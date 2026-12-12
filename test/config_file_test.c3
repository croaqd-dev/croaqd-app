// Round-trip test for the configuration file: change some settings, save,
// load into fresh defaults, and check everything came back.
// Run with: c3c test
module croaqd::model::test;
import croaqd::model, std::io;

const String PATH = "/tmp/croaqd_config_test.croaqd";

fn void save_then_load_round_trips() @test
{
	GuitarSettings s = model::defaults();
	s.strum_sensitivity = 4;
	s.strum_haptics = 0;
	s.led_preset = 4;
	s.led_brightness = 5;
	s.reactive_lighting = false;
	s.tilt_up_angle = 40;
	s.tilt_down_angle = 70;
	s.polling_rate = 0;
	s.neck_type = 1;
	s.dpad_enabled = false;
	s.mapping[1][0] = model::CODE_NONE;
	s.mapping[4][10] = 0x1B;
	s.mapping[2][3] = 0x42;      // An undecoded output code survives as hex
	s.mapping2[3][12] = 0x17;

	model::save_file(PATH, &s)!!;

	GuitarSettings loaded = model::defaults();
	model::load_file(PATH, &loaded)!!;
	assert(same(&loaded, &s), "Loaded settings differ from saved settings");
}

fn void rejects_files_without_header() @test
{
	file::save("/tmp/croaqd_not_config.croaqd", "hello = world")!!;
	GuitarSettings s = model::defaults();
	assert(@catch(model::load_file("/tmp/croaqd_not_config.croaqd", &s)) == model::BAD_FILE);
	GuitarSettings d = model::defaults();
	assert(same(&s, &d), "A rejected file must not change settings");
}

// Byte-wise comparison; settings structs are always fully initialised.
fn bool same(GuitarSettings* a, GuitarSettings* b) => mem::equals(a, b, 1);

fn void loads_files_saved_before_the_rename() @test
{
	file::save("/tmp/croaqd_old_name.croakd", "# CROAKD guitar configuration\nversion = 1\nstrum_sensitivity = 5\n")!!;
	GuitarSettings s = model::defaults();
	model::load_file("/tmp/croaqd_old_name.croakd", &s)!!;
	assert(s.strum_sensitivity == 4, "Files from before the rename still load");
}
