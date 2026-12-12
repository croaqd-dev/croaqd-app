// strum.c3: the Strum page: strum bar sensitivity and haptic feedback.
module croaqd;
import croaqd::ui, croaqd::model, croaqd::text;

fn void page_strum()
{
	ui::subtitle(text::STRUM_SUBTITLE);
	ui::section_begin("Strum Bar", 2);
	ui::slider_row("Sensitivity", &app.settings.strum_sensitivity, 0, (int)model::SENSITIVITY.len - 1, model::SENSITIVITY);
	ui::slider_row("Haptic Feedback", &app.settings.strum_haptics, 0, (int)model::HAPTIC_LEVELS.len - 1, model::HAPTIC_LEVELS);
	ui::section_end(live() ? text::STRUM_NOTE_LIVE : text::STRUM_NOTE);

	if (restore_defaults_button())
	{
		GuitarSettings d = model::defaults();
		app.settings.strum_sensitivity = d.strum_sensitivity;
		app.settings.strum_haptics = d.strum_haptics;
	}
}
