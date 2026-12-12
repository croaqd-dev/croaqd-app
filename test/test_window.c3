// test_window.c3: one hidden 940x700 window shared by every test that draws.
//
// Widgets and pages draw as they go, so they need a window and fonts. Without
// a display (no DISPLAY or WAYLAND_DISPLAY) window() returns false and those
// tests return early, passing trivially.
module croaqd::testing;
import croaqd::ui, raylib6::rl, std::os::env;

const int WINDOW_W = 940;
const int WINDOW_H = 700;

bool window_tried;
bool window_ready;

fn bool window()
{
	if (window_tried) return window_ready;
	window_tried = true;
	bool display;
	@pool()
	{
		display = !@catch(env::tget_var("DISPLAY")) || !@catch(env::tget_var("WAYLAND_DISPLAY"));
	};
	if (!display) return false;
	rl::set_trace_log_level(RLTraceLogLevel.ERROR);
	rl::set_config_flags(RLConfigFlag.WINDOW_HIDDEN);
	rl::init_window(WINDOW_W, WINDOW_H, "croaqd test");
	window_ready = rl::is_window_ready();
	if (window_ready) ui::theme_init("resources/fonts/", DARK, 1);
	return window_ready;
}
