// inputs.c3: the Inputs page: the mapping tables, one pop-up per key, the
// game-specific layout and binding sections, and the mode dial guide.
//
// Order on the page: subtitle with a "?" button, table tabs, the chosen
// game's layout section, the keys by group, the game's "Binding in" cheat
// sheet, Options, then the Mode Dial guide.
module croaqd;
import std::math;
import raylib6::rl;
import croaqd::ui, croaqd::model, croaqd::text;

// Owner id for the remap menu, so its choice isn't mistaken for another
// menu's. Other menus use the address of the setting they change, which is
// never 1.
const uptr REMAP_MENU = 1;

// Names of model::OUTPUTS, in order, for the remap menu (filled in by main).
String[model::OUTPUTS.len] output_names;

// Output menu groups: face buttons, shoulders and triggers, D-pad,
// system buttons, the stick, then None. A separator follows each index.
const int[] OUTPUT_MENU_GROUPS = { 3, 7, 11, 15, 16 };

// Mapping table 0 (Default) is the guitar's own and can't be changed.
fn bool table_editable() => app.table > 0 && (!live() || can_write());

fn void page_inputs()
{
	inputs_subtitle();
	ui::tabs(model::TABLE_NAMES, &app.table);
	bool editable = table_editable();
	@pool() { ui::note(join_notes(table_note(), write_status())); };

	// The chosen game's ready-made layout, above the keys.
	if (gitadora_mode())
	{
		gitadora_layout_section(editable);
	}
	else if (app.game == model::GAME_FESTIVAL)
	{
		festival_section();
	}
	else if (model::game_has_layout(app.game))
	{
		game_layout_section(editable);
	}

	bool g = gitadora_mode();
	input_section(g ? "Neck Buttons" : "Fret Buttons", &model::FRET_KEYS, editable, true);
	input_section(g ? "Picking" : "Strum Bar", &model::STRUM_KEYS, editable, false);
	input_section("D-pad", &model::DPAD_KEYS, editable, false);
	input_section(g ? "Solo Neck Buttons" : "Solo Frets", &model::SOLO_KEYS, editable, true);
	input_section("Other", &model::OTHER_KEYS, editable, false);

	// What the game will see, below the keys.
	if (g)
	{
		gitadora_binding_section();
	}
	else if (model::game_has_layout(app.game))
	{
		game_binding_section();
	}

	ui::section_begin("Options", 3);
	ui::toggle_row("D-pad", &app.settings.dpad_enabled);
	ui::toggle_row("8-Button Navigation Hub", &app.settings.nav_hub_enabled);
	ui::disable_rows(!editable);
	if (ui::button_row("This Mapping Table", { "Reset Table" }, 0) == 0) model::reset_table(&app.settings, app.table);
	ui::section_end();

	mode_dial_section();
}

// The subtitle, with a "?" button beside it that jumps to the Mode Dial
// section at the bottom of the page.
fn void inputs_subtitle()
{
	const float B = 24;
	float y = ui::layout_y();
	float h = ui::text_wrapped(BODY, text::INPUTS_SUBTITLE,
		ui::ctx.x + ui::ROW_INSET, y, ui::ctx.w - 2 * ui::ROW_INSET - B - 10, ui::theme.pal.secondary_label);
	Rect help = ui::rect(ui::ctx.x + ui::ctx.w - ui::ROW_INSET - B, y - 3, B, B);
	if (ui::button(help, "?", ui::ButtonRole.PRIMARY)) app.scroll = app.mode_dial_y - ui::TITLE_BAR_H - 8;
	if (ui::hit(help)) rl::set_mouse_cursor(POINTING_HAND);
	ui::space(h + 16);
}

// The note under the table tabs: the most pressing of these applies.
fn String table_note()
{
	if (live() && !app.status.table_read[app.table]) return text::TABLE_READING;
	if (live() && !can_write()) return text::TABLE_BACKING_UP;
	if (app.table == 0) return text::TABLE_READ_ONLY;
	if (live() && !app.writes_allowed) return text::TABLE_NOT_SENT;
	if (live()) return text::TABLE_SENT;
	return text::TABLE_OFFLINE;
}

// One form box of remappable keys, each with a pop-up button.
fn void input_section(String header, int[] keys, bool editable, bool fret_dots)
{
	ui::section_begin(header, (int)keys.len);
	ui::disable_rows(!editable);
	foreach (i, k : keys)
	{
		RLColor dot = { 0, 0, 0, 0 };
		if (fret_dots) dot = fret_color((int)i);
		char code = app.settings.mapping[app.table][k];
		@pool()
		{
			String output = model::output_name(code);
			bool open = ui::picker_row(key_name(k), dot, output, 120);
			if (app.remap_on_start == k && editable) open = true;   // --remap
			if (open)
			{
				app.remap_on_start = -1;
				app.remap_pkey = k;
				ui::menu_open(REMAP_MENU, ui::ctx.last_control, &output_names, output_index(code), null, OUTPUT_MENU_GROUPS);
			}
		};
	}
	ui::section_end();
}

// The remap menu closed on output `chosen` (an index into model::OUTPUTS).
fn void apply_remap(int chosen)
{
	if (app.remap_pkey < 0 || app.table <= 0 || chosen >= model::OUTPUTS.len) return;
	app.settings.mapping[app.table][app.remap_pkey] = model::OUTPUTS[chosen].code;
}

// Index of an output code in model::OUTPUTS, for the menu's checkmark.
fn int output_index(char code)
{
	foreach (i, o : model::OUTPUTS)
	{
		if (o.code == code) return (int)i;
	}
	return -1;
}

// ---------------------------------------------------------------------------
// Game sections (see Game Labels on the Appearance page)
// ---------------------------------------------------------------------------

// GITADORA: a button that puts the ready-made layout in this table.
fn void gitadora_layout_section(bool editable)
{
	int t = app.table;
	ui::section_begin("GITADORA", 1);
	ui::disable_rows(!editable || model::is_gitadora(&app.settings, t));
	if (ui::button_row("GITADORA Layout", { "Apply to This Table" }) == 0)
	{
		model::apply_gitadora(&app.settings, t);
	}
	@pool()
	{
		String footer = text::GITADORA_LAYOUT_NOTE;
		if (model::is_gitadora(&app.settings, t)) footer = text::GITADORA_LAYOUT_APPLIED;
		if (t == 0) footer = string::tformat(text::GITADORA_PICK_TABLE_FMT, model::TABLE_NAMES[model::GITADORA_TABLE]);
		ui::section_end(footer);
	};
}

// The guitar-layout games (Clone Hero, YARG, Guitar Hero, Rock Band, Stage
// Tour): a button that puts the Xbox 360 guitar layout in this table.
fn void game_layout_section(bool editable)
{
	int t = app.table;
	String game = model::GAME_NAMES[model::clamp_game(app.game)];
	@pool()
	{
		ui::section_begin(game, 1);
		ui::disable_rows(!editable || model::is_game_layout(&app.settings, app.game, t));
		if (ui::button_row(string::tformat("%s Layout", game), { "Apply to This Table" }) == 0)
		{
			model::apply_game(&app.settings, app.game, t);
		}
		String footer = string::tformat(text::GUITAR_LAYOUT_NOTE_FMT, tilt_name());
		if (model::is_game_layout(&app.settings, app.game, t)) footer = string::tformat(text::GUITAR_LAYOUT_APPLIED_FMT, game);
		if (t == 0) footer = string::tformat(text::GUITAR_PICK_TABLE_FMT, model::TABLE_NAMES[model::game_table(app.game)]);
		ui::section_end(footer);
	};
}

// Fortnite Festival: the guitar's stock dials already match the game, so
// there's nothing to apply; say which dial to use.
fn void festival_section()
{
	ui::section_begin("Fortnite Festival", (int)model::FESTIVAL_DIALS.len);
	foreach (d : model::FESTIVAL_DIALS) ui::value_row(d.label, d.dial);
	ui::section_end(text::FESTIVAL_NOTE);
}

// "Binding in Konaste / spice2x": what each line of the game's
// button-assignment screen will see.
fn void gitadora_binding_section()
{
	String game = model::GITADORA_GAMES[math::clamp(app.gitadora_game, 0, (int)model::GITADORA_GAMES.len - 1)];
	String tips = app.gitadora_game == 0 ? text::KONASTE_TIPS : text::SPICE2X_TIPS;
	@pool()
	{
		binding_section(string::tformat("Binding in %s", game), model::GITADORA_FUNCTIONS, false, tips);
	};
}

// "Binding in <game>" for the guitar-layout games.
fn void game_binding_section()
{
	@pool()
	{
		binding_section(string::tformat("Binding in %s", model::GAME_NAMES[model::clamp_game(app.game)]),
			model::GUITAR_FUNCTIONS, true, model::game_tips(app.game));
	};
}

<*
 A cheat sheet of game functions and the output each sends in this table,
 with a warning first if two functions share an output. Call inside @pool.
 @param power_shared : "Tilt and the CTRL button are one function (the power-up), so they may share an output"
*>
fn void binding_section(String header, GameFunction[] functions, bool power_shared, String tips)
{
	int t = app.table;
	ui::section_begin(header, (int)functions.len);
	foreach (f : functions)
	{
		String name = f.name;
		if (power_shared && f.pkey == model::PKEY_TILT_UP) name = tilt_name();
		ui::value_row(name, model::output_name(app.settings.mapping[t][f.pkey]));
	}
	int a;
	int b;
	if (model::find_clash(&app.settings, t, functions, power_shared, &a, &b))
	{
		tips = string::tformat(text::CLASH_FMT, functions[a].name, functions[b].name,
			model::output_name(app.settings.mapping[t][functions[a].pkey]), tips);
	}
	ui::section_end(string::tformat(text::BINDING_NOTE_FMT, tips));
}

// ---------------------------------------------------------------------------
// Mode dial guide
// ---------------------------------------------------------------------------

// What each mode dial position does. Positions 2-4 and 9 are CRKD's own and
// can't be changed here; their contents were read from the guitar.
fn void mode_dial_section()
{
	app.mode_dial_y = ui::layout_y() + app.scroll_shown;   // For the ? button at the top of the page
	ui::section_begin("Mode Dial", (int)text::MODE_DIAL_ROWS.len);
	foreach (row : text::MODE_DIAL_ROWS) ui::value_row(row[0], row[1]);
	ui::section_end(text::MODE_DIAL_NOTE);
}
