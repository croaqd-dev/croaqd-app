// Tests for the UI widgets' behaviour: what a click, drag or key press does
// to the value a control edits, and when input is ignored.
//
// Widgets draw as they go, so these use the shared hidden test window. Input is
// fed by setting ui::ctx directly instead of reading the mouse. Without a
// display (no DISPLAY or WAYLAND_DISPLAY), the window tests pass trivially
// and say so once on stderr. Run with: c3c test
module croaqd::ui::test;
import croaqd::ui, croaqd::testing, raylib6::rl, std::io, std::math;

fn bool window() => testing::window();

// Clear all widget state, as at startup.
fn void reset()
{
	ui::ctx = { .focus = -1, .clip_bottom = testing::WINDOW_H, .dt = 1.0f / 60 };
	ui::menu = {};
	ui::anim_count = 0;
}

// Set this frame's mouse state.
fn void mouse(float x, float y, bool pressed = false, bool down = false, bool released = false)
{
	ui::ctx.mouse = { x, y };
	ui::ctx.pressed = pressed;
	ui::ctx.down = down || pressed;
	ui::ctx.released = released;
}

// Start a frame with one 400 px wide form box at the top left.
fn void frame_begin(int rows = 1)
{
	rl::begin_drawing();
	ui::ctx.focus_total = ui::ctx.focus_count;
	ui::ctx.focus_count = 0;
	ui::layout_begin(0, 0, 400);
	ui::section_begin("", rows);
}

fn void frame_end()
{
	ui::section_end();
	ui::end_frame();
	rl::end_drawing();
	// Keys and clicks last one frame.
	ui::ctx.pressed = false;
	ui::ctx.released = false;
	ui::ctx.key_activate = false;
	ui::ctx.key_left = false;
	ui::ctx.key_right = false;
	ui::ctx.key_up = false;
	ui::ctx.key_down = false;
	ui::ctx.key_escape = false;
}

// ---------------------------------------------------------------------------
// No window needed
// ---------------------------------------------------------------------------

fn bool same(RLColor a, RLColor b) => a[0] == b[0] && a[1] == b[1] && a[2] == b[2] && a[3] == b[3];

fn void colours_mix_linearly() @test
{
	RLColor a = { 0, 100, 200, 255 };
	RLColor b = { 100, 200, 0, 55 };
	assert(same(ui::mix(a, b, 0), a));
	assert(same(ui::mix(a, b, 1), b));
	assert(same(ui::mix(a, b, 0.5f), { 50, 150, 100, 155 }));
	assert(same(ui::with_alpha(a, 7), { 0, 100, 200, 7 }));
}

fn void slider_ticks_span_the_track() @test
{
	Rect r = ui::rect(100, 0, 222, 18);
	assert(ui::slider_tick_x(r, 0, 5) == 111, "Half a thumb in from the left");
	assert(ui::slider_tick_x(r, 4, 5) == 311, "Half a thumb in from the right");
	assert(ui::slider_tick_x(r, 2, 5) == 211);
	assert(ui::slider_tick_x(r, 0, 1) == 111, "A single step sits at the start");
}

fn void animation_starts_at_its_target_then_eases() @test
{
	reset();
	int a;
	int b;
	assert(ui::animate((uptr)&a, 1) == 1, "Nothing animates the first time");
	assert(!ui::ctx.animating);
	float v = ui::animate((uptr)&a, 0);
	assert(v < 1 && v > 0, "Then it moves part of the way");
	assert(ui::ctx.animating, "And asks for another frame");
	for (int i = 0; i < 200; i++) v = ui::animate((uptr)&a, 0);
	assert(v == 0, "It settles exactly");
	assert(ui::animate((uptr)&b, 5) == 5, "Each id has its own value");
}

fn void animation_table_overflow_just_skips_animation() @test
{
	reset();
	char[200] ids;
	for (int i = 0; i < 200; i++) ui::animate((uptr)&ids[i], 1);
	assert(ui::anim_count == ui::anim_slots.len);
	assert(ui::animate((uptr)&ids[199], 0) == 0, "No slot left: jumps to the target");
	reset();
}

fn void hit_respects_disabled_blocked_and_clipping() @test
{
	reset();
	Rect r = ui::rect(10, 10, 100, 20);
	mouse(50, 20);
	assert(ui::hit(r));
	ui::ctx.disabled = true;
	assert(!ui::hit(r));
	ui::ctx.disabled = false;
	ui::ctx.blocked = true;
	assert(!ui::hit(r));
	ui::ctx.blocked = false;
	ui::ctx.clip_top = 25;
	assert(!ui::hit(r), "Scrolled under the title area");
	ui::ctx.clip_top = 0;
	mouse(110, 20);
	assert(!ui::hit(r), "The right edge is outside");
}

fn void focus_goes_to_controls_in_drawing_order() @test
{
	reset();
	Rect r;
	ui::ctx.focus = 1;
	assert(!ui::take_focus(r));
	assert(ui::take_focus(r));
	assert(!ui::take_focus(r));
	assert(ui::ctx.focus_count == 3);
	ui::ctx.disabled = true;
	assert(!ui::take_focus(r), "Disabled controls are skipped");
	assert(ui::ctx.focus_count == 3, "and not counted");
}

fn void menu_keeps_at_most_eight_separators() @test
{
	reset();
	int[10] seps = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9 };
	String[] items = { "a", "b" };
	ui::ctx.focus = 3;
	ui::menu_open(1, ui::rect(0, 0, 10, 10), items, 1, null, &seps);
	assert(ui::menu_is_open());
	assert(ui::menu.sep_count == 8);
	assert(ui::menu_sep_after(7) && !ui::menu_sep_after(8));
	assert(ui::menu.hover == 1, "The current item starts highlighted");
	assert(ui::ctx.focus == -1, "Opening a menu clears keyboard focus");
}

// ---------------------------------------------------------------------------
// Widgets, in a hidden window
// ---------------------------------------------------------------------------

fn void toggle_flips_on_click_anywhere_in_its_row() @test
{
	if (!window()) return;
	reset();
	bool on = false;
	mouse(30, 18, pressed: true);
	frame_begin();
	assert(ui::toggle_row("Tilt", &on));
	frame_end();
	assert(on);
	mouse(30, 18, down: true);
	frame_begin();
	assert(!ui::toggle_row("Tilt", &on), "Holding doesn't flip it again");
	frame_end();
	mouse(30, 50, pressed: true);
	frame_begin();
	ui::toggle_row("Tilt", &on);
	frame_end();
	assert(on, "A click below the row misses");
}

fn void disabled_rows_ignore_clicks_and_keys() @test
{
	if (!window()) return;
	reset();
	bool on = false;
	ui::ctx.focus = 0;
	ui::ctx.key_activate = true;
	mouse(30, 18, pressed: true);
	frame_begin();
	ui::disable_rows();
	ui::toggle_row("Tilt", &on);
	frame_end();
	assert(!on);
}

fn void toggle_flips_with_space_when_focused() @test
{
	if (!window()) return;
	reset();
	bool a = false;
	bool b = false;
	ui::ctx.focus = 1;
	ui::ctx.key_activate = true;
	mouse(-100, -100);
	frame_begin(2);
	ui::toggle_row("A", &a);
	ui::toggle_row("B", &b);
	frame_end();
	assert(!a && b, "Only the focused control acts");
}

fn void slider_follows_a_drag_and_clamps() @test
{
	if (!window()) return;
	reset();
	int v = 2;
	// Track: x 168..388 (ticks at 179..377), y 12..30.
	mouse(179, 20, pressed: true);
	frame_begin();
	assert(ui::slider_row("Level", &v, 0, 4));
	frame_end();
	assert(v == 0, "Pressing the first tick picks the minimum");
	mouse(278, 60, down: true);
	frame_begin();
	ui::slider_row("Level", &v, 0, 4);
	frame_end();
	assert(v == 2, "Dragging keeps working off the track");
	mouse(1000, 20, down: true);
	frame_begin();
	ui::slider_row("Level", &v, 0, 4);
	frame_end();
	assert(v == 4, "Past the end clamps to the maximum");
	mouse(179, 20, released: true);
	frame_begin();
	ui::slider_row("Level", &v, 0, 4);
	frame_end();
	mouse(179, 20);
	frame_begin();
	ui::slider_row("Level", &v, 0, 4);
	frame_end();
	assert(v == 4, "Release ends the drag; hovering the first tick does not move it");
	int before = v;
	mouse(179, 20);
	frame_begin();
	ui::slider_row("Level", &v, 0, 4);
	frame_end();
	assert(v == before, "Hovering doesn't move it");
}

fn void slider_steps_with_arrow_keys() @test
{
	if (!window()) return;
	reset();
	int v = 1;
	ui::ctx.focus = 0;
	mouse(-100, -100);
	ui::ctx.key_left = true;
	frame_begin();
	ui::slider_row("Level", &v, 1, 3);
	frame_end();
	assert(v == 1, "Stops at the minimum");
	ui::ctx.key_right = true;
	frame_begin();
	ui::slider_row("Level", &v, 1, 3);
	frame_end();
	assert(v == 2);
}

fn void slider_shows_an_out_of_range_value_without_crashing() @test
{
	if (!window()) return;
	reset();
	int v = 50;
	mouse(-100, -100);
	frame_begin();
	assert(!ui::slider_row("Level", &v, 0, 10), "Drawing alone doesn't change it");
	frame_end();
	assert(v == 50);
}

fn void stepper_arrows_step_and_clamp() @test
{
	if (!window()) return;
	reset();
	int v = 89;
	// Arrows at x 373..388; up half y 4..18, down half y 18..32.
	mouse(380, 10, pressed: true);
	frame_begin();
	assert(ui::stepper_row("Up", &v, 1, 90));
	frame_end();
	assert(v == 90);
	mouse(380, 10, pressed: true);
	frame_begin();
	assert(!ui::stepper_row("Up", &v, 1, 90), "Already at the maximum");
	frame_end();
	mouse(380, 26, pressed: true);
	frame_begin();
	ui::stepper_row("Up", &v, 1, 90);
	frame_end();
	assert(v == 89);
	ui::ctx.focus = 0;
	ui::ctx.key_down = true;
	mouse(-100, -100);
	frame_begin();
	ui::stepper_row("Up", &v, 1, 90);
	frame_end();
	assert(v == 88, "Down arrow key steps down");
}

fn void radio_selects_on_release_over_the_same_item() @test
{
	if (!window()) return;
	reset();
	String[] options = { "Automatic", "Dark", "Light" };
	float item_w = 0;
	foreach (o : options) item_w = math::max(item_w, 16 + 6 + ui::measure(BODY, o).x + 18);
	float x0 = 400 - 12 - item_w * 3 + 18;
	float light_x = x0 + 2 * item_w + 8;
	float dark_x = x0 + item_w + 8;
	int sel = 0;
	mouse(light_x, 18, pressed: true);
	frame_begin();
	ui::radio_row("Appearance", options, &sel);
	frame_end();
	assert(sel == 0, "Not on press");
	mouse(light_x, 18, released: true);
	frame_begin();
	assert(ui::radio_row("Appearance", options, &sel));
	frame_end();
	assert(sel == 2, "On release");
	mouse(dark_x, 18, pressed: true);
	frame_begin();
	ui::radio_row("Appearance", options, &sel);
	frame_end();
	mouse(light_x - item_w * 2, 18, released: true);
	frame_begin();
	ui::radio_row("Appearance", options, &sel);
	frame_end();
	assert(sel == 2, "Releasing over another item picks nothing");
	ui::ctx.focus = 0;
	ui::ctx.key_right = true;
	mouse(-100, -100);
	frame_begin();
	ui::radio_row("Appearance", options, &sel);
	frame_end();
	assert(sel == 2, "Arrow keys stop at the last option");
}

fn void tabs_switch_on_click_and_arrow_keys() @test
{
	if (!window()) return;
	reset();
	String[] options = { "Default", "Mode 5", "Mode 6" };
	int sel = 0;
	float seg_w = 0;
	foreach (o : options) seg_w = math::max(seg_w, ui::measure(CONTROL, o).x + 28);
	float x = math::round((400 - seg_w * 3) / 2);
	mouse(x + seg_w * 2.5f, 12, pressed: true);
	rl::begin_drawing();
	ui::layout_begin(0, 0, 400);
	assert(ui::tabs(options, &sel));
	ui::end_frame();
	rl::end_drawing();
	assert(sel == 2);
	ui::ctx.pressed = false;
	ui::ctx.focus = 0;
	ui::ctx.focus_count = 0;
	ui::ctx.key_left = true;
	mouse(-100, -100);
	rl::begin_drawing();
	ui::layout_begin(0, 0, 400);
	ui::tabs(options, &sel);
	rl::end_drawing();
	assert(sel == 1);
}

fn void buttons_click_on_release_inside() @test
{
	if (!window()) return;
	reset();
	Rect r = ui::rect(100, 100, 120, 24);
	String label = "Save…";
	mouse(150, 110, pressed: true);
	frame_begin();
	assert(!ui::button(r, label), "Not on press");
	frame_end();
	mouse(150, 110, released: true);
	frame_begin();
	assert(ui::button(r, label), "On release inside");
	frame_end();

	mouse(150, 110, pressed: true);
	frame_begin();
	ui::button(r, label);
	frame_end();
	mouse(400, 400, released: true);
	frame_begin();
	assert(!ui::button(r, label), "Dragging off cancels, as on macOS");
	frame_end();
}

fn void button_row_reports_which_button() @test
{
	if (!window()) return;
	reset();
	String[] buttons = { "Open…", "Save…" };
	ui::ctx.focus = 1;
	ui::ctx.key_activate = true;
	mouse(-100, -100);
	frame_begin();
	int clicked = ui::button_row("Configuration File", buttons);
	frame_end();
	assert(clicked == 1);
	frame_begin();
	assert(ui::button_row("Configuration File", buttons) == -1, "Nothing without input");
	frame_end();
}

fn void popup_row_opens_a_menu_that_sets_the_value() @test
{
	if (!window()) return;
	reset();
	String[] options = { "Tune 1", "Tune 2", "Tune 3" };
	int sel = 0;
	ui::ctx.focus = 0;
	ui::ctx.key_activate = true;
	mouse(-100, -100);
	frame_begin();
	ui::popup_row("Preset", options, &sel);
	frame_end();
	assert(ui::menu_is_open());
	assert(ui::menu.target == &sel);

	// Down twice, then Return.
	rl::begin_drawing();
	ui::ctx.key_down = true;
	ui::menu_draw();
	rl::end_drawing();
	rl::begin_drawing();
	ui::ctx.key_down = true;
	ui::menu_draw();
	rl::end_drawing();
	ui::ctx.key_down = false;
	rl::begin_drawing();
	ui::ctx.key_activate = true;
	int chosen = ui::menu_draw();
	rl::end_drawing();
	ui::ctx.key_activate = false;
	assert(chosen == 2 && sel == 2);
	assert(!ui::menu_is_open());
	assert(ui::menu.chosen_owner == (uptr)&sel);
}

fn void menu_closes_on_escape_or_a_click_outside_without_choosing() @test
{
	if (!window()) return;
	reset();
	String[] items = { "A", "B" };
	int sel = 0;
	ui::menu_open(1, ui::rect(100, 100, 120, 24), items, 0, &sel);
	ui::ctx.key_escape = true;
	rl::begin_drawing();
	assert(ui::menu_draw() == -1);
	rl::end_drawing();
	ui::ctx.key_escape = false;
	assert(!ui::menu_is_open() && sel == 0);

	ui::menu_open(1, ui::rect(100, 100, 120, 24), items, 0, &sel);
	mouse(700, 500, pressed: true);
	rl::begin_drawing();
	assert(ui::menu_draw() == -1);
	rl::end_drawing();
	assert(!ui::menu_is_open() && sel == 0);
}

fn void menu_picks_the_item_under_a_click() @test
{
	if (!window()) return;
	reset();
	String[] items = { "A", "B", "C" };
	int sel = 0;
	// Current item 0 lines up with the anchor, so item 1 is one row lower.
	Rect anchor = ui::rect(100, 200, 120, 24);
	ui::menu_open(1, anchor, items, 0, &sel);
	mouse(130, anchor.y + anchor.height / 2 + ui::MENU_ITEM_H, pressed: true);
	rl::begin_drawing();
	assert(ui::menu_draw() == 1);
	rl::end_drawing();
	assert(sel == 1);
}

fn void menu_stays_on_screen() @test
{
	if (!window()) return;
	reset();
	String[] items = { "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O", "P", "Q", "R" };
	ui::menu_open(1, ui::rect(700, 20, 120, 24), items, 17);
	mouse(-100, -100);
	rl::begin_drawing();
	ui::menu_draw();
	rl::end_drawing();
	// The checked item sits at the anchor, which would put the menu's top
	// far above the window; it is moved down to 8 px instead. A click at the
	// first item's row picks item 0.
	mouse(720, 8 + ui::MENU_PAD + ui::MENU_ITEM_H / 2, pressed: true);
	rl::begin_drawing();
	assert(ui::menu_draw() == 0);
	rl::end_drawing();
}

fn void alert_reports_clicks_outside_its_panel() @test
{
	if (!window()) return;
	reset();
	float h;
	rl::begin_drawing();
	Rect first = ui::alert_begin("Restore Factory Settings?", "Everything goes back.", 300, &h, 2);
	rl::end_drawing();
	assert(h > 0);
	assert(first.width == 300 - 32, "Buttons span the panel inside its padding");
	mouse(400, 300, pressed: true);
	assert(!ui::clicked_outside(300, h), "The middle of the window is the panel");
	mouse(5, 5, pressed: true);
	assert(ui::clicked_outside(300, h));
	mouse(5, 5);
	assert(!ui::clicked_outside(300, h), "Only a press counts");
}
