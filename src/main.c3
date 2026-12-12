// main.c3: croaqd, a desktop configuration tool for CRKD's Multi-Platform
// guitar controllers. This file holds main() and the frame loop.
//
// One window: a floating sidebar of pages on the left and a scrolling column
// of form boxes on the right, after Apple's Human Interface Guidelines for
// macOS (System Settings). The pages mirror the CRKD phone app's tabs.
//
// Where things are:
//   src/app/     the app around the pages: state, prefs, the guitar link,
//                files, alerts, the window and sidebar
//   src/pages/   one file per sidebar page, plus text.c3 with the longer
//                on-screen text
//   src/ui/      the widget toolkit (widgets.c3), how controls look
//                (draw.c3) and colours, fonts and sizes (theme.c3)
//   src/model/   settings, game layouts, .croaqd files (no I/O to the guitar)
//   src/protocol/, src/ble/   the guitar's commands and the Bluetooth link
//
// Command line:
//   croaqd                         run normally
//   croaqd --address AA:BB:..      set the guitar's Bluetooth address (remembered)
//   croaqd --dark / --light        dark or light for this run, instead of the App Theme setting
//   croaqd --wayland / --x11       on Linux, run as a native Wayland window or under X11
//   croaqd --fps N                 frame rate limit while anything moves: 0 = uncapped
//                                  (no vsync). Default: the display's own refresh rate.
//                                  (the default; Wayland is still being tested)
//   croaqd --game ID               Game Labels for this run (an entry of model::GAME_IDS)
//   croaqd --connect               connect to the guitar on start
//   croaqd --demo                  pretend a guitar is connected (no Bluetooth)
//   croaqd --page N                start on page N (0-based, see PAGES)
//   croaqd --remap N               open the remap menu for pkey N (Inputs page)
//   croaqd --screenshot FILE       render a few frames, save a PNG, and exit
// For screenshots only: --gitadora (same as --game gitadora), --scroll N,
// --reset-alert and --quit-alert.
module croaqd;
import std::math;
import raylib6::rl;
import croaqd::ui, croaqd::model, croaqd::ble;

// Options that only matter while starting up or taking a screenshot.
struct StartOptions
{
	bool connect;          // --connect
	String screenshot;     // --screenshot FILE, or empty
	float scroll;          // --scroll N: applied once the page has been laid out
	int display;           // --x11 / --wayland: DISPLAY_* (Linux only)
	int fps;               // --fps N: 0 = uncapped, FPS_VSYNC = follow the display
}

const int FPS_VSYNC = -1;   // Let vsync pace frames at the display's refresh rate
const int FPS_POLL = 15;    // Bluetooth polling while nothing on screen moves

fn StartOptions parse_args(String[] args)
{
	StartOptions opt = { .fps = FPS_VSYNC };
	for (sz i = 1; i < args.len; i++)
	{
		String a = args[i];
		bool has_value = i + 1 < args.len;
		switch
		{
			case a == "--dark":
				app.appearance = APPEARANCE_DARK;
				app.appearance_from_args = true;
			case a == "--light":
				app.appearance = APPEARANCE_LIGHT;
				app.appearance_from_args = true;
			case a == "--wayland":
				opt.display = DISPLAY_WAYLAND;
			case a == "--x11":
				opt.display = DISPLAY_X11;
			case a == "--fps" && has_value:
				opt.fps = math::max(0, args[++i].to_int() ?? FPS_VSYNC);
			case a == "--demo":
				app.demo = true;
			case a == "--connect":
				opt.connect = true;
			case a == "--gitadora":
				app.game = app.prefs_game = model::GAME_GITADORA;
				app.game_from_args = true;
			case a == "--game" && has_value:
				String id = args[++i];
				foreach (g, name : model::GAME_IDS) if (name == id) app.game = (int)g;
				app.prefs_game = app.game;
				app.game_from_args = true;
			case a == "--page" && has_value:
				app.page = math::clamp(args[++i].to_int() ?? 0, 0, (int)PAGES.len - 1);
			case a == "--remap" && has_value:
				app.remap_on_start = math::clamp(args[++i].to_int() ?? 0, 0, model::PKEY_COUNT - 1);
				app.page = PAGE_INPUTS;
			case a == "--address" && has_value:
				set_address(args[++i]);
				save_address();
			case a == "--screenshot" && has_value:
				opt.screenshot = args[++i];
			case a == "--scroll" && has_value:
				opt.scroll = (float)(args[++i].to_int() ?? 0);
			case a == "--reset-alert":
				app.confirm_reset = true;
			case a == "--quit-alert":
				app.confirm_quit = true;
		}
	}
	return opt;
}

fn int main(String[] args)
{
	app.settings = model::defaults();
	migrate_old_config();
	load_address();
	load_prefs();
	StartOptions opt = parse_args(args);
	if (app.demo)
	{
		app.table = 1;   // A custom table, so the demo can be edited
		app.status.pitch = 12;
		app.status.pitch_valid = true;
	}
	foreach (i, o : model::OUTPUTS) output_names[i] = o.name;

	// croaqd does its own scaling (see ui::ui_scale), so raylib's HiDPI mode stays off.
	// Vsync paces frames at the display's refresh rate (60 Hz, 120 Hz, 240 Hz...)
	// unless --fps asks for a fixed limit or none.
	RLConfigFlag flags = RLConfigFlag.WINDOW_RESIZABLE | RLConfigFlag.MSAA_4X_HINT;
	if (opt.fps == FPS_VSYNC) flags |= RLConfigFlag.VSYNC_HINT;
	rl::set_config_flags(flags);
	choose_display_server(opt.display);
	rl::init_window(WINDOW_W, WINDOW_H, "croaqd");
	defer rl::close_window();
	defer app.session.disconnect();
	rl::set_exit_key(RLKeyboardKey.NONE);   // Escape should not quit a desktop app.
	// Frame rate while anything moves: no limit of croaqd's own with vsync
	// (the display sets the pace) or with --fps 0, else the --fps number.
	int active_fps = opt.fps == FPS_VSYNC ? 0 : opt.fps;
	rl::set_target_fps(active_fps);

	// Fonts and the logo live in resources/, one level up from the binary.
	String app_dir = ((ZString)rl::get_application_directory()).str_view().copy(mem);
	ui::theme_init(string::tformat("%s../resources/fonts/", app_dir), DARK, 1);
	apply_appearance();
	apply_scale(app_dir, true);
	defer ui::theme_shutdown();
	if (opt.connect && app.address.len && !app.demo) connect();

	int frame = 0;
	int target_fps = active_fps;
	double last_input = 0;
	bool was_focused = true;
	while (true)
	{
		// raylib reports a close request for one frame only, so it can be refused.
		if (rl::window_should_close() && request_quit()) break;

		// Pick up a change to the desktop's appearance when the user comes back.
		bool focused = rl::is_window_focused();
		if (focused && !was_focused && app.appearance == APPEARANCE_AUTOMATIC) apply_appearance();
		was_focused = focused;

		update_session();
		apply_scale(app_dir, false);   // Picks up a size change, or a move to a screen with another scale
		if (++frame == 2 && opt.scroll > 0) app.scroll = app.scroll_shown = opt.scroll;
		bool quit = draw_frame();
		if (quit) break;

		// --screenshot: wait a few frames, and for the guitar's settings when
		// --connect is used (giving up after 50 seconds).
		bool data_ready = !opt.connect || app.demo
			|| (app.session.connected() && app.session.remaining() == 0
				&& (app.page != PAGE_TILT || app.status.pitch_valid))
			|| app.session.link.state == FAILED || rl::get_time() > 50;
		// Also wait for fades and slides to finish (or 2 seconds).
		bool settled = !ui::ctx.animating || rl::get_time() > 2;
		if (opt.screenshot.len && frame >= 5 && data_ready && settled)
		{
			@pool() { rl::take_screenshot(opt.screenshot.zstr_tcopy()); };
			break;
		}

		// Sleep until the next input event unless something is moving or
		// Bluetooth is active, so CPU use stays near zero while idle. Anything
		// moving, and the half second after any input, runs at the full rate
		// (the display's, with vsync). While connected but quiet, the socket
		// is still polled, 15 times a second.
		if (had_input()) last_input = rl::get_time();
		bool recent_input = rl::get_time() - last_input < 0.5;
		Link* link = &app.session.link;
		bool bluetooth_active = link.busy() || link.ready();
		bool bluetooth_busy = link.busy() || (link.ready() && (app.session.remaining() > 0 || app.page == PAGE_TILT));
		bool moving = ui::ctx.animating || ui::ctx.down || recent_input || opt.screenshot.len;
		int fps = active_fps;
		if (!moving && bluetooth_busy) fps = active_fps == 0 ? 60 : math::min(active_fps, 60);   // Polling only: no need to spin faster
		if (!moving && !bluetooth_busy && bluetooth_active) fps = FPS_POLL;
		if (fps != target_fps)
		{
			rl::set_target_fps(fps);
			target_fps = fps;
		}
		if (moving || bluetooth_active)
		{
			rl::disable_event_waiting();
		}
		else
		{
			rl::enable_event_waiting();
		}
	}
	return 0;
}

// Any mouse or keyboard input this frame (read without consuming the key queue).
fn bool had_input()
{
	RLVector2 d = rl::get_mouse_delta();
	if (d.x != 0 || d.y != 0 || rl::get_mouse_wheel_move() != 0) return true;
	if (ui::ctx.pressed || ui::ctx.down || ui::ctx.released || ui::ctx.focus_moved) return true;
	return ui::ctx.key_activate || ui::ctx.key_left || ui::ctx.key_right || ui::ctx.key_up || ui::ctx.key_down || ui::ctx.key_escape;
}

// Draw one frame: sidebar, page, then any menu or alert on top.
// @return "true if the app should quit"
fn bool draw_frame()
{
	ui::begin_frame();
	float w = ui::screen_w();
	float h = ui::screen_h();

	rl::begin_drawing();
	rl::clear_background(ui::theme.pal.window_bg);
	rl::begin_mode2d({ .zoom = ui::ui_scale });
	ui::ctx.blocked = ui::menu_is_open() || app.confirm_reset || app.confirm_quit;
	bool quit = handle_shortcuts() && request_quit();
	draw_sidebar(h);
	draw_content(w, h);

	// Menus and alerts draw on top of everything else.
	int chosen = ui::menu_draw();
	if (chosen >= 0 && ui::menu.chosen_owner == REMAP_MENU) apply_remap(chosen);
	if (!ui::menu_is_open()) app.remap_pkey = -1;
	draw_reset_alert();
	if (draw_quit_alert()) quit = true;
	rl::end_mode2d();
	rl::end_drawing();

	scroll_focus_into_view(h);
	ui::end_frame();
	return quit;
}
