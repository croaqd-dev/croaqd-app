// protocol.c3: the CRKD Multi-Platform guitar's configuration commands.
//
// Pure functions that build command bytes and decode the guitar's replies
// into GuitarSettings. Nothing here does I/O, so it can be unit tested.
// The protocol was worked out from the guitar's behaviour and the phone
// app; the full notes aren't in this repository yet.
//
// Wire format (no framing, no checksum):
//   50 <cmd> ...   GET  -> reply notification D0 <cmd> <payload, zero padded>
//   51 <cmd> ...   SET  -> ack D1 <cmd> ...
//   52 03          start the motion sensor stream -> D2 03 01, then D4 04 frames
//
// Writes: the key mapping SET (51 30 01 ...) is confirmed on hardware: the
// guitar acks it with an exact echo (D1 30 01 ...) and applies it at once.
// The setting writes in WRITABLE_SETTINGS follow the firmware and the app
// but aren't confirmed on hardware yet; each is read back to check it.
// Everything else stays read-only until its format is confirmed.
module croaqd::protocol;
import croaqd::model, std::math;

const char GET = 0x50;
const char SET = 0x51;
const char STREAM = 0x52;
const char REPLY_GET = 0xD0;
const char REPLY_SET = 0xD1;
const char REPLY_STREAM_ACK = 0xD2;
const char REPLY_STREAM = 0xD4;

// GET commands for every readable setting, in the order croaqd reads them.
// Some take a trailing 00, exactly as the app sends them.
const char[][] READ_SETTINGS = {
	x"50 2C",     // Strum bar
	x"50 2D",     // Strum haptics
	x"50 2E",     // LED brightness
	x"50 2F",     // RGB preset
	x"50 3B 00",  // Reactive lighting
	x"50 35 00",  // Tilt sensor
	x"50 38 00",  // D-pad
	x"50 32",     // Tilt angles
	x"50 39 00",  // Polling rate
	x"50 3C 00",  // Pro Tune preset
	x"50 41",     // Neck mode
};

// Start the motion sensor stream (the app's Tilt tab "live view").
const char[] START_STREAM = x"52 03";

// ---------------------------------------------------------------------------
// Safety: the only commands croaqd may ever send
// ---------------------------------------------------------------------------
//
// The firmware treats several "get" and "set" codes as actions. The worst is
// 50 1A: despite being a GET, it writes a firmware-update flag into the
// settings record in flash (the guitar answers D0 1A 00 and keeps running).
// Others close Bluetooth Classic (51 36), start a neck firmware upload
// (51 3E), write reserved memory (51 40) or do undocumented things. So every
// command passes through is_allowed() before it is queued, and anything not
// listed here is dropped.

const char UPDATE_MODE = 0x1A;   // 50 1A: sets the update flag in flash. Never send.
// Frames starting 0x21 go to JieLi's dual-bank firmware-update receiver
// (01 starts an update, 05 sends data, 07 finishes). Never send any of them.
const char FIRMWARE_UPDATE_CHANNEL = 0x21;

// GET codes: settings, mapping table reads.
const char[] ALLOWED_GET = x"2C 2D 2E 2F 30 32 35 38 39 3B 3C 41";
// SET codes: mapping, settings with known value formats, tilt limit reset,
// factory reset.
const char[] ALLOWED_SET = x"15 2D 2F 30 34 35 38 39 3B 3C 41";

// A mapping write (51 30) may only carry output codes croaqd knows, in both
// func1 and func2: the codes in model::OUTPUTS, with 23 as "none". Tested on
// the guitar: 23 through 51 30 is a clean "none", but an unknown code (40) was
// accepted and read back as 01, so unknown codes aren't a safe "nothing".
// From reading the firmware (research/crkd-custom-firmware.md, 5.10), some
// codes are worse: 30 holds the left stick fully up, and 05, 06 and 1D-20
// land past the 32-bit key mask. 51 18, the single-code set, has no "none"
// check at all and is never sent (it isn't in ALLOWED_SET).
fn bool is_known_output(char code)
{
	foreach (o : model::OUTPUTS) if (o.code == code) return true;
	return false;
}

<*
 @return "true if a 51 30 mapping write carries only known output codes"
*>
fn bool mapping_write_is_safe(char[] cmd)
{
	return cmd.len >= 6 && is_known_output(cmd[4]) && is_known_output(cmd[5]);
}

fn bool is_allowed(char[] cmd)
{
	if (cmd.len < 2) return false;
	// The two firmware-update paths, refused by name (the switch below would
	// refuse them too, so this stays true if the allow-lists ever grow).
	if (cmd[0] == FIRMWARE_UPDATE_CHANNEL) return false;
	if (cmd[0] == GET && cmd[1] == UPDATE_MODE) return false;
	if (cmd[0] == SET && cmd[1] == 0x30 && !mapping_write_is_safe(cmd)) return false;
	switch (cmd[0])
	{
		case GET:
			foreach (c : ALLOWED_GET) if (c == cmd[1]) return true;
		case SET:
			foreach (c : ALLOWED_SET) if (c == cmd[1]) return true;
		case STREAM:
			return cmd.len == 2 && cmd[1] == 0x03;
	}
	return false;
}

// ---------------------------------------------------------------------------
// Setting writes
// ---------------------------------------------------------------------------
//
// Settings croaqd can write, one raw byte each: 51 <cmd> <v>. Each is the
// exact inverse of how apply_reply() decodes the GET reply, and every write
// is read back to check it. Left out until their formats are pinned down:
// strum (51 2C v s j d: s j d are per-level parameters), LED brightness
// (range unknown), neck hardware (51 3D, no read to verify it), tilt
// calibration (51 32 / 51 33 arguments not decoded).
const char[] WRITABLE_SETTINGS = x"2D 2F 3B 35 38 39 3C 41";

const char FACTORY_RESET = 0x15;
const char TILT_RESET = 0x34;     // 51 34 01 = positive side, 51 34 00 = negative side

<*
 The raw byte the guitar stores for one writable setting.
 @return "the raw value, or -1 if cmd is not a writable setting"
*>
fn int encode_setting(char cmd, GuitarSettings* s)
{
	switch (cmd)
	{
		case 0x2D: return s.strum_haptics + 1;        // app level 2 reads 03
		case 0x2F: return s.led_preset;
		case 0x3B: return s.reactive_lighting ? 0 : 1;  // stored as "disable"
		case 0x35: return s.tilt_enabled ? 1 : 0;       // firmware: senser_map_key_open
		case 0x38: return s.dpad_enabled ? 0 : 1;       // stored as "disable"
		case 0x39: return 3 - s.polling_rate;           // 00 = 1000 Hz
		case 0x3C: return s.tune_preset;
		case 0x41: return s.neck_mode;
	}
	return -1;
}

fn char[3] set_setting(char cmd, char v) => { SET, cmd, v };

// The GET command for one setting, exactly as READ_SETTINGS sends it.
fn char[] get_setting(char cmd)
{
	foreach (c : READ_SETTINGS) if (c[1] == cmd) return c;
	return {};
}

// GET for one key in one mapping table: 50 30 00 <pkey> 00 00 <table>.
fn char[7] get_mapping(char pkey, char table)
{
	return { GET, 0x30, 0x00, pkey, 0x00, 0x00, table };
}

// SET one key in one mapping table: 51 30 01 <pkey> <func1> <func2> <table>.
// Acked by an exact echo starting D1.
fn char[7] set_mapping(char pkey, char func1, char func2, char table)
{
	return { SET, 0x30, 0x01, pkey, func1, func2, table };
}

// True if reply is the guitar's echo of this exact SET command.
fn bool is_set_echo(char[] reply, char[] command)
{
	if (reply.len < command.len || !command.len || reply[0] != REPLY_SET) return false;
	for (sz i = 1; i < command.len; i++)
	{
		if (reply[i] != command[i]) return false;
	}
	return true;
}

// The command byte a reply answers (the second byte), or -1.
fn int reply_command(char[] reply)
{
	if (reply.len < 2) return -1;
	return reply[1];
}

fn bool is_get_reply(char[] reply) => reply.len >= 2 && reply[0] == REPLY_GET;

// Unsigned 16-bit little-endian value at offset i.
fn int u16(char[] d, int i) => d[i] | (d[i + 1] << 8);

// Tilt thresholds are stored as accelerometer readings, 0x8000 -/+ n.
// The default 57 degrees reads n = 6800 (bytes 70 65 / 90 9A). A tilt
// threshold on an accelerometer is naturally n = g * sin(angle); with
// g = 6800 / sin(57) = 8108, close to the ~8192 per g measured on the sensor,
// the default converts exactly. The exact scale is not confirmed (?).
const float TILT_G = 8108.0f;

fn int tilt_degrees(int n)
{
	float ratio = math::clamp((float)n / TILT_G, -1.0f, 1.0f);
	return (int)math::round(math::asin(ratio) * (float)(180.0 / math::PI));
}

<*
 Apply one GET reply (D0 <cmd> <payload>) to the settings. A mapping SET
 echo (D1 30 01 ...) carries the same layout and is applied the same way.
 Unknown or malformed replies are ignored.
 @return "true if the reply was understood"
*>
fn bool apply_reply(char[] r, GuitarSettings* s, GuitarStatus* st)
{
	if (r.len < 3) return false;
	bool mapping_echo = r[0] == REPLY_SET && r[1] == 0x30;
	if (!is_get_reply(r) && !mapping_echo) return false;
	char v = r[2];
	switch (r[1])
	{
		case 0x2C: s.strum_sensitivity = math::clamp((int)v, 0, 4);     // level - 1
		case 0x2D: s.strum_haptics = math::clamp((int)v - 1, 0, 4);     // app level 2 reads 03 (?)
		case 0x2E: s.led_brightness = v;                                 // range (?)
		case 0x2F: s.led_preset = math::clamp((int)v, 0, 4);
		case 0x3B: s.reactive_lighting = v == 0;                         // stored as "disable"
		case 0x35: s.tilt_enabled = v == 1;                              // polarity (?)
		case 0x38: s.dpad_enabled = v == 0;                              // stored as "disable"
		case 0x39: s.polling_rate = 3 - math::clamp((int)v, 0, 3);       // 00 = 1000 Hz
		case 0x3C: s.tune_preset = math::clamp((int)v, 0, 4);            // preset - 1
		case 0x41: s.neck_mode = math::clamp((int)v, 0, 1);              // 00 = GH
		case 0x32:
			if (r.len < 6) return false;
			int up = 0x8000 - u16(r, 2);
			int down = u16(r, 4) - 0x8000;
			// Same range a .croaqd file allows, so an odd reading can't
			// put a negative or zero angle on screen.
			s.tilt_up_angle = math::clamp(tilt_degrees(up), 1, 90);
			s.tilt_down_angle = math::clamp(tilt_degrees(down), 1, 90);
		case 0x30:
			// D0 30 01 <pkey> <func1> <func2> <table>
			if (r.len < 7) return false;
			char pkey = r[3];
			if (pkey >= model::PKEY_COUNT) return false;
			foreach (t, id : model::TABLE_IDS)
			{
				if (id != r[6]) continue;
				s.mapping[t][pkey] = r[4];
				s.mapping2[t][pkey] = r[5];
				st.key_known[t][pkey] = true;
			}
			return true;
		default:
			return false;
	}
	st.setting_known[r[1]] = true;
	return true;
}

<*
 True once the guitar has answered every settings read and every key of
 every mapping table, so the settings hold only the guitar's own values.
*>
fn bool fully_read(GuitarStatus* st)
{
	foreach (cmd : READ_SETTINGS) if (!st.setting_known[cmd[1]]) return false;
	foreach (table : st.key_known)
	{
		foreach (known : table) if (!known) return false;
	}
	return true;
}

<*
 Decode a motion sensor frame (D4 04 ...) into the neck's pitch in degrees.
 Six little-endian uint16 values, offset binary (0x8000 = 0), at offsets
 2..12. Offset 2 is the accelerometer across the body and offset 6 along the
 neck, so pitch = atan2(-acc6, acc2).
 @return "true if this was a sensor frame"
*>
fn bool decode_pitch(char[] r, float* pitch)
{
	if (r.len < 14 || r[0] != REPLY_STREAM || r[1] != 0x04) return false;
	float across = (float)(u16(r, 2) - 0x8000);
	float along = (float)(u16(r, 6) - 0x8000);
	*pitch = (float)math::atan2(-along, across) * (float)(180.0 / math::PI);
	return true;
}
