// prefs.c3: croaqd's own preferences and the remembered guitar address,
// kept as small text files in the settings folder (see config_dir()):
//
//   prefs     "key = value" lines: appearance, high_contrast, reduce_motion,
//             size, game, gitadora_game. Unknown keys and values are ignored.
//   address   the guitar's Bluetooth address, set with --address
module croaqd;
import std::io, std::math;
import croaqd::ui, croaqd::model;

const String[] APPEARANCES = { "Automatic", "Dark", "Light" };
const int APPEARANCE_AUTOMATIC = 0;   // Follow the desktop
const int APPEARANCE_DARK = 1;
const int APPEARANCE_LIGHT = 2;

// Apply the App Theme setting.
fn void apply_appearance()
{
	switch (app.appearance)
	{
		case APPEARANCE_DARK: ui::set_appearance(DARK);
		case APPEARANCE_LIGHT: ui::set_appearance(LIGHT);
		default: ui::set_appearance(system_appearance());
	}
}

fn void load_prefs()
{
	@pool()
	{
		String? dir = config_dir();
		if (catch dir) return;
		char[]? data = file::load_temp(string::tformat("%s/prefs", dir));
		if (catch data) return;
		foreach (raw : ((String)data).tsplit("\n"))
		{
			String[] kv = raw.tsplit("=", 2);
			if (kv.len != 2) continue;
			String key = kv[0].trim();
			String val = kv[1].trim();
			switch (key)
			{
				case "appearance":
					foreach (i, a : APPEARANCES) if (a == val) app.appearance = (int)i;
				case "high_contrast":
					ui::high_contrast = val == "on";
				case "reduce_motion":
					ui::reduce_motion = val == "on";
				case "size":
					foreach (i, z : SIZES) if (z == val) app.size = (int)i;
				case "game":
					foreach (i, g : model::GAME_IDS) if (g == val) app.game = (int)i;
				case "gitadora":
					// Older prefs: GITADORA Mode was an on/off switch.
					if (val == "on") app.game = model::GAME_GITADORA;
				case "gitadora_game":
					foreach (i, g : model::GITADORA_GAMES) if (g == val) app.gitadora_game = (int)i;
			}
		}
		app.prefs_game = app.file_game = app.game;
		app.prefs_size = app.size;
		app.file_appearance = app.appearance;
	};
}

// Save every preference. A setting changed only by a command-line flag
// (--dark, --light, --game) keeps the value already in the file.
fn void save_prefs()
{
	app.prefs_game = app.game;
	app.prefs_size = app.size;
	if (!app.appearance_from_args) app.file_appearance = app.appearance;
	if (!app.game_from_args) app.file_game = app.game;
	@pool()
	{
		String? dir = config_dir();
		if (catch dir) return;
		(void)path::mkdir(dir, true);
		String text = string::tformat("appearance = %s\nhigh_contrast = %s\nreduce_motion = %s\nsize = %s\ngame = %s\ngitadora_game = %s\n",
			APPEARANCES[math::clamp(app.file_appearance, 0, (int)APPEARANCES.len - 1)],
			ui::high_contrast ? "on" : "off", ui::reduce_motion ? "on" : "off",
			SIZES[math::clamp(app.size, 0, (int)SIZES.len - 1)],
			model::GAME_IDS[model::clamp_game(app.file_game)],
			model::GITADORA_GAMES[math::clamp(app.gitadora_game, 0, (int)model::GITADORA_GAMES.len - 1)]);
		(void)file::save(string::tformat("%s/prefs", dir), text);
	};
}

// Set the guitar's address (as typed; Link checks it when connecting).
fn void set_address(String text)
{
	String t = text.trim();
	int n = math::min((int)t.len, (int)app.address_buf.len);
	app.address_buf[:n] = t[:n];
	app.address = (String)app.address_buf[:n];
}

fn void load_address()
{
	@pool()
	{
		String? dir = config_dir();
		if (catch dir) return;
		char[]? data = file::load_temp(string::tformat("%s/address", dir));
		if (try data) set_address((String)data);
	};
}

fn void save_address()
{
	@pool()
	{
		String? dir = config_dir();
		if (catch dir) return;
		(void)path::mkdir(dir, true);
		(void)file::save(string::tformat("%s/address", dir), app.address);
	};
}
