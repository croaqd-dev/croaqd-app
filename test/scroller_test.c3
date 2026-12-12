// Tests for the scroller along the content's right edge. Run with: c3c test
module croaqd::scroller_test;
import croaqd::ui, croaqd::testing, raylib6::rl;

fn void input(float x, float y, bool pressed, bool down)
{
	ui::ctx = { .focus = -1, .clip_bottom = testing::WINDOW_H, .mouse = { x, y }, .pressed = pressed, .down = down, .active = ui::ctx.active };
}

fn void hidden_when_nothing_scrolls() @test
{
	if (!testing::window()) return;
	input(935, 300, true, true);
	rl::begin_drawing();
	assert(ui::scroller(940, 52, 648, 0, 0) == 0);
	rl::end_drawing();
	assert(ui::ctx.active != ui::SCROLLER_ID);
}

fn void dragging_the_thumb_scrolls() @test
{
	if (!testing::window()) return;
	defer ui::ctx = { .focus = -1 };
	rl::begin_drawing();
	input(932, 70, true, true);    // Press on the thumb at the top
	float s = ui::scroller(940, 52, 648, 0, 1000);
	assert(ui::ctx.active == ui::SCROLLER_ID && s == 0);
	input(932, 690, false, true);  // Drag to the bottom
	s = ui::scroller(940, 52, 648, s, 1000);
	assert(s == 1000, "Clamped to the end");
	input(932, 300, false, true);
	s = ui::scroller(940, 52, 648, s, 1000);
	assert(s > 0 && s < 1000);
	rl::end_drawing();
}

fn void clicking_the_track_moves_a_page() @test
{
	if (!testing::window()) return;
	defer ui::ctx = { .focus = -1 };
	rl::begin_drawing();
	input(932, 640, true, true);   // Below the thumb
	float s = ui::scroller(940, 52, 648, 0, 2000);
	assert(s > 500 && s < 648, "About one page down");
	input(932, 60, true, true);    // Above it
	assert(ui::scroller(940, 52, 648, s, 2000) == 0);
	rl::end_drawing();
}

fn void ignores_input_behind_an_alert() @test
{
	if (!testing::window()) return;
	defer ui::ctx = { .focus = -1 };
	rl::begin_drawing();
	input(932, 640, true, true);
	ui::ctx.blocked = true;
	assert(ui::scroller(940, 52, 648, 0, 2000) == 0);
	rl::end_drawing();
}
