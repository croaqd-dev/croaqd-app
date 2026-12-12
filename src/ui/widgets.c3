// widgets.c3: behaviour and layout for croaqd's controls.
//
// This is a small "immediate mode" UI: every frame the app calls functions
// such as toggle_row(...) in order, and each call both handles input and
// draws the control (through draw.c3). There is no retained widget tree, so
// the code that builds a page reads top to bottom like the page itself.
//
// Layout model, after macOS System Settings forms (HIG: Settings, Layout):
//   section_begin("Header", rows)  -> bold header above a rounded form box
//   ...rows...                     -> each row draws its own slice of the box:
//                                     label on the leading side, control on
//                                     the trailing side
//   section_end("Footer text")     -> small grey note under the box
// Pop-up buttons open a real pop-up menu (menu_open / menu_draw), drawn on
// top of everything at the end of the frame.
//
// Keyboard: Tab / Shift+Tab move focus between controls, Space or Enter
// activates, Left / Right change tabs, sliders, steppers and radio groups,
// Up / Down move through an open menu, Escape closes a menu or alert.
module croaqd::ui;
import raylib6::rl, std::math;

// ---------------------------------------------------------------------------
// Per-frame input and layout state
// ---------------------------------------------------------------------------

struct Ctx
{
	RLVector2 mouse;
	bool pressed;    // Left button went down this frame
	bool released;   // Left button went up this frame
	bool down;       // Left button is held
	uptr active;     // Control currently being held or dragged (0 = none)
	bool animating;  // Something is still moving; keep redrawing
	float dt;        // Seconds since last frame, capped

	// Keyboard focus. Controls are numbered in the order they are drawn.
	int focus;           // Focused control number, or -1 for none
	int focus_count;     // Controls counted so far this frame
	int focus_total;     // Controls counted last frame
	Rect focus_rect;     // Where the focused control was drawn
	bool focus_moved;    // Focus changed by keyboard this frame
	bool key_activate;   // Space or Enter
	bool key_left;       // Left arrow (with repeat)
	bool key_right;      // Right arrow (with repeat)
	bool key_up;         // Up arrow (with repeat)
	bool key_down;       // Down arrow (with repeat)
	bool key_escape;

	// Input gating
	bool disabled;   // Rows drawn now are greyed out and ignore input
	bool blocked;    // An alert or menu is open; everything behind it ignores input

	// Content column cursor
	float x, y, w;

	// Form box state
	int group_rows;
	int group_index;
	float group_top;
	bool row_first, row_last;

	// The last pop-up button drawn, so a menu can open over it.
	Rect last_control;

	// Visible vertical band of the scrolling content, for hit tests
	float clip_top, clip_bottom;
}

Ctx ctx = { .focus = -1 };

fn void begin_frame()
{
	rl::set_mouse_scale(1 / ui_scale, 1 / ui_scale);
	ctx.mouse = rl::get_mouse_position();
	ctx.pressed = rl::is_mouse_button_pressed(LEFT);
	ctx.released = rl::is_mouse_button_released(LEFT);
	ctx.down = rl::is_mouse_button_down(LEFT);
	// After the app has been idle the frame time can be seconds long;
	// cap it so animations do not jump.
	ctx.dt = math::min(rl::get_frame_time(), 1.0f / 30.0f);
	ctx.animating = false;
	opacity = 1;
	alert_seen_before = alert_seen;
	alert_seen = false;
	ctx.clip_top = 0;
	ctx.clip_bottom = screen_h();
	ctx.disabled = false;

	// Keyboard focus movement.
	ctx.focus_total = ctx.focus_count;
	ctx.focus_count = 0;
	ctx.focus_moved = false;
	if (!menu.open && (rl::is_key_pressed_repeat(TAB) || rl::is_key_pressed(TAB)))
	{
		bool back = rl::is_key_down(LEFT_SHIFT) || rl::is_key_down(RIGHT_SHIFT);
		int n = math::max(ctx.focus_total, 1);
		if (ctx.focus < 0)
		{
			ctx.focus = back ? n - 1 : 0;
		}
		else
		{
			ctx.focus = (ctx.focus + (back ? n - 1 : 1)) % n;
		}
		ctx.focus_moved = true;
	}
	ctx.key_activate = rl::is_key_pressed(SPACE) || rl::is_key_pressed(ENTER) || rl::is_key_pressed(KP_ENTER);
	ctx.key_left = rl::is_key_pressed(LEFT) || rl::is_key_pressed_repeat(LEFT);
	ctx.key_right = rl::is_key_pressed(RIGHT) || rl::is_key_pressed_repeat(RIGHT);
	ctx.key_up = rl::is_key_pressed(UP) || rl::is_key_pressed_repeat(UP);
	ctx.key_down = rl::is_key_pressed(DOWN) || rl::is_key_pressed_repeat(DOWN);
	ctx.key_escape = rl::is_key_pressed(ESCAPE);
	if (ctx.focus >= 0 && ctx.key_escape && !ctx.blocked) ctx.focus = -1;

	// Clicking hides the keyboard focus ring, like macOS.
	if (ctx.pressed && !menu.open) ctx.focus = -1;
}

fn void end_frame()
{
	if (ctx.released || !ctx.down) ctx.active = 0;
}

// True when the mouse is inside r, inside the visible content band, and the
// control is accepting input.
fn bool hit(Rect r)
{
	if (ctx.disabled || ctx.blocked) return false;
	if (ctx.mouse.y < ctx.clip_top || ctx.mouse.y > ctx.clip_bottom) return false;
	return rl::check_collision_point_rec(ctx.mouse, r);
}

<*
 Register a focusable control drawn at r.
 @return "true if this control has keyboard focus"
*>
fn bool take_focus(Rect r)
{
	if (ctx.disabled || ctx.blocked) return false;
	int id = ctx.focus_count++;
	if (id != ctx.focus) return false;
	ctx.focus_rect = r;
	return true;
}

// Reset focus, for example when switching pages or opening an alert.
fn void clear_focus() => ctx.focus = -1;

// Text colour for a row label: dimmed while rows are disabled.
fn RLColor label_color() => ctx.disabled ? theme.pal.tertiary_label : theme.pal.label;

// ---------------------------------------------------------------------------
// Animation: each animated control keeps one float, keyed by an id
// (we use the address of the setting it edits, which is stable).
// ---------------------------------------------------------------------------

struct AnimSlot
{
	uptr id;
	float value;
}

AnimSlot[128] anim_slots;
int anim_count;

// Reduce Motion: controls jump to their new state instead of sliding.
bool reduce_motion = false;

<*
 Advance a 0-to-1 timer by this frame's time over `seconds`, and return it
 eased out (fast start, gentle stop). Keeps frames coming until it reaches 1.
 With Reduce Motion it jumps straight to 1.
*>
fn float advance(float* t, float seconds)
{
	if (reduce_motion || *t >= 1)
	{
		*t = 1;
		return 1;
	}
	*t = math::min(1.0f, *t + ctx.dt / seconds);
	ctx.animating = true;
	float u = 1 - *t;
	return 1 - u * u * u;   // Cubic ease-out
}

<*
 Move the stored value for `id` smoothly towards `target` and return it.
 The first time an id is seen it starts at the target, so nothing animates
 when a page first appears.
 @param rate : "How fast it catches up; higher is quicker (16 settles in about 0.2 s)"
*>
fn float animate(uptr id, float target, float rate = 16)
{
	if (reduce_motion) return target;
	AnimSlot* slot = null;
	for (int i = 0; i < anim_count; i++)
	{
		if (anim_slots[i].id == id)
		{
			slot = &anim_slots[i];
			break;
		}
	}
	if (!slot)
	{
		if (anim_count == anim_slots.len) return target;  // Table full: no animation
		slot = &anim_slots[anim_count++];
		*slot = { .id = id, .value = target };
	}

	float diff = target - slot.value;
	if (math::abs(diff) < 0.002f)
	{
		slot.value = target;
	}
	else
	{
		// Exponential ease-out; the default rate settles in about 0.2 s. The
		// same share of the gap closes per second at any frame rate.
		slot.value += diff * (1 - math::exp(-rate * ctx.dt));
		ctx.animating = true;
	}
	return slot.value;
}

// ---------------------------------------------------------------------------
// Layout
// ---------------------------------------------------------------------------

fn void layout_begin(float x, float y, float w)
{
	ctx.x = x;
	ctx.y = y;
	ctx.w = w;
}

fn float layout_y() => ctx.y;

fn void space(float h)
{
	ctx.y += h;
}

// A short description of the pane, under the title area.
fn void subtitle(String str)
{
	ctx.y += text_wrapped(BODY, str, ctx.x + ROW_INSET, ctx.y, ctx.w - 2 * ROW_INSET, theme.pal.secondary_label);
	ctx.y += 16;
}

// A footnote that is not attached to a form box.
fn void note(String str)
{
	if (!str.len) return;
	ctx.y += text_wrapped(CAPTION, str, ctx.x + ROW_INSET, ctx.y, ctx.w - 2 * ROW_INSET, theme.pal.secondary_label);
	ctx.y += SECTION_GAP - 6;
}

<*
 Start a form box.
 @param header : "Bold header shown above the box; empty for none"
 @param rows : "How many rows follow, so the last one gets rounded corners"
*>
fn void section_begin(String header, int rows)
{
	if (header.len)
	{
		text(HEADLINE, header, ctx.x + ROW_INSET, ctx.y, theme.pal.label);
		ctx.y += TEXT_SIZE[TextStyle.HEADLINE.ordinal] + 8;
	}
	ctx.group_rows = rows;
	ctx.group_index = 0;
	ctx.group_top = ctx.y;
}

fn void section_end(String footer = "")
{
	// Hairline around the whole box, as in System Settings.
	if (ctx.group_index > 0)
	{
		stroke_round(rect(ctx.x, ctx.group_top, ctx.w, ctx.y - ctx.group_top), GROUP_RADIUS, theme.pal.group_border);
	}
	ctx.group_index = 0;
	ctx.group_rows = 0;
	if (footer.len)
	{
		ctx.y += 6;
		ctx.y += text_wrapped(CAPTION, footer, ctx.x + ROW_INSET, ctx.y, ctx.w - 2 * ROW_INSET, theme.pal.secondary_label);
	}
	ctx.y += SECTION_GAP;
	ctx.disabled = false;
}

// Grey out (and ignore input on) the rows that follow, until enable_rows()
// or the end of the section.
fn void disable_rows(bool disabled = true) => ctx.disabled = disabled;
fn void enable_rows() => ctx.disabled = false;

// Reserve the next row of the current box and paint its background.
fn Rect row_begin(float h, bool highlighted)
{
	Rect r = rect(ctx.x, ctx.y, ctx.w, h);
	ctx.row_first = ctx.group_index == 0;
	ctx.row_last = ctx.group_index >= ctx.group_rows - 1;
	fill_round_ends(r, GROUP_RADIUS, ctx.row_first, ctx.row_last,
		highlighted ? theme.pal.group_pressed : theme.pal.group_bg);
	if (!ctx.row_last)
	{
		// Separators are inset by the same amount on both sides.
		fill_rect(rect(r.x + ROW_INSET, r.y + h - 1, r.width - 2 * ROW_INSET, 1), theme.pal.separator);
	}
	ctx.group_index++;
	ctx.y += h;
	return r;
}

// Finish a row: if rows are disabled, wash its controls out with the row colour.
fn void row_end(Rect r)
{
	if (!ctx.disabled) return;
	RLColor veil = with_alpha(theme.pal.group_bg, 140);
	Rect inner = rect(r.x + 1, r.y + 1, r.width - 2, r.height - 2);
	fill_round_ends(inner, GROUP_RADIUS - 1, ctx.row_first, ctx.row_last, veil);
}

// ---------------------------------------------------------------------------
// Rows
// ---------------------------------------------------------------------------

<*
 Label on the left, switch on the right. Clicking the switch or the label
 flips it.
 @return "true if the value changed this frame"
*>
fn bool toggle_row(String label, bool* value)
{
	Rect r = row_begin(ROW_H, false);
	text_mid(BODY, label, r.x + ROW_INSET, r.y + r.height / 2, theme.pal.label);

	Rect sw = rect(r.x + r.width - ROW_INSET - SWITCH_W, r.y + (r.height - SWITCH_H) / 2, SWITCH_W, SWITCH_H);
	bool focused = take_focus(sw);
	bool changed = false;
	if ((ctx.pressed && hit(r)) || (focused && ctx.key_activate))
	{
		*value = !*value;
		changed = true;
	}
	draw_switch(sw, animate((uptr)value, *value ? 1.0f : 0.0f));
	if (focused) draw_focus_ring(sw, sw.height / 2);
	row_end(r);
	return changed;
}

<*
 Tab control centred over the content, for switching what the page shows
 (HIG: use a tab view, not a segmented control, for view switching).
 Drawn outside any form box.
 @return "true if the selection changed this frame"
*>
fn bool tabs(String[] options, int* selected)
{
	float seg_w = 0;
	foreach (o : options) seg_w = math::max(seg_w, measure(CONTROL, o).x + 28);
	float w = math::min(seg_w * options.len, ctx.w);
	Rect ctl = rect(math::round(ctx.x + (ctx.w - w) / 2), ctx.y, w, CONTROL_H);
	bool focused = take_focus(ctl);
	int old = *selected;
	if (ctx.pressed && hit(ctl))
	{
		int i = (int)((ctx.mouse.x - ctl.x) / (ctl.width / options.len));
		*selected = math::clamp(i, 0, (int)options.len - 1);
	}
	if (focused && ctx.key_left) *selected = math::max(*selected - 1, 0);
	if (focused && ctx.key_right) *selected = math::min(*selected + 1, (int)options.len - 1);

	draw_tabs(ctl, options, animate((uptr)selected, (float)*selected));
	if (focused) draw_focus_ring(ctl, ctl.height / 2);
	ctx.y += CONTROL_H + 10;
	return *selected != old;
}

<*
 Label on the left; slider with tick marks on the right, labelled under
 the ticks. Drag or click to set.
 @param names : "Display name per step (e.g. Off, 1, 2...); empty shows the numbers"
 @return "true if the value changed this frame"
*>
fn bool slider_row(String label, int* value, int min, int max, String[] names = {})
{
	int steps = max - min + 1;
	Rect r = row_begin(54, false);
	text_mid(BODY, label, r.x + ROW_INSET, r.y + 20, theme.pal.label);

	float sw = math::min(280.0f, r.width * 0.55f);
	Rect track = rect(r.x + r.width - ROW_INSET - sw, r.y + 12, sw, 18);
	bool focused = take_focus(track);
	uptr id = (uptr)value;
	if (ctx.pressed && hit(rect(track.x - 4, track.y - 4, track.width + 8, track.height + 8))) ctx.active = id;

	int old = *value;
	if (ctx.active == id && ctx.down)
	{
		float x0 = slider_tick_x(track, 0, steps);
		float x1 = slider_tick_x(track, steps - 1, steps);
		float t = (ctx.mouse.x - x0) / (x1 - x0);
		t = math::clamp(t, 0.0f, 1.0f);
		*value = min + (int)math::round(t * (float)(max - min));
	}
	if (focused && ctx.key_left) *value = math::max(*value - 1, min);
	if (focused && ctx.key_right) *value = math::min(*value + 1, max);

	float target = max > min ? math::clamp((float)(*value - min) / (float)(max - min), 0.0f, 1.0f) : 0.0f;
	draw_slider(track, animate(id, target), steps);

	// Label every tick when there are only a few, otherwise the ends.
	@pool()
	{
		for (int i = 0; i < steps; i++)
		{
			if (steps > 6 && i != 0 && i != steps - 1) continue;
			String name = i < names.len ? names[i] : string::tformat("%d", min + i);
			float tx = slider_tick_x(track, i, steps);
			float w = measure(CAPTION, name).x;
			RLColor c = min + i == *value ? theme.pal.label : theme.pal.secondary_label;
			text(CAPTION, name, math::round(tx - w / 2), track.y + 22, c);
		}
	};
	if (focused) draw_focus_ring(rect(track.x, track.y, track.width, 16), 8);
	row_end(r);
	return *value != old;
}

<*
 Label on the left; value field and a macOS up/down stepper on the right.
 @param unit : "Text drawn after the number, e.g. a degree sign"
 @return "true if the value changed this frame"
*>
fn bool stepper_row(String label, int* value, int min, int max, String unit = "")
{
	Rect r = row_begin(ROW_H, false);
	float cy = r.y + r.height / 2;
	text_mid(BODY, label, r.x + ROW_INSET, cy, theme.pal.label);

	Rect arrows = rect(r.x + r.width - ROW_INSET - 15, cy - 12, 15, 24);
	Rect field = rect(arrows.x - 4 - 56, cy - 11, 56, 22);
	Rect up = rect(arrows.x - 2, arrows.y - 2, arrows.width + 4, arrows.height / 2 + 2);
	Rect down = rect(arrows.x - 2, arrows.y + arrows.height / 2, arrows.width + 4, arrows.height / 2 + 2);
	bool focused = take_focus(rect(field.x, field.y, arrows.x + arrows.width - field.x, field.height));

	int old = *value;
	bool shift = rl::is_key_down(LEFT_SHIFT) || rl::is_key_down(RIGHT_SHIFT);
	int step = shift ? 10 : 1;   // HIG: Shift-click changes a stepper by more
	if (ctx.pressed && hit(up)) *value = math::min(*value + step, max);
	if (ctx.pressed && hit(down)) *value = math::max(*value - step, min);
	if (focused && (ctx.key_left || ctx.key_down)) *value = math::max(*value - 1, min);
	if (focused && (ctx.key_right || ctx.key_up)) *value = math::min(*value + 1, max);

	int held = 0;
	if (ctx.down && hit(up)) held = 1;
	if (ctx.down && hit(down)) held = -1;
	@pool()
	{
		draw_stepper(field, arrows, string::tformat("%d%s", *value, unit), *value > min, *value < max, held);
	};
	if (focused) draw_focus_ring(rect(field.x, field.y, arrows.x + arrows.width - field.x, field.height), 6);
	row_end(r);
	return *value != old;
}

// Read-only row: label on the left, value on the right.
fn void value_row(String label, String value)
{
	Rect r = row_begin(ROW_H, false);
	float cy = r.y + r.height / 2;
	text_mid(BODY, label, r.x + ROW_INSET, cy, theme.pal.label);
	text_mid_right(BODY, value, r.x + r.width - ROW_INSET, cy, theme.pal.secondary_label);
	row_end(r);
}

<*
 Label on the left (with an optional colour dot), pop-up button on the right
 showing the current value. The caller opens a menu over ctx.last_control
 when this returns true.
 @param dot : "Colour of a small dot before the label; alpha 0 for none"
 @param width : "Pop-up button width"
 @return "true when clicked or activated"
*>
fn bool picker_row(String label, RLColor dot, String value, float width = 120)
{
	Rect r = row_begin(ROW_H, false);
	float cy = r.y + r.height / 2;
	float lx = r.x + ROW_INSET;
	if (dot[3] > 0)
	{
		rl::draw_circle_v({ lx + 5, cy }, 5, dot);
		lx += 18;
	}
	text_mid(BODY, label, lx, cy, theme.pal.label);

	Rect btn = rect(r.x + r.width - ROW_INSET - width, cy - CONTROL_H / 2, width, CONTROL_H);
	ctx.last_control = btn;
	uptr id = (uptr)label.ptr ^ (uptr)(int)btn.y;
	bool focused = take_focus(btn);
	if (ctx.pressed && hit(btn)) ctx.active = id;
	bool held = ctx.active == id && ctx.down && hit(btn);
	draw_popup_button(btn, value, held || (menu.open && menu.anchor.y == btn.y && menu.anchor.x == btn.x), !ctx.disabled);
	if (focused) draw_focus_ring(btn, btn.height / 2);
	row_end(r);
	return (ctx.active == id && ctx.released && hit(btn)) || (focused && ctx.key_activate);
}

<*
 Label on the left, pop-up button on the right; picking from its menu sets
 *selected. Use for a flat list of mutually exclusive options.
 @return "true if the selection changed this frame"
*>
fn bool popup_row(String label, String[] options, int* selected)
{
	int old = *selected;
	if (picker_row(label, { 0, 0, 0, 0 }, options[math::clamp(*selected, 0, (int)options.len - 1)], popup_width(options)))
	{
		menu_open((uptr)selected, ctx.last_control, options, *selected, selected);
	}
	return *selected != old;
}

<*
 Label on the left, a horizontal group of radio buttons on the right, spaced
 evenly by the longest option (HIG: radio buttons for 2 to 5 exclusive options).
 @return "true if the selection changed this frame"
*>
fn bool radio_row(String label, String[] options, int* selected)
{
	Rect r = row_begin(ROW_H, false);
	float cy = r.y + r.height / 2;
	text_mid(BODY, label, r.x + ROW_INSET, cy, theme.pal.label);

	float item_w = 0;
	foreach (o : options) item_w = math::max(item_w, 16 + 6 + measure(BODY, o).x + 18);
	float x = r.x + r.width - ROW_INSET - item_w * options.len + 18;
	Rect group = rect(x - 4, cy - 11, item_w * options.len - 18 + 8, 22);
	bool focused = take_focus(group);
	int old = *selected;
	foreach (i, o : options)
	{
		Rect item = rect(x + i * item_w, cy - 11, item_w - 18, 22);
		// The option number goes in the top byte, which real addresses never
		// use, so these ids can't collide with another control's.
		uptr id = (uptr)selected ^ ((uptr)(i + 1) << 56);
		if (ctx.pressed && hit(item)) ctx.active = id;
		bool held = ctx.active == id && ctx.down && hit(item);
		if (ctx.active == id && ctx.released && hit(item)) *selected = (int)i;
		draw_radio(item.x + 8, cy, *selected == i, held);
		text_mid(BODY, o, item.x + 22, cy, theme.pal.label);
	}
	if (focused && ctx.key_left) *selected = math::max(*selected - 1, 0);
	if (focused && ctx.key_right) *selected = math::min(*selected + 1, (int)options.len - 1);
	if (focused) draw_focus_ring(group, 6);
	row_end(r);
	return *selected != old;
}

<*
 Label on the left, one or more push buttons on the trailing side.
 @param destructive : "Index of a button that destroys data (red text), or -1"
 @return "Index of the button clicked or activated this frame, or -1"
*>
fn int button_row(String label, String[] buttons, int destructive = -1)
{
	Rect r = row_begin(ROW_H, false);
	float cy = r.y + r.height / 2;
	text_mid(BODY, label, r.x + ROW_INSET, cy, theme.pal.label);
	int clicked = -1;
	float right = r.x + r.width - ROW_INSET;
	float total = 0;
	foreach (b : buttons) total += button_width(b) + 8;
	float x = right - total + 8;
	foreach (i, b : buttons)
	{
		float w = button_width(b);
		if (button(rect(x, cy - CONTROL_H / 2, w, CONTROL_H), b, i == destructive ? DESTRUCTIVE : NORMAL)) clicked = (int)i;
		x += w + 8;
	}
	row_end(r);
	return clicked;
}

<*
 Push buttons outside any form box, aligned to the trailing edge, such as
 Restore Defaults at the end of a pane.
 @return "Index of the button clicked or activated this frame, or -1"
*>
fn int button_bar(String[] buttons, int destructive = -1)
{
	int clicked = -1;
	float total = 0;
	foreach (b : buttons) total += button_width(b) + 8;
	float x = ctx.x + ctx.w - total + 8;
	foreach (i, b : buttons)
	{
		float w = button_width(b);
		if (button(rect(x, ctx.y, w, CONTROL_H), b, i == destructive ? DESTRUCTIVE : NORMAL)) clicked = (int)i;
		x += w + 8;
	}
	ctx.y += CONTROL_H + SECTION_GAP;
	ctx.disabled = false;
	return clicked;
}

<*
 Free-standing push button at an explicit position.
 @return "true when clicked or activated"
*>
fn bool button(Rect r, String label, ButtonRole role = NORMAL)
{
	uptr id = (uptr)label.ptr ^ ((uptr)(int)r.x << 16) ^ (uptr)(int)r.y;
	bool enabled = !ctx.disabled;
	bool focused = take_focus(r);
	if (ctx.pressed && hit(r)) ctx.active = id;
	bool held = ctx.active == id && ctx.down && hit(r);
	draw_button(r, label, role, held, enabled);
	if (focused) draw_focus_ring(r, r.height / 2);
	return (ctx.active == id && ctx.released && hit(r)) || (focused && ctx.key_activate);
}

<*
 Sidebar entry with a System Settings-style icon. The selection capsule is
 drawn separately (draw_sidebar_selection) so it can slide between entries.
 @param lit : "How much of the capsule is under this entry, 0 to 1; the label colour follows it"
 @return "true when clicked or activated"
*>
fn bool sidebar_item(Rect r, String label, String glyph, RLColor icon_bg, float lit)
{
	bool focused = take_focus(r);
	bool clicked = ctx.pressed && hit(r);
	draw_icon(rect(r.x + 6, r.y + (r.height - 20) / 2, 20, 20), icon_bg, glyph);
	text_mid(BODY, label, r.x + 34, r.y + r.height / 2, mix(theme.pal.label, theme.pal.on_accent, lit));
	if (focused) draw_focus_ring(r, r.height / 2);
	return clicked || (focused && ctx.key_activate);
}

// ---------------------------------------------------------------------------
// Scroller
// ---------------------------------------------------------------------------

const float SCROLLER_W = 10;         // Width at rest
const float SCROLLER_HOT_W = 13;     // Width while hovered or dragged
const float SCROLLER_MIN_THUMB = 32;
const uptr SCROLLER_ID = 2;          // ctx.active while the thumb is dragged
float scroller_grab;                 // Where on the thumb the drag started

<*
 Vertical scroller along the right edge of a scrolling area. Drag the thumb,
 or click the track to move a page up or down.
 @param x_right : "Right edge of the scroller"
 @param top : "Top of the scrolling area"
 @param view_h : "Visible height of the area"
 @param scroll : "Current scroll offset"
 @param max_scroll : "Largest scroll offset; 0 hides the scroller"
 @return "The new scroll offset"
*>
fn float scroller(float x_right, float top, float view_h, float scroll, float max_scroll)
{
	if (max_scroll <= 0) return scroll;
	float pad = 4;
	float track_h = view_h - 2 * pad;
	float content_h = view_h + max_scroll;
	float thumb_h = math::max(SCROLLER_MIN_THUMB, track_h * view_h / content_h);
	float travel = track_h - thumb_h;
	bool dragging = ctx.active == SCROLLER_ID;
	Rect hot_area = rect(x_right - SCROLLER_HOT_W - 2, top + pad, SCROLLER_HOT_W + 2, track_h);
	bool over = !ctx.blocked && rl::check_collision_point_rec(ctx.mouse, hot_area);
	float w = over || dragging ? SCROLLER_HOT_W : SCROLLER_W;
	Rect track = rect(x_right - w - 2, top + pad, w, track_h);
	Rect thumb = rect(track.x, track.y + travel * math::clamp(scroll / max_scroll, 0.0f, 1.0f), w, thumb_h);

	if (over && ctx.pressed)
	{
		if (rl::check_collision_point_rec(ctx.mouse, thumb))
		{
			ctx.active = SCROLLER_ID;
			scroller_grab = ctx.mouse.y - thumb.y;
			dragging = true;
		}
		else
		{
			scroll += ctx.mouse.y < thumb.y ? -view_h * 0.9f : view_h * 0.9f;   // A page at a time
		}
	}
	if (dragging && ctx.down && travel > 0)
	{
		scroll = (ctx.mouse.y - scroller_grab - track.y) / travel * max_scroll;
	}
	draw_scroller(track, thumb, over || dragging, dragging);
	return math::clamp(scroll, 0.0f, max_scroll);
}

// ---------------------------------------------------------------------------
// Pop-up menus
// ---------------------------------------------------------------------------

struct MenuState
{
	bool open;
	uptr owner;        // Which control opened it
	Rect anchor;       // The pop-up button it belongs to
	String[] items;
	int current;       // The checked item
	int hover;         // Highlighted item, or -1
	int* target;       // Written when an item is chosen; may be null
	float shown;       // Fade-in progress, 0 to 1
	int[8] seps;       // Draw a separator after these item indexes
	int sep_count;
	int chosen;        // Item chosen this frame, or -1
	uptr chosen_owner; // Owner of the menu the choice came from
}

MenuState menu;

<*
 Open a pop-up menu over a pop-up button. The checked item lines up with
 the button's text, as macOS does.
 @param separators_after : "Item indexes that end a group; a separator follows each"
*>
fn void menu_open(uptr owner, Rect anchor, String[] items, int current, int* target = null, int[] separators_after = {})
{
	menu.open = true;
	menu.shown = 0;
	menu.owner = owner;
	menu.anchor = anchor;
	menu.items = items;
	menu.current = current;
	menu.hover = current;
	menu.target = target;
	menu.sep_count = math::min((int)separators_after.len, (int)menu.seps.len);
	for (int i = 0; i < menu.sep_count; i++) menu.seps[i] = separators_after[i];
	clear_focus();
}

fn bool menu_is_open() => menu.open;

fn bool menu_sep_after(int i)
{
	for (int s = 0; s < menu.sep_count; s++)
	{
		if (menu.seps[s] == i) return true;
	}
	return false;
}

const float MENU_SEP_H = 11;

<*
 Draw the open menu on top of everything and handle its input. Call once per
 frame after the rest of the window.
 @return "Index of the item chosen this frame, or -1"
*>
fn int menu_draw()
{
	menu.chosen = -1;
	if (!menu.open) return -1;
	ctx.blocked = false;
	ctx.disabled = false;

	// Size and place the menu.
	float text_w = 0;
	foreach (it : menu.items) text_w = math::max(text_w, measure(BODY, it).x);
	float w = math::max(menu.anchor.width + 20, text_w + 24 + 30);
	float h = 2 * MENU_PAD;
	float current_y = 0;
	foreach (i, it : menu.items)
	{
		if (i == menu.current) current_y = h - MENU_PAD;
		h += MENU_ITEM_H;
		if (menu_sep_after((int)i) && i + 1 < menu.items.len) h += MENU_SEP_H;
	}
	float sh = screen_h();
	float sw = screen_w();
	float x = menu.anchor.x - 14;
	float y = menu.anchor.y + menu.anchor.height / 2 - (MENU_PAD + current_y + MENU_ITEM_H / 2);
	y = math::clamp(y, 8.0f, math::max(8.0f, sh - h - 8));
	x = math::clamp(x, 8.0f, math::max(8.0f, sw - w - 8));
	Rect box = rect(math::round(x), math::round(y), w, h);

	// Keyboard.
	int n = (int)menu.items.len;
	if (ctx.key_down) menu.hover = math::min(menu.hover + 1, n - 1);
	if (ctx.key_up) menu.hover = math::max(menu.hover - 1, 0);
	bool choose_key = ctx.key_activate && menu.hover >= 0;
	bool close = ctx.key_escape;

	// Paint, fading in and dropping into place over a tenth of a second.
	float t = advance(&menu.shown, 0.12f);
	opacity = t;
	box.y = math::round(box.y - 4 * (1 - t));
	soft_shadow(box, 10, 10, theme.pal.shadow);
	fill_round(box, 10, theme.pal.menu_bg);
	stroke_round(box, 10, theme.pal.menu_border);

	bool inside = rl::check_collision_point_rec(ctx.mouse, box);
	float iy = box.y + MENU_PAD;
	foreach (i, it : menu.items)
	{
		Rect item = rect(box.x + MENU_PAD, iy, box.width - 2 * MENU_PAD, MENU_ITEM_H);
		if (rl::check_collision_point_rec(ctx.mouse, item) && (rl::get_mouse_delta().x != 0 || rl::get_mouse_delta().y != 0 || ctx.pressed))
		{
			menu.hover = (int)i;
		}
		bool lit = menu.hover == i;
		if (lit) fill_round(item, 5, theme.pal.accent);
		RLColor fg = lit ? theme.pal.on_accent : theme.pal.label;
		if (i == menu.current) draw_check(item.x + 11, item.y + item.height / 2, fg);
		text_mid(BODY, it, item.x + 24, item.y + item.height / 2, fg);
		if (ctx.pressed && rl::check_collision_point_rec(ctx.mouse, item)) menu.chosen = (int)i;
		iy += MENU_ITEM_H;
		if (menu_sep_after((int)i) && i + 1 < menu.items.len)
		{
			// Menu separators are inset by the same amount on both sides.
			fill_rect(rect(box.x + 10, math::round(iy + MENU_SEP_H / 2), box.width - 20, 1), theme.pal.separator);
			iy += MENU_SEP_H;
		}
	}

	if (choose_key) menu.chosen = menu.hover;
	if (ctx.pressed && !inside) close = true;
	if (menu.chosen >= 0)
	{
		if (menu.target) *menu.target = menu.chosen;
		menu.chosen_owner = menu.owner;
		close = true;
	}
	if (close)
	{
		menu.open = false;
		ctx.active = 0;
	}
	opacity = 1;
	return menu.chosen;
}

// ---------------------------------------------------------------------------
// Alerts (modal dialogs)
// ---------------------------------------------------------------------------

bool alert_seen;          // An alert was drawn this frame
bool alert_seen_before;   // ...and last frame, so it isn't new
float alert_shown;        // Fade-in progress of the current alert, 0 to 1

<*
 Dim the window and draw a centred alert panel, like a macOS alert: bold
 title and a short message, then full-width buttons stacked below.
 Input is unblocked while the alert's buttons are drawn.
 @return "Where the first button goes; stack further buttons below it"
*>
fn Rect alert_begin(String title, String message, float w, float* out_h, int buttons)
{
	ctx.blocked = false;
	ctx.disabled = false;
	float sw = screen_w();
	float sh = screen_h();
	// A new alert fades in, with the panel settling from slightly lower.
	// The caller's buttons are drawn at the same opacity.
	if (!alert_seen_before) alert_shown = 0;
	alert_seen = true;
	float t = advance(&alert_shown, 0.18f);
	opacity = t;
	fill_rect(rect(0, 0, sw, sh), { 0, 0, 0, 90 });

	float pad = 16;
	float msg_h = text_wrapped(CAPTION, message, 0, 0, w - 2 * pad, theme.pal.label, false);
	float h = pad + 18 + 6 + msg_h + 14 + buttons * (CONTROL_H + 4) - 4 + pad;
	*out_h = h;
	Rect card = rect(math::round((sw - w) / 2), math::round((sh - h) / 2 + 10 * (1 - t)), w, h);
	soft_shadow(card, 16, 14, theme.pal.shadow);
	fill_round(card, 16, theme.pal.menu_bg);
	stroke_round(card, 16, theme.pal.menu_border);
	text(HEADLINE, title, card.x + pad, card.y + pad, theme.pal.label);
	text_wrapped(CAPTION, message, card.x + pad, card.y + pad + 22, w - 2 * pad, theme.pal.label);
	return rect(card.x + pad, card.y + h - pad - buttons * (CONTROL_H + 4) + 4, w - 2 * pad, CONTROL_H);
}

// True when the mouse was pressed outside a centred w x h panel.
fn bool clicked_outside(float w, float h)
{
	float sw = screen_w();
	float sh = screen_h();
	Rect card = rect(math::round((sw - w) / 2), math::round((sh - h) / 2), w, h);
	return ctx.pressed && !rl::check_collision_point_rec(ctx.mouse, card);
}
