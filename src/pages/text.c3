// text.c3: the longer text croaqd shows: page subtitles, footers under form
// boxes, notices and alert messages, grouped by page.
//
// To reword the app, edit the strings here; the page files only place them.
// Short labels (row names, button titles, section headers) stay next to the
// controls they name. Strings ending in _FMT are format strings: keep their
// %s / %d placeholders in the same order.
module croaqd::text;

// ---------------------------------------------------------------------------
// Guitar page
// ---------------------------------------------------------------------------

const String CONFIG_MODE_HINT = "Hold the CTRL button for 6 to 8 seconds to put the guitar in config mode, then click Connect.";
const String NO_ADDRESS_HINT = "Start croaqd once with --address AA:BB:CC:DD:EE:FF to set the guitar's Bluetooth address.";

const String SEND_CHANGES_NOTE = "Off by default. When on, croaqd backs up the guitar first, then sends each change and reads it back to check it. "
	"Button mappings, haptics, lighting preset, reactive lighting, tilt on/off, D-pad, polling rate, Pro Tune preset and neck mode can be sent. "
	"Other settings stay in croaqd for now.";
const String CHANGES_WAITING_FMT = "%d changes are waiting to be sent. %s";   // count, SEND_CHANGES_NOTE
const String READING_BEFORE_SEND = "Reading the guitar and backing it up before changes can be sent…";
const String READ_INCOMPLETE_NO_SEND = "The guitar didn't answer every read, so croaqd can't back it up and won't send changes. Disconnect and connect again.";
const String BACKUP_LOCATION_FMT = "The guitar's settings from before your changes are backed up in %s";   // path

const String SENDING_FMT = "Sending to the guitar (%d left)…";
const String WRITES_FAILED_FMT = "%d of %d changes weren't confirmed by the guitar, so croaqd read those keys back.";
const String WRITES_CONFIRMED = "All changes are saved on the guitar.";

// How to connect the guitar for playing, from CRKD's user guide (v1.4).
const String PLAY_HELP_TITLE = "Connecting the Guitar to Play";
const String PLAY_HELP_INTRO = "croaqd's own connection, above, always uses Bluetooth config mode (hold CTRL). "
	"To play, connect the guitar one of these ways, then turn the mode dial to the mode you want.";
const String PLAY_WIRED = "Set the platform slider to PC (P3 for PlayStation legacy games, NS for Switch with Pro Controller Wired Communication on). "
	"Connect the guitar with a USB-C cable and press the Home (CRKD) button; the status LEDs stay white. "
	"This is the lowest-latency option, and the only one Pro Tune applies to.";
const String PLAY_DONGLE = "Plug in the USB receiver and hold its Sync button for 3 seconds until its LED blinks quickly. "
	"Turn the guitar on with Home, set the slider, then hold the guitar's Sync button for 3 seconds. "
	"The status LEDs turn solid green once they're paired.";
const String PLAY_BLUETOOTH = "With the guitar off and the slider on PC, hold Home for 3 seconds until the LEDs blink blue. "
	"Pair \"CRKD Guitar\" in your computer's Bluetooth settings (on Android, use the AN slider position and pair \"Gamepad\"). "
	"The LEDs stay solid blue while connected.";

const String ABOUT_FOOTER = "Works with CRKD's Multi-Platform guitars, whatever the body style.";

// Notices after saving, loading or restoring (Configuration section).
const String NOT_SAVED_INCOMPLETE = "Not saved: the guitar didn't answer every read, so the file would mix in croaqd's defaults. Disconnect and connect again, then save.";
const String NOT_SAVED_READING = "Not saved yet: croaqd is still reading the guitar. Save again when it's done.";
const String SAVE_FAILED = "Could not save the file.";
const String SAVED = "Configuration saved.";
const String NOT_A_CONFIG = "That file is not a croaqd configuration.";
const String LOADED_LIVE = "Configuration loaded into croaqd. Turn on Send Changes to Guitar to write it to the guitar.";
const String LOADED = "Configuration loaded.";
const String DEFAULTS_KEPT_MAPPINGS = "Settings restored to defaults in croaqd. Button mappings were kept.";
const String DEFAULTS_RESTORED = "All settings restored to defaults in croaqd.";
const String BACKUP_FAILED_NOT_SENT = "Could not save a backup of the guitar, so nothing was sent.";
const String BACKUP_FAILED_NOT_RESET = "Could not save a backup of the guitar, so it was not reset.";
const String FACTORY_RESET_DONE = "Factory settings restored. Reading the guitar again...";

// ---------------------------------------------------------------------------
// Inputs page
// ---------------------------------------------------------------------------

const String INPUTS_SUBTITLE = "Each mode dial position has its own mapping table. Mode 1 is the default and can't be changed; modes 5 to 8 can be customised.";

// The note under the table tabs; the first that applies is shown.
const String TABLE_READING = "Reading this table from the guitar…";
const String TABLE_BACKING_UP = "Reading the other tables and backing them up before changes are allowed…";
const String TABLE_READ_ONLY = "The default mapping is read-only.";
const String TABLE_NOT_SENT = "Changes stay in croaqd until you turn on Send Changes to Guitar on the Guitar page.";
const String TABLE_SENT = "Changes are sent to the guitar right away. Turn the mode dial to this number to use the table.";
const String TABLE_OFFLINE = "Turn the guitar's mode dial to this number to use the table.";

// Layout sections above the keys.
const String GITADORA_LAYOUT_NOTE = "Puts the ready-made layout in this table: frets by position (R G B Y P from the headstock), "
	"strum for picking, tilt for wailing and the CTRL button for Menu. Every function gets its own output.";
const String GITADORA_LAYOUT_APPLIED = "This table holds the GITADORA layout.";
const String GITADORA_PICK_TABLE_FMT = "The default table can't be changed. Choose a custom table first; %s is suggested.";   // table
const String GUITAR_LAYOUT_NOTE_FMT = "Puts the Xbox 360 guitar layout in this table: frets on A B Y X LB, strum on the D-pad, "
	"whammy on LT, and tilt and the CTRL button on View for %s, where an Xbox 360 guitar has it.";   // power-up name
const String GUITAR_LAYOUT_APPLIED_FMT = "This table holds the %s layout.";   // game
const String GUITAR_PICK_TABLE_FMT = "The default table can't be changed, and it sends tilt and the CTRL button as D-pad Left. "
	"Choose a custom table first; %s is suggested.";   // table
const String FESTIVAL_NOTE = "CRKD's guide sets aside dials 2 to 4 for Festival. Read from the guitar, they send strum on LB and RB, "
	"whammy on LT, and tilt and the CTRL button on RT for Overdrive. Turn the dial to match the difficulty you play. "
	"If a lane doesn't respond, check which controller preset Fortnite is using.";

// "Binding in ..." sections below the keys.
const String BINDING_NOTE_FMT = "Press the guitar control on the left; the game sees the output on the right. %s";   // tips
const String CLASH_FMT = "%s and %s both send %s, so the game can't tell them apart. %s";   // function, function, output, tips
const String KONASTE_TIPS = "In Konaste's button assignment settings, leave the checkbox for Konami's own guitar controller off, "
	"then press each control when the game asks. Connect the guitar before starting the game (Ctrl+F12 reconnects it).";
const String SPICE2X_TIPS = "In spicecfg, bind the GuitarFreaks buttons to these outputs, and use the digital Wail Up and Wail Down buttons rather than the analog axes.";

// Mode Dial section: what each dial position does (read from the guitar).
const String[2][6] MODE_DIAL_ROWS = {
	{ "1 · Default", "Standard controller layout, read-only" },
	{ "2 · Festival Pro", "Fortnite Festival Pro Lead and Pro Bass" },
	{ "3 · Festival", "Fortnite Festival Easy, Medium and Hard" },
	{ "4 · Festival Expert", "Fortnite Festival Expert" },
	{ "5 to 8 · Custom", "Your own layouts, edited above" },
	{ "9 · KEYJAM", "Keyboard and mouse" },
};
const String MODE_DIAL_NOTE = "Dial 1 sends the frets as A B Y X LB, strum on the D-pad, whammy on LT, and tilt and the CTRL button as D-pad Left. "
	"Dials 2 to 4 are set up for Fortnite Festival: strum on LB and RB, whammy on LT, and tilt and CTRL on RT for Overdrive. "
	"Dial 9 (KEYJAM, with the slider on PC) makes the guitar a keyboard and mouse; its keys aren't stored in these tables. "
	"Only dials 5 to 8 can be changed here. On the P3 slider position the dial isn't used.";

// ---------------------------------------------------------------------------
// Strum page
// ---------------------------------------------------------------------------

const String STRUM_SUBTITLE = "Adjust strum bar sensitivity and haptic feedback strength.";
const String STRUM_NOTE_LIVE = "Sensitivity 1 is the most sensitive and 5 the least. Haptic feedback can be sent to the guitar; "
	"sensitivity stays in croaqd until its format is confirmed.";
const String STRUM_NOTE = "Sensitivity 1 is the most sensitive and 5 the least. The default is 3. Haptic feedback defaults to 2.";

// ---------------------------------------------------------------------------
// Neck page
// ---------------------------------------------------------------------------

const String NECK_SUBTITLE = "Pick a fret neck lighting preset and brightness.";
const String LIGHTING_NOTE = "Reactive lighting lights the frets as you press them. The brightness range isn't confirmed yet, so brightness stays in croaqd.";
const String NECK_MODE_NOTE = "Which style of game the neck behaves for: GH (Guitar Hero) or RB (Rock Band). CRKD doesn't document the difference. "
	"It most likely changes how the lower solo frets on a Solo neck are reported, since Rock Band treats them as separate solo buttons "
	"and Guitar Hero has no solo frets. Leave it on GH unless a Rock Band game misreads the solo frets.";

// ---------------------------------------------------------------------------
// Tilt page
// ---------------------------------------------------------------------------

const String TILT_SUBTITLE_FMT = "%s triggers when the neck tilts past these angles. You can calibrate them by hand: "
	"set each angle below, or hold the guitar where you want it and choose Use Current Angle.";   // power-up name
const String GAUGE_OFFLINE = "Connect the guitar to see the live angle.";
const String GAUGE_WAITING = "Waiting for the motion sensor…";
const String ANGLES_NOTE_LIVE = "These are the angles the guitar is set to. It stores them by calibration, which croaqd can't do yet, "
	"so they can only be reset to 57 degrees.";
const String ANGLES_NOTE = "The default is 57 degrees each way. Tilt works on one axis only (the neck lifting or dipping).";
const String SET_FROM_GUITAR_NOTE_LIVE = "Restore Defaults puts both limits back to 57 degrees on the guitar and turns tilt on. "
	"Calibrating to the current angle isn't supported yet.";
const String SET_FROM_GUITAR_NOTE = "Tilt the guitar to the angle you want, then choose Use Current Angle.";

// ---------------------------------------------------------------------------
// Pro Tune page
// ---------------------------------------------------------------------------

const String PRO_TUNE_SUBTITLE = "Faster polling and input sync for wired PC play. These settings only apply in PC wired mode.";
const String TIMING_NOTE = "Input sync adjusts signal timing to better match games with variable frame rates. Its command isn't known yet, so it stays in croaqd.";
const String TUNE_PRESET_NOTE = "CRKD's app offers five ready-made Pro Tune presets as an alternative to setting the timing yourself. "
	"CRKD doesn't say what each one changes, and it hasn't been measured yet; they most likely pair a polling rate with "
	"an input sync level. Like the settings above, a preset only matters when the guitar is wired to a PC.";

// ---------------------------------------------------------------------------
// Firmware page
// ---------------------------------------------------------------------------

const String FIRMWARE_SUBTITLE = "Under construction: nothing on this page works yet. croaqd can't read the guitar's firmware version or update it. "
	"To update, use CRKD's official updater (Windows) or the CRKD CTRL phone app. "
	"Updating from croaqd is a possible future feature, but a failed update can leave the guitar unusable, so it won't be added until it's well understood.";
const String FIRMWARE_NOTE = "Firmware updates are not supported. Use CRKD's official updater. "
	"croaqd can never send the command that puts the guitar into firmware update mode.";
const String NECK_TYPE_NOTE = "Choose the neck fitted to the guitar: the standard OG neck or the Solo neck. "
	"This stays in croaqd for now, because the guitar has no way to read it back and check it.";

// ---------------------------------------------------------------------------
// Appearance page
// ---------------------------------------------------------------------------

const String APPEARANCE_NOTE = "Automatic follows your desktop's light or dark setting. High Contrast makes text solid and edges stronger. "
	"Reduce Motion stops controls and the lighting preview from animating. Automatic UI scale follows your desktop's "
	"display scale; Ctrl + and Ctrl - change it, and Ctrl 0 goes back to Automatic.";
const String GAME_LABELS_NOTE_FMT = "Only changes croaqd's own labels, colours and tips; the guitar's settings stay exactly as they are. %s";   // one of GAME_LABELS_*
const String GAME_LABELS_NONE = "Choose the game you play to see its names for the guitar's controls, "
	"and get a ready-made table and binding tips for it on the Inputs page.";
const String GAME_LABELS_FESTIVAL = "The Inputs page shows which stock dial matches each Festival difficulty, and the Tilt page calls tilt Overdrive. "
	"Nothing is sent to the guitar by choosing a game.";
const String GAME_LABELS_GITADORA = "For GITADORA GuitarFreaks. The Inputs page uses GITADORA's names and neck colours (R G B Y P) and "
	"can set up a table for the game, and the Tilt page shows when a wail registers. Nothing is sent to the guitar by choosing a game.";
const String GAME_LABELS_GUITAR = "The Inputs page can set up a table with the Xbox 360 guitar layout this game expects, and lists what to bind. "
	"Nothing is sent to the guitar by choosing a game.";
const String PREVIEW_NOTE = "How the fret, strum and tilt rows are named with this setting.";

// ---------------------------------------------------------------------------
// Alerts
// ---------------------------------------------------------------------------

const String RESET_TITLE = "Restore Factory Settings?";
const String RESET_MESSAGE = "Every setting and button mapping on the guitar goes back to how it shipped. "
	"croaqd saves a backup first, which you can open and send back later.";
const String QUIT_TITLE = "Changes Are Still Being Sent";
const String QUIT_MESSAGE_ONE = "croaqd is still sending 1 change to the guitar. Quitting now could leave the guitar with only part of your changes.";
const String QUIT_MESSAGE_FMT = "croaqd is still sending %d changes to the guitar. Quitting now could leave the guitar with only some of them.";   // count
