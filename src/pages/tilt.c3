// tilt.c3: the Tilt page: the live angle gauge and the trigger angles.
//
// The guitar stores one tilt axis with a raw limit each way. On a connected
// guitar the limits can only be reset to the default (calibration isn't
// supported yet), so the angle controls only edit files while offline.
module croaqd;
import std::math;
import raylib6::rl;
import croaqd::ui, croaqd::model, croaqd::text;

const int DEFAULT_TILT_ANGLE = 57;   // Degrees, both ways (the firmware default)
const int MIN_TILT_ANGLE = 10;
const int MAX_TILT_ANGLE = 90;

fn void page_tilt()
{
	@pool() { ui::subtitle(string::tformat(text::TILT_SUBTITLE_FMT, tilt_name())); };

	bool angle_ok = app.status.pitch_valid && connected();
	float angle = angle_ok ? app.status.pitch : ui::NO_ANGLE;
	tilt_gauge(angle_ok, angle);

	bool on_guitar = live();
	String up_label = gitadora_mode() ? "Wailing Up" : "Tilt Up";
	String down_label = gitadora_mode() ? "Wailing Down" : "Tilt Down";

	ui::section_begin("Trigger Angles", 3);
	ui::toggle_row("Tilt Sensor", &app.settings.tilt_enabled);
	ui::disable_rows(!app.settings.tilt_enabled || on_guitar);
	ui::stepper_row(up_label, &app.settings.tilt_up_angle, MIN_TILT_ANGLE, MAX_TILT_ANGLE, "°");
	ui::stepper_row(down_label, &app.settings.tilt_down_angle, MIN_TILT_ANGLE, MAX_TILT_ANGLE, "°");
	ui::section_end(on_guitar ? text::ANGLES_NOTE_LIVE : text::ANGLES_NOTE);

	ui::section_begin("Set From Guitar", 2);
	ui::disable_rows(!angle_ok || !app.settings.tilt_enabled || on_guitar);
	int current = math::clamp((int)math::round(math::abs(angle)), MIN_TILT_ANGLE, MAX_TILT_ANGLE);
	if (ui::button_row(up_label, { "Use Current Angle" }) == 0) app.settings.tilt_up_angle = current;
	if (ui::button_row(down_label, { "Use Current Angle" }) == 0) app.settings.tilt_down_angle = current;
	ui::section_end(on_guitar ? text::SET_FROM_GUITAR_NOTE_LIVE : text::SET_FROM_GUITAR_NOTE);

	ui::disable_rows(on_guitar && (!can_write() || !app.writes_allowed));
	if (restore_defaults_button())
	{
		app.settings.tilt_enabled = true;
		app.settings.tilt_up_angle = DEFAULT_TILT_ANGLE;
		app.settings.tilt_down_angle = DEFAULT_TILT_ANGLE;
		if (on_guitar) reset_tilt_limits();
	}
}

// Gauge box with the live angle from the guitar's motion sensor.
fn void tilt_gauge(bool angle_ok, float angle)
{
	ui::section_begin("", 1);
	Rect r = ui::row_begin(220, false);
	float cx = r.x + r.width * 0.42f + 60;
	ui::draw_tilt_gauge(cx, r.y + 110, 88, angle, app.settings.tilt_up_angle,
		app.settings.tilt_down_angle, app.settings.tilt_enabled);
	float tx = r.x + r.width - ui::ROW_INSET - 4;
	ui::text_mid_right(CAPTION, "Current Angle", tx, r.y + 28, ui::theme.pal.secondary_label);
	@pool()
	{
		String readout = angle_ok ? string::tformat("%d°", (int)math::round(angle)) : "–";
		ui::text_mid_right(TITLE, readout, tx, r.y + 58, ui::theme.pal.label);
		// GITADORA: light up when a wail would register.
		if (gitadora_mode() && angle_ok && app.settings.tilt_enabled)
		{
			String wail = wail_state(angle, app.settings.tilt_up_angle, app.settings.tilt_down_angle);
			RLColor c = wail.len ? ui::theme.pal.accent : ui::theme.pal.tertiary_label;
			ui::text_mid_right(HEADLINE, wail.len ? wail : "No Wail", tx, r.y + 92, c);
		}
	};
	String note = text::GAUGE_OFFLINE;
	if (connected()) note = angle_ok ? "" : text::GAUGE_WAITING;
	ui::section_end(note);
}

// Which wail the live angle would trigger: "Wailing Up", "Wailing Down" or "".
fn String wail_state(float angle, int up, int down)
{
	if (angle >= (float)up) return "Wailing Up";
	if (angle <= -(float)down) return "Wailing Down";
	return "";
}
