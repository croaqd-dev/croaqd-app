// Edge cases for the protocol decoders and builders: malformed, short and
// out-of-range replies must never crash or corrupt settings.
// Run with: c3c test
module croaqd::protocol::edge_test;
import croaqd::protocol, croaqd::model, std::math;

fn bool same(GuitarSettings* a, GuitarSettings* b) => mem::equals(a, b, 1);

fn void out_of_range_values_are_clamped() @test
{
	GuitarSettings s = model::defaults();
	GuitarStatus st;
	protocol::apply_reply(x"D0 2C FF", &s, &st);
	assert(s.strum_sensitivity == 4);
	protocol::apply_reply(x"D0 2D 00", &s, &st);
	assert(s.strum_haptics == 0);
	protocol::apply_reply(x"D0 2D 09", &s, &st);
	assert(s.strum_haptics == 4);
	protocol::apply_reply(x"D0 2F 09", &s, &st);
	assert(s.led_preset == 4);
	protocol::apply_reply(x"D0 39 07", &s, &st);
	assert(s.polling_rate == 0, "Anything past 03 is the slowest rate");
	protocol::apply_reply(x"D0 3C 20", &s, &st);
	assert(s.tune_preset == 4);
	protocol::apply_reply(x"D0 41 02", &s, &st);
	assert(s.neck_mode == 1);
	protocol::apply_reply(x"D0 2E C8", &s, &st);
	assert(s.led_brightness == 200, "Brightness is kept raw");
}

fn void malformed_mapping_replies_change_nothing() @test
{
	GuitarSettings s = model::defaults();
	GuitarSettings before = s;
	GuitarStatus st;
	assert(!protocol::apply_reply(x"D0 30 01 0A 03 23", &s, &st), "Too short");
	assert(!protocol::apply_reply(x"D0 30 01 16 03 23 05", &s, &st), "pkey 22 does not exist");
	assert(!protocol::apply_reply(x"D0 30 01 FF 03 23 05", &s, &st));
	assert(protocol::apply_reply(x"D0 30 01 00 03 23 02", &s, &st), "A table croaqd doesn't show is understood");
	assert(same(&s, &before), "but changes nothing");
}

fn void replies_that_are_not_gets_change_nothing() @test
{
	GuitarSettings s = model::defaults();
	GuitarSettings before = s;
	GuitarStatus st;
	assert(!protocol::apply_reply({}, &s, &st));
	assert(!protocol::apply_reply(x"D0 2C", &s, &st), "No payload");
	assert(!protocol::apply_reply(x"D2 03 01", &s, &st), "Stream ack");
	assert(!protocol::apply_reply(x"D1 2F 04", &s, &st), "Setting echoes wait for the verify read");
	assert(!protocol::apply_reply(x"D0 99 01", &s, &st), "Unknown setting");
	assert(!protocol::apply_reply(x"D0 32 70 65 90", &s, &st), "Short tilt");
	assert(same(&s, &before));
}

fn void tilt_degrees_handles_the_whole_range() @test
{
	assert(protocol::tilt_degrees(0) == 0);
	assert(protocol::tilt_degrees(6800) == 57);
	assert(protocol::tilt_degrees(-6800) == -57);
	assert(protocol::tilt_degrees(8108) == 90);
	assert(protocol::tilt_degrees(32767) == 90, "Past 1 g clamps to 90");
	assert(protocol::tilt_degrees(-32768) == -90);
}

fn void tilt_reply_decodes_asymmetric_limits() @test
{
	GuitarSettings s;
	GuitarStatus st;
	// Up: 0x8000 - 0x6C... = 4054 (30 deg); down: 0x8000 + 7022 (60 deg).
	int up = (int)math::round(8108.0 * math::sin(30.0 * math::PI / 180.0));
	int down = (int)math::round(8108.0 * math::sin(60.0 * math::PI / 180.0));
	int a = 0x8000 - up;
	int b = 0x8000 + down;
	char[6] r = { 0xD0, 0x32, (char)(a & 0xFF), (char)(a >> 8), (char)(b & 0xFF), (char)(b >> 8) };
	assert(protocol::apply_reply(&r, &s, &st));
	assert(s.tilt_up_angle == 30 && s.tilt_down_angle == 60);
}

fn void pitch_follows_the_neck() @test
{
	float pitch;
	// Lying flat: gravity is all across the body.
	assert(protocol::decode_pitch(x"D4 04 00 A0 00 80 00 80 00 80 00 80 00 80", &pitch));
	assert(math::abs(pitch) < 0.5f);
	// Neck straight up: along-neck reading is -1 g.
	assert(protocol::decode_pitch(x"D4 04 00 80 00 80 00 60 00 80 00 80 00 80", &pitch));
	assert(math::abs(pitch - 90.0f) < 0.5f);
	// Neck straight down.
	assert(protocol::decode_pitch(x"D4 04 00 80 00 80 00 A0 00 80 00 80 00 80", &pitch));
	assert(math::abs(pitch + 90.0f) < 0.5f);
}

fn void only_full_sensor_frames_are_decoded() @test
{
	float pitch = 123;
	assert(!protocol::decode_pitch(x"D4 04 00 A0 00 80 00 80 00 80 00 80 00", &pitch), "13 bytes");
	assert(!protocol::decode_pitch(x"D4 05 00 A0 00 80 00 80 00 80 00 80 00 80", &pitch), "Other stream type");
	assert(!protocol::decode_pitch(x"D0 04 00 A0 00 80 00 80 00 80 00 80 00 80", &pitch), "Not a stream frame");
	assert(pitch == 123, "Untouched when not decoded");
}

fn void set_echo_needs_the_whole_command() @test
{
	char[] cmd = x"51 2F 03";
	assert(protocol::is_set_echo(x"D1 2F 03", cmd));
	assert(protocol::is_set_echo(x"D1 2F 03 00 00", cmd), "Zero padding after the echo is fine");
	assert(!protocol::is_set_echo(x"D1 2F", cmd), "Too short");
	assert(!protocol::is_set_echo(x"D1 2F 04", cmd), "Different value");
	assert(!protocol::is_set_echo(x"D1 2F 03", {}), "No command");
}

fn void reply_helpers() @test
{
	assert(protocol::reply_command(x"D0 2C 01") == 0x2C);
	assert(protocol::reply_command(x"D0") == -1);
	assert(protocol::is_get_reply(x"D0 2C"));
	assert(!protocol::is_get_reply(x"D0"));
	assert(!protocol::is_get_reply(x"D1 2C"));
	assert(protocol::u16(x"34 12", 0) == 0x1234);
}

fn void get_setting_matches_the_read_list() @test
{
	assert(protocol::get_setting(0x3B) == x"50 3B 00", "Sent with its trailing 00, as the app does");
	assert(protocol::get_setting(0x2C) == x"50 2C");
	assert(protocol::get_setting(0x1A).len == 0, "Update mode has no read");
	assert(protocol::get_setting(0x30).len == 0, "Mappings are read per key");
}

fn void every_allowed_get_is_a_known_read() @test
{
	// The allow-list must not grow quietly: each allowed GET is either a
	// settings read or the mapping read.
	foreach (c : protocol::ALLOWED_GET)
	{
		assert(c == 0x30 || protocol::get_setting(c).len, "GET %02X is allowed but never used", c);
	}
	foreach (c : protocol::WRITABLE_SETTINGS)
	{
		bool allowed = false;
		foreach (a : protocol::ALLOWED_SET) if (a == c) allowed = true;
		assert(allowed, "Writable setting %02X is allowed", c);
	}
}

fn void allow_list_checks_every_possible_two_byte_command() @test
{
	int allowed = 0;
	for (int a = 0; a < 256; a++)
	{
		for (int b = 0; b < 256; b++)
		{
			char[2] cmd = { (char)a, (char)b };
			if (!protocol::is_allowed(&cmd)) continue;
			allowed++;
			assert(a == 0x50 || a == 0x51 || a == 0x52, "Only GET, SET and STREAM");
			assert(!(a == 0x50 && b == 0x1A), "Never update mode");
		}
	}
	// Minus one: a bare 51 30 has no output codes to check, so it's refused.
	assert(allowed == protocol::ALLOWED_GET.len + protocol::ALLOWED_SET.len + 1 - 1);
}

fn void encode_setting_inverts_the_decoder_for_defaults() @test
{
	GuitarSettings s = model::defaults();
	assert(protocol::encode_setting(0x2D, &s) == 3, "Haptics level 2 is stored as 03");
	assert(protocol::encode_setting(0x3B, &s) == 0, "Reactive on is stored as 00");
	assert(protocol::encode_setting(0x38, &s) == 0, "D-pad on is stored as 00");
	assert(protocol::encode_setting(0x39, &s) == 0, "1000 Hz is stored as 00");
	assert(protocol::encode_setting(0x35, &s) == 1);
}

fn void replies_record_what_the_guitar_answered() @test
{
	GuitarSettings s = model::defaults();
	GuitarStatus st;
	assert(!st.setting_known[0x2C]);
	protocol::apply_reply(x"D0 2C 01", &s, &st);
	assert(st.setting_known[0x2C]);
	protocol::apply_reply(x"D0 30 01 04 10 23 07", &s, &st);
	assert(st.key_known[3][4] && !st.key_known[3][5] && !st.key_known[2][4]);
	protocol::apply_reply(x"D0 99 01", &s, &st);
	assert(!st.setting_known[0x99], "Unknown replies are not recorded");
	protocol::apply_reply(x"D0 32 70", &s, &st);
	assert(!st.setting_known[0x32], "Nor malformed ones");
}

fn void fully_read_needs_every_setting_and_every_key() @test
{
	GuitarSettings s = model::defaults();
	GuitarStatus st;
	foreach (cmd : protocol::READ_SETTINGS)
	{
		char[6] r = { 0xD0, cmd[1], 0x70, 0x65, 0x90, 0x9A };
		protocol::apply_reply(&r, &s, &st);
	}
	assert(!protocol::fully_read(&st), "Keys still missing");
	foreach (t, id : model::TABLE_IDS)
	{
		for (int k = 0; k < model::PKEY_COUNT; k++)
		{
			char[7] r = { 0xD0, 0x30, 0x01, (char)k, 0x10, 0x23, id };
			protocol::apply_reply(&r, &s, &st);
		}
	}
	assert(protocol::fully_read(&st));
	st.key_known[4][21] = false;
	assert(!protocol::fully_read(&st), "One key is enough to be incomplete");
	st.key_known[4][21] = true;
	st.setting_known[0x41] = false;
	assert(!protocol::fully_read(&st));
}
