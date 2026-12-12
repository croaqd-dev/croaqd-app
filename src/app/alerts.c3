// alerts.c3: the two modal alerts: restoring factory settings, and quitting
// while changes are still being sent. Their text is in pages/text.c3.
module croaqd;
import std::math;
import croaqd::ui, croaqd::text;

const float ALERT_W = 300;
const float ALERT_BUTTON_STEP = ui::CONTROL_H + 4;   // From one stacked button to the next

// Ask before restoring the guitar's factory settings. Restore is the
// destructive button (red); Cancel is the default button (Return).
fn void draw_reset_alert()
{
	if (!app.confirm_reset) return;
	float h;
	Rect b = ui::alert_begin(text::RESET_TITLE, text::RESET_MESSAGE, ALERT_W, &h, 2);
	if (ui::button(b, "Restore Factory Settings", DESTRUCTIVE))
	{
		factory_reset();
		app.confirm_reset = false;
	}
	b.y += ALERT_BUTTON_STEP;
	bool cancel = ui::button(b, "Cancel", PRIMARY);
	if (ui::ctx.focus < 0 && ui::ctx.key_activate) cancel = true;
	if (cancel || ui::ctx.key_escape || ui::clicked_outside(ALERT_W, h)) app.confirm_reset = false;
	if (!app.confirm_reset) ui::clear_focus();
}

// Ask before quitting while changes are still on their way to the guitar.
// Quit When Done is the default button (Return). croaqd quits by itself as
// soon as nothing is left to send, whichever button was used.
// @return "true to quit now"
fn bool draw_quit_alert()
{
	if (!app.confirm_quit) return false;
	// Once nothing is left to send, the reason to ask is gone: quit.
	int n = changes_in_flight();
	if (n == 0 && !app.demo) return true;
	if (app.demo) n = 3;   // --demo --quit-alert, for screenshots
	float h;
	@pool()
	{
		String message = n == 1 ? text::QUIT_MESSAGE_ONE : string::tformat(text::QUIT_MESSAGE_FMT, n);
		Rect b = ui::alert_begin(text::QUIT_TITLE, message, ALERT_W, &h, 3);
		bool done = ui::button(b, app.quit_when_sent ? "Waiting…" : "Quit When Done", PRIMARY);
		if (ui::ctx.focus < 0 && ui::ctx.key_activate) done = true;
		if (done) app.quit_when_sent = true;   // Keeps the alert up; it quits when n reaches 0
		b.y += ALERT_BUTTON_STEP;
		if (ui::button(b, "Quit Now", DESTRUCTIVE)) return true;
		b.y += ALERT_BUTTON_STEP;
		if (ui::button(b, "Cancel") || ui::ctx.key_escape || ui::clicked_outside(ALERT_W, h))
		{
			app.confirm_quit = false;
			app.quit_when_sent = false;
			ui::clear_focus();
		}
	};
	return false;
}

// The window's close button or Ctrl+Q: quit, unless changes are still being
// sent, in which case ask first.
// @return "true to quit now"
fn bool request_quit()
{
	if (changes_in_flight() == 0) return true;
	if (!app.confirm_quit)
	{
		app.confirm_quit = true;
		app.quit_when_sent = false;
		ui::clear_focus();
	}
	return false;
}
