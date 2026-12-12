// Protocol decoder tests, using real replies captured from the guitar on
// 2026-12-09 (firmware 3.3.0). Run with: c3c test
module croaqd::protocol::test;
import croaqd::protocol, croaqd::model, croaqd::ble, croaqd::session, std::math;

fn void decodes_settings_readback() @test
{
	GuitarSettings s = model::defaults();
	GuitarStatus st;
	assert(protocol::apply_reply(x"D0 2C 02 28 01 00", &s, &st));
	assert(s.strum_sensitivity == 2, "Strum level 3 is stored as 02");
	assert(protocol::apply_reply(x"D0 2D 03", &s, &st));
	assert(s.strum_haptics == 2, "Haptics level 2 reads as 03");
	assert(protocol::apply_reply(x"D0 2F 01", &s, &st));
	assert(s.led_preset == 1, "01 is White");
	assert(protocol::apply_reply(x"D0 3B 00", &s, &st));
	assert(s.reactive_lighting, "00 means reactive lighting is on");
	assert(protocol::apply_reply(x"D0 38 00", &s, &st));
	assert(s.dpad_enabled, "00 means the D-pad is enabled");
	assert(protocol::apply_reply(x"D0 39 00", &s, &st));
	assert(s.polling_rate == 3, "00 is 1000 Hz");
	assert(protocol::apply_reply(x"D0 3C 01", &s, &st));
	assert(s.tune_preset == 1, "Preset 2 reads as 01");
	assert(protocol::apply_reply(x"D0 41 00", &s, &st));
	assert(s.neck_mode == 0, "00 is GH");
}

fn void decodes_tilt_angles() @test
{
	GuitarSettings s;
	GuitarStatus st;
	s.tilt_up_angle = 0;
	s.tilt_down_angle = 0;
	assert(protocol::apply_reply(x"D0 32 70 65 90 9A", &s, &st));
	assert(s.tilt_up_angle == 57 && s.tilt_down_angle == 57, "Default thresholds are +/-57 degrees");
}

fn void decodes_mapping_reply() @test
{
	GuitarSettings s = model::defaults();
	GuitarStatus st;
	// Table 5, Tilt Up (pkey 10) -> 0x03, second output none.
	assert(protocol::apply_reply(x"D0 30 01 0A 03 23 05", &s, &st));
	assert(s.mapping[1][10] == 0x03);
	assert(s.mapping2[1][10] == 0x23);
	assert(s.mapping[0][10] == 0x0E, "Other tables are untouched");
}

fn void builds_mapping_get() @test
{
	char[7] cmd = protocol::get_mapping(10, 5);
	assert(cmd == x"50 30 00 0A 00 00 05");
}

fn void ignores_other_frames() @test
{
	GuitarSettings s = model::defaults();
	GuitarStatus st;
	assert(!protocol::apply_reply(x"D1 2E", &s, &st));
	assert(!protocol::apply_reply(x"D0", &s, &st));
	assert(!protocol::apply_reply(x"D0 32 70", &s, &st), "Short tilt reply is rejected");
}

fn void decodes_pitch_from_sensor_frame() @test
{
	// Across-body accel +7200, along-neck accel -2620: neck about 20 degrees up.
	char[14] frame = x"D4 04 20 9C 00 80 C4 75 00 80 00 80 00 80";
	float pitch;
	assert(protocol::decode_pitch(&frame, &pitch));
	assert(math::abs(pitch - 20.0f) < 0.5f, "Pitch should be about 20 degrees");
}

fn void parses_bluetooth_address() @test
{
	char[6] raw;
	@pool()
	{
		assert(ble::parse_address("12:34:56:78:9A:00", &raw));
		assert(raw == x"00 9A 78 56 34 12", "Linux stores the address byte-reversed");
		assert(!ble::parse_address("12:34:56:78:9A", &raw));
		assert(!ble::parse_address("hello", &raw));
	};
}

fn void builds_mapping_set() @test
{
	// Confirmed on hardware: map Green Fret (00) to LT (09) in table 5.
	char[7] cmd = protocol::set_mapping(0x00, 0x09, 0x00, 0x05);
	char[7] want = x"51 30 01 00 09 00 05";
	assert(mem::equals(&cmd, &want, 1));
}

fn void matches_set_echo_and_applies_it() @test
{
	char[7] cmd = protocol::set_mapping(0x03, 0x1B, 0x00, 0x06);
	char[] echo = x"D1 30 01 03 1B 00 06";
	assert(protocol::is_set_echo(echo, &cmd), "The exact echo confirms the write");
	assert(!protocol::is_set_echo(x"D1 30 01 03 1B 00 05", &cmd), "A different table is not our echo");
	assert(!protocol::is_set_echo(x"D0 30 01 03 1B 00 06", &cmd), "A GET reply is not an ack");

	GuitarSettings s = model::defaults();
	GuitarStatus st;
	assert(protocol::apply_reply(echo, &s, &st));
	assert(s.mapping[2][3] == 0x1B, "Table 6 is index 2");
	assert(!protocol::apply_reply(x"D1 2C 02", &s, &st), "Other SET acks are not applied");
}

fn void never_allows_update_mode_or_unknown_commands() @test
{
	assert(!protocol::is_allowed(x"50 1A"), "50 1A writes the firmware-update flag to flash");
	assert(!protocol::is_allowed(x"50 1A 00"));
	assert(!protocol::is_allowed(x"51 1A"));
	assert(!protocol::is_allowed(x"51 36 00"), "Closes Bluetooth Classic");
	assert(!protocol::is_allowed(x"51 3E 01"), "Neck firmware upload");
	assert(!protocol::is_allowed(x"51 40 00"), "Reserved memory");
	assert(!protocol::is_allowed(x"51 2C 02 28 01 00"), "Strum write format not pinned down");
	assert(!protocol::is_allowed(x"52 01"), "Other test modes");
	assert(!protocol::is_allowed(x"21 00 09 07"), "OTA / system channel");
	assert(!protocol::is_allowed(x"50"));
	assert(!protocol::is_allowed({}));

	foreach (cmd : protocol::READ_SETTINGS) assert(protocol::is_allowed(cmd), "Every settings read is allowed");
	assert(protocol::is_allowed(x"52 03"));
	assert(protocol::is_allowed(x"51 30 01 00 10 23 05"));
	assert(protocol::is_allowed(x"51 15"));
	assert(protocol::is_allowed(x"51 34 01"));
}

fn void session_refuses_update_mode() @test
{
	Session s;
	assert(!s.queue_command(x"50 1A", true));
	assert(s.count == 0 && s.refused == 1);
	assert(s.queue_command(x"50 2E", true));
	assert(s.count == 1);
}

fn void setting_writes_round_trip() @test
{
	foreach (cmd : protocol::WRITABLE_SETTINGS)
	{
		char[3] set = protocol::set_setting(cmd, 0);
		assert(protocol::is_allowed(&set), "Writable settings can be sent");
		assert(protocol::get_setting(cmd).len, "Writable settings can be read back");
	}
	// For every raw value each setting can hold, decoding then encoding
	// gives the same byte back, so a write sends exactly what was read.
	char[] raw_max = x"05 04 01 01 01 03 04 01";
	foreach (i, cmd : protocol::WRITABLE_SETTINGS)
	{
		int lowest = cmd == 0x2D ? 1 : 0;   // Haptics: Off reads as 01 (?)
		for (int v = lowest; v <= raw_max[i]; v++)
		{
			GuitarSettings s = model::defaults();
			GuitarStatus st;
			char[3] reply = { protocol::REPLY_GET, cmd, (char)v };
			assert(protocol::apply_reply(&reply, &s, &st));
			assert(protocol::encode_setting(cmd, &s) == v, "Round trip failed");
		}
	}
	GuitarSettings s;
	assert(protocol::encode_setting(0x2C, &s) == -1, "Strum is not writable");
	assert(protocol::encode_setting(0x1A, &s) == -1);
}
