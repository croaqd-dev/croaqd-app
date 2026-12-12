// draw.c3: the "look" of every control.
//
// These functions only paint. They take a rectangle and the control's current
// visual state (for example a switch's knob position from 0.0 to 1.0) and draw
// it. They never read the mouse or change settings; that is widgets.c3's job.
//
// This split is deliberate: when the final artwork comes from Illustrator,
// only the functions in this file need replacing (for example with textures
// or nine-slice images). Behaviour and layout stay as they are.
//
// Shapes follow the macOS controls in Apple's Human Interface Guidelines:
// capsule push buttons, pop-up buttons with an up/down indicator, switches
// that fill with the accent colour, sliders with tick marks below the track,
// steppers beside a value field, and radio buttons.
module croaqd::ui;
import raylib6::rl, std::math;

// ---------------------------------------------------------------------------
// Small helpers
// ---------------------------------------------------------------------------

fn Rect rect(float x, float y, float w, float h) @inline
{
	return { .v = { x, y, w, h } };
}

// Linear blend between two colours, including alpha. t = 0 gives a, 1 gives b.
fn RLColor mix(RLColor a, RLColor b, float t)
{
	float[<4>] fa = (float[<4>])a;
	float[<4>] fb = (float[<4>])b;
	return (RLColor)(fa + (fb - fa) * t);
}

// The same colour with a different alpha.
fn RLColor with_alpha(RLColor c, char a)
{
	c[3] = a;
	return c;
}

// Opacity for everything drawn through the helpers below, 0 to 1. Menus and
// alerts lower it while they fade in; begin_frame() puts it back to 1.
float opacity = 1;

// c with the current opacity applied.
fn RLColor faded(RLColor c)
{
	if (opacity >= 1) return c;
	c[3] = (char)(c[3] * math::max(opacity, 0.0f));
	return c;
}

fn void fill_rect(Rect r, RLColor c) => rl::draw_rectangle_rec(r, faded(c));

// Rounded rectangle with a corner radius in points. raylib expresses
// roundness as a fraction of the shorter side, so convert here.
fn void fill_round(Rect r, float radius, RLColor c)
{
	float shorter = math::min(r.width, r.height);
	if (shorter <= 0) return;
	float roundness = math::min(1.0f, 2.0f * radius / shorter);
	rl::draw_rectangle_rounded(r, roundness, 16, faded(c));
}

// One-point outline of a rounded rectangle.
fn void stroke_round(Rect r, float radius, RLColor c)
{
	float shorter = math::min(r.width, r.height);
	if (shorter <= 0 || c[3] == 0) return;
	float roundness = math::min(1.0f, 2.0f * radius / shorter);
	rl::draw_rectangle_rounded_lines_ex(r, roundness, 16, 1, faded(c));
}

// Soft shadow under a floating shape: a few stacked, growing, faint copies.
fn void soft_shadow(Rect r, float radius, float spread, RLColor c)
{
	for (int i = 3; i >= 1; i--)
	{
		float g = spread * (float)i / 3.0f;
		fill_round(rect(r.x - g, r.y - g + spread / 2, r.width + 2 * g, r.height + 2 * g),
			radius + g, with_alpha(c, (char)(c[3] / 3)));
	}
}

// Rounded only at the top and/or bottom. Used for rows, so the first and
// last row of a form box make one rounded box.
fn void fill_round_ends(Rect r, float radius, bool top, bool bottom, RLColor c)
{
	if (!top && !bottom)
	{
		fill_rect(r, c);
		return;
	}
	fill_round(r, radius, c);
	// Square off the corners that should not be rounded.
	if (!top) fill_rect(rect(r.x, r.y, r.width, radius), c);
	if (!bottom) fill_rect(rect(r.x, r.y + r.height - radius, r.width, radius), c);
}

// ---------------------------------------------------------------------------
// Text
// ---------------------------------------------------------------------------

// The size to draw a style at: exactly the font's raster size in points, so
// each glyph pixel lands on one screen pixel (no resampling blur).
fn float font_size(TextStyle style)
{
	int px = theme.fonts[style.ordinal].base_size;
	return px > 0 ? px / ui_scale : TEXT_SIZE[style.ordinal];
}

fn RLVector2 measure(TextStyle style, String str)
{
	RLVector2 size;
	@pool()
	{
		size = rl::measure_text_ex(theme.fonts[style.ordinal], str.zstr_tcopy(), font_size(style), 0);
	};
	return size;
}

// Width of the wordmark when drawn `h` points tall.
fn float logo_width(float h)
{
	RLTexture2D t = theme.logo;
	if (!t.id) return measure(TITLE, "croaqd").x;
	return h * (float)t.width / (float)t.height;
}

// The croaqd wordmark, `h` points tall, top-left at (x, y), tinted `c`.
// Falls back to the name in the title font if the logo file is missing.
fn void draw_logo(float x, float y, float h, RLColor c)
{
	RLTexture2D t = theme.logo;
	if (!t.id)
	{
		text(TITLE, "croaqd", x, y, c);
		return;
	}
	// Snap to whole physical pixels and draw at the texture's own pixel size,
	// so the wordmark isn't resampled (that blurs it and bleeds its edges).
	float s = ui_scale;
	rl::draw_texture_pro(t, { 0, 0, (float)t.width, (float)t.height },
		{ math::round(x * s) / s, math::round(y * s) / s, (float)t.width / s, (float)t.height / s }, { 0, 0 }, 0, c);
}

// Draw text with its top-left corner at (x, y).
fn void text(TextStyle style, String str, float x, float y, RLColor c)
{
	@pool()
	{
		rl::draw_text_ex(theme.fonts[style.ordinal], str.zstr_tcopy(),
			{ math::round(x * ui_scale) / ui_scale, math::round(y * ui_scale) / ui_scale }, font_size(style), 0, faded(c));
	};
}

// Draw text vertically centred on cy, left-aligned at x.
fn void text_mid(TextStyle style, String str, float x, float cy, RLColor c)
{
	text(style, str, x, cy - TEXT_SIZE[style.ordinal] / 2, c);
}

// Draw text vertically centred on cy, right-aligned so it ends at right_x.
fn void text_mid_right(TextStyle style, String str, float right_x, float cy, RLColor c)
{
	text_mid(style, str, right_x - measure(style, str).x, cy, c);
}

// Draw text centred inside a rectangle.
fn void text_center(TextStyle style, String str, Rect r, RLColor c)
{
	float w = measure(style, str).x;
	text_mid(style, str, r.x + (r.width - w) / 2, r.y + r.height / 2, c);
}

// ---------------------------------------------------------------------------
// Controls
// ---------------------------------------------------------------------------

<*
 macOS switch: the track fills with the accent colour when on.
 @param t : "Knob position: 0.0 = off (left), 1.0 = on (right)"
*>
fn void draw_switch(Rect r, float t)
{
	fill_round(r, r.height / 2, mix(theme.pal.track, theme.pal.accent, t));
	float d = r.height - 3;
	float cx = r.x + 1.5f + d / 2 + t * (r.width - 3 - d);
	float cy = r.y + r.height / 2;
	draw_knob(cx, cy, d / 2);
}

<*
 Tab control, like the Day / Week / Month / Year control in macOS Calendar:
 a capsule track with a raised capsule behind the selected segment.
 @param sel : "Position of the raised segment; fractional while animating"
*>
fn void draw_tabs(Rect r, String[] options, float sel)
{
	fill_round(r, r.height / 2, theme.pal.track);
	float seg_w = r.width / options.len;

	// Thin separators between segments that are not next to the raised one.
	for (int i = 1; i < options.len; i++)
	{
		if (math::abs(sel - ((float)i - 0.5f)) < 1.0f) continue;
		fill_rect(rect(r.x + i * seg_w, r.y + 6, 1, r.height - 12), theme.pal.separator);
	}

	Rect s = rect(r.x + 2 + sel * seg_w, r.y + 2, seg_w - 4, r.height - 4);
	fill_round(rect(s.x, s.y + 0.5f, s.width, s.height + 0.5f), s.height / 2, theme.pal.shadow);
	fill_round(s, s.height / 2, theme.pal.segment_selected);

	foreach (i, opt : options)
	{
		text_center(CONTROL, opt, rect(r.x + i * seg_w, r.y, seg_w, r.height), theme.pal.label);
	}
}

<*
 Horizontal slider with tick marks below the track (macOS linear slider).
 @param t : "Thumb position from 0.0 (left) to 1.0 (right)"
 @param steps : "Number of discrete positions, or 0 for a continuous slider"
*>
fn void draw_slider(Rect r, float t, int steps)
{
	float cy = r.y + 8;
	float thumb_w = 22;
	float x0 = r.x + thumb_w / 2;
	float x1 = r.x + r.width - thumb_w / 2;
	float tx = x0 + (x1 - x0) * t;

	fill_round(rect(x0 - 2, cy - 2, x1 - x0 + 4, 4), 2, theme.pal.track);
	fill_round(rect(x0 - 2, cy - 2, tx - x0 + 2, 4), 2, theme.pal.accent);

	if (steps > 1 && steps <= 21)
	{
		for (int i = 0; i < steps; i++)
		{
			float sx = x0 + (x1 - x0) * (float)i / (float)(steps - 1);
			fill_rect(rect(math::round(sx) - 0.5f, cy + 7, 1, 4), theme.pal.tertiary_label);
		}
	}

	// Lozenge-shaped thumb.
	Rect k = rect(tx - thumb_w / 2, cy - 7, thumb_w, 14);
	fill_round(rect(k.x, k.y + 1, k.width, k.height), 7, theme.pal.shadow);
	fill_round(rect(k.x - 0.5f, k.y - 0.5f, k.width + 1, k.height + 1), 7.5f, theme.pal.knob_edge);
	fill_round(k, 7, theme.pal.knob);
}

// X position of tick `i` of `steps` for a slider drawn in r, for tick labels.
fn float slider_tick_x(Rect r, int i, int steps)
{
	float thumb_w = 22;
	float x0 = r.x + thumb_w / 2;
	float x1 = r.x + r.width - thumb_w / 2;
	if (steps < 2) return x0;
	return x0 + (x1 - x0) * (float)i / (float)(steps - 1);
}

// White circular knob with a soft drop shadow and a faint edge,
// shared by switches and the tilt gauge.
fn void draw_knob(float cx, float cy, float radius)
{
	rl::draw_circle_v({ cx, cy + 1 }, radius + 0.5f, theme.pal.shadow);
	rl::draw_circle_v({ cx, cy }, radius + 0.5f, theme.pal.knob_edge);
	rl::draw_circle_v({ cx, cy }, radius, theme.pal.knob);
}

// Button roles from the HIG: a default (primary) button uses the accent
// colour; a destructive button uses red text; a normal button is plain.
enum ButtonRole
{
	NORMAL,
	PRIMARY,
	DESTRUCTIVE,
}

// Bezel shared by push buttons and pop-up buttons.
fn void draw_bezel(Rect r, RLColor bg)
{
	float radius = r.height / 2;
	fill_round(rect(r.x, r.y + 0.5f, r.width, r.height), radius, with_alpha(theme.pal.shadow, (char)(theme.pal.shadow[3] / 2)));
	fill_round(r, radius, bg);
	stroke_round(r, radius, theme.pal.control_border);
}

// Capsule push button.
fn void draw_button(Rect r, String label, ButtonRole role, bool pressed, bool enabled = true)
{
	RLColor bg = role == PRIMARY ? theme.pal.accent : theme.pal.control_bg;
	RLColor fg = theme.pal.label;
	if (role == PRIMARY) fg = theme.pal.on_accent;
	if (role == DESTRUCTIVE) fg = theme.pal.destructive;
	if (pressed) bg = role == PRIMARY ? mix(bg, { 0, 0, 0, 255 }, 0.18f) : theme.pal.control_pressed;
	if (!enabled)
	{
		bg = theme.pal.control_bg;
		fg = theme.pal.tertiary_label;
	}
	draw_bezel(r, bg);
	text_center(CONTROL, label, r, fg);
}

// Width a push button needs for its label.
fn float button_width(String label) => math::max(80.0f, math::round(measure(CONTROL, label).x + 32));

// Pop-up button: current value on the left, up/down indicator on the right.
fn void draw_popup_button(Rect r, String value, bool pressed, bool enabled = true)
{
	draw_bezel(r, pressed ? theme.pal.control_pressed : theme.pal.control_bg);
	RLColor fg = enabled ? theme.pal.label : theme.pal.tertiary_label;
	text_mid(CONTROL, value, r.x + 12, r.y + r.height / 2, fg);
	draw_updown(r.x + r.width - 14, r.y + r.height / 2, fg);
}

// Width a pop-up button needs to fit its longest option.
fn float popup_width(String[] options)
{
	float w = 0;
	foreach (o : options) w = math::max(w, measure(CONTROL, o).x);
	return math::max(96.0f, math::round(w + 44));
}

// The small up/down chevron pair that marks a pop-up button, centred at (cx, cy).
fn void draw_updown(float cx, float cy, RLColor c)
{
	rl::draw_line_ex({ cx - 3, cy - 2 }, { cx, cy - 5 }, 1.5f, c);
	rl::draw_line_ex({ cx, cy - 5 }, { cx + 3, cy - 2 }, 1.5f, c);
	rl::draw_line_ex({ cx - 3, cy + 2 }, { cx, cy + 5 }, 1.5f, c);
	rl::draw_line_ex({ cx, cy + 5 }, { cx + 3, cy + 2 }, 1.5f, c);
}

// Checkmark used in pop-up menus, centred at (cx, cy).
fn void draw_check(float cx, float cy, RLColor c)
{
	rl::draw_line_ex({ cx - 4, cy }, { cx - 1.5f, cy + 3 }, 1.8f, faded(c));
	rl::draw_line_ex({ cx - 1.5f, cy + 3 }, { cx + 4, cy - 4 }, 1.8f, faded(c));
}

<*
 Radio button: a filled accent circle with a white dot when selected,
 an empty bezel when not.
*>
fn void draw_radio(float cx, float cy, bool selected, bool pressed)
{
	float r = 8;
	if (selected)
	{
		rl::draw_circle_v({ cx, cy }, r, pressed ? mix(theme.pal.accent, { 0, 0, 0, 255 }, 0.18f) : theme.pal.accent);
		rl::draw_circle_v({ cx, cy }, 3, theme.pal.on_accent);
		return;
	}
	rl::draw_circle_v({ cx, cy }, r + 0.5f, theme.pal.control_border);
	rl::draw_circle_v({ cx, cy }, r, pressed ? theme.pal.control_pressed : theme.pal.control_bg);
}

<*
 macOS stepper: a value field with a small vertical up/down control beside it.
 @param pressed : "-1 while the down half is held, 1 for up, 0 for neither"
*>
fn void draw_stepper(Rect field, Rect arrows, String value, bool can_dec, bool can_inc, int pressed)
{
	fill_round(field, 6, theme.pal.field_bg);
	stroke_round(field, 6, theme.pal.field_border);
	text_mid_right(CONTROL, value, field.x + field.width - 8, field.y + field.height / 2, theme.pal.label);

	draw_bezel(arrows, theme.pal.control_bg);
	float half = arrows.height / 2;
	if (pressed != 0)
	{
		Rect h = rect(arrows.x + 1, pressed > 0 ? arrows.y + 1 : arrows.y + half, arrows.width - 2, half - 1);
		fill_round(h, h.width / 2, theme.pal.control_pressed);
	}
	float cx = arrows.x + arrows.width / 2;
	float cy = arrows.y + half;
	RLColor up = can_inc ? theme.pal.label : theme.pal.tertiary_label;
	RLColor down = can_dec ? theme.pal.label : theme.pal.tertiary_label;
	rl::draw_line_ex({ cx - 3, cy - 3 }, { cx, cy - 6 }, 1.5f, up);
	rl::draw_line_ex({ cx, cy - 6 }, { cx + 3, cy - 3 }, 1.5f, up);
	rl::draw_line_ex({ cx - 3, cy + 3 }, { cx, cy + 6 }, 1.5f, down);
	rl::draw_line_ex({ cx, cy + 6 }, { cx + 3, cy + 3 }, 1.5f, down);
}

<*
 macOS scroller: a capsule thumb over a track that only shows while the
 mouse is over it or the thumb is being dragged.
 @param hot : "The mouse is over the scroller or dragging it"
*>
fn void draw_scroller(Rect track, Rect thumb, bool hot, bool dragging)
{
	if (hot) fill_round(track, track.width / 2, with_alpha(theme.pal.track, 140));
	char a = dragging ? 175 : (hot ? 145 : 110);
	Rect t = rect(thumb.x + 2, thumb.y + 2, thumb.width - 4, thumb.height - 4);
	fill_round(t, t.width / 2, with_alpha(theme.pal.label, a));
}

// Rounded-square sidebar icon with a short glyph, like System Settings.
fn void draw_icon(Rect r, RLColor bg, String glyph)
{
	fill_round(r, 5, bg);
	text_center(ICON, glyph, r, { 255, 255, 255, 255 });
}

// The sidebar's selection capsule, in the accent colour.
fn void draw_sidebar_selection(Rect r) => fill_round(r, r.height / 2, theme.pal.accent);

// Keyboard focus ring: a translucent accent outline hugging the control.
fn void draw_focus_ring(Rect r, float radius)
{
	Rect o = rect(r.x - 3, r.y - 3, r.width + 6, r.height + 6);
	float shorter = math::min(o.width, o.height);
	float roundness = math::min(1.0f, 2.0f * (radius + 3) / shorter);
	rl::draw_rectangle_rounded_lines_ex(o, roundness, 16, 3, with_alpha(theme.pal.accent, 150));
}

// Pass as the live angle when the guitar is not connected.
const float NO_ANGLE = -1000;

<*
 Fret light preview: a row of round lights on a dark strip, like the neck
 itself, so every colour (white included) shows in both themes.
 @param cx : "Centre of the row"
 @param cy : "Centre of the row"
 @param colors : "One colour per light; alpha 0 means the light is off"
 @param level : "Brightness from 0 to 1"
*>
fn void draw_fret_lights(float cx, float cy, float radius, float gap, RLColor[] colors, float level)
{
	const RLColor NECK = { 28, 28, 30, 255 };
	const RLColor UNLIT = { 72, 72, 76, 255 };
	float n = colors.len;
	float total = n * 2 * radius + (n - 1) * gap;
	float pad = radius;
	fill_round(rect(cx - total / 2 - pad, cy - radius - pad, total + 2 * pad, 2 * (radius + pad)), radius + pad, NECK);
	stroke_round(rect(cx - total / 2 - pad, cy - radius - pad, total + 2 * pad, 2 * (radius + pad)), radius + pad, theme.pal.separator);
	foreach (i, col : colors)
	{
		RLVector2 c = { cx - total / 2 + radius + i * (2 * radius + gap), cy };
		if (col.a == 0 || level <= 0)
		{
			rl::draw_circle_lines_v(c, radius, UNLIT);
			continue;
		}
		// Dim lights still read as lit: brightness 1 of 10 is 64% of full.
		RLColor lit = mix(NECK, col, 0.6f + 0.4f * level);
		rl::draw_circle_v(c, radius + 4, with_alpha(lit, (char)(40 + 60 * level)));   // Glow
		rl::draw_circle_v(c, radius, lit);
	}
}

<*
 Tilt gauge: a half circle opening to the right, like the CRKD app.
 0 degrees is level (pointing left), positive angles point up.
 @param live : "Current neck angle in degrees, or NO_ANGLE when unknown"
 @param up : "Trigger angle above level, degrees"
 @param down : "Trigger angle below level, degrees"
*>
fn void draw_tilt_gauge(float cx, float cy, float radius, float live, int up, int down, bool enabled)
{
	// raylib measures angles clockwise from +x with y pointing down, so a
	// neck angle `a` (up positive) sits at 180 + a on screen.
	RLColor idle = theme.pal.track;
	RLColor zone = enabled ? theme.pal.accent : theme.pal.tertiary_label;
	rl::draw_ring({ cx, cy }, radius - 2, radius + 2, 90, 270, 64, idle);
	rl::draw_ring({ cx, cy }, radius - 3, radius + 3, 180 + (float)up, 270, 48, zone);
	rl::draw_ring({ cx, cy }, radius - 3, radius + 3, 90, 180 - (float)down, 48, zone);

	// Threshold markers and labels.
	float[2] angles = { (float)up, -(float)down };
	foreach (a : angles)
	{
		float rad = (180 + a) * rl::DEG2RAD;
		float mx = cx + radius * math::cos(rad);
		float my = cy + radius * math::sin(rad);
		draw_knob(mx, my, 8);
		@pool()
		{
			String label = string::tformat("%s%d°", a > 0 ? "+" : "−", (int)math::abs(a));
			text_mid_right(CAPTION, label, mx - 14, my, theme.pal.secondary_label);
		};
	}
	text_mid_right(CAPTION, "0°", cx - radius - 10, cy, theme.pal.secondary_label);

	// Live needle.
	if (live > NO_ANGLE)
	{
		float rad = (180 + live) * rl::DEG2RAD;
		RLVector2 tip = { cx + (radius - 14) * math::cos(rad), cy + (radius - 14) * math::sin(rad) };
		rl::draw_line_ex({ cx, cy }, tip, 3, theme.pal.label);
		rl::draw_circle_v({ cx, cy }, 5, theme.pal.label);
	}
}

// ---------------------------------------------------------------------------
// Wrapped text
// ---------------------------------------------------------------------------

<*
 Draw text word-wrapped to max_w. Pass draw = false to only measure.
 @return "Height of the wrapped block"
*>
fn float text_wrapped(TextStyle style, String str, float x, float y, float max_w, RLColor c, bool draw = true)
{
	float line_h = math::round(TEXT_SIZE[style.ordinal] * 1.3f);
	float space_w = measure(style, " ").x;
	float cx = 0;
	float cy = 0;
	@pool()
	{
		foreach (word : str.tsplit(" "))
		{
			float w = measure(style, word).x;
			if (cx > 0 && cx + w > max_w)
			{
				cx = 0;
				cy += line_h;
			}
			if (draw) text(style, word, x + cx, y + cy, c);
			cx += w + space_w;
		}
	};
	return cy + line_h;
}
