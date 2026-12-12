// config_file.c3: save and load a full guitar configuration as a text file.
//
// The format is plain "key = value" lines so a person can read and edit it.
// Option values are stored by their display name (for example
// "polling_rate = 1000 Hz"), not by index, so the file stays meaningful if
// the option lists are ever reordered. Unknown keys are ignored, and keys
// missing from the file keep their current value.
//
// Example:
//   # croaqd guitar configuration
//   version = 1
//   strum_sensitivity = 3
//   map.Mode 5.Green Fret = A
module croaqd::model;
import std::io;

const String FILE_HEADER = "# croaqd guitar configuration";
const String OLD_FILE_HEADER = "# CROAKD guitar configuration";   // Before the rename; same format
const long MAX_FILE_SIZE = 1024 * 1024;   // A full config is about 6 KB; refuse anything absurd

faultdef BAD_FILE;

// ---------------------------------------------------------------------------
// Saving
// ---------------------------------------------------------------------------

extern fn CInt c_rename_file(ZString from, ZString to) @cname("rename");

<*
 Write the configuration to `path`. The file is written next to it under a
 temporary name first and then renamed over it, so a failed save never
 leaves a half-written file in place of a good one.
*>
fn void? save_file(String path, GuitarSettings* s)
{
	@pool()
	{
		String tmp = string::tformat("%s.tmp", path);
		// A leftover temp file (or a link someone planted there) is removed,
		// and write_file creates the temp file exclusively, so it never
		// writes through a link to some other file.
		(void)file::delete(tmp);
		if (catch err = write_file(tmp, s))
		{
			(void)file::delete(tmp);
			return err~;
		}
		if (c_rename_file(tmp.zstr_tcopy(), path.zstr_tcopy()) != 0)
		{
			(void)file::delete(tmp);
			return BAD_FILE~;
		}
	};
}

// The display name of option i, clamped so a bad index can't read past the list.
fn String option_name(String[] options, int i) => options[i < 0 ? 0 : (i >= options.len ? options.len - 1 : i)];

fn void? write_file(String path, GuitarSettings* s)
{
	File f = file::open(path, "wbx")!;   // x: fail if it exists (O_EXCL)
	defer (void)f.close();

	io::fprintfn(&f, "%s", FILE_HEADER)!;
	io::fprintfn(&f, "version = 1")!;
	io::fprintfn(&f, "")!;

	io::fprintfn(&f, "# Inputs: map.<table>.<input> = <output>, map2 is the second output")!;
	for (int t = 0; t < TABLE_COUNT; t++)
	{
		for (int k = 0; k < PKEY_COUNT; k++)
		{
			@pool()
			{
				io::fprintfn(&f, "map.%s.%s = %s", TABLE_NAMES[t], PKEY_NAMES[k], output_name(s.mapping[t][k]))!;
				if (s.mapping2[t][k] != CODE_NONE)
				{
					io::fprintfn(&f, "map2.%s.%s = %s", TABLE_NAMES[t], PKEY_NAMES[k], output_name(s.mapping2[t][k]))!;
				}
			};
		}
	}
	io::fprintfn(&f, "dpad = %s", on_off(s.dpad_enabled))!;
	io::fprintfn(&f, "nav_hub = %s", on_off(s.nav_hub_enabled))!;

	io::fprintfn(&f, "\n# Strum")!;
	io::fprintfn(&f, "strum_sensitivity = %s", option_name(SENSITIVITY, s.strum_sensitivity))!;
	io::fprintfn(&f, "strum_haptics = %s", option_name(HAPTIC_LEVELS, s.strum_haptics))!;

	io::fprintfn(&f, "\n# Neck")!;
	io::fprintfn(&f, "led_preset = %s", option_name(LED_PRESETS, s.led_preset))!;
	io::fprintfn(&f, "led_brightness = %d", s.led_brightness)!;
	io::fprintfn(&f, "reactive_lighting = %s", on_off(s.reactive_lighting))!;
	io::fprintfn(&f, "neck_mode = %s", option_name(NECK_MODES, s.neck_mode))!;

	io::fprintfn(&f, "\n# Tilt")!;
	io::fprintfn(&f, "tilt = %s", on_off(s.tilt_enabled))!;
	io::fprintfn(&f, "tilt_up_angle = %d", s.tilt_up_angle)!;
	io::fprintfn(&f, "tilt_down_angle = %d", s.tilt_down_angle)!;

	io::fprintfn(&f, "\n# Pro Tune")!;
	io::fprintfn(&f, "polling_rate = %s", option_name(POLLING_RATES, s.polling_rate))!;
	io::fprintfn(&f, "sync_level = %s", option_name(SYNC_LEVELS, s.sync_level))!;
	io::fprintfn(&f, "tune_preset = %s", option_name(TUNE_PRESETS, s.tune_preset))!;

	io::fprintfn(&f, "\n# Firmware")!;
	io::fprintfn(&f, "neck_type = %s", option_name(NECK_TYPES, s.neck_type))!;
}

fn String on_off(bool b) => b ? "on" : "off";

// ---------------------------------------------------------------------------
// Loading
// ---------------------------------------------------------------------------

<*
 Read a configuration file into `out`. On any error `out` is left unchanged.
*>
fn void? load_file(String path, GuitarSettings* out)
{
	GuitarSettings s = *out;
	@pool()
	{
		if (file::get_size(path)! > MAX_FILE_SIZE) return BAD_FILE~;
		String text = (String)file::load_temp(path)!;
		String start = text.trim();
		if (!start.starts_with(FILE_HEADER) && !start.starts_with(OLD_FILE_HEADER)) return BAD_FILE~;

		foreach (raw_line : text.tsplit("\n"))
		{
			String line = raw_line.trim();
			if (!line.len || line[0] == '#') continue;
			String[] kv = line.tsplit("=", 2);
			if (kv.len != 2) continue;
			apply(&s, kv[0].trim(), kv[1].trim());
		}
	};
	*out = s;
}

// Apply one "key = value" pair. Bad values are skipped, keeping the old value.
fn void apply(GuitarSettings* s, String key, String val)
{
	bool second = key.starts_with("map2.");
	if (second || key.starts_with("map."))
	{
		// key is map.<table>.<input>; value is an output name or 0xNN.
		String[] parts = key.tsplit(".", 3);
		if (parts.len != 3) return;
		char? code = parse_output(val);
		if (catch code) return;
		foreach (t, table : TABLE_NAMES)
		{
			if (table != parts[1]) continue;
			foreach (k, input : PKEY_NAMES)
			{
				if (input != parts[2]) continue;
				if (second)
				{
					s.mapping2[t][k] = code;
				}
				else
				{
					s.mapping[t][k] = code;
				}
			}
		}
		return;
	}
	switch (key)
	{
		case "dpad":              set_bool(&s.dpad_enabled, val);
		case "nav_hub":           set_bool(&s.nav_hub_enabled, val);
		case "strum_sensitivity": set_option(&s.strum_sensitivity, SENSITIVITY, val);
		case "strum_haptics":     set_option(&s.strum_haptics, HAPTIC_LEVELS, val);
		case "led_preset":        set_option(&s.led_preset, LED_PRESETS, val);
		case "led_brightness":    set_int(&s.led_brightness, val, 0, 255);
		case "reactive_lighting": set_bool(&s.reactive_lighting, val);
		case "neck_mode":         set_option(&s.neck_mode, NECK_MODES, val);
		case "tilt":              set_bool(&s.tilt_enabled, val);
		case "tilt_up_angle":     set_int(&s.tilt_up_angle, val, 1, 90);
		case "tilt_down_angle":   set_int(&s.tilt_down_angle, val, 1, 90);
		case "polling_rate":      set_option(&s.polling_rate, POLLING_RATES, val);
		case "sync_level":        set_option(&s.sync_level, SYNC_LEVELS, val);
		case "tune_preset":       set_option(&s.tune_preset, TUNE_PRESETS, val);
		case "neck_type":         set_option(&s.neck_type, NECK_TYPES, val);
		default:                  break;  // Unknown or informational key (e.g. version)
	}
}

fn char? parse_output(String val)
{
	foreach (o : OUTPUTS)
	{
		if (o.name == val) return o.code;
	}
	if (val.starts_with("0x"))
	{
		int? v = val[2..].to_int(16);
		if (try v && v >= 0 && v <= 255) return (char)v;
	}
	return BAD_FILE~;
}

fn void set_bool(bool* field, String val)
{
	if (val == "on") *field = true;
	if (val == "off") *field = false;
}

fn void set_int(int* field, String val, int min, int max)
{
	int? v = val.to_int();
	if (try v && v >= min && v <= max) *field = v;
}

fn void set_option(int* field, String[] options, String val)
{
	foreach (i, opt : options)
	{
		if (opt == val) *field = (int)i;
	}
}
