// window.c3: the window around the pages: the sidebar, the scrolling content
// column, keyboard shortcuts and the interface scale.
module croaqd;
import std::math;
import raylib6::rl;
import croaqd::ui, croaqd::model;

// ---------------------------------------------------------------------------
// Pages
// ---------------------------------------------------------------------------

alias PageFn = fn void();

struct PageInfo
{
	String name;
	String glyph;     // Short text shown in the sidebar icon
	RLColor color;    // Sidebar icon background
	PageFn draw;      // Lays out and draws the page's contents
}

// The sidebar, in order. To add a page, write its function in src/pages/
// and add a line here (and a PAGE_ constant if other code needs to find it).
const PageInfo[] PAGES = {
	{ "Guitar",     "G", { 52, 199, 89, 255 },   &page_guitar },
	{ "Inputs",     "I", { 0, 122, 255, 255 },   &page_inputs },
	{ "Strum",      "S", { 255, 149, 0, 255 },   &page_strum },
	{ "Neck",       "N", { 175, 82, 222, 255 },  &page_neck },
	{ "Tilt",       "T", { 90, 200, 250, 255 },  &page_tilt },
	{ "Pro Tune",   "P", { 255, 59, 48, 255 },   &page_pro_tune },
	{ "Firmware",   "F", { 142, 142, 147, 255 }, &page_firmware },
	{ "Appearance", "A", { 99, 99, 102, 255 },   &page_appearance },
};
const int PAGE_GUITAR = 0;
const int PAGE_INPUTS = 1;
const int PAGE_TILT = 4;
const int PAGE_APPEARANCE = 7;

// Pages are grouped as: the guitar itself; its controls (Inputs to Pro Tune);
// then firmware and app appearance. starts_group() marks the first of a group.
const float GROUP_GAP = 13;
fn bool starts_group(sz i) => i == 1 || i == 6;

fn void go_to_page(int i)
{
	app.page = math::clamp(i, 0, (int)PAGES.len - 1);
	app.scroll = app.scroll_shown = 0;
	app.page_shown = 0;
}

// ---------------------------------------------------------------------------
// Sidebar
// ---------------------------------------------------------------------------

const float LOGO_H = 30;   // Sidebar wordmark height, ascender of "d" to descender of "q"
const String TAGLINE_TEXT = "at least it's not a smartphone app";
const float TAGLINE_NUDGE = 2;    // Optical correction for the italic slant
const float SIDEBAR_SEP_INSET = 14;   // Separator inset from the panel edges, both sides

fn void draw_sidebar(float height)
{
	// Floating sidebar panel, inset from the window edges.
	float gap = ui::SIDEBAR_GAP;
	Rect panel = ui::rect(gap, gap, ui::SIDEBAR_WIDTH - gap, height - 2 * gap);
	ui::fill_round(panel, ui::SIDEBAR_RADIUS, ui::theme.pal.sidebar_bg);
	ui::stroke_round(panel, ui::SIDEBAR_RADIUS, ui::theme.pal.sidebar_border);

	// Logo and tagline, both centred over the panel. Italic text leans
	// right at the top, so it reads as left of centre; nudge it over a touch.
	float mid = panel.x + panel.width / 2;
	float logo_w = ui::logo_width(LOGO_H);
	float tag_w = ui::measure(TAGLINE, TAGLINE_TEXT).x;
	float logo_y = panel.y + 18;
	ui::draw_logo(math::round(mid - logo_w / 2), logo_y, LOGO_H, ui::theme.pal.label);
	float tag_y = logo_y + LOGO_H + 5;
	ui::text(TAGLINE, TAGLINE_TEXT, math::round(mid - tag_w / 2 + TAGLINE_NUDGE), tag_y, ui::theme.pal.secondary_label);

	// Separators are hairlines inset by the same amount on both sides,
	// placed between groups of related pages rather than under every row.
	float sep_x = panel.x + SIDEBAR_SEP_INSET;
	float sep_w = panel.width - 2 * SIDEBAR_SEP_INSET;
	float div_y = math::round(tag_y + ui::TEXT_SIZE[TextStyle.TAGLINE.ordinal] + 14);
	ui::fill_rect(ui::rect(sep_x, div_y, sep_w, 1), ui::theme.pal.separator);

	// Row positions first, so the selection capsule can slide to the
	// selected row and sit under the labels.
	float[PAGES.len] row_y;
	float y = div_y + 9;
	foreach (i, p : PAGES)
	{
		if (starts_group(i))
		{
			y += GROUP_GAP / 2;
			ui::fill_rect(ui::rect(sep_x, math::round(y - 1), sep_w, 1), ui::theme.pal.separator);
			y += GROUP_GAP / 2;
		}
		row_y[i] = y;
		y += ui::SIDEBAR_ROW_H + 2;
	}
	float row_x = panel.x + 8;
	float row_w = panel.width - 16;
	float cap_y = ui::animate(SIDEBAR_SELECTION_ID, row_y[math::clamp(app.page, 0, (int)PAGES.len - 1)], SIDEBAR_SLIDE_RATE);
	ui::draw_sidebar_selection(ui::rect(row_x, cap_y, row_w, ui::SIDEBAR_ROW_H));
	foreach (i, p : PAGES)
	{
		Rect r = ui::rect(row_x, row_y[i], row_w, ui::SIDEBAR_ROW_H);
		float lit = math::max(0.0f, 1 - math::abs(cap_y - row_y[i]) / ui::SIDEBAR_ROW_H);
		if (ui::sidebar_item(r, p.name, p.glyph, p.color, lit) && app.page != i)
		{
			go_to_page((int)i);
		}
	}
}

const uptr SIDEBAR_SELECTION_ID = 3;   // animate() id for the capsule (small ids aren't addresses)
const float SIDEBAR_SLIDE_RATE = 40;  // Capsule slide: about 0.1 s, quicker than other controls
const float PAGE_FADE_SECONDS = 0.1f; // New page fade-in

// ---------------------------------------------------------------------------
// Content column
// ---------------------------------------------------------------------------

fn void draw_content(float width, float height)
{
	float left = ui::SIDEBAR_WIDTH;
	float avail = width - left - 2 * ui::CONTENT_MARGIN;
	float col_w = math::min(avail, ui::CONTENT_MAX_W);
	float col_x = math::round(left + ui::CONTENT_MARGIN + (avail - col_w) / 2);
	float top_y = ui::TITLE_BAR_H;

	// Mouse-wheel scrolling, clamped to the content height. The wheel, the
	// ? button and keyboard focus move the target (app.scroll); the page
	// glides there over a few frames (app.scroll_shown), like a trackpad.
	float max_scroll = math::max(0.0f, app.content_h + top_y + 24 - height);
	if (!ui::ctx.blocked) app.scroll -= rl::get_mouse_wheel_move() * SCROLL_STEP;
	app.scroll = math::clamp(app.scroll, 0.0f, max_scroll);
	ease_scroll(max_scroll);

	ui::begin_clip(left, top_y, width - left, height - top_y);
	ui::ctx.clip_top = top_y;
	ui::ctx.clip_bottom = height;

	// A newly opened page fades in while rising a few points into place.
	// The fade is a veil in the window colour that clears, so every control
	// fades evenly without each one having to support transparency.
	float shown = ui::advance(&app.page_shown, PAGE_FADE_SECONDS);
	float top = top_y + 4 - app.scroll_shown + 5 * (1 - shown);
	ui::layout_begin(col_x, top, col_w);
	PAGES[math::clamp(app.page, 0, (int)PAGES.len - 1)].draw();
	app.content_h = ui::layout_y() - top;
	ui::ctx.disabled = false;
	if (shown < 1) ui::fill_rect(ui::rect(left, top_y, width - left, height - top_y), ui::with_alpha(ui::theme.pal.window_bg, (char)(255 * (1 - shown))));
	rl::end_scissor_mode();

	// Scroller along the window's right edge, once the page is taller than the window.
	max_scroll = math::max(0.0f, app.content_h + top_y + 24 - height);
	float dragged = ui::scroller(width, top_y, height - top_y, app.scroll_shown, max_scroll);
	if (dragged != app.scroll_shown) app.scroll = app.scroll_shown = dragged;   // The thumb follows the mouse exactly

	// Title area: the pane's name at the leading edge, like a macOS window
	// title next to the sidebar. A hairline appears once content scrolls
	// under it (a simple scroll edge effect).
	ui::text_mid(PANE_TITLE, PAGES[app.page].name, left + 16, top_y / 2 + 2, ui::theme.pal.label);
	if (app.scroll_shown > 0) ui::fill_rect(ui::rect(left, top_y - 1, width - left, 1), ui::theme.pal.separator);
}

const float SCROLL_STEP = 40;     // Points per mouse-wheel notch
const float SCROLL_EASE = 18;     // How fast the page catches up: higher is snappier

// Move the drawn scroll position toward the target. Each frame closes the
// same share of the remaining gap, whatever the frame rate, so a wheel notch
// glides to a stop in about a sixth of a second. Reduce Motion jumps.
fn void ease_scroll(float max_scroll)
{
	app.scroll_shown = math::clamp(app.scroll_shown, 0.0f, max_scroll);
	float gap = app.scroll - app.scroll_shown;
	if (ui::reduce_motion || math::abs(gap) < 0.5f)
	{
		app.scroll_shown = app.scroll;
		return;
	}
	// After an idle wait the frame time can be long; cap it so the first
	// frame of a scroll still moves only part of the way.
	float dt = math::min(rl::get_frame_time(), 1.0f / 30);
	app.scroll_shown += gap * (1 - math::exp(-SCROLL_EASE * dt));
	ui::ctx.animating = true;   // Keeps drawing at 60 frames a second until it settles
}

// Keep the keyboard-focused control on screen when Tab moves past the edge.
fn void scroll_focus_into_view(float height)
{
	if (!ui::ctx.focus_moved || ui::menu_is_open() || app.confirm_reset) return;
	Rect f = ui::ctx.focus_rect;
	if (f.x < ui::SIDEBAR_WIDTH) return;
	float margin = 24;
	float top = ui::TITLE_BAR_H + margin;
	if (f.y < top)
	{
		app.scroll -= top - f.y;
	}
	else if (f.y + f.height > height - margin)
	{
		app.scroll += f.y + f.height - (height - margin);
	}
	else
	{
		return;
	}
	ui::ctx.animating = true;  // Draw one more frame at the new scroll position
}

// ---------------------------------------------------------------------------
// Interface scale
// ---------------------------------------------------------------------------

// Automatic is the desktop's own scale times AUTO_SIZE: croaqd's sizes are in
// macOS points, which look small next to Linux desktop apps at the same scale.
const String[] SIZES = { "Automatic", "100%", "125%", "150%", "175%", "200%" };
const float[] SIZE_FACTORS = { 0, 1.0, 1.25, 1.5, 1.75, 2.0 };
const float AUTO_SIZE = 1.25;
const int WINDOW_W = 940;   // Starting window size, in points
const int WINDOW_H = 700;
const int MIN_W = 780;      // Smallest window size, in points
const int MIN_H = 540;

// The desktop's scale for the window's screen (1 when it doesn't say).
fn float system_scale()
{
	float s = rl::get_window_scale_dpi().x;
	return s < 1 || s > 4 ? 1 : s;
}

// The scale the UI Scale setting asks for.
fn float wanted_scale()
{
	int i = math::clamp(app.size, 0, (int)SIZES.len - 1);
	return i == 0 ? system_scale() * AUTO_SIZE : SIZE_FACTORS[i];
}

// The next size up (dir 1) or down (dir -1) from the current one;
// Automatic counts as its nearest fixed size.
fn int step_size(int dir)
{
	float now = ui::ui_scale;
	int best = 1;
	for (int i = 1; i < SIZES.len; i++)
	{
		if (math::abs(SIZE_FACTORS[i] - now) < math::abs(SIZE_FACTORS[best] - now)) best = i;
	}
	return math::clamp(best + dir, 1, (int)SIZES.len - 1);
}

// Change the interface scale if it should change: reload the fonts and logo
// at the new resolution, keep the window the same size in points (but on
// screen), and update the minimum size.
float last_wanted_scale = 0;

fn void apply_scale(String app_dir, bool first)
{
	// Runs every frame, so only look at the monitor when the wanted scale
	// changes: finding the current monitor asks for the window position,
	// which Wayland doesn't give (GLFW logs a warning each time).
	float s = wanted_scale();
	if (!first && s == last_wanted_scale) return;
	last_wanted_scale = s;
	int mon = rl::get_current_monitor();
	int mw = rl::get_monitor_width(mon);
	int mh = rl::get_monitor_height(mon);
	// On a small or portrait screen, cap the scale so the smallest window
	// still fits in 90% of the monitor instead of running off its edge.
	if (mw > 0) s = math::min(s, mw * 0.9f / MIN_W);
	if (mh > 0) s = math::min(s, mh * 0.9f / MIN_H);
	s = math::max(1.0f, math::floor(s * 20) / 20);
	if (!first && s == ui::ui_scale) return;
	float old = ui::ui_scale;
	ui::ui_scale = s;
	@pool()
	{
		ui::load_fonts(string::tformat("%s../resources/fonts/", app_dir), s);
		if (ui::theme.logo.id) rl::unload_texture(ui::theme.logo);
		ui::theme.logo = {};
		ui::load_logo(string::tformat("%s../resources/logo/croaqd_black.png", app_dir), (int)(LOGO_H * s + 0.5f));
	};
	rl::set_window_min_size((int)(MIN_W * s), (int)(MIN_H * s));
	float pw = first ? WINDOW_W : rl::get_screen_width() / old;
	float ph = first ? WINDOW_H : rl::get_screen_height() / old;
	int nw = (int)(pw * s);
	int nh = (int)(ph * s);
	if (mw > 0 && nw > mw * 9 / 10) nw = mw * 9 / 10;
	if (mh > 0 && nh > mh * 9 / 10) nh = mh * 9 / 10;
	rl::set_window_size(math::max(nw, (int)(MIN_W * s)), math::max(nh, (int)(MIN_H * s)));
}

// ---------------------------------------------------------------------------
// Keyboard shortcuts
// ---------------------------------------------------------------------------

// Ctrl+O open, Ctrl+S save, Ctrl+1 to Ctrl+8 switch pages, Ctrl + / Ctrl - /
// Ctrl 0 change the interface size (as in a browser), Ctrl+Q quit.
// @return "true when the app should quit"
fn bool handle_shortcuts()
{
	if (ui::ctx.blocked) return false;
	bool ctrl = rl::is_key_down(LEFT_CONTROL) || rl::is_key_down(RIGHT_CONTROL);
	if (!ctrl) return false;
	int size = app.size;
	if (rl::is_key_pressed(EQUAL) || rl::is_key_pressed(KP_ADD)) size = step_size(1);
	if (rl::is_key_pressed(MINUS) || rl::is_key_pressed(KP_SUBTRACT)) size = step_size(-1);
	if (rl::is_key_pressed(ZERO) || rl::is_key_pressed(KP_0)) size = 0;
	if (size != app.size)
	{
		app.size = size;
		save_prefs();
	}
	if (rl::is_key_pressed(O)) load_config();
	if (rl::is_key_pressed(S)) save_config();
	for (int i = 0; i < PAGES.len && i < 9; i++)
	{
		if (rl::is_key_pressed((RLKeyboardKey)((int)RLKeyboardKey.ONE + i))) go_to_page(i);
	}
	return rl::is_key_pressed(Q);
}
