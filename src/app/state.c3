// state.c3: the app's state, and what croaqd knows about the guitar.
//
// `app` is the single source of truth for everything on screen. The page
// functions read and change it directly, and the Bluetooth session fills in
// what the guitar reports. Nothing here draws.
module croaqd;
import std::io;
import raylib6::rl;
import croaqd::model, croaqd::session, croaqd::protocol;

struct App
{
	// --- What's on screen ---
	int page;                        // Index into PAGES
	int table;                       // Inputs page: index into model::TABLE_IDS
	float scroll;                    // Where the content should scroll to, in points
	float scroll_shown;              // Where it's drawn this frame; eases toward scroll
	float page_shown;                // Fade-in progress of the current page, 0 to 1 (the first page fades in too)
	float content_h;                 // Height of the content laid out last frame
	float mode_dial_y;               // Inputs page: where the Mode Dial section starts, in content coordinates
	int remap_pkey;                  // Key whose remap menu is open, or -1
	int remap_on_start;              // --remap: open this key's menu once drawn, or -1
	String notice;                   // Result of the last save, load or restore, shown on the Guitar page

	// --- Preferences (saved in the prefs file, see prefs.c3) ---
	int appearance;                  // Index into APPEARANCES
	int size;                        // Index into SIZES (0 = Automatic)
	int game;                        // Game Labels: index into model::GAME_NAMES
	int gitadora_game;               // Index into model::GITADORA_GAMES
	int prefs_size;                  // The size last saved or loaded, to notice a change
	int prefs_game;                  // The game last saved or loaded, to notice a change
	// --dark, --light and --game change these for one run only. While set,
	// save_prefs() writes the file's own value instead.
	bool appearance_from_args;
	bool game_from_args;
	int file_appearance;             // The values in the prefs file
	int file_game;

	// --- The guitar ---
	bool demo;                       // --demo: pretend to be connected
	char[32] address_buf;
	String address;                  // Guitar's Bluetooth address, or empty
	Session session;
	GuitarSettings settings;         // The settings on screen
	GuitarStatus status;             // What the guitar has reported so far
	bool[model::TABLE_COUNT] table_requested;

	// What the guitar is known to hold. Differences from `settings` are the
	// changes croaqd sends when writing is allowed.
	GuitarSettings mirror;
	bool writes_allowed;             // "Send Changes to Guitar", off at every start

	// The guitar's settings as first read after connecting, saved to a
	// backup file just before the first write.
	GuitarSettings snapshot;
	bool snapshot_taken;
	bool backup_saved;
	char[512] backup_buf;
	String backup_path;

	// --- Alerts ---
	bool confirm_reset;              // Factory reset alert is open
	bool confirm_quit;               // "Changes are still being sent" alert is open
	bool quit_when_sent;             // Quit as soon as the last change is confirmed
}

App app = { .remap_pkey = -1, .remap_on_start = -1 };

// The demo shows a made-up address, so screenshots never show a real guitar's.
const String DEMO_ADDRESS = "AA:BB:CC:DD:EE:FF";

// ---------------------------------------------------------------------------
// Connection state
// ---------------------------------------------------------------------------

// Connected to a guitar, or pretending to be (--demo).
fn bool connected() => app.demo || app.session.connected();

// Connected to a real guitar (not the demo).
fn bool live() => !app.demo && app.session.connected();

fn bool all_tables_read()
{
	foreach (r : app.status.table_read) if (!r) return false;
	return true;
}

// Changes go to the guitar only once every value has been read, so the
// backup taken before the first write is complete.
fn bool can_write() => live() && app.snapshot_taken;

// Every read has finished, but the guitar didn't answer some of them even
// after retries: those values are croaqd's defaults, not the guitar's.
fn bool read_incomplete()
{
	return live() && app.session.remaining() == 0 && app.status.settings_read
		&& all_tables_read() && !protocol::fully_read(&app.status);
}

// Changes queued or waiting to be sent that quitting now would cut off.
fn int changes_in_flight()
{
	if (!live()) return 0;
	int n = app.session.writes_pending();
	if (app.writes_allowed && can_write()) n += unsent_changes();
	return n;
}

// Take the snapshot (what goes in the backup) once the guitar has answered
// every read, so the backup never mixes in croaqd's defaults.
fn void take_snapshot_when_ready()
{
	if (!live() || app.snapshot_taken || !protocol::fully_read(&app.status)) return;
	app.snapshot = app.settings;
	app.snapshot_taken = true;
	io::eprintfn("croaqd: everything read from the guitar (%d replies timed out)", app.session.timeouts);
}

// ---------------------------------------------------------------------------
// Game Labels: names and colours that follow the chosen game
// ---------------------------------------------------------------------------

// Fret colours for the dots on the Inputs page (green, red, yellow, blue, orange).
const RLColor[5] FRET_COLORS = {
	{ 52, 199, 89, 255 }, { 255, 59, 48, 255 }, { 255, 204, 0, 255 },
	{ 0, 122, 255, 255 }, { 255, 149, 0, 255 },
};

// GITADORA's neck button colours (R G B Y P), sampled from Konami's own
// beginner diagram, for the same fret positions.
const RLColor[5] GITADORA_FRET_COLORS = {
	{ 233, 64, 45, 255 }, { 138, 206, 62, 255 }, { 76, 169, 235, 255 },
	{ 249, 225, 86, 255 }, { 232, 62, 214, 255 },
};

fn bool gitadora_mode() => app.game == model::GAME_GITADORA;

// Colour of fret i (0 = the fret nearest the headstock).
fn RLColor fret_color(int i) => gitadora_mode() ? GITADORA_FRET_COLORS[i] : FRET_COLORS[i];

// What the Inputs page calls a key with the current Game Labels setting.
fn String key_name(int pkey) => model::game_key_name(app.game, pkey);

// What the current game calls the power-up that tilt triggers.
fn String tilt_name() => model::GAME_TILT_NAMES[model::clamp_game(app.game)];
