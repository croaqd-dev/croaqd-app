// guitar.c3: the Guitar page: connection, sending changes, configuration
// files, how to connect the guitar for playing, and About.
module croaqd;
import std::math;
import raylib6::rl;
import croaqd::ui, croaqd::model, croaqd::ble, croaqd::protocol, croaqd::text;

fn void page_guitar()
{
	connection_section();
	changes_section();
	configuration_section();
	play_connection_help();
	about_section();
}

// Status box: device name and connection state, with the one action that
// applies right now as a push button.
fn void connection_section()
{
	Link* link = &app.session.link;
	String state = "Not connected";
	RLColor dot = ui::theme.pal.tertiary_label;
	String action = "Connect";
	if (app.demo)
	{
		state = "Demo mode (no Bluetooth)";
		dot = ui::theme.pal.status_green;
		action = "";
	}
	else if (link.busy())
	{
		state = "Connecting…";
		dot = ui::theme.pal.status_yellow;
		action = "Cancel";
	}
	else if (link.ready())
	{
		state = app.session.remaining() > 0 ? "Connected, reading settings…" : "Connected over Bluetooth";
		dot = ui::theme.pal.status_green;
		action = "Disconnect";
	}
	else if (link.state == FAILED)
	{
		state = "Connection failed";
		dot = ui::theme.pal.destructive;
	}

	ui::section_begin("", 1);
	Rect card = ui::row_begin(60, false);
	ui::text(PANE_TITLE, "CRKD Guitar", card.x + ui::ROW_INSET, card.y + 11, ui::theme.pal.label);
	rl::draw_circle_v({ card.x + ui::ROW_INSET + 4, card.y + 41 }, 4, dot);
	ui::text_mid(BODY, state, card.x + ui::ROW_INSET + 14, card.y + 41, ui::theme.pal.secondary_label);
	if (action.len)
	{
		float bw = ui::button_width(action);
		Rect btn = ui::rect(card.x + card.width - ui::ROW_INSET - bw, card.y + (card.height - ui::CONTROL_H) / 2, bw, ui::CONTROL_H);
		bool is_connect = action == "Connect";
		if (ui::button(btn, action, is_connect ? ui::ButtonRole.PRIMARY : ui::ButtonRole.NORMAL))
		{
			if (is_connect)
			{
				connect();
			}
			else
			{
				disconnect();
			}
		}
	}
	String footer = text::CONFIG_MODE_HINT;
	if (link.state == FAILED) footer = link.error;
	if (!app.address.len && !app.demo) footer = text::NO_ADDRESS_HINT;
	ui::section_end(footer);
}

// Writing to the guitar: off until the user turns it on.
fn void changes_section()
{
	ui::section_begin("Changes", 2);
	ui::disable_rows(!live());
	ui::toggle_row("Send Changes to Guitar", &app.writes_allowed);
	ui::disable_rows(!can_write() || !app.writes_allowed || app.session.writes_pending() > 0);
	if (ui::button_row("Factory Settings", { "Restore…" }, 0) == 0)
	{
		app.confirm_reset = true;
		ui::clear_focus();
	}
	ui::enable_rows();
	@pool()
	{
		String note = text::SEND_CHANGES_NOTE;
		int unsent = live() ? unsent_changes() : 0;
		if (unsent > 0 && !app.writes_allowed) note = string::tformat(text::CHANGES_WAITING_FMT, unsent, note);
		if (live() && !can_write()) note = text::READING_BEFORE_SEND;
		if (read_incomplete()) note = text::READ_INCOMPLETE_NO_SEND;
		ui::section_end(join_notes(note, write_status()));
	};
}

fn void configuration_section()
{
	ui::section_begin("Configuration", 2);
	switch (ui::button_row("Configuration File", { "Open…", "Save…" }))
	{
		case 0: load_config();
		case 1: save_config();
	}
	if (ui::button_row("All Settings", { "Restore Defaults" }, 0) == 0) restore_all_defaults();
	@pool()
	{
		String note = app.notice;
		if (app.backup_saved) note = join_notes(note, string::tformat(text::BACKUP_LOCATION_FMT, tilde(app.backup_path)));
		ui::section_end(note);
	};
}

// How to connect the guitar to a computer or console for playing. This is
// separate from croaqd's own Bluetooth link.
fn void play_connection_help()
{
	ui::text(PANE_TITLE, text::PLAY_HELP_TITLE, ui::ctx.x + ui::ROW_INSET, ui::layout_y(), ui::theme.pal.label);
	ui::space(28);
	ui::note(text::PLAY_HELP_INTRO);
	info_block("Wired (USB)", text::PLAY_WIRED);
	info_block("Wireless (Dongle)", text::PLAY_DONGLE);
	info_block("Wireless (Bluetooth)", text::PLAY_BLUETOOTH);
}

fn void about_section()
{
	ui::section_begin("About", 3);
	ui::value_row("Edition", "Multi-Platform");
	ui::value_row("Bluetooth Address", app.demo ? DEMO_ADDRESS : (app.address.len ? app.address : "Not set"));
	String source = app.demo ? "Demo values" : "Defaults";
	if (live() && protocol::fully_read(&app.status)) source = "Read from guitar";
	if (read_incomplete()) source = "Some couldn't be read";
	ui::value_row("Settings", source);
	ui::section_end(text::ABOUT_FOOTER);
}
