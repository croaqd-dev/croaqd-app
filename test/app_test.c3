// Tests for the app logic in src/app and src/pages: when changes may be written to
// the guitar, what gets written, the backup taken first, and the small
// helpers behind the pages. HOME points at a temp folder so nothing touches
// the real ~/.config/croaqd. Run with: c3c test
module croaqd::app_test;
import croaqd, croaqd::model, croaqd::protocol, croaqd::session, croaqd::ble, croaqd::testing;
import std::io, std::os::env;

const String HOME = "/tmp/croaqd_app_test";

FakeGuitar guitar;

// A fresh app with HOME in a clean temp folder.
fn void fresh()
{
	guitar.close();
	croaqd::app.session.disconnect();
	croaqd::app = { .remap_pkey = -1, .remap_on_start = -1 };
	croaqd::app.settings = model::defaults();
	croaqd::app.mirror = model::defaults();
	@pool() { (void)path::rmtree(path::tnew(HOME)!!); };
	(void)path::mkdir(HOME, true);
	env::set_var("HOME", HOME);
}

// Connected to a (fake) guitar with every table read, as after connecting.
fn void fresh_live()
{
	fresh();
	guitar.attach(&croaqd::app.session.link);
	foreach (&r : croaqd::app.status.table_read) *r = true;
	croaqd::app.status.settings_read = true;
	know_everything();
	croaqd::app.snapshot = croaqd::app.settings;
	croaqd::app.snapshot_taken = true;
}

// Mark every setting and key as answered by the guitar.
fn void know_everything()
{
	foreach (cmd : protocol::READ_SETTINGS) croaqd::app.status.setting_known[cmd[1]] = true;
	foreach (&t : croaqd::app.status.key_known)
	{
		foreach (&k : *t) *k = true;
	}
}

fn int backups()
{
	int n = 0;
	@pool()
	{
		PathList? list = path::ls(tmem, path::tnew(string::tformat("%s/.config/croaqd/backups", HOME))!!);
		if (catch list) return 0;
		foreach (p : list) if (((String)p).ends_with(".croaqd")) n++;
	};
	return n;
}

// ---------------------------------------------------------------------------
// Write gating
// ---------------------------------------------------------------------------

fn void nothing_is_written_while_send_changes_is_off() @test
{
	fresh_live();
	defer fresh();
	croaqd::app.settings.led_preset = 3;
	croaqd::app.settings.mapping[1][0] = 0x09;
	assert(croaqd::unsent_changes() == 2);
	croaqd::sync_to_guitar();
	assert(croaqd::app.session.count == 0);
	assert(backups() == 0, "Not even a backup");
	assert(croaqd::app.mirror.led_preset == 1, "The mirror still shows the guitar");
}

fn void nothing_is_written_before_every_table_is_read() @test
{
	fresh_live();
	defer fresh();
	croaqd::app.snapshot_taken = false;
	croaqd::app.writes_allowed = true;
	croaqd::app.settings.led_preset = 3;
	assert(!croaqd::can_write());
	croaqd::sync_to_guitar();
	assert(croaqd::app.session.count == 0);
}

fn void nothing_is_written_in_the_demo() @test
{
	fresh();
	defer fresh();
	croaqd::app.demo = true;
	croaqd::app.snapshot_taken = true;
	croaqd::app.writes_allowed = true;
	croaqd::app.settings.led_preset = 3;
	assert(croaqd::connected() && !croaqd::live());
	croaqd::sync_to_guitar();
	assert(croaqd::app.session.count == 0);
}

fn void changes_are_backed_up_then_written() @test
{
	fresh_live();
	defer fresh();
	croaqd::app.writes_allowed = true;
	croaqd::app.settings.led_preset = 3;
	croaqd::app.settings.mapping[1][0] = 0x09;
	croaqd::sync_to_guitar();
	assert(backups() == 1, "A backup is saved before the first write");
	assert(croaqd::app.backup_saved);
	assert(croaqd::app.session.writes_queued == 2);
	assert(croaqd::app.mirror.led_preset == 3 && croaqd::app.mirror.mapping[1][0] == 0x09, "The mirror assumes success");
	assert(croaqd::unsent_changes() == 0);

	// The commands on the wire, in order.
	GuitarSettings s;
	GuitarStatus st;
	char[][] want = { x"51 2F 03", x"50 2F", x"51 30 01 00 09 23 05" };
	foreach (w : want)
	{
		croaqd::app.session.update(100, &s, &s, &st);
		assert(guitar.next_command() == w);
		croaqd::app.session.waiting = false;   // Skip the reply
	}

	// Later changes don't make a second backup.
	croaqd::app.settings.led_preset = 4;
	croaqd::sync_to_guitar();
	assert(backups() == 1);
}

fn void the_backup_holds_the_guitars_settings_not_the_edits() @test
{
	fresh_live();
	defer fresh();
	croaqd::app.writes_allowed = true;
	croaqd::app.settings.led_preset = 3;
	croaqd::sync_to_guitar();
	GuitarSettings backup = model::defaults();
	backup.led_preset = 0;
	model::load_file(croaqd::app.backup_path, &backup)!!;
	assert(backup.led_preset == 1, "The value from before the change");
}

fn void no_backup_means_no_write() @test
{
	fresh_live();
	defer fresh();
	env::set_var("HOME", "/proc/croaqd-no-such-home");   // Can't create folders here
	croaqd::app.writes_allowed = true;
	croaqd::app.settings.led_preset = 3;
	croaqd::sync_to_guitar();
	assert(croaqd::app.session.count == 0);
	assert(!croaqd::app.writes_allowed, "Send Changes is switched back off");
	assert(croaqd::app.notice.contains("backup"));
}

fn void the_default_table_is_never_written() @test
{
	fresh_live();
	defer fresh();
	croaqd::app.writes_allowed = true;
	croaqd::app.settings.mapping[0][0] = 0x09;
	croaqd::app.settings.strum_sensitivity = 0;   // Not writable either
	croaqd::app.settings.led_brightness = 9;
	assert(croaqd::unsent_changes() == 0);
	croaqd::sync_to_guitar();
	assert(croaqd::app.session.count == 0);
}

fn void factory_reset_needs_send_changes_and_a_backup() @test
{
	fresh_live();
	defer fresh();
	croaqd::factory_reset();
	assert(croaqd::app.session.count == 0, "Off: nothing happens");

	croaqd::app.writes_allowed = true;
	croaqd::factory_reset();
	assert(backups() == 1);
	assert(croaqd::app.session.queue[0].bytes[:2] == x"51 15");
	assert(croaqd::app.session.count == 1 + protocol::READ_SETTINGS.len, "Then everything is read again");
	assert(!croaqd::app.snapshot_taken, "Writes pause until the re-read finishes");
	assert(!croaqd::app.status.settings_read);
	foreach (r : croaqd::app.status.table_read) assert(!r);
}

fn void factory_reset_without_a_backup_does_nothing() @test
{
	fresh_live();
	defer fresh();
	env::set_var("HOME", "/proc/croaqd-no-such-home");
	croaqd::app.writes_allowed = true;
	croaqd::factory_reset();
	assert(croaqd::app.session.count == 0);
	assert(croaqd::app.notice.contains("not reset"));
}

fn void tilt_reset_needs_send_changes() @test
{
	fresh_live();
	defer fresh();
	croaqd::reset_tilt_limits();
	assert(croaqd::app.session.count == 0);
	croaqd::app.writes_allowed = true;
	croaqd::reset_tilt_limits();
	assert(croaqd::app.session.count == 3);
}

// ---------------------------------------------------------------------------
// Page helpers
// ---------------------------------------------------------------------------

fn void restore_defaults_keeps_mappings_on_a_connected_guitar() @test
{
	fresh_live();
	defer fresh();
	croaqd::app.settings.mapping[2][4] = 0x09;
	croaqd::app.settings.led_preset = 4;
	croaqd::restore_all_defaults();
	assert(croaqd::app.settings.led_preset == 1);
	assert(croaqd::app.settings.mapping[2][4] == 0x09);
	assert(croaqd::app.notice.contains("kept"));
}

fn void restore_defaults_resets_everything_offline() @test
{
	fresh();
	defer fresh();
	croaqd::app.settings.mapping[2][4] = 0x09;
	croaqd::restore_all_defaults();
	assert(croaqd::app.settings.mapping[2][4] == model::DEFAULT_MAPPING[4]);
}

fn void write_status_reports_progress() @test
{
	fresh_live();
	defer fresh();
	Session* s = &croaqd::app.session;
	@pool()
	{
		assert(croaqd::write_status() == "");
		s.writes_queued = 3;
		s.writes_confirmed = 1;
		assert(croaqd::write_status().contains("2 left"));
		s.writes_confirmed = 2;
		s.writes_failed = 1;
		assert(croaqd::write_status().contains("1 of 3"));
		s.writes_failed = 0;
		s.writes_confirmed = 3;
		assert(croaqd::write_status() == "All changes are saved on the guitar.");
	};
	croaqd::app.session.link.state = IDLE;
	assert(croaqd::write_status() == "", "Nothing to say offline");
}

fn void join_notes_skips_empty_parts() @test
{
	@pool()
	{
		assert(croaqd::join_notes("", "b") == "b");
		assert(croaqd::join_notes("a", "") == "a");
		assert(croaqd::join_notes("a.", "b.") == "a. b.");
	};
}

fn void output_index_finds_each_output() @test
{
	foreach (i, o : model::OUTPUTS) assert(croaqd::output_index(o.code) == i);
	assert(croaqd::output_index(0x42) == -1);
}

fn void remap_menu_groups_are_in_range() @test
{
	int last = -1;
	foreach (g : croaqd::OUTPUT_MENU_GROUPS)
	{
		assert(g > last && g < model::OUTPUTS.len - 1, "Separators sit between items, in order");
		last = g;
	}
}

fn void sidebar_groups() @test
{
	assert(croaqd::starts_group(1) && croaqd::starts_group(6));
	assert(!croaqd::starts_group(0) && !croaqd::starts_group(7));
	assert(croaqd::PAGES[croaqd::PAGE_TILT].name == "Tilt");
}

// ---------------------------------------------------------------------------
// Guitar address
// ---------------------------------------------------------------------------

fn void address_is_trimmed_and_truncated() @test
{
	fresh();
	defer fresh();
	croaqd::set_address("  12:34:56:78:9A:00\n");
	assert(croaqd::app.address == "12:34:56:78:9A:00");
	croaqd::set_address("0123456789012345678901234567890123456789");
	assert(croaqd::app.address.len == 32, "Never overflows its buffer");
}

fn void address_is_remembered() @test
{
	fresh();
	defer fresh();
	croaqd::set_address("12:34:56:78:9A:00");
	croaqd::save_address();
	croaqd::set_address("");
	croaqd::load_address();
	assert(croaqd::app.address == "12:34:56:78:9A:00");
}

fn void old_settings_folder_is_moved_once() @test
{
	fresh();
	defer fresh();
	@pool()
	{
		String old_dir = string::tformat("%s/.config/croakd", HOME);
		String new_dir = string::tformat("%s/.config/croaqd", HOME);
		(void)path::mkdir(old_dir, true);
		file::save(string::tformat("%s/address", old_dir), "AA:BB:CC:DD:EE:FF")!!;
		croaqd::migrate_old_config();
		assert(!file::is_dir(old_dir) && file::is_dir(new_dir));
		croaqd::load_address();
		assert(croaqd::app.address == "AA:BB:CC:DD:EE:FF");

		// An existing new folder is never overwritten.
		(void)path::mkdir(old_dir, true);
		croaqd::migrate_old_config();
		assert(file::is_dir(old_dir), "Left alone when croaqd's folder exists");
	};
}

// ---------------------------------------------------------------------------
// Opening a file, quitting, and incomplete reads
// ---------------------------------------------------------------------------

fn void opening_a_file_switches_send_changes_off() @test
{
	fresh_live();
	defer fresh();
	croaqd::app.writes_allowed = true;
	GuitarSettings f = model::defaults();
	f.led_preset = 4;
	f.mapping[2][0] = 0x09;
	String p = HOME +++ "/file.croaqd";
	model::save_file(p, &f)!!;
	assert(croaqd::open_config(p));
	assert(croaqd::app.settings.led_preset == 4);
	assert(!croaqd::app.writes_allowed, "Send Changes is off after opening a file");
	assert(croaqd::app.notice.contains("Turn on Send Changes"));
	croaqd::sync_to_guitar();
	assert(croaqd::app.session.count == 0, "Nothing is written");
	assert(croaqd::unsent_changes() == 2, "The file's changes wait to be sent");
	assert(backups() == 0);
}

fn void opening_a_bad_file_changes_nothing() @test
{
	fresh_live();
	defer fresh();
	croaqd::app.writes_allowed = true;
	assert(!croaqd::open_config(HOME +++ "/missing.croaqd"));
	assert(croaqd::app.writes_allowed, "A failed open leaves Send Changes alone");
	assert(croaqd::unsent_changes() == 0);
}

fn void quitting_asks_only_while_changes_are_in_flight() @test
{
	fresh_live();
	defer fresh();
	assert(croaqd::request_quit(), "Nothing to send: quit at once");
	croaqd::app.settings.led_preset = 3;
	assert(croaqd::changes_in_flight() == 0, "Unsent changes with Send Changes off are not in flight");
	assert(croaqd::request_quit());

	croaqd::app.writes_allowed = true;
	assert(croaqd::changes_in_flight() == 1, "About to be sent");
	assert(!croaqd::request_quit());
	assert(croaqd::app.confirm_quit, "The alert opens");
	croaqd::sync_to_guitar();
	assert(croaqd::changes_in_flight() == 1, "Queued and not yet confirmed");
	assert(!croaqd::request_quit());

	croaqd::app.session.writes_confirmed = croaqd::app.session.writes_queued;
	assert(croaqd::changes_in_flight() == 0);
	assert(croaqd::request_quit(), "Confirmed: quit");
}

fn void quitting_offline_never_asks() @test
{
	fresh();
	defer fresh();
	croaqd::app.writes_allowed = true;
	croaqd::app.settings.led_preset = 3;
	assert(croaqd::request_quit());
	assert(!croaqd::app.confirm_quit);
}

fn void no_backup_until_the_guitar_answered_everything() @test
{
	fresh_live();
	defer fresh();
	croaqd::app.snapshot_taken = false;
	croaqd::app.status.key_known[3][7] = false;
	croaqd::take_snapshot_when_ready();
	assert(!croaqd::app.snapshot_taken, "One key missing: no snapshot, so no writes");
	assert(croaqd::read_incomplete(), "Every read finished, one value missing");
	croaqd::app.status.key_known[3][7] = true;
	croaqd::take_snapshot_when_ready();
	assert(croaqd::app.snapshot_taken);
	assert(!croaqd::read_incomplete());
}

fn void saving_while_connected_needs_every_value_from_the_guitar() @test
{
	fresh_live();
	defer fresh();
	String p = HOME +++ "/save.croaqd";
	croaqd::app.status.setting_known[0x39] = false;
	assert(!croaqd::save_config_to(p));
	assert(!file::exists(p));
	assert(croaqd::app.notice.contains("connect again"));

	croaqd::app.status.settings_read = false;   // Still reading
	assert(!croaqd::save_config_to(p));
	assert(croaqd::app.notice.contains("still reading"));

	croaqd::app.status.setting_known[0x39] = true;
	assert(croaqd::save_config_to(p));
	assert(file::exists(p));
}

fn void saving_offline_always_works() @test
{
	fresh();
	defer fresh();
	String p = HOME +++ "/offline.croaqd";
	assert(croaqd::save_config_to(p));
	assert(file::exists(p));
}

fn void factory_reset_forgets_what_was_read() @test
{
	fresh_live();
	defer fresh();
	croaqd::app.writes_allowed = true;
	croaqd::factory_reset();
	assert(!croaqd::app.status.setting_known[0x2C]);
	assert(!croaqd::app.status.key_known[0][0]);
}
