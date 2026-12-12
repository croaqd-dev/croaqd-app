// Tests for the settings model and the config file's parsing rules.
// Run with: c3c test
module croaqd::model::test;
import croaqd::model, std::io;

const String DIR = "/tmp/croaqd_model_test";

fn String tmp_path(String name) => string::tformat("%s/%s", DIR, name);

fn void setup()
{
	(void)path::mkdir(DIR, true);
}

fn void defaults_match_the_guitar_as_shipped() @test
{
	GuitarSettings s = model::defaults();
	for (int t = 0; t < model::TABLE_COUNT; t++)
	{
		assert(s.mapping[t] == model::DEFAULT_MAPPING, "Every table starts as the default mapping");
		for (int k = 0; k < model::PKEY_COUNT; k++) assert(s.mapping2[t][k] == model::CODE_NONE);
	}
	assert(s.tilt_up_angle == 57 && s.tilt_down_angle == 57);
	assert(model::POLLING_RATES[s.polling_rate] == "1000 Hz");
	assert(s.dpad_enabled && s.tilt_enabled && s.reactive_lighting);
}

fn void option_indexes_are_within_their_lists() @test
{
	GuitarSettings s = model::defaults();
	assert(s.strum_sensitivity < model::SENSITIVITY.len);
	assert(s.strum_haptics < model::HAPTIC_LEVELS.len);
	assert(s.led_preset < model::LED_PRESETS.len);
	assert(s.neck_mode < model::NECK_MODES.len);
	assert(s.polling_rate < model::POLLING_RATES.len);
	assert(s.sync_level < model::SYNC_LEVELS.len);
	assert(s.tune_preset < model::TUNE_PRESETS.len);
	assert(s.neck_type < model::NECK_TYPES.len);
}

fn void tables_and_keys_are_consistent() @test
{
	assert(model::TABLE_NAMES.len == model::TABLE_COUNT);
	assert(model::TABLE_IDS[0] == 1, "Table 1 is the default table");
	// Every key appears in exactly one Inputs page group.
	int[model::PKEY_COUNT] seen;
	foreach (k : model::FRET_KEYS) seen[k]++;
	foreach (k : model::SOLO_KEYS) seen[k]++;
	foreach (k : model::STRUM_KEYS) seen[k]++;
	foreach (k : model::DPAD_KEYS) seen[k]++;
	foreach (k : model::OTHER_KEYS) seen[k]++;
	foreach (k, n : seen) assert(n == 1, "Key %d is shown %d times", k, n);
}

fn void output_codes_and_names_are_unique() @test
{
	foreach (i, a : model::OUTPUTS)
	{
		foreach (j, b : model::OUTPUTS)
		{
			if (i == j) continue;
			assert(a.code != b.code, "Duplicate output code");
			assert(a.name != b.name, "Duplicate output name");
		}
	}
	bool has_none = false;
	foreach (o : model::OUTPUTS) if (o.code == model::CODE_NONE) has_none = true;
	assert(has_none);
}

fn void output_names_fall_back_to_hex() @test
{
	assert(model::output_name(0x10) == "A");
	assert(model::output_name(model::CODE_NONE) == "None");
	assert(model::output_name(0x42) == "0x42");
	assert(model::output_name(0x05) == "0x05");
}

fn void parse_output_accepts_names_and_hex() @test
{
	assert(model::parse_output("LT")!! == 0x09);
	assert(model::parse_output("0x42")!! == 0x42);
	assert(model::parse_output("0xff")!! == 0xFF);
	assert(@catch(model::parse_output("0x100")), "Out of range");
	assert(@catch(model::parse_output("lt")), "Names are case sensitive");
	assert(@catch(model::parse_output("")));
	assert(@catch(model::parse_output("0x")));
}

fn void option_name_clamps_bad_indexes() @test
{
	assert(model::option_name(model::NECK_MODES, 0) == "GH");
	assert(model::option_name(model::NECK_MODES, 1) == "RB");
	assert(model::option_name(model::NECK_MODES, 7) == "RB");
	assert(model::option_name(model::NECK_MODES, -3) == "GH");
}

fn void apply_handles_each_kind_of_value() @test
{
	GuitarSettings s = model::defaults();
	model::apply(&s, "tilt", "off");
	assert(!s.tilt_enabled);
	model::apply(&s, "tilt", "yes");
	assert(!s.tilt_enabled, "Only on and off are understood");
	model::apply(&s, "tilt_up_angle", "45");
	assert(s.tilt_up_angle == 45);
	model::apply(&s, "tilt_up_angle", "91");
	model::apply(&s, "tilt_up_angle", "0");
	model::apply(&s, "tilt_up_angle", "abc");
	assert(s.tilt_up_angle == 45, "Out-of-range and junk numbers are ignored");
	model::apply(&s, "led_brightness", "255");
	assert(s.led_brightness == 255);
	model::apply(&s, "polling_rate", "250 Hz");
	assert(s.polling_rate == 1);
	model::apply(&s, "polling_rate", "300 Hz");
	assert(s.polling_rate == 1, "Unknown options are ignored");
	model::apply(&s, "neck_type", "Solo Style");
	assert(s.neck_type == 1);
	model::apply(&s, "map.Mode 7.D-pad Left", "RB");
	assert(s.mapping[3][20] == 0x14);
	model::apply(&s, "map2.Mode 7.D-pad Left", "0x17");
	assert(s.mapping2[3][20] == 0x17);
	GuitarSettings before = s;
	model::apply(&s, "map.Mode 9.D-pad Left", "RB");
	model::apply(&s, "map.Mode 7.Elbow", "RB");
	model::apply(&s, "map.Mode 7", "RB");
	model::apply(&s, "map.Mode 7.D-pad Left", "Nonsense");
	model::apply(&s, "colour", "blue");
	model::apply(&s, "version", "1");
	assert(same(&s, &before), "Unknown tables, inputs, outputs and keys change nothing");
}

fn void load_tolerates_hand_edited_files() @test
{
	setup();
	String p = tmp_path("edited.croaqd");
	file::save(p, "\n  # croaqd guitar configuration\r\n"
		"version = 2\r\n"
		"   strum_sensitivity=4   \r\n"
		"# tilt = off\r\n"
		"not a key value line\r\n"
		"neck_mode =    RB\r\n"
		"map.Default.Green Fret = Y = Z\r\n")!!;
	GuitarSettings s = model::defaults();
	model::load_file(p, &s)!!;
	assert(s.strum_sensitivity == 3, "No spaces around = and CRLF line ends are fine");
	assert(s.tilt_enabled, "Comments are skipped");
	assert(s.neck_mode == 1);
	assert(s.mapping[0][0] == model::DEFAULT_MAPPING[0], "A value with a second = is not an output");
}

fn void keys_missing_from_a_file_keep_their_values() @test
{
	setup();
	String p = tmp_path("partial.croaqd");
	file::save(p, "# croaqd guitar configuration\ntilt = off\n")!!;
	GuitarSettings s = model::defaults();
	s.led_preset = 4;
	model::load_file(p, &s)!!;
	assert(!s.tilt_enabled);
	assert(s.led_preset == 4);
}

fn void loading_a_missing_file_fails_and_changes_nothing() @test
{
	GuitarSettings s = model::defaults();
	s.led_preset = 4;
	assert(@catch(model::load_file("/tmp/croaqd_model_test/does-not-exist.croaqd", &s)));
	assert(s.led_preset == 4);
}

fn void the_header_must_start_the_file() @test
{
	setup();
	String p = tmp_path("late-header.croaqd");
	file::save(p, "tilt = off\n# croaqd guitar configuration\n")!!;
	GuitarSettings s = model::defaults();
	assert(@catch(model::load_file(p, &s)) == model::BAD_FILE);
	assert(s.tilt_enabled);
}

fn void saving_leaves_no_temporary_file() @test
{
	setup();
	String p = tmp_path("atomic.croaqd");
	GuitarSettings s = model::defaults();
	model::save_file(p, &s)!!;
	assert(file::exists(p));
	assert(!file::exists(string::tformat("%s.tmp", p)));
}

fn void saving_replaces_an_existing_file() @test
{
	setup();
	String p = tmp_path("replace.croaqd");
	file::save(p, "old contents that are much longer than nothing at all, really quite long\n")!!;
	GuitarSettings s = model::defaults();
	s.neck_type = 1;
	model::save_file(p, &s)!!;
	GuitarSettings loaded = model::defaults();
	model::load_file(p, &loaded)!!;
	assert(loaded.neck_type == 1);
}

fn void a_failed_save_leaves_nothing_behind() @test
{
	GuitarSettings s = model::defaults();
	String p = "/tmp/croaqd_model_test/no-such-folder/x.croaqd";
	assert(@catch(model::save_file(p, &s)));
	assert(!file::exists(p));
	assert(!file::exists(string::tformat("%s.tmp", p)));
}

fn void a_failed_rename_keeps_the_old_file() @test
{
	setup();
	// Renaming a file over a folder fails, after the temp file is written.
	String p = tmp_path("is-a-folder.croaqd");
	(void)path::mkdir(p, true);
	GuitarSettings s = model::defaults();
	assert(@catch(model::save_file(p, &s)) == model::BAD_FILE);
	assert(file::is_dir(p), "The target is untouched");
	assert(!file::exists(string::tformat("%s.tmp", p)), "The temp file is cleaned up");
}

fn void out_of_range_values_save_as_the_nearest_option() @test
{
	setup();
	String p = tmp_path("clamped.croaqd");
	GuitarSettings s = model::defaults();
	s.polling_rate = 99;
	s.neck_type = -1;
	model::save_file(p, &s)!!;
	GuitarSettings loaded = model::defaults();
	loaded.polling_rate = 0;
	loaded.neck_type = 1;
	model::load_file(p, &loaded)!!;
	assert(loaded.polling_rate == 3);
	assert(loaded.neck_type == 0);
}

fn void every_setting_survives_a_round_trip() @test
{
	setup();
	String p = tmp_path("every.croaqd");
	// Change every field away from its default, including every mapping.
	GuitarSettings s = model::defaults();
	for (int t = 0; t < model::TABLE_COUNT; t++)
	{
		for (int k = 0; k < model::PKEY_COUNT; k++)
		{
			s.mapping[t][k] = model::OUTPUTS[(t * 7 + k) % (int)model::OUTPUTS.len].code;
			s.mapping2[t][k] = (t + k) % 3 == 0 ? (char)(0x40 + k) : model::CODE_NONE;
		}
	}
	s.dpad_enabled = false;
	s.nav_hub_enabled = false;
	s.strum_sensitivity = 0;
	s.strum_haptics = 4;
	s.led_preset = 3;
	s.led_brightness = 200;
	s.reactive_lighting = false;
	s.neck_mode = 1;
	s.tilt_enabled = false;
	s.tilt_up_angle = 1;
	s.tilt_down_angle = 90;
	s.polling_rate = 2;
	s.sync_level = 3;
	s.tune_preset = 4;
	s.neck_type = 1;
	model::save_file(p, &s)!!;
	GuitarSettings loaded = model::defaults();
	model::load_file(p, &loaded)!!;
	assert(same(&loaded, &s));
}
