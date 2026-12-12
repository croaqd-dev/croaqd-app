// Tests for the command session: queueing, one command in flight at a
// time, replies applied to both copies of the settings, write checking and
// timeouts. A fake guitar on a socket pair stands in for Bluetooth.
// Run with: c3c test
module croaqd::session::test;
import croaqd::session, croaqd::protocol, croaqd::model, croaqd::ble, croaqd::testing;

struct Rig
{
	Session s;
	FakeGuitar g;
	GuitarSettings app;
	GuitarSettings mirror;
	GuitarStatus st;
	double now;
}

fn void Rig.init(&self)
{
	*self = {};
	self.g.attach(&self.s.link);
	self.app = model::defaults();
	self.mirror = model::defaults();
}

fn void Rig.free(&self)
{
	self.s.disconnect();
	self.g.close();
}

// One frame, `dt` seconds after the last.
fn void Rig.tick(&self, double dt = 0.016)
{
	self.now += dt;
	self.s.update(self.now, &self.app, &self.mirror, &self.st);
}

// Tick, then expect exactly this command on the wire and nothing else.
fn void Rig.expect(&self, char[] cmd, String msg = "Unexpected command")
{
	self.tick();
	assert(self.g.next_command() == cmd, "%s", msg);
	assert(self.g.next_command().len == 0, "Only one command is in flight");
}

// The guitar answers with a notification; the next tick handles it.
fn void Rig.reply(&self, char[] v) => self.g.notify(v);

fn void sends_one_command_at_a_time() @test
{
	Rig r;
	r.init();
	defer r.free();
	assert(r.s.queue_command(x"50 2C", true));
	assert(r.s.queue_command(x"50 2D", true));
	assert(r.s.remaining() == 2);
	r.expect(x"50 2C");
	r.tick();
	assert(r.g.next_command().len == 0, "Waits for the reply");
	assert(r.s.remaining() == 2, "One waiting, one queued");
	r.reply(x"D0 2C 04");
	r.expect(x"50 2D", "The reply releases the next command");
	assert(r.app.strum_sensitivity == 4 && r.mirror.strum_sensitivity == 4, "Replies reach both copies");
	r.reply(x"D0 2D 01");
	r.tick();
	assert(r.s.remaining() == 0);
}

fn void a_reply_to_another_command_does_not_release_the_queue() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.queue_command(x"50 2C", true);
	r.s.queue_command(x"50 2D", true);
	r.expect(x"50 2C");
	r.reply(x"D0 2E 05");            // Unsolicited, for another setting
	r.tick();
	assert(r.g.next_command().len == 0);
	assert(r.app.led_brightness == 5, "It is still applied");
	assert(r.s.waiting);
}

fn void sensor_frames_update_pitch_and_answer_nothing() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.queue_command(x"50 2C", true);
	r.expect(x"50 2C");
	r.reply(x"D4 04 20 9C 00 80 C4 75 00 80 00 80 00 80");
	r.tick();
	assert(r.st.pitch_valid);
	assert(r.s.waiting, "A sensor frame is not a reply");
}

fn void a_missing_reply_times_out_and_moves_on() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.queue_command(x"50 2C", true);
	r.s.queue_command(x"50 2D", true);
	r.expect(x"50 2C");
	r.tick(session::REPLY_TIMEOUT - 0.1);
	assert(r.g.next_command().len == 0, "Still waiting before the timeout");
	r.tick(0.2);
	assert(r.s.timeouts == 1);
	assert(r.g.next_command() == x"50 2D", "The next command goes out");
	r.reply(x"D0 2D 01");
	r.tick();
	assert(r.g.next_command() == x"50 2C", "Then the read that timed out is asked again");
}

fn void a_read_is_tried_three_times_then_given_up() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.queue_command(x"50 2E", true, session::TAG_SETTINGS);
	int sent = 0;
	for (int i = 0; i < 10; i++)
	{
		r.tick(1.0);
		while (r.g.next_command().len) sent++;
		if (i < 2) assert(!r.st.settings_read, "Not finished while a retry is pending");
	}
	assert(sent == session::MAX_TRIES);
	assert(r.s.remaining() == 0);
	assert(r.st.settings_read, "Finished after the last try");
	assert(!r.st.setting_known[0x2E], "But the value is not the guitar's");
}

fn void a_retry_that_gets_an_answer_counts() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.queue_command(x"50 2E", true, session::TAG_SETTINGS);
	r.expect(x"50 2E");
	r.tick(1.0);
	assert(r.g.next_command() == x"50 2E", "Sent again");
	r.reply(x"D0 2E 07");
	r.tick();
	assert(r.st.settings_read && r.st.setting_known[0x2E]);
	assert(r.app.led_brightness == 7);
	assert(r.s.remaining() == 0);
}

fn void writes_are_never_sent_twice() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.write_mapping(1, 0, 0x09, 0x23);
	r.expect(x"51 30 01 00 09 23 05");
	r.tick(1.0);
	assert(r.g.next_command() == x"50 30 00 00 00 00 05", "A failed write is read back, not repeated");
	r.s.queue_command(x"51 15", true);
	r.tick(1.0);                       // The read back times out and is retried
	r.tick(1.0);
	r.tick(1.0);
	int resets = 0;
	for (int i = 0; i < 6; i++)
	{
		r.tick(1.0);
		while (true)
		{
			char[] c = r.g.next_command();
			if (!c.len) break;
			if (c == x"51 15") resets++;
		}
	}
	assert(resets <= 1, "A factory reset that isn't answered is not repeated");
}

fn void read_settings_reads_everything_then_marks_settings_read() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.read_settings();
	assert(r.s.count == protocol::READ_SETTINGS.len);
	foreach (i, cmd : protocol::READ_SETTINGS)
	{
		r.expect(cmd);
		assert(!r.st.settings_read, "Not before the last reply");
		char[3] reply = { protocol::REPLY_GET, cmd[1], 0 };
		r.reply(&reply);
	}
	r.tick();
	assert(r.st.settings_read);
}

fn void settings_read_finishes_even_if_the_guitar_never_answers() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.read_settings();
	int attempts = protocol::READ_SETTINGS.len * session::MAX_TRIES;
	for (int i = 0; i < attempts; i++) r.tick(1.0);
	assert(!r.st.settings_read);
	r.tick(1.0);
	assert(r.st.settings_read);
	assert(r.s.timeouts == attempts);
	assert(!protocol::fully_read(&r.st), "Nothing is known");
}

fn void read_table_reads_all_keys_of_that_table() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.read_table(2);   // Mode 6
	for (int k = 0; k < model::PKEY_COUNT; k++)
	{
		char[7] want = protocol::get_mapping((char)k, 6);
		r.expect(&want);
		char[7] reply = { protocol::REPLY_GET, 0x30, 0x01, (char)k, 0x1B, 0x23, 6 };
		r.reply(&reply);
	}
	r.tick();
	assert(r.st.table_read[2]);
	assert(!r.st.table_read[1]);
	for (int k = 0; k < model::PKEY_COUNT; k++) assert(r.app.mapping[2][k] == 0x1B);
}

fn void a_mapping_write_is_confirmed_by_its_echo() @test
{
	Rig r;
	r.init();
	defer r.free();
	assert(r.s.write_mapping(1, 0, 0x09, 0x23));
	assert(r.s.writes_pending() == 1);
	r.expect(x"51 30 01 00 09 23 05");
	r.reply(x"D1 30 01 00 09 23 05");
	r.tick();
	assert(r.s.writes_confirmed == 1 && r.s.writes_failed == 0);
	assert(r.s.writes_pending() == 0);
	assert(r.mirror.mapping[1][0] == 0x09, "The echo updates the mirror");
}

fn void an_unconfirmed_mapping_write_reads_the_key_back() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.write_mapping(1, 3, 0x09, 0x23);
	r.expect(x"51 30 01 03 09 23 05");
	r.reply(x"D1 30 01 03 09 23 06");   // Echo for another table: not ours
	r.tick();
	r.tick(1.0);
	assert(r.s.writes_failed == 1 && r.s.writes_confirmed == 0);
	assert(r.g.next_command() == x"50 30 00 03 00 00 05", "Reads the key back to show the truth");
	r.reply(x"D0 30 01 03 12 23 05");
	r.tick();
	assert(r.app.mapping[1][3] == 0x12 && r.mirror.mapping[1][3] == 0x12);
}

fn void a_setting_write_is_checked_by_reading_it_back() @test
{
	Rig r;
	r.init();
	defer r.free();
	assert(r.s.write_setting(0x2F, 3));
	r.expect(x"51 2F 03");
	r.reply(x"D1 2F 03");
	r.expect(x"50 2F", "Then the verify read");
	assert(r.s.writes_pending() == 1, "The echo alone does not confirm it");
	r.reply(x"D0 2F 03");
	r.tick();
	assert(r.s.writes_confirmed == 1 && r.s.writes_pending() == 0);
	assert(r.app.led_preset == 3);
}

fn void a_setting_write_that_did_not_stick_fails() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.write_setting(0x2F, 3);
	r.expect(x"51 2F 03");
	r.tick(1.0);                      // No echo: the verify read decides
	assert(r.s.writes_failed == 0);
	assert(r.g.next_command() == x"50 2F");
	r.reply(x"D0 2F 01");
	r.tick();
	assert(r.s.writes_failed == 1 && r.s.writes_confirmed == 0);
	assert(r.app.led_preset == 1, "The guitar's real value is shown");
}

fn void a_verify_read_that_never_answers_fails_the_write() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.write_setting(0x3C, 2);
	r.expect(x"51 3C 02");
	r.reply(x"D1 3C 02");
	r.expect(x"50 3C 00");
	r.tick(1.0);
	assert(r.s.writes_failed == 1);
}

fn void only_writable_settings_can_be_written() @test
{
	Session s;
	assert(!s.write_setting(0x2C, 1), "Strum's write format is unknown");
	assert(!s.write_setting(0x2E, 1), "Brightness range is unknown");
	assert(!s.write_setting(0x1A, 0), "Never update mode");
	assert(s.count == 0 && s.writes_queued == 0);
}

fn void the_stream_starts_once_and_needs_no_reply() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.start_stream();
	r.s.start_stream();
	r.s.queue_command(x"50 2C", true);
	r.tick();
	assert(r.g.next_command() == x"52 03");
	assert(r.g.next_command() == x"50 2C", "No wait after a command without a reply");
	assert(r.g.next_command().len == 0, "Started only once");
}

fn void tilt_reset_and_factory_reset_send_the_known_commands() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.reset_tilt_limits();
	r.expect(x"51 34 01");
	r.tick(1.0);
	assert(r.g.next_command() == x"51 34 00");
	r.tick(1.0);
	assert(r.g.next_command() == x"50 32", "Then reads the limits back");
	r.reply(x"D0 32 70 65 90 9A");
	r.tick();
	r.s.factory_reset();
	r.expect(x"51 15");
}

fn void the_queue_has_a_limit() @test
{
	Session s;
	for (int i = 0; i < session::MAX_PENDING; i++) assert(s.queue_command(x"50 2C", true));
	assert(!s.queue_command(x"50 2C", true), "Full");
	assert(!s.write_setting(0x2F, 1), "A write needs room for its verify read too");
	assert(s.writes_queued == 0);
	char[9] long_cmd = x"50 2C 00 00 00 00 00 00 00";
	Session t;
	assert(!t.queue_command(&long_cmd, true), "Commands longer than MAX_COMMAND are refused");
}

fn void a_disallowed_command_in_the_queue_is_never_sent() @test
{
	Rig r;
	r.init();
	defer r.free();
	// Bypass queue_command's check, as memory corruption might.
	r.s.queue[0] = { .bytes = { 0x50, 0x1A, 0, 0, 0, 0, 0, 0 }, .len = 2, .expect_reply = true, .tag = session::TAG_NONE };
	r.s.count = 1;
	r.s.queue_command(x"50 2C", true);
	r.tick();
	assert(r.g.next_command() == x"50 2C", "Skipped straight to the next command");
	assert(r.s.refused == 1);
}

fn void nothing_is_sent_while_disconnected() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.link.state = SETUP_NOTIFY;
	r.s.queue_command(x"50 2C", true);
	r.tick();
	assert(r.g.drain() == 0);
	assert(!r.s.connected());
	assert(r.s.count == 1, "Kept for when the link is ready");
}

fn void disconnect_clears_the_session() @test
{
	Rig r;
	r.init();
	defer r.g.close();
	r.s.write_mapping(1, 0, 0x09, 0x23);
	r.tick();
	r.s.disconnect();
	assert(r.s.remaining() == 0);
	assert(r.s.writes_queued == 0 && r.s.writes_pending() == 0);
	assert(!r.s.connected());
	assert(!r.s.stream_started);
}

// Every public operation, with every reply missing: the wire must never carry
// 50 1A or any command outside the allow-list.
fn void no_operation_ever_sends_a_disallowed_command() @test
{
	Rig r;
	r.init();
	defer r.free();
	r.s.read_settings();
	for (int t = 0; t < model::TABLE_COUNT; t++) r.s.read_table(t);
	for (int t = 0; t < model::TABLE_COUNT; t++)
	{
		for (int k = 0; k < model::PKEY_COUNT; k++) r.s.write_mapping(t, k, 0x10, 0x23);
	}
	for (int c = 0; c < 256; c++) r.s.write_setting((char)c, 1);
	r.s.reset_tilt_limits();
	r.s.factory_reset();
	r.s.start_stream();
	int sent = 0;
	for (int i = 0; i < 2000 && r.s.remaining() > 0; i++)
	{
		r.tick(1.0);
		while (true)
		{
			char[] cmd = r.g.next_command();
			if (!cmd.len) break;
			assert(protocol::is_allowed(cmd), "Only allowed commands reach the guitar");
			assert(!(cmd[0] == 0x50 && cmd[1] == 0x1A), "Never update mode");
			sent++;
		}
	}
	assert(sent > 100);
}
