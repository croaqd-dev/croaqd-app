// games.c3: the Game Labels setting. Each rhythm game croaqd knows gets its
// own names (what tilt is called, how frets read), a ready-made layout where
// one helps, and tips for binding the guitar in that game. Choosing a game
// only changes what croaqd shows; nothing is sent to the guitar.
//
// What the stock tables already do (read from a guitar on firmware 3.3.0):
//   Dial 1 (Default): frets A B Y X LB, strum on D-pad up/down, whammy LT,
//     and the CTRL button, Tilt Up and Tilt Down all send D-pad Left.
//   Dials 2-4: Fortnite Festival's gamepad layouts (Pro, Easy/Medium/Hard,
//     Expert): strum LB/RB, whammy LT, tilt and CTRL on RT for Overdrive.
//   Dial 9 (KEYJAM) doesn't use the mapping tables.
//
// Clone Hero, YARG, Guitar Hero, Rock Band and Stage Tour all read the Xbox
// 360 guitar convention: frets A B Y X LB, strum on the D-pad, and Back
// (View) for star power. Dial 1 sends star power as D-pad Left, so these
// games get the "guitar layout" below for a custom dial, with star power on
// View. GITADORA has its own layout (gitadora.c3). Festival needs none.
module croaqd::model;

const int GAME_NONE        = 0;
const int GAME_CLONE_HERO  = 1;
const int GAME_YARG        = 2;
const int GAME_GUITAR_HERO = 3;
const int GAME_ROCK_BAND   = 4;
const int GAME_FESTIVAL    = 5;
const int GAME_STAGE_TOUR  = 6;
const int GAME_GITADORA    = 7;

const String[] GAME_NAMES = {
	"None", "Clone Hero", "YARG", "Guitar Hero", "Rock Band", "Fortnite Festival", "Stage Tour", "GITADORA",
};

// How each game is written in the prefs file and on the command line (--game).
const String[] GAME_IDS = {
	"none", "clone-hero", "yarg", "guitar-hero", "rock-band", "festival", "stage-tour", "gitadora",
};

// What each game calls the power-up that tilt triggers.
const String[] GAME_TILT_NAMES = {
	"Star Power", "Star Power", "Star Power", "Star Power", "Overdrive", "Overdrive", "Stage Presence", "Wailing",
};

// Suggested custom dial for a game's layout (index into TABLE_IDS): Mode 5,
// with GITADORA on Mode 6 so both can live on the guitar at once.
const int GUITAR_TABLE = 1;

// The Xbox 360 guitar layout (func1 per pkey; func2 is None throughout).
// View (0x15) comes from the app's output table and hasn't been seen over
// USB yet (?).
const char[PKEY_COUNT] GUITAR_MAPPING = {
	0x10, 0x0F, 0x11, 0x12, 0x13,   // Frets: A B Y X LB, as on an Xbox 360 guitar
	0x23,                           // Neck whammy: unused
	0x15,                           // CTRL button -> View: star power, like tilt
	0x0B, 0x0D,                     // Strum up / down -> D-pad up / down
	0x09,                           // Whammy bar -> LT
	0x15, 0x15,                     // Tilt up / down -> View (Back): star power
	0x10, 0x0F, 0x11, 0x12, 0x13,   // Solo frets copy the main frets
	0x23,                           // Solo neck whammy: unused
	0x0B, 0x0D, 0x0E, 0x0C,         // D-pad -> D-pad
};

// Any out-of-range game (from an old or hand-edited prefs file) is None.
fn int clamp_game(int g) => g < 0 || g >= (int)GAME_NAMES.len ? GAME_NONE : g;

// Does croaqd have a layout to put in a table for this game?
fn bool game_has_layout(int g) => g != GAME_NONE && g != GAME_FESTIVAL && clamp_game(g) == g;

fn char[PKEY_COUNT] game_mapping(int g) => g == GAME_GITADORA ? GITADORA_MAPPING : GUITAR_MAPPING;

// The dial suggested for this game's layout (index into TABLE_IDS).
fn int game_table(int g) => g == GAME_GITADORA ? GITADORA_TABLE : GUITAR_TABLE;

// Put the game's layout into one mapping table (index into TABLE_IDS).
fn void apply_game(GuitarSettings* s, int g, int table)
{
	if (!game_has_layout(g)) return;
	s.mapping[table] = game_mapping(g);
	for (int k = 0; k < PKEY_COUNT; k++) s.mapping2[table][k] = CODE_NONE;
}

fn bool is_game_layout(GuitarSettings* s, int g, int table)
	=> game_has_layout(g) && s.mapping[table] == game_mapping(g);

// The name the Inputs page shows for a key while a game is chosen.
// Call inside @pool.
fn String game_key_name(int g, int pkey)
{
	g = clamp_game(g);
	if (g == GAME_GITADORA) return GITADORA_KEY_NAMES[pkey];
	if (g == GAME_NONE) return PKEY_NAMES[pkey];
	switch (pkey)
	{
		case PKEY_TILT_UP: return string::tformat("%s · Tilt Up", GAME_TILT_NAMES[g]);
		case PKEY_TILT_DOWN: return string::tformat("%s · Tilt Down", GAME_TILT_NAMES[g]);
		default: return PKEY_NAMES[pkey];
	}
}

// ---------------------------------------------------------------------------
// "Binding in" cheat sheets
// ---------------------------------------------------------------------------

// A game function and the guitar key that plays it.
struct GameFunction
{
	String name;
	int pkey;
}

// The functions to bind in the guitar-layout games, in the usual order.
const GameFunction[] GUITAR_FUNCTIONS = {
	{ "Green", 0 }, { "Red", 1 }, { "Yellow", 2 }, { "Blue", 3 }, { "Orange", 4 },
	{ "Strum Up", PKEY_STRUM_UP }, { "Strum Down", PKEY_STRUM_DOWN }, { "Whammy", PKEY_WHAMMY },
	{ "Power (Tilt)", PKEY_TILT_UP }, { "Power (CTRL)", PKEY_CTRL },
};

// In the guitar-layout games, tilt and the CTRL button both trigger the
// power-up, so sharing an output between them isn't a clash.
fn bool is_power_key(int pkey) => pkey == PKEY_CTRL || pkey == PKEY_TILT_UP || pkey == PKEY_TILT_DOWN;

<*
 Find two functions that send the same output in this table, so the game
 can't tell them apart. Unused outputs (None) never clash.
 @param power_shared : "Tilt and the CTRL button are one function, so they may share an output"
 @return "true if a clash was found; a and b are indexes into functions"
*>
fn bool find_clash(GuitarSettings* s, int table, GameFunction[] functions, bool power_shared, int* a, int* b)
{
	foreach (i, f : functions)
	{
		char code = s.mapping[table][f.pkey];
		if (code == CODE_NONE) continue;
		for (usz j = (usz)i + 1; j < functions.len; j++)
		{
			int other = functions[j].pkey;
			if (s.mapping[table][other] != code) continue;
			if (power_shared && is_power_key(f.pkey) && is_power_key(other)) continue;
			*a = (int)i;
			*b = (int)j;
			return true;
		}
	}
	return false;
}

fn bool guitar_clash(GuitarSettings* s, int table, int* a, int* b)
	=> find_clash(s, table, GUITAR_FUNCTIONS, true, a, b);

// ---------------------------------------------------------------------------
// Fortnite Festival and setup tips
// ---------------------------------------------------------------------------

// Fortnite Festival: the stock dials, by difficulty.
struct FestivalDial
{
	String label;
	String dial;
}

const FestivalDial[] FESTIVAL_DIALS = {
	{ "Pro Lead, Pro Bass", "Dial 2" },
	{ "Easy, Medium, Hard", "Dial 3" },
	{ "Expert", "Dial 4" },
};

// How to set the game up, shown under the binding list.
fn String game_tips(int g)
{
	switch (clamp_game(g))
	{
		case GAME_CLONE_HERO:
			return "In Clone Hero, open Settings > Controls, add the guitar as a 5-fret guitar and bind each line. "
				"Bind Star Power and Select to View. Whammy is the LT axis; calibrate it in the control mapper.";
		case GAME_YARG:
			return "In YARG, open the profile's Edit Bindings, add the guitar as a 5-fret guitar and press each control when asked. "
				"Bind Star Power to View and Whammy to the LT axis.";
		case GAME_GUITAR_HERO:
			return "Guitar Hero III and World Tour on PC, and the PS3 games in RPCS3, read an Xbox 360 guitar this way. "
				"Rebind any line the game doesn't pick up by itself. Star Power is View.";
		case GAME_ROCK_BAND:
			return "Rock Band on PC runs in RPCS3 (Rock Band 3) or Xenia. Map the emulated guitar to these outputs, with Overdrive on View. "
				"The upper solo frets copy the main frets.";
		case GAME_STAGE_TOUR:
			return "Stage Tour supports legacy guitars, so this follows the Xbox 360 guitar layout. "
				"Its own bindings weren't known when this was written; check them in the game's settings.";
		default:
			return "";
	}
}
