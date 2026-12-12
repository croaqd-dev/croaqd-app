// guitar_link.c3: connecting to the guitar, reading it, and sending changes.
//
// Writes only happen while "Send Changes to Guitar" is on, only after every
// value has been read back once, and only after a backup file was saved.
module croaqd;
import std::io, std::math, std::time;
import raylib6::rl;
import croaqd::model, croaqd::session, croaqd::ble, croaqd::protocol, croaqd::text;

fn void connect()
{
	app.status = {};
	app.table_requested = {};
	app.snapshot_taken = false;
	app.backup_saved = false;
	app.mirror = app.settings;
	app.session.connect(app.address, rl::get_time());
}

fn void disconnect()
{
	app.session.disconnect();
	app.status = {};
	app.table_requested = {};
	app.snapshot_taken = false;
}

// Save the snapshot of the guitar's settings and mappings, once per
// connection, before anything is written.
// @return "false if the file couldn't be written"
fn bool save_backup()
{
	if (app.backup_saved) return true;
	@pool()
	{
		String? config = config_dir();
		if (catch config) return false;
		String dir = string::tformat("%s/backups", config);
		(void)path::mkdir(dir, true);
		DateTime t = datetime::now().to_local().date_time;
		String p = string::tformat("%s/guitar-%04d%02d%02d-%02d%02d%02d.croaqd", dir,
			t.year, t.month.ordinal + 1, t.day, t.hour, t.min, t.sec);
		if (catch model::save_file(p, &app.snapshot)) return false;
		int n = math::min((int)p.len, (int)app.backup_buf.len);
		app.backup_buf[:n] = p[:n];
		app.backup_path = (String)app.backup_buf[:n];
	};
	app.backup_saved = true;
	@pool() { io::eprintfn("croaqd: backup saved to %s", tilde(app.backup_path)); };
	return true;
}

// Changes on screen that the guitar doesn't hold yet (writable ones only).
fn int unsent_changes()
{
	int n = 0;
	foreach (cmd : protocol::WRITABLE_SETTINGS)
	{
		if (protocol::encode_setting(cmd, &app.settings) != protocol::encode_setting(cmd, &app.mirror)) n++;
	}
	for (int t = 1; t < model::TABLE_COUNT; t++)
	{
		for (int k = 0; k < model::PKEY_COUNT; k++)
		{
			if (app.settings.mapping[t][k] != app.mirror.mapping[t][k]) n++;
		}
	}
	return n;
}

// Send every unsent change, once writing is allowed and the backup exists.
// The mirror is updated as each write is queued; if the guitar doesn't
// confirm it, the read-back puts the real value on screen and in the mirror.
fn void sync_to_guitar()
{
	if (!can_write() || !app.writes_allowed || unsent_changes() == 0) return;
	if (!save_backup())
	{
		app.writes_allowed = false;
		app.notice = text::BACKUP_FAILED_NOT_SENT;
		return;
	}
	foreach (cmd : protocol::WRITABLE_SETTINGS)
	{
		int want = protocol::encode_setting(cmd, &app.settings);
		if (want == protocol::encode_setting(cmd, &app.mirror)) continue;
		if (!app.session.write_setting(cmd, (char)want)) continue;
		char[3] assumed = { protocol::REPLY_GET, cmd, (char)want };
		protocol::apply_reply(&assumed, &app.mirror, &app.status);
	}
	for (int t = 1; t < model::TABLE_COUNT; t++)
	{
		for (int k = 0; k < model::PKEY_COUNT; k++)
		{
			char code = app.settings.mapping[t][k];
			if (code == app.mirror.mapping[t][k]) continue;
			if (!app.session.write_mapping(t, k, code, app.settings.mapping2[t][k])) continue;
			app.mirror.mapping[t][k] = code;
			app.mirror.mapping2[t][k] = app.settings.mapping2[t][k];
		}
	}
}

// Restore the guitar's factory settings (51 15), then read everything again.
fn void factory_reset()
{
	if (!can_write() || !app.writes_allowed) return;
	if (!save_backup())
	{
		app.notice = text::BACKUP_FAILED_NOT_RESET;
		return;
	}
	app.session.factory_reset();
	app.status.settings_read = false;
	app.status.table_read = {};
	app.status.setting_known = {};
	app.status.key_known = {};
	app.table_requested = {};
	app.snapshot_taken = false;   // Pauses writes until everything is re-read
	app.session.read_settings();
	app.notice = text::FACTORY_RESET_DONE;
}

// Reset both tilt limits to the default 57 degrees on the guitar.
fn void reset_tilt_limits()
{
	if (!can_write() || !app.writes_allowed || !save_backup()) return;
	app.session.reset_tilt_limits();
}

// Per-frame Bluetooth work: drive the link, and queue reads once connected.
fn void update_session()
{
	if (app.demo) return;
	Session* s = &app.session;
	bool was_ready = s.connected();
	LinkState before = s.link.state;
	bool settings_before = app.status.settings_read;
	s.update(rl::get_time(), &app.settings, &app.mirror, &app.status);

	// Log connection progress to the terminal, for troubleshooting.
	if (s.link.state != before)
	{
		io::eprintfn("croaqd: bluetooth %s -> %s %s", before, s.link.state, s.link.state == FAILED ? s.link.error : "");
	}
	if (app.status.settings_read && !settings_before)
	{
		io::eprintfn("croaqd: settings read (%d replies timed out)", s.timeouts);
	}

	if (s.connected() && !was_ready)
	{
		// Just connected: read every setting, then the table on screen.
		s.read_settings();
	}
	if (s.connected())
	{
		// The table on screen first, then the rest, so every table is known
		// (and backed up) before anything is written.
		if (!app.table_requested[app.table])
		{
			s.read_table(app.table);
			app.table_requested[app.table] = true;
		}
		foreach (t, requested : app.table_requested)
		{
			if (requested) continue;
			s.read_table((int)t);
			app.table_requested[t] = true;
		}
	}
	take_snapshot_when_ready();
	if (s.connected() && app.page == PAGE_TILT) s.start_stream();
	sync_to_guitar();
}

// Progress of mapping writes, for footers. Call inside @pool.
fn String write_status()
{
	Session* s = &app.session;
	if (!live()) return "";
	if (s.writes_pending() > 0) return string::tformat(text::SENDING_FMT, s.writes_pending());
	if (s.writes_failed > 0)
	{
		return string::tformat(text::WRITES_FAILED_FMT,
			s.writes_failed, s.writes_queued);
	}
	if (s.writes_confirmed > 0) return text::WRITES_CONFIRMED;
	return "";
}
