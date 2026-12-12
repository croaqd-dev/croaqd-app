// settings.c3: everything croaqd can show or change on the guitar.
//
// The pages and options mirror the CRKD phone app (v1.0.368, firmware 3.3.0).
// Command bytes and value meanings come from reading the guitar and the app.
// Items marked (?) are not confirmed on hardware yet.
module croaqd::model;

// ---------------------------------------------------------------------------
// Button remapping (Inputs page, command 0x30)
// ---------------------------------------------------------------------------

// The guitar's physical keys ("pkeys"). The number is the id the 0x30
// command uses; all 22 answer on hardware.
const int PKEY_COUNT = 22;
const String[PKEY_COUNT] PKEY_NAMES = {
	"Green Fret", "Red Fret", "Yellow Fret", "Blue Fret", "Orange Fret",
	"Neck Whammy", "CTRL Button", "Strum Up", "Strum Down", "Whammy Bar",
	"Tilt Up", "Tilt Down",
	"Solo Green", "Solo Red", "Solo Yellow", "Solo Blue", "Solo Orange",
	"Solo Neck Whammy",
	"D-pad Up", "D-pad Down", "D-pad Left", "D-pad Right",
};

// pkeys that other code refers to by name.
const int PKEY_CTRL = 6;        // Most likely the CTRL (Star Power) button: the stock tables always pair it with tilt (?)
const int PKEY_STRUM_UP = 7;
const int PKEY_STRUM_DOWN = 8;
const int PKEY_WHAMMY = 9;
const int PKEY_TILT_UP = 10;
const int PKEY_TILT_DOWN = 11;

// How the Inputs page groups the keys (pkey numbers, in display order).
const int[5] FRET_KEYS  = { 0, 1, 2, 3, 4 };
const int[5] SOLO_KEYS  = { 12, 13, 14, 15, 16 };
const int[2] STRUM_KEYS = { 7, 8 };
const int[4] DPAD_KEYS  = { 18, 19, 20, 21 };
const int[6] OTHER_KEYS = { 9, 5, 17, 6, 10, 11 };

// Gamepad outputs, by the one-byte code the guitar uses on the wire.
// From the app's output table, checked against the guitar's USB output
// where marked.
struct OutputInfo
{
	String name;
	char code;
}

const OutputInfo[] OUTPUTS = {
	{ "A", 0x10 },     { "B", 0x0F },     { "X", 0x12 },     { "Y", 0x11 },
	{ "LB", 0x13 },    { "RB", 0x14 },    { "LT", 0x09 },    { "RT", 0x0A },
	{ "Up", 0x0B },    { "Down", 0x0D },  { "Left", 0x0E },  { "Right", 0x0C },
	{ "View", 0x15 },  { "Menu", 0x16 },  { "L3", 0x17 },    { "R3", 0x18 },
	{ "RX -", 0x1B },  { "None", 0x23 },
};
const char CODE_NONE = 0x23;

// Display name for an output code; unknown codes show as hex.
fn String output_name(char code)
{
	foreach (o : OUTPUTS)
	{
		if (o.code == code) return o.name;
	}
	return string::tformat("0x%02X", code);
}

// Mapping tables match the mode dial: 1 is the default (read-only in the app),
// 2-4 are Festival presets, 5-8 are customisable, 9 is KEYJAM.
// croaqd shows table 1 and the four custom tables.
const int TABLE_COUNT = 5;
const char[TABLE_COUNT] TABLE_IDS = { 1, 5, 6, 7, 8 };
const String[] TABLE_NAMES = { "Default", "Mode 5", "Mode 6", "Mode 7", "Mode 8" };

// Table 1 as read back from the guitar on firmware 3.3.0 (func1 per pkey).
// The CTRL button, Tilt Up and Tilt Down really do all read 0x0E (Left).
const char[PKEY_COUNT] DEFAULT_MAPPING = {
	0x10, 0x0F, 0x11, 0x12, 0x13,   // Frets: A B Y X LB
	0x23, 0x0E, 0x0B, 0x0D, 0x09,   // Neck whammy, CTRL, Strum up/down, Whammy (LT)
	0x0E, 0x0E,                     // Tilt up/down
	0x10, 0x0F, 0x11, 0x12, 0x13,   // Solo frets
	0x23,                           // Solo neck whammy
	0x0B, 0x0D, 0x0E, 0x0C,         // D-pad up/down/left/right
};

// ---------------------------------------------------------------------------
// Option lists, by display name (also how .croaqd files store them)
// ---------------------------------------------------------------------------

const String[] SENSITIVITY    = { "1", "2", "3", "4", "5" };
const String[] HAPTIC_LEVELS  = { "Off", "1", "2", "3", "4" };
const String[] LED_PRESETS    = { "Off", "White", "Purple", "Slow Wave", "Fast Wave" };
const String[] NECK_MODES     = { "GH", "RB" };
const String[] POLLING_RATES  = { "125 Hz", "250 Hz", "500 Hz", "1000 Hz" };
const String[] SYNC_LEVELS    = { "Level 0", "Level 1", "Level 2", "Level 3" };
const String[] TUNE_PRESETS   = { "Tune 1", "Tune 2", "Tune 3", "Tune 4", "Tune 5" };
const String[] NECK_TYPES     = { "OG Style", "Solo Style" };

// ---------------------------------------------------------------------------
// The settings themselves
// ---------------------------------------------------------------------------

struct GuitarSettings
{
	// Inputs: func1 / func2 output codes per table and pkey (cmd 0x30).
	// func2 is kept so a later write can send it back unchanged.
	char[PKEY_COUNT][TABLE_COUNT] mapping;   // [table][pkey]
	char[PKEY_COUNT][TABLE_COUNT] mapping2;
	bool dpad_enabled;         // cmd 0x38; the guitar stores "disabled"
	bool nav_hub_enabled;      // "8-button navigation hub" (cmd not found yet)

	// Strum (cmd 0x2C / 0x2D)
	int strum_sensitivity;     // Index into SENSITIVITY: 0 = 1 (most sensitive)
	int strum_haptics;         // Index into HAPTIC_LEVELS: 0 = Off

	// Neck lighting (cmd 0x2F / 0x2E / 0x3B), neck mode (cmd 0x41)
	int led_preset;            // Index into LED_PRESETS
	int led_brightness;        // Raw value from cmd 0x2E; range (?)
	bool reactive_lighting;
	int neck_mode;             // Index into NECK_MODES

	// Tilt (cmd 0x35 / 0x32)
	bool tilt_enabled;
	int tilt_up_angle;         // Degrees, default 57
	int tilt_down_angle;       // Degrees, default 57 (shown as -57)

	// Pro Tune, wired PC mode only (cmd 0x39 / 0x3C; sync level not located)
	int polling_rate;          // Index into POLLING_RATES
	int sync_level;            // Index into SYNC_LEVELS
	int tune_preset;           // Index into TUNE_PRESETS

	// Firmware page: fret neck hardware (cmd 0x3D, write only)
	int neck_type;             // Index into NECK_TYPES
}

// Live information the guitar reports while connected.
struct GuitarStatus
{
	bool[TABLE_COUNT] table_read;   // Every read of this mapping table has finished (answered or not)
	bool settings_read;             // Every settings read has finished (answered or not)

	// What the guitar has actually answered. A read that times out leaves its
	// value at croaqd's default, so these say which values are the guitar's.
	bool[256] setting_known;                     // By GET command byte
	bool[PKEY_COUNT][TABLE_COUNT] key_known;     // [table][pkey]

	float pitch;                    // Neck angle from the motion sensor, degrees
	bool pitch_valid;
}

fn GuitarSettings defaults()
{
	GuitarSettings s = {
		.dpad_enabled      = true,
		.nav_hub_enabled   = true,
		.strum_sensitivity = 2,
		.strum_haptics     = 2,
		.led_preset        = 1,
		.led_brightness    = 1,
		.reactive_lighting = true,
		.neck_mode         = 0,
		.tilt_enabled      = true,
		.tilt_up_angle     = 57,
		.tilt_down_angle   = 57,
		.polling_rate      = 3,
		.sync_level        = 0,
		.tune_preset       = 1,
		.neck_type         = 0,
	};
	for (int t = 0; t < TABLE_COUNT; t++) reset_table(&s, t);
	return s;
}

// Put the default mapping (dial 1's) into one table (index into TABLE_IDS).
fn void reset_table(GuitarSettings* s, int table)
{
	s.mapping[table] = DEFAULT_MAPPING;
	for (int k = 0; k < PKEY_COUNT; k++) s.mapping2[table][k] = CODE_NONE;
}
