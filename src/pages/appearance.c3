// appearance.c3: the Appearance page: theme, accessibility, UI scale, and
// the Game Labels setting with its preview. Every change here is saved to
// the prefs file straight away.
module croaqd;
import std::math;
import raylib6::rl;
import croaqd::ui, croaqd::model, croaqd::text;

fn void page_appearance()
{
	ui::section_begin("", 4);
	if (ui::radio_row("App Theme", APPEARANCES, &app.appearance))
	{
		app.appearance_from_args = false;   // Chosen here, so it's saved
		apply_appearance();
		save_prefs();
	}
	if (ui::toggle_row("High Contrast", &ui::high_contrast))
	{
		apply_appearance();
		save_prefs();
	}
	if (ui::toggle_row("Reduce Motion", &ui::reduce_motion)) save_prefs();
	// Pop-up menus set their value when they close, after this page is drawn,
	// so a new size or game shows up as a difference on the next frame.
	ui::popup_row("UI Scale", SIZES, &app.size);
	if (app.size != app.prefs_size) save_prefs();
	ui::section_end(text::APPEARANCE_NOTE);

	ui::section_begin("Game Labels", gitadora_mode() ? 2 : 1);
	ui::popup_row("Label Things For", model::GAME_NAMES, &app.game);
	if (gitadora_mode() && ui::radio_row("Version", model::GITADORA_GAMES, &app.gitadora_game)) save_prefs();
	if (app.game != app.prefs_game)
	{
		app.game_from_args = false;   // Chosen here, so it's saved
		save_prefs();
	}
	@pool() { ui::section_end(string::tformat(text::GAME_LABELS_NOTE_FMT, game_labels_note())); };
	game_preview();
}

// A few rows as the Inputs and Tilt pages will show them with the chosen
// game labels, so the effect of the setting is visible right here.
fn void game_preview()
{
	const int[4] PREVIEW_KEYS = { 0, 4, model::PKEY_STRUM_UP, model::PKEY_TILT_UP };
	ui::section_begin("Preview", PREVIEW_KEYS.len);
	foreach (pkey : PREVIEW_KEYS)
	{
		Rect r = ui::row_begin(ui::ROW_H, false);
		float x = r.x + ui::ROW_INSET;
		if (pkey < 5)   // A fret: show its colour, as the Inputs page does
		{
			rl::draw_circle_v({ x + 5, r.y + r.height / 2 }, 5, fret_color(pkey));
			x += 18;
		}
		@pool() { ui::text_mid(BODY, key_name(pkey), x, r.y + r.height / 2, ui::theme.pal.label); };
		ui::row_end(r);
	}
	ui::section_end(text::PREVIEW_NOTE);
}

// The second half of the Game Labels footer, for the chosen game.
fn String game_labels_note()
{
	switch (model::clamp_game(app.game))
	{
		case model::GAME_NONE: return text::GAME_LABELS_NONE;
		case model::GAME_FESTIVAL: return text::GAME_LABELS_FESTIVAL;
		case model::GAME_GITADORA: return text::GAME_LABELS_GITADORA;
		default: return text::GAME_LABELS_GUITAR;
	}
}
