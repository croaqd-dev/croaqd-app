// Tests for GITADORA Mode: the ready-made layout, clash detection, names
// and colours, the wailing indicator, and the remembered preference.
// Run with: c3c test
module croaqd::gitadora_test;
import croaqd, croaqd::app_test, croaqd::model, croaqd::protocol, croaqd::testing, croaqd::ui, raylib6::rl;
import std::io;

fn void the_layout_matches_the_preset_file() @test
{
	// tools/presets/gitadora_guitarfreaks.json, by pkey.
	char[model::PKEY_COUNT] want = {
		0x10, 0x0F, 0x12, 0x11, 0x13, 0x23, 0x16, 0x0B, 0x0D, 0x09, 0x14,
		0x0A, 0x10, 0x0F, 0x12, 0x11, 0x13, 0x23, 0x0B, 0x0D, 0x0E, 0x0C,
	};
	assert(model::GITADORA_MAPPING == want);
	assert(model::TABLE_IDS[model::GITADORA_TABLE] == 6, "Dial position 6");
}

fn void every_game_function_has_its_own_output() @test
{
	GuitarSettings s = model::defaults();
	model::apply_gitadora(&s, 1);
	int a;
	int b;
	assert(!model::gitadora_clash(&s, 1, &a, &b));
	assert(model::is_gitadora(&s, 1));
	foreach (k : s.mapping2[1]) assert(k == model::CODE_NONE);
	assert(!model::is_gitadora(&s, 2), "Only the table it was applied to");
}

fn void the_stock_table_clashes_on_wailing() @test
{
	GuitarSettings s = model::defaults();
	int a;
	int b;
	assert(model::gitadora_clash(&s, 0, &a, &b));
	assert(model::GITADORA_FUNCTIONS[a].name == "Wailing Up" && model::GITADORA_FUNCTIONS[b].name == "Wailing Down",
		"Tilt + and Tilt - both send D-pad left");
}

fn void unused_outputs_never_count_as_a_clash() @test
{
	GuitarSettings s = model::defaults();
	model::apply_gitadora(&s, 1);
	s.mapping[1][10] = model::CODE_NONE;
	s.mapping[1][11] = model::CODE_NONE;
	int a;
	int b;
	assert(!model::gitadora_clash(&s, 1, &a, &b));
}

fn void frets_are_matched_by_position() @test
{
	assert(model::GITADORA_KEY_NAMES[0].starts_with("Neck R") && model::GITADORA_KEY_NAMES[0].contains("Green"));
	assert(model::GITADORA_KEY_NAMES[4].starts_with("Neck P") && model::GITADORA_KEY_NAMES[4].contains("Orange"));
	assert(model::GITADORA_KEY_NAMES[10].starts_with("Wailing Up"));
	foreach (f : model::GITADORA_FUNCTIONS) assert(f.pkey >= 0 && f.pkey < model::PKEY_COUNT);
}

fn void applying_the_layout_is_only_a_local_change() @test
{
	app_test::fresh_live();
	defer app_test::fresh();
	model::apply_gitadora(&croaqd::app.settings, 2);
	assert(croaqd::unsent_changes() > 0);
	croaqd::sync_to_guitar();
	assert(croaqd::app.session.count == 0, "Send Changes is off: nothing is written");
	int changed = croaqd::unsent_changes();
	croaqd::app.writes_allowed = true;
	croaqd::sync_to_guitar();
	assert(croaqd::app.session.writes_queued == changed, "One write per key that differs");
	assert(croaqd::unsent_changes() == 0);
	foreach (i : croaqd::app.session.queue[:croaqd::app.session.count])
	{
		assert(protocol::is_allowed(i.bytes[:i.len]));
		assert(i.bytes[0] == 0x51 && i.bytes[1] == 0x30 && i.bytes[6] == 6, "Only mapping writes to table 6");
	}
}

fn void names_and_colours_follow_the_mode() @test
{
	app_test::fresh();
	defer app_test::fresh();
	assert(croaqd::key_name(0) == "Green Fret");
	RLColor c = croaqd::fret_color(0);
	assert(c[0] == 52 && c[1] == 199, "Green");
	croaqd::app.game = model::GAME_GITADORA;
	assert(croaqd::key_name(0) == "Neck R · Green Fret");
	c = croaqd::fret_color(0);
	assert(c[0] == 233 && c[1] == 64, "GITADORA red");
	c = croaqd::fret_color(4);
	assert(c[0] == 232 && c[2] == 214, "GITADORA purple");
}

fn void the_wail_indicator_uses_the_trigger_angles() @test
{
	assert(croaqd::wail_state(60, 57, 57) == "Wailing Up");
	assert(croaqd::wail_state(57, 57, 57) == "Wailing Up", "At the limit counts");
	assert(croaqd::wail_state(56.9f, 57, 57) == "");
	assert(croaqd::wail_state(-40, 57, 30) == "Wailing Down");
	assert(croaqd::wail_state(0, 57, 57) == "");
}

fn void the_mode_is_remembered() @test
{
	app_test::fresh();
	defer app_test::fresh();
	croaqd::app.game = model::GAME_GITADORA;
	croaqd::app.gitadora_game = 1;
	croaqd::app.appearance = 2;
	croaqd::save_prefs();
	croaqd::app.game = model::GAME_NONE;
	croaqd::app.gitadora_game = 0;
	croaqd::app.appearance = 0;
	croaqd::load_prefs();
	assert(croaqd::gitadora_mode() && croaqd::app.gitadora_game == 1 && croaqd::app.appearance == 2);
}

fn void bad_prefs_are_ignored() @test
{
	app_test::fresh();
	defer app_test::fresh();
	@pool()
	{
		(void)path::mkdir(app_test::HOME +++ "/.config/croaqd", true);
		file::save(app_test::HOME +++ "/.config/croaqd/prefs", "appearance = Sepia\ngitadora_game = 9\nnonsense\n = \ngitadora=on")!!;
	};
	croaqd::load_prefs();
	assert(croaqd::app.appearance == 0 && croaqd::app.gitadora_game == 0);
	assert(croaqd::gitadora_mode(), "Spacing around = doesn't matter");
}

fn void gitadora_pages_draw() @test
{
	if (!testing::window()) return;
	defer app_test::fresh();
	for (int state = 0; state < 2; state++)
	{
		for (int p = 0; p < croaqd::PAGES.len; p++)
		{
			app_test::fresh();
			if (state == 0) croaqd::app.demo = true;
			if (state == 1) app_test::fresh_live();
			croaqd::app.game = model::GAME_GITADORA;
			croaqd::app.page = p;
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

fn void the_apply_button_fills_the_table_on_screen() @test
{
	if (!testing::window()) return;
	defer app_test::fresh();
	app_test::fresh();
	croaqd::app.game = model::GAME_GITADORA;
	croaqd::app.page = 1;
	croaqd::app.table = 3;
	// Controls in drawing order: 8 sidebar items, the ? button, the table tabs, then Apply.
	ui::ctx = { .focus = 10, .clip_bottom = testing::WINDOW_H, .mouse = { -100, -100 }, .key_activate = true };
	rl::begin_drawing();
	croaqd::draw_sidebar(testing::WINDOW_H);
	croaqd::draw_content(testing::WINDOW_W, testing::WINDOW_H);
	rl::end_drawing();
	assert(model::is_gitadora(&croaqd::app.settings, 3));
	assert(!model::is_gitadora(&croaqd::app.settings, 1));
}

fn void the_default_table_cannot_take_the_layout() @test
{
	if (!testing::window()) return;
	defer app_test::fresh();
	app_test::fresh();
	croaqd::app.game = model::GAME_GITADORA;
	croaqd::app.page = 1;
	croaqd::app.table = 0;
	ui::ctx = { .focus = 10, .clip_bottom = testing::WINDOW_H, .mouse = { -100, -100 }, .key_activate = true };
	rl::begin_drawing();
	croaqd::draw_sidebar(testing::WINDOW_H);
	croaqd::draw_content(testing::WINDOW_W, testing::WINDOW_H);
	rl::end_drawing();
	assert(!model::is_gitadora(&croaqd::app.settings, 0));
	assert(croaqd::app.settings.mapping[0] == model::DEFAULT_MAPPING);
}
