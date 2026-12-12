// pro_tune.c3: the Pro Tune page: USB polling rate, input sync and presets.
// All of these only apply when the guitar is wired to a PC.
module croaqd;
import croaqd::ui, croaqd::model, croaqd::text;

fn void page_pro_tune()
{
	ui::subtitle(text::PRO_TUNE_SUBTITLE);
	ui::section_begin("Timing", 2);
	ui::popup_row("USB Polling Rate", model::POLLING_RATES, &app.settings.polling_rate);
	ui::popup_row("Input Sync Level", model::SYNC_LEVELS, &app.settings.sync_level);
	ui::section_end(text::TIMING_NOTE);

	ui::section_begin("", 1);
	ui::popup_row("Tune Preset", model::TUNE_PRESETS, &app.settings.tune_preset);
	ui::section_end(text::TUNE_PRESET_NOTE);

	if (restore_defaults_button())
	{
		GuitarSettings d = model::defaults();
		app.settings.polling_rate = d.polling_rate;
		app.settings.sync_level = d.sync_level;
		app.settings.tune_preset = d.tune_preset;
	}
}
