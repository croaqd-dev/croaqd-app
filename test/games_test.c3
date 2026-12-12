// Tests for the Game setting: the Xbox 360 guitar layout, names per game,
// Fortnite Festival's no-write path, the remembered choice (and the
// migration from the old GITADORA switch), and every page in every game.
// Run with: c3c test
module croaqd::games_test;
import croaqd, croaqd::app_test, croaqd::model, croaqd::protocol, croaqd::testing, croaqd::ui, raylib6::rl;
import std::io;

fn void the_lists_line_up() @test
{
	assert(model::GAME_NAMES.len == model::GAME_IDS.len);
	assert(model::GAME_NAMES.len == model::GAME_TILT_NAMES.len);
	assert(model::GAME_NAMES[model::GAME_GITADORA] == "GITADORA");
	assert(model::GAME_NAMES[model::GAME_FESTIVAL] == "Fortnite Festival");
	assert(model::TABLE_IDS[model::GUITAR_TABLE] == 5, "Dial position 5");
	assert(model::game_table(model::GAME_GITADORA) != model::GUITAR_TABLE, "GITADORA and the others can share the guitar");
}

fn void the_guitar_layout_follows_the_xbox_360_guitar() @test
{
	char[model::PKEY_COUNT] m = model::GUITAR_MAPPING;
	assert(m[0] == 0x10 && m[1] == 0x0F && m[2] == 0x11 && m[3] == 0x12 && m[4] == 0x13, "Frets A B Y X LB");
	assert(m[7] == 0x0B && m[8] == 0x0D, "Strum on D-pad up / down");
	assert(m[9] == 0x09, "Whammy on LT");
	assert(m[10] == 0x15 && m[11] == 0x15 && m[6] == 0x15, "Tilt and CTRL on View");
	for (int k = 0; k < 5; k++) assert(m[12 + k] == m[k], "Solo frets copy the frets");
	foreach (code : m) assert(model::output_name(code)[0] != '0', "Every code is a named output");
}

fn void the_layout_fixes_the_stock_tables_shared_start() @test
{
	GuitarSettings s = model::defaults();
	int a;
	int b;
	assert(!model::guitar_clash(&s, 0, &a, &b), "Tilt and CTRL sharing an output is intended");
	s.mapping[0][1] = s.mapping[0][0];
	assert(model::guitar_clash(&s, 0, &a, &b) && a == 0 && b == 1, "Two frets on one output");
	model::apply_game(&s, model::GAME_CLONE_HERO, 1);
	assert(!model::guitar_clash(&s, 1, &a, &b));
	assert(model::is_game_layout(&s, model::GAME_YARG, 1), "The guitar-layout games share one layout");
	assert(!model::is_game_layout(&s, model::GAME_GITADORA, 1));
	foreach (k : s.mapping2[1]) assert(k == model::CODE_NONE);
	assert(s.mapping[2] == model::DEFAULT_MAPPING, "Only the table it was applied to");
}

fn void gitadora_keeps_its_own_layout() @test
{
	GuitarSettings s = model::defaults();
	model::apply_game(&s, model::GAME_GITADORA, 2);
	assert(model::is_gitadora(&s, 2));
	assert(model::is_game_layout(&s, model::GAME_GITADORA, 2));
}

fn void festival_and_none_have_nothing_to_apply() @test
{
	GuitarSettings s = model::defaults();
	GuitarSettings before = s;
	model::apply_game(&s, model::GAME_FESTIVAL, 1);
	model::apply_game(&s, model::GAME_NONE, 1);
	model::apply_game(&s, 99, 1);
	assert(s.mapping == before.mapping && s.mapping2 == before.mapping2);
	assert(!model::game_has_layout(model::GAME_FESTIVAL) && !model::game_has_layout(model::GAME_NONE));
	assert(!model::game_has_layout(-1) && !model::game_has_layout(99));
	assert(model::FESTIVAL_DIALS.len == 3);
}

fn void key_names_follow_the_game() @test
{
	assert(model::game_key_name(model::GAME_NONE, 10) == "Tilt Up");
	assert(model::game_key_name(model::GAME_CLONE_HERO, 10) == "Star Power · Tilt Up");
	assert(model::game_key_name(model::GAME_ROCK_BAND, 11) == "Overdrive · Tilt Down");
	assert(model::game_key_name(model::GAME_STAGE_TOUR, 10) == "Stage Presence · Tilt Up");
	assert(model::game_key_name(model::GAME_GITADORA, 0) == model::GITADORA_KEY_NAMES[0]);
	assert(model::game_key_name(model::GAME_YARG, 0) == "Green Fret");
	assert(model::game_key_name(42, 0) == "Green Fret", "Out of range acts as None");
	for (int g = 0; g < model::GAME_NAMES.len; g++)
	{
		if (model::game_has_layout(g) && g != model::GAME_GITADORA) assert(model::game_tips(g).len > 0);
	}
}

fn void applying_a_layout_is_only_a_local_change() @test
{
	app_test::fresh_live();
	defer app_test::fresh();
	model::apply_game(&croaqd::app.settings, model::GAME_CLONE_HERO, 1);
	assert(croaqd::unsent_changes() > 0);
	croaqd::sync_to_guitar();
	assert(croaqd::app.session.count == 0, "Send Changes is off: nothing is written");
	croaqd::app.writes_allowed = true;
	croaqd::sync_to_guitar();
	foreach (i : croaqd::app.session.queue[:croaqd::app.session.count])
	{
		assert(protocol::is_allowed(i.bytes[:i.len]));
		assert(i.bytes[0] == 0x51 && i.bytes[1] == 0x30 && i.bytes[6] == 5, "Only mapping writes to table 5");
	}
}

fn void the_game_is_remembered() @test
{
	app_test::fresh();
	defer app_test::fresh();
	croaqd::app.game = model::GAME_YARG;
	croaqd::save_prefs();
	assert(croaqd::app.prefs_game == model::GAME_YARG);
	croaqd::app.game = model::GAME_NONE;
	croaqd::load_prefs();
	assert(croaqd::app.game == model::GAME_YARG);
	assert(croaqd::app.prefs_game == model::GAME_YARG, "Loading doesn't count as a change to save");
}

fn void the_old_gitadora_switch_still_loads() @test
{
	app_test::fresh();
	defer app_test::fresh();
	@pool()
	{
		(void)path::mkdir(app_test::HOME +++ "/.config/croaqd", true);
		file::save(app_test::HOME +++ "/.config/croaqd/prefs", "appearance = Dark\ngitadora = on\ngitadora_game = spice2x\n")!!;
	};
	croaqd::load_prefs();
	assert(croaqd::app.game == model::GAME_GITADORA && croaqd::app.gitadora_game == 1);
	croaqd::save_prefs();
	croaqd::app.game = model::GAME_NONE;
	croaqd::load_prefs();
	assert(croaqd::app.game == model::GAME_GITADORA, "Saved back in the new form");
}

fn void unknown_games_are_ignored() @test
{
	app_test::fresh();
	defer app_test::fresh();
	@pool()
	{
		(void)path::mkdir(app_test::HOME +++ "/.config/croaqd", true);
		file::save(app_test::HOME +++ "/.config/croaqd/prefs", "game = pong\ngitadora = off\n")!!;
	};
	croaqd::load_prefs();
	assert(croaqd::app.game == model::GAME_NONE);
}

fn void every_page_draws_in_every_game() @test
{
	if (!testing::window()) return;
	defer app_test::fresh();
	for (int g = 0; g < model::GAME_NAMES.len; g++)
	{
		for (int state = 0; state < 2; state++)
		{
			for (int p = 0; p < croaqd::PAGES.len; p++)
			{
				app_test::fresh();
				if (state == 0) croaqd::app.demo = true;
				if (state == 1) app_test::fresh_live();
				croaqd::app.game = croaqd::app.prefs_game = g;
				croaqd::app.page = p;
				croaqd::app.table = 1;
				ui::ctx = { .focus = -1, .clip_bottom = testing::WINDOW_H, .mouse = { -100, -100 } };
				for (int f = 0; f < 2; f++)
				{
					rl::begin_drawing();
					croaqd::draw_sidebar(testing::WINDOW_H);
					croaqd::draw_content(testing::WINDOW_W, testing::WINDOW_H);
					rl::end_drawing();
					ui::ctx.focus_count = 0;
				}
				assert(croaqd::app.content_h > 50);
			}
		}
	}
}

fn void the_apply_button_fills_the_table_on_screen() @test
{
	if (!testing::window()) return;
	defer app_test::fresh();
	app_test::fresh();
	croaqd::app.game = croaqd::app.prefs_game = model::GAME_ROCK_BAND;
	croaqd::app.page = 1;
	croaqd::app.table = 2;
	// Controls in drawing order: 8 sidebar items, the ? button, the table tabs, then Apply.
	ui::ctx = { .focus = 10, .clip_bottom = testing::WINDOW_H, .mouse = { -100, -100 }, .key_activate = true };
	rl::begin_drawing();
	croaqd::draw_sidebar(testing::WINDOW_H);
	croaqd::draw_content(testing::WINDOW_W, testing::WINDOW_H);
	rl::end_drawing();
	assert(model::is_game_layout(&croaqd::app.settings, model::GAME_ROCK_BAND, 2));
	assert(croaqd::app.settings.mapping[1] == model::DEFAULT_MAPPING);
}

fn void choosing_a_game_on_screen_is_saved() @test
{
	if (!testing::window()) return;
	defer app_test::fresh();
	app_test::fresh();
	croaqd::app.page = (int)croaqd::PAGES.len - 1;
	croaqd::app.game = model::GAME_FESTIVAL;   // As if the pop-up menu had just closed on it
	ui::ctx = { .focus = -1, .clip_bottom = testing::WINDOW_H, .mouse = { -100, -100 } };
	rl::begin_drawing();
	croaqd::draw_sidebar(testing::WINDOW_H);
	croaqd::draw_content(testing::WINDOW_W, testing::WINDOW_H);
	rl::end_drawing();
	assert(croaqd::app.prefs_game == model::GAME_FESTIVAL);
	croaqd::app.game = model::GAME_NONE;
	croaqd::load_prefs();
	assert(croaqd::app.game == model::GAME_FESTIVAL);
}
