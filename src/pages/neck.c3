// neck.c3: the Neck page: fret lighting, with a live preview, and neck mode.
module croaqd;
import std::math;
import raylib6::rl;
import croaqd::ui, croaqd::model, croaqd::text;

fn void page_neck()
{
	ui::subtitle(text::NECK_SUBTITLE);
	lighting_preview();
	ui::section_begin("Fret Neck Lighting", 3);
	ui::popup_row("Preset", model::LED_PRESETS, &app.settings.led_preset);
	ui::slider_row("Brightness", &app.settings.led_brightness, 0, 10);
	ui::toggle_row("Reactive Lighting", &app.settings.reactive_lighting);
	ui::section_end(text::LIGHTING_NOTE);

	ui::section_begin("", 1);
	ui::radio_row("Neck Mode", model::NECK_MODES, &app.settings.neck_mode);
	ui::section_end(text::NECK_MODE_NOTE);

	if (restore_defaults_button())
	{
		GuitarSettings d = model::defaults();
		app.settings.led_preset = d.led_preset;
		app.settings.led_brightness = d.led_brightness;
		app.settings.reactive_lighting = d.reactive_lighting;
		app.settings.neck_mode = d.neck_mode;
	}
}

// Five fret lights in a row, showing the chosen preset and brightness, like
// the preview in CRKD's app. The waves cycle through the colours, fret by
// fret. This is an approximation: the guitar's real colours and speeds
// haven't been measured.
fn void lighting_preview()
{
	const float R = 11;     // Light radius
	const float GAP = 22;   // Space between lights
	float level = math::clamp(app.settings.led_brightness, 0, 10) / 10.0f;
	double t = ui::reduce_motion ? 0 : rl::get_time();
	RLColor[5] colors;
	for (int i = 0; i < 5; i++)
	{
		switch (app.settings.led_preset)   // Index into model::LED_PRESETS
		{
			case 1: colors[i] = { 255, 255, 255, 255 };   // White
			case 2: colors[i] = { 175, 82, 222, 255 };    // Purple
			case 3:                                       // Slow Wave
			case 4:                                       // Fast Wave
				float speed = app.settings.led_preset == 3 ? 0.12f : 0.5f;   // Turns of the colour wheel per second
				double turns = t * speed + i / 9.0;
				float hue = (float)((turns - math::floor(turns)) * 360.0);
				colors[i] = rl::color_from_hsv(hue, 0.85f, 1.0f);
				if (!ui::reduce_motion) ui::ctx.animating = true;
			default: colors[i] = { 0, 0, 0, 0 };          // Off
		}
	}
	ui::draw_fret_lights(ui::ctx.x + ui::ctx.w / 2, ui::layout_y() + 2 * R + 2, R, GAP, &colors, level);
	ui::space(4 * R + 4 + ui::SECTION_GAP);
}
