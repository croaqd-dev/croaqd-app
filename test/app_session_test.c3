// Tests for update_session(), the per-frame Bluetooth work in src/app/guitar_link.c3:
// what croaqd reads when a guitar connects, in what order, and the whole
// path from connecting to a confirmed write. A simulated guitar answers
// on the fake link. Run with: c3c test
module croaqd::app_session_test;
import croaqd, croaqd::app_test, croaqd::model, croaqd::protocol, croaqd::session, croaqd::ble, croaqd::testing;
import std::io;

// A guitar that answers like the real one: settings read back what was last
// set, mapping reads return what was last written (A everywhere at first).
struct SimGuitar
{
	char[256] value;
	char[model::PKEY_COUNT][256] map;   // [table id][pkey]
	bool silent;                         // Answer nothing
	int ignore_table;                    // Never answer reads of this table id (0 = none)
	int commands;
	int streams;
}

fn void SimGuitar.init(&self)
{
	*self = {};
	foreach (&v : self.value) *v = 1;
	foreach (&t : self.map)
	{
		foreach (&k : *t) *k = 0x10;
	}
}

fn void SimGuitar.answer(&self, char[] cmd)
{
	self.commands++;
	if (self.silent) return;
	switch (cmd[0])
	{
		case 0x50:
			if (cmd[1] == 0x30)
			{
				if (cmd[6] == self.ignore_table) return;
				char[7] r = { 0xD0, 0x30, 0x01, cmd[3], self.map[cmd[6]][cmd[3]], 0x23, cmd[6] };
				app_test::guitar.notify(&r);
				return;
			}
			if (cmd[1] == 0x32)
			{
				app_test::guitar.notify(x"D0 32 70 65 90 9A");
				return;
			}
			char[3] r = { 0xD0, cmd[1], self.value[cmd[1]] };
			app_test::guitar.notify(&r);
		case 0x51:
			if (cmd[1] == 0x30 && cmd.len == 7) self.map[cmd[6]][cmd[3]] = cmd[4];
			if (cmd.len == 3) self.value[cmd[1]] = cmd[2];
			char[8] echo;
			echo[0] = 0xD1;
			echo[1:cmd.len - 1] = cmd[1..];
			app_test::guitar.notify(echo[:cmd.len]);
		case 0x52:
			self.streams++;
			app_test::guitar.notify(x"D2 03 01");
	}
}

// Run frames until nothing is queued (or a frame limit), answering everything.
fn void SimGuitar.pump(&self, int max_frames = 2000)
{
	for (int f = 0; f < max_frames; f++)
	{
		croaqd::update_session();
		while (true)
		{
			char[] cmd = app_test::guitar.next_command();
			if (!cmd.len) break;
			self.answer(cmd);
		}
		if (croaqd::app.session.remaining() == 0 && f > 2) return;
	}
}

// A connection that has just finished its handshake on this frame.
fn void just_connected()
{
	app_test::fresh();
	app_test::guitar.attach(&croaqd::app.session.link, SETUP_NOTIFY);
	app_test::guitar.send_pdu(x"13");   // Write response: notifications are on
}

fn void connecting_reads_every_setting_then_every_table() @test
{
	just_connected();
	defer app_test::fresh();
	croaqd::update_session();
	assert(croaqd::app.session.connected());
	assert(app_test::guitar.drain() == 0, "Reads are queued on the frame the link becomes ready");
	croaqd::update_session();
	assert(app_test::guitar.next_command() == protocol::READ_SETTINGS[0], "Settings first");
	assert(croaqd::app.session.remaining() == protocol::READ_SETTINGS.len + model::TABLE_COUNT * model::PKEY_COUNT);
	foreach (r : croaqd::app.table_requested) assert(r, "Every table is queued");
}

fn void the_table_on_screen_is_read_first() @test
{
	just_connected();
	defer app_test::fresh();
	croaqd::app.table = 3;
	SimGuitar g;
	g.init();
	croaqd::update_session();
	for (int i = 0; i < 200; i++)
	{
		char[] cmd = app_test::guitar.next_command();
		if (cmd.len && cmd[1] == 0x30)
		{
			assert(cmd[6] == model::TABLE_IDS[3], "Mode 7, the one on screen, comes first");
			return;
		}
		if (cmd.len) g.answer(cmd);
		croaqd::update_session();
	}
	assert(false, "No table was read");
}

fn void a_full_read_allows_writing_and_a_write_is_confirmed() @test
{
	just_connected();
	defer app_test::fresh();
	SimGuitar g;
	g.init();
	g.map[5][4] = 0x12;
	g.value[0x2F] = 2;
	g.pump();
	assert(croaqd::app.status.settings_read && croaqd::all_tables_read());
	assert(protocol::fully_read(&croaqd::app.status));
	assert(croaqd::app.snapshot_taken && croaqd::can_write());
	assert(croaqd::app.settings.mapping[1][4] == 0x12 && croaqd::app.settings.led_preset == 2, "The guitar's values are on screen");
	assert(croaqd::unsent_changes() == 0, "Screen and mirror agree");
	int reads = g.commands;
	assert(reads == protocol::READ_SETTINGS.len + model::TABLE_COUNT * model::PKEY_COUNT, "Each read once, none repeated");

	// Change two things and send them.
	croaqd::app.writes_allowed = true;
	croaqd::app.settings.led_preset = 4;
	croaqd::app.settings.mapping[2][0] = 0x09;
	g.pump();
	assert(app_test::backups() == 1);
	assert(g.value[0x2F] == 4 && g.map[6][0] == 0x09, "The guitar holds the changes");
	assert(croaqd::app.session.writes_confirmed == 2 && croaqd::app.session.writes_failed == 0);
	assert(croaqd::changes_in_flight() == 0);
	@pool() { assert(croaqd::write_status() == "All changes are saved on the guitar."); };
}

fn void a_guitar_that_never_answers_a_table_blocks_writes() @test
{
	just_connected();
	defer app_test::fresh();
	SimGuitar g;
	g.init();
	g.ignore_table = 8;
	// Without real time passing nothing times out, so the reads stay pending.
	for (int i = 0; i < 300; i++)
	{
		croaqd::update_session();
		while (true)
		{
			char[] cmd = app_test::guitar.next_command();
			if (!cmd.len) break;
			g.answer(cmd);
		}
	}
	assert(!croaqd::app.snapshot_taken && !croaqd::can_write());
	croaqd::app.writes_allowed = true;
	croaqd::app.settings.led_preset = 4;
	int before = g.commands;
	croaqd::update_session();
	assert(app_test::guitar.drain() == 0 || g.commands == before, "Nothing written");
	assert(app_test::backups() == 0);
}

fn void the_tilt_page_starts_the_sensor_stream_once() @test
{
	just_connected();
	defer app_test::fresh();
	SimGuitar g;
	g.init();
	croaqd::app.page = croaqd::PAGE_TILT;
	g.pump();
	croaqd::update_session();
	croaqd::update_session();
	assert(g.streams == 1);
}

fn void other_pages_never_start_the_stream() @test
{
	just_connected();
	defer app_test::fresh();
	SimGuitar g;
	g.init();
	croaqd::app.page = 2;
	g.pump();
	assert(g.streams == 0);
}

fn void the_demo_never_touches_bluetooth() @test
{
	app_test::fresh();
	defer app_test::fresh();
	app_test::guitar.attach(&croaqd::app.session.link);
	croaqd::app.demo = true;
	croaqd::update_session();
	assert(app_test::guitar.drain() == 0);
	assert(croaqd::app.session.remaining() == 0);
}

fn void nothing_is_read_while_not_connected() @test
{
	app_test::fresh();
	defer app_test::fresh();
	croaqd::update_session();
	assert(croaqd::app.session.remaining() == 0);
	foreach (r : croaqd::app.table_requested) assert(!r);
}

fn void disconnect_forgets_the_guitar() @test
{
	just_connected();
	defer app_test::fresh();
	SimGuitar g;
	g.init();
	g.pump();
	assert(croaqd::app.snapshot_taken);
	croaqd::disconnect();
	assert(!croaqd::app.snapshot_taken && !croaqd::app.status.settings_read);
	assert(!croaqd::live() && !croaqd::can_write());
	foreach (r : croaqd::app.table_requested) assert(!r);
}

// ---------------------------------------------------------------------------
// Small helpers of the app
// ---------------------------------------------------------------------------

fn void run_capture_keeps_the_start_of_the_output() @test
{
	char[64] buf;
	assert(croaqd::run_capture("printf 'one\\ntwo\\n'", &buf) == "one\ntwo\n");
	char[5] small;
	assert(croaqd::run_capture("echo abcdefgh", &small) == "abcd", "Cut to fit, leaving room for the terminator");
	assert(croaqd::run_capture("true", &buf) == "", "No output");
	assert(croaqd::run_capture("croaqd-no-such-command 2>/dev/null", &buf) == "");
}

fn void go_to_page_clamps_and_scrolls_to_the_top() @test
{
	app_test::fresh();
	defer app_test::fresh();
	croaqd::app.scroll = 120;
	croaqd::go_to_page(3);
	assert(croaqd::app.page == 3 && croaqd::app.scroll == 0);
	croaqd::go_to_page(99);
	assert(croaqd::app.page == croaqd::PAGES.len - 1);
	croaqd::go_to_page(-1);
	assert(croaqd::app.page == 0);
}
