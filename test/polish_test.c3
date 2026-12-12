// Tests for fixes made in the pre-release audit: command-line overrides that
// must not be saved, the read-only Default table, Reset Table, the shared
// clash check, a refused MTU exchange, the page table, the text file and the
// firmware-update channel.
// Run with: c3c test
module croaqd::polish_test;
import croaqd, croaqd::app_test, croaqd::model, croaqd::testing, croaqd::ui, croaqd::ble, croaqd::text, croaqd::protocol, croaqd::session;
import raylib6::rl;

fn void command_line_theme_and_game_are_not_saved() @test
{
	app_test::fresh();
	defer app_test::fresh();
	croaqd::load_prefs();   // No file yet: Automatic, no game
	croaqd::app.appearance = croaqd::APPEARANCE_DARK;   // As --dark does
	croaqd::app.appearance_from_args = true;
	croaqd::app.game = model::GAME_YARG;                 // As --game yarg does
	croaqd::app.game_from_args = true;
	croaqd::app.size = 2;                                // A real change, made in the app
	croaqd::save_prefs();

	croaqd::app = { .remap_pkey = -1, .remap_on_start = -1 };
	croaqd::load_prefs();
	assert(croaqd::app.appearance == croaqd::APPEARANCE_AUTOMATIC, "--dark was for one run only");
	assert(croaqd::app.game == model::GAME_NONE, "--game was for one run only");
	assert(croaqd::app.size == 2, "The change made in the app was saved");
}

fn void choosing_a_game_on_screen_replaces_the_command_line_one() @test
{
	if (!testing::window()) return;
	app_test::fresh();
	defer app_test::fresh();
	croaqd::app.game = croaqd::app.prefs_game = model::GAME_YARG;   // --game yarg
	croaqd::app.game_from_args = true;
	croaqd::app.page = croaqd::PAGE_APPEARANCE;
	croaqd::app.game = model::GAME_ROCK_BAND;   // As if the pop-up menu had just closed on it
	ui::ctx = { .focus = -1, .clip_bottom = testing::WINDOW_H, .mouse = { -100, -100 } };
	rl::begin_drawing();
	croaqd::draw_content(testing::WINDOW_W, testing::WINDOW_H);
	rl::end_drawing();
	assert(!croaqd::app.game_from_args);
	croaqd::app.game = model::GAME_NONE;
	croaqd::load_prefs();
	assert(croaqd::app.game == model::GAME_ROCK_BAND);
}

fn void the_remap_menu_never_changes_the_default_table() @test
{
	app_test::fresh();
	defer app_test::fresh();
	int b = croaqd::output_index(0x0F);   // "B"
	croaqd::app.remap_pkey = 0;
	croaqd::app.table = 0;
	croaqd::apply_remap(b);
	assert(croaqd::app.settings.mapping[0][0] == model::DEFAULT_MAPPING[0], "Default is read-only");
	croaqd::app.table = 1;
	croaqd::apply_remap(b);
	assert(croaqd::app.settings.mapping[1][0] == 0x0F);
	croaqd::app.remap_pkey = -1;
	croaqd::apply_remap(croaqd::output_index(0x10));
	assert(croaqd::app.settings.mapping[1][0] == 0x0F, "No key, no change");
}

fn void reset_table_also_clears_second_outputs() @test
{
	GuitarSettings s = model::defaults();
	s.mapping[2][3] = 0x16;
	s.mapping2[2][3] = 0x16;
	model::reset_table(&s, 2);
	assert(s.mapping[2] == model::DEFAULT_MAPPING);
	assert(s.mapping2[2][3] == model::CODE_NONE);
}

fn void tilt_and_ctrl_share_only_in_the_guitar_games() @test
{
	GuitarSettings s = model::defaults();
	int a;
	int b;
	s.mapping[1] = model::GUITAR_MAPPING;   // Tilt and CTRL both on View
	assert(!model::guitar_clash(&s, 1, &a, &b));
	s.mapping[1][model::PKEY_TILT_DOWN] = 0x14;   // Wailing needs Up and Down apart
	s.mapping[1][model::PKEY_TILT_UP] = 0x14;
	assert(model::gitadora_clash(&s, 1, &a, &b));
	assert(model::GITADORA_FUNCTIONS[a].pkey == model::PKEY_TILT_UP || model::GITADORA_FUNCTIONS[b].pkey == model::PKEY_TILT_DOWN);
}

fn void a_refused_mtu_exchange_still_connects() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link, SETUP_MTU);
	defer { link.close(); g.close(); }
	link.mtu = 23;                      // As Link.open() sets it
	g.send_pdu(x"01 02 00 00 06");      // Error response to the MTU request: not supported
	link.update(0);
	assert(link.state == SETUP_NOTIFY, "Carries on with the default MTU");
	assert(link.mtu == 23);
	assert(g.next_pdu() == x"12 0F 00 01 00");
}

fn void a_tiny_mtu_is_raised_to_the_minimum() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link, SETUP_MTU);
	defer { link.close(); g.close(); }
	g.send_pdu(x"03 05 00");            // MTU 5, which ATT doesn't allow
	link.update(0);
	assert(link.mtu == 23);
}

fn void every_page_has_a_name_and_a_body() @test
{
	foreach (p : croaqd::PAGES)
	{
		assert(p.name.len > 0 && p.glyph.len > 0);
		assert(p.draw != null);
	}
	assert(croaqd::PAGES[croaqd::PAGE_GUITAR].name == "Guitar");
	assert(croaqd::PAGES[croaqd::PAGE_INPUTS].name == "Inputs");
	assert(croaqd::PAGES[croaqd::PAGE_APPEARANCE].name == "Appearance");
}

fn void format_strings_keep_their_placeholders() @test
{
	assert(text::CHANGES_WAITING_FMT.contains("%d") && text::CHANGES_WAITING_FMT.contains("%s"));
	assert(text::CLASH_FMT.count("%s") == 4);
	assert(text::QUIT_MESSAGE_FMT.contains("%d"));
	assert(text::TILT_SUBTITLE_FMT.contains("%s"));
	assert(text::WRITES_FAILED_FMT.count("%d") == 2);
	assert(!text::SEND_CHANGES_NOTE.contains("%"), "Plain text has no stray placeholders");
}

fn void the_firmware_update_channel_is_never_allowed() @test
{
	// Every frame starting 0x21, of any length and content, is refused,
	// including the battery query 21 <seq> 09 07 00.
	assert(!protocol::is_allowed(x"21 00 09 07 00"), "Battery query");
	for (int b = 0; b < 256; b++)
	{
		char[2] two = { 0x21, (char)b };
		assert(!protocol::is_allowed(&two));
		char[5] five = { 0x21, (char)b, 0x01, 0x05, 0x07 };
		assert(!protocol::is_allowed(&five));
	}
	// The session drops them before they're queued.
	Session s;
	assert(!s.queue_command(x"21 00 01", true));
	assert(s.count == 0 && s.refused == 1);
}

fn void mapping_writes_only_carry_known_output_codes() @test
{
	// 51 30 01 <pkey> <func1> <func2> <table>
	assert(protocol::is_allowed(x"51 30 01 00 10 23 05"), "23 is the firmware's real none");
	assert(protocol::is_allowed(x"51 30 01 00 23 23 05"), "an empty key is fine");
	assert(!protocol::is_allowed(x"51 30 01 00 10 30 05"), "30 is left stick up");
	assert(!protocol::is_allowed(x"51 30 01 00 30 23 05"), "in func1 too");
	foreach (c : x"05 06 1D 1E 1F 20")
	{
		char[7] cmd = { 0x51, 0x30, 0x01, 0x00, c, 0x23, 0x05 };
		assert(!protocol::is_allowed(&cmd), "bits 32-37 overflow the key mask");
	}
	assert(!protocol::is_allowed(x"51 18 00 23"), "the single-code set is never sent");
	assert(!protocol::is_allowed(x"51 30 01 00 40 23 05"), "unknown codes are stored as something else");
	assert(!protocol::is_allowed(x"51 30 01 00 10 40 05"), "in func2 too");
	foreach (o : model::OUTPUTS)
	{
		char[7] cmd = { 0x51, 0x30, 0x01, 0x00, o.code, model::CODE_NONE, 0x05 };
		assert(protocol::is_allowed(&cmd), "every output in the menu can be sent");
	}
}
