// firmware.c3: the Firmware page. Mostly a placeholder: croaqd can't read the
// firmware version or update it yet (see text::FIRMWARE_SUBTITLE).
module croaqd;
import croaqd::ui, croaqd::model, croaqd::text;

fn void page_firmware()
{
	ui::subtitle(text::FIRMWARE_SUBTITLE);
	ui::section_begin("Firmware", 2);
	ui::value_row("Guitar Firmware", "Not read yet");
	ui::disable_rows();
	ui::button_row("Firmware Update", { "Update…" });
	ui::section_end(text::FIRMWARE_NOTE);

	ui::section_begin("", 1);
	ui::radio_row("Fret Neck", model::NECK_TYPES, &app.settings.neck_type);
	ui::section_end(text::NECK_TYPE_NOTE);
}
