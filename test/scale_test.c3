// Tests for the interface size: the size steps, the remembered choice, and
// that mouse and window sizes are worked out in points.
// Run with: c3c test
module croaqd::scale_test;
import croaqd, croaqd::app_test, croaqd::ui;

fn void sizes_line_up() @test
{
	assert(croaqd::SIZES.len == croaqd::SIZE_FACTORS.len);
	assert(croaqd::SIZES[0] == "Automatic");
}

fn void ctrl_plus_and_minus_step_through_the_sizes() @test
{
	float old = ui::ui_scale;
	defer ui::ui_scale = old;
	ui::ui_scale = 1.25;
	assert(croaqd::SIZE_FACTORS[croaqd::step_size(1)] == 1.5);
	assert(croaqd::SIZE_FACTORS[croaqd::step_size(-1)] == 1.0);
	ui::ui_scale = 2.0;
	assert(croaqd::SIZE_FACTORS[croaqd::step_size(1)] == 2.0, "Stops at the largest");
	ui::ui_scale = 1.0;
	assert(croaqd::SIZE_FACTORS[croaqd::step_size(-1)] == 1.0, "Stops at the smallest");
	ui::ui_scale = 1.3;
	assert(croaqd::SIZE_FACTORS[croaqd::step_size(1)] == 1.5, "Automatic steps from its nearest size");
}

fn void the_size_is_remembered() @test
{
	app_test::fresh();
	defer app_test::fresh();
	croaqd::app.size = 3;
	croaqd::save_prefs();
	croaqd::app.size = 0;
	croaqd::load_prefs();
	assert(croaqd::app.size == 3 && croaqd::app.prefs_size == 3);
}

fn void a_fixed_size_ignores_the_desktop() @test
{
	app_test::fresh();
	defer app_test::fresh();
	croaqd::app.size = 4;
	assert(croaqd::wanted_scale() == 1.75);
}

fn void high_contrast_strengthens_text_and_edges() @test
{
	defer { ui::high_contrast = false; ui::set_appearance(DARK); }
	foreach (a : (ui::Appearance[]){ DARK, LIGHT })
	{
		ui::high_contrast = false;
		ui::set_appearance(a);
		ui::Palette normal = ui::theme.pal;
		ui::high_contrast = true;
		ui::set_appearance(a);
		assert(ui::theme.pal.label.a == 255 && ui::theme.pal.secondary_label.a > normal.secondary_label.a);
		assert(ui::theme.pal.separator.a > normal.separator.a && ui::theme.pal.group_border.a > normal.group_border.a);
	}
}

fn void reduce_motion_skips_animation() @test
{
	defer ui::reduce_motion = false;
	ui::reduce_motion = true;
	assert(ui::animate(0xC0FFEE, 0) == 0);
	assert(ui::animate(0xC0FFEE, 1) == 1, "Jumps straight to the new value");
}

fn void accessibility_settings_are_remembered() @test
{
	app_test::fresh();
	defer { app_test::fresh(); ui::high_contrast = false; ui::reduce_motion = false; }
	ui::high_contrast = true;
	ui::reduce_motion = true;
	croaqd::save_prefs();
	ui::high_contrast = false;
	ui::reduce_motion = false;
	croaqd::load_prefs();
	assert(ui::high_contrast && ui::reduce_motion);
}
