// gitadora.c3: the GITADORA labels and layout, for playing GITADORA
// GuitarFreaks (Konaste on PC, or arcade data through spice2x) with the CRKD
// guitar.
//
// GITADORA's neck buttons read R G B Y P from the headstock; the CRKD neck
// reads Green Red Yellow Blue Orange. Frets are matched by position, so the
// fingers land where the chart expects. Wailing in both games is two digital
// inputs (Wailing up / down), which the guitar's two tilt keys provide.
//
// The ready-made layout gives every GITADORA function its own output,
// because the stock table sends Tilt Up, Tilt Down and the CTRL button all as
// D-pad Left. RB and RT for wailing come from the app's output table and are
// not yet confirmed over USB (?).
module croaqd::model;

const String[] GITADORA_GAMES = { "Konaste", "spice2x" };

// Suggested dial position for the layout: Mode 6 (index into TABLE_IDS).
const int GITADORA_TABLE = 2;

// func1 for every pkey in the GITADORA layout (func2 is None throughout).
const char[PKEY_COUNT] GITADORA_MAPPING = {
	0x10, 0x0F, 0x12, 0x11, 0x13,   // Frets 1-5 -> R G B Y P: A B X Y LB
	0x23,                           // Neck whammy: unused
	0x16,                           // CTRL button -> Menu
	0x0B, 0x0D,                     // Strum up / down -> pick up / down (D-pad up / down)
	0x09,                           // Whammy bar -> LT (spare, can be a second Wailing down)
	0x14, 0x0A,                     // Tilt up / down -> Wailing up / down (RB / RT) (?)
	0x10, 0x0F, 0x12, 0x11, 0x13,   // Solo frets copy the main frets
	0x23,                           // Solo neck whammy: unused
	0x0B, 0x0D, 0x0E, 0x0C,         // D-pad -> D-pad, for the menus
};

// GITADORA names for the guitar's keys, as the Inputs page shows them.
const String[PKEY_COUNT] GITADORA_KEY_NAMES = {
	"Neck R · Green Fret", "Neck G · Red Fret", "Neck B · Yellow Fret", "Neck Y · Blue Fret", "Neck P · Orange Fret",
	"Neck Whammy", "CTRL Button (Menu, Decide)", "Picking Up · Strum Up", "Picking Down · Strum Down", "Whammy Bar",
	"Wailing Up · Tilt Up", "Wailing Down · Tilt Down",
	"Solo Neck R", "Solo Neck G", "Solo Neck B", "Solo Neck Y", "Solo Neck P",
	"Solo Neck Whammy",
	"D-pad Up", "D-pad Down", "D-pad Left", "D-pad Right",
};

// The functions bound in the game, in the order its assignment screen asks
// for them, with the guitar key that plays each.
const GameFunction[] GITADORA_FUNCTIONS = {
	{ "Neck R", 0 }, { "Neck G", 1 }, { "Neck B", 2 }, { "Neck Y", 3 }, { "Neck P", 4 },
	{ "Picking Up", PKEY_STRUM_UP }, { "Picking Down", PKEY_STRUM_DOWN },
	{ "Wailing Up", PKEY_TILT_UP }, { "Wailing Down", PKEY_TILT_DOWN },
	{ "Menu, Decide", PKEY_CTRL },
};

// Put the GITADORA layout into one mapping table (index into TABLE_IDS).
fn void apply_gitadora(GuitarSettings* s, int table)
{
	s.mapping[table] = GITADORA_MAPPING;
	for (int k = 0; k < PKEY_COUNT; k++) s.mapping2[table][k] = CODE_NONE;
}

// Does this table hold the GITADORA layout?
fn bool is_gitadora(GuitarSettings* s, int table) => s.mapping[table] == GITADORA_MAPPING;

// Two GITADORA functions on one output (see find_clash). Every function is
// separate in GITADORA, including Wailing Up and Down.
fn bool gitadora_clash(GuitarSettings* s, int table, int* a, int* b)
	=> find_clash(s, table, GITADORA_FUNCTIONS, false, a, b);
