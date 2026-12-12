// Smoke tests: draw every page, in both appearances, offline, in the demo
// and connected, with the remap menu and both alerts open, and check that
// nothing crashes and the layout is sane. Also the sidebar's page switching
// and the remaining small widgets. Uses the shared hidden window.
// Run with: c3c test
module croaqd::pages_test;
import croaqd, croaqd::app_test, croaqd::ui, croaqd::model, croaqd::testing, raylib6::rl, std::math;

fn bool same(RLColor a, RLColor b) => a[0] == b[0] && a[1] == b[1] && a[2] == b[2] && a[3] == b[3];

fn void clear_input()
{
	ui::ctx = { .focus = -1, .clip_bottom = testing::WINDOW_H, .dt = 1.0f / 60, .mouse = { -100, -100 } };
	ui::menu = {};
}

// One full frame of the app, as main() draws it, without reading real input.
fn void draw_app()
{
	float w = testing::WINDOW_W;
	float h = testing::WINDOW_H;
	rl::begin_drawing();
	rl::clear_background(ui::theme.pal.window_bg);
	ui::ctx.blocked = ui::menu_is_open() || croaqd::app.confirm_reset || croaqd::app.confirm_quit;
	ui::ctx.focus_total = ui::ctx.focus_count;
	ui::ctx.focus_count = 0;
	croaqd::draw_sidebar(h);
	croaqd::draw_content(w, h);
	ui::menu_draw();
	croaqd::draw_reset_alert();
	croaqd::draw_quit_alert();
	rl::end_drawing();
	ui::end_frame();
}

fn void every_page_draws_in_every_state() @test
{
	if (!testing::window()) return;
	defer app_test::fresh();
	for (int state = 0; state < 3; state++)        // offline, demo, connected
	{
		for (int look = 0; look < 2; look++)
		{
			ui::set_appearance(look == 0 ? DARK : LIGHT);
			for (int p = 0; p < croaqd::PAGES.len; p++)
			{
				app_test::fresh();
				if (state == 1) croaqd::app.demo = true;
				if (state == 2) app_test::fresh_live();
				clear_input();
				croaqd::app.page = p;
				draw_app();
				draw_app();
				assert(croaqd::app.content_h > 50, "Page %d has content", p);
				assert(croaqd::app.content_h < 2000, "Page %d has a sane height", p);
			}
		}
	}
	ui::set_appearance(DARK);
}

fn void appearance_picks_its_palette() @test
{
	ui::set_appearance(LIGHT);
	assert(ui::theme.appearance == LIGHT);
	assert(same(ui::theme.pal.window_bg, ui::LIGHT_PALETTE.window_bg));
	ui::set_appearance(DARK);
	assert(same(ui::theme.pal.window_bg, ui::DARK_PALETTE.window_bg));
}

fn void the_remap_menu_and_both_alerts_draw() @test
{
	if (!testing::window()) return;
	defer app_test::fresh();
	app_test::fresh();
	croaqd::app.demo = true;
	croaqd::app.page = 1;
	clear_input();
	croaqd::app.remap_pkey = 0;
	ui::menu_open(croaqd::REMAP_MENU, ui::rect(500, 300, 120, 24), &croaqd::output_names, 0, null, croaqd::OUTPUT_MENU_GROUPS);
	draw_app();
	assert(ui::menu_is_open());
	ui::menu = {};

	croaqd::app.confirm_reset = true;
	draw_app();
	assert(croaqd::app.confirm_reset, "The alert stays until answered");
	ui::ctx.key_escape = true;
	draw_app();
	assert(!croaqd::app.confirm_reset, "Escape cancels it");

	croaqd::app.confirm_quit = true;
	clear_input();
	draw_app();
	assert(croaqd::app.confirm_quit);
	ui::ctx.key_escape = true;
	draw_app();
	assert(!croaqd::app.confirm_quit, "Escape cancels quitting");
}

fn void the_reset_alert_never_resets_on_return() @test
{
	if (!testing::window()) return;
	defer app_test::fresh();
	app_test::fresh_live();
	croaqd::app.writes_allowed = true;
	croaqd::app.confirm_reset = true;
	clear_input();
	ui::ctx.key_activate = true;   // Return: the default button is Cancel
	draw_app();
	assert(!croaqd::app.confirm_reset);
	assert(croaqd::app.session.count == 0, "No factory reset was queued");
}

fn void the_sidebar_switches_pages() @test
{
	if (!testing::window()) return;
	defer app_test::fresh();
	app_test::fresh();
	croaqd::app.demo = true;
	clear_input();
	draw_app();
	ui::ctx.focus = 3;            // Sidebar items are the first controls drawn
	ui::ctx.key_activate = true;
	draw_app();
	assert(croaqd::app.page == 3, "Neck");
}

// ---------------------------------------------------------------------------
// Text and sizing
// ---------------------------------------------------------------------------

fn void wrapped_text_measures_its_lines() @test
{
	if (!testing::window()) return;
	float line = 18;   // round(14 * 1.3)
	assert(ui::text_wrapped(BODY, "Short", 0, 0, 500, { 255, 255, 255, 255 }, false) == line);
	String long_text = "one two three four five six seven eight nine ten eleven twelve";
	float one = ui::measure(BODY, long_text).x;
	assert(ui::text_wrapped(BODY, long_text, 0, 0, one + 10, { 255, 255, 255, 255 }, false) == line, "Fits on one line");
	float h = ui::text_wrapped(BODY, long_text, 0, 0, one / 2.5f, { 255, 255, 255, 255 }, false);
	assert(h >= 3 * line && h <= 4 * line, "Wraps onto three or four lines");
	float word = ui::measure(BODY, "three").x;
	assert(ui::text_wrapped(BODY, "three three", 0, 0, word / 2, { 255, 255, 255, 255 }, false) == 2 * line,
		"A word wider than the line still gets its own line");
	assert(ui::text_wrapped(BODY, "", 0, 0, 100, { 255, 255, 255, 255 }, false) == line);
}

fn void controls_size_to_their_labels() @test
{
	if (!testing::window()) return;
	assert(ui::button_width("OK") == 80, "Push buttons have a minimum width");
	float long_w = ui::button_width("Restore Factory Settings");
	assert(long_w > 80 && long_w == math::round(ui::measure(CONTROL, "Restore Factory Settings").x + 32));
	assert(ui::popup_width({ "A", "B" }) == 96, "Pop-up buttons have a minimum width");
	assert(ui::popup_width(model::POLLING_RATES) >= ui::measure(CONTROL, "1000 Hz").x + 44 - 1);
	assert(ui::logo_width(30) > 0);
}

// ---------------------------------------------------------------------------
// Remaining widgets and layout helpers
// ---------------------------------------------------------------------------

fn void layout_helpers_move_the_cursor() @test
{
	if (!testing::window()) return;
	clear_input();
	rl::begin_drawing();
	ui::layout_begin(10, 100, 400);
	assert(ui::layout_y() == 100);
	ui::space(12);
	assert(ui::layout_y() == 112);
	ui::note("");
	assert(ui::layout_y() == 112, "An empty note takes no space");
	ui::note("A footnote.");
	assert(ui::layout_y() > 112);
	float y = ui::layout_y();
	ui::subtitle("A pane description.");
	assert(ui::layout_y() == y + 18 + 16);
	y = ui::layout_y();
	ui::section_begin("", 2);
	ui::value_row("Model", "CK25GM");
	assert(ui::layout_y() == y + ui::ROW_H);
	ui::disable_rows();
	assert(same(ui::label_color(), ui::theme.pal.tertiary_label));
	ui::enable_rows();
	assert(same(ui::label_color(), ui::theme.pal.label));
	ui::value_row("Address", "Not set");
	ui::section_end();
	rl::end_drawing();
	ui::ctx.focus = 2;
	ui::clear_focus();
	assert(ui::ctx.focus == -1);
}

fn void button_bar_reports_its_button_and_resets_disabled() @test
{
	if (!testing::window()) return;
	clear_input();
	ui::ctx.focus = 1;
	ui::ctx.key_activate = true;
	rl::begin_drawing();
	ui::layout_begin(0, 0, 400);
	assert(ui::button_bar({ "Reset", "Calibrate" }) == 1);
	ui::disable_rows();
	ui::ctx.key_activate = false;
	assert(ui::button_bar({ "Reset" }) == -1);
	assert(!ui::ctx.disabled, "A button bar ends the disabled run");
	rl::end_drawing();
}

fn void sidebar_items_click_on_press() @test
{
	if (!testing::window()) return;
	clear_input();
	Rect r = ui::rect(10, 10, 200, 28);
	rl::begin_drawing();
	ui::ctx.mouse = { 50, 20 };
	ui::ctx.pressed = true;
	ui::ctx.down = true;
	assert(ui::sidebar_item(r, "Neck", "N", { 175, 82, 222, 255 }, 0), "Sidebar rows react on press, like macOS");
	ui::ctx.mouse = { 50, 60 };
	assert(!ui::sidebar_item(r, "Neck", "N", { 175, 82, 222, 255 }, 1));
	rl::end_drawing();
}
