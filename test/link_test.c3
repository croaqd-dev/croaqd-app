// Tests for the Bluetooth link (ATT handling, notification queue, command
// framing), driven through a fake guitar on a socket pair. Run with: c3c test
module croaqd::ble::test;
import croaqd::ble, croaqd::testing;

fn void handshake_asks_for_notifications_then_becomes_ready() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link, SETUP_MTU);
	defer { link.close(); g.close(); }

	g.send_pdu(x"03 17 00");            // MTU response: 23
	link.update(0);
	assert(link.mtu == 23, "The smaller MTU wins");
	assert(link.state == SETUP_NOTIFY);
	assert(g.next_pdu() == x"12 0F 00 01 00", "Turns notifications on by writing 01 00 to the CCCD");

	g.send_pdu(x"13");                  // Write response
	link.update(0);
	assert(link.ready());
}

fn void mtu_is_capped_at_what_croaqd_asked_for() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link, SETUP_MTU);
	defer { link.close(); g.close(); }
	g.send_pdu(x"03 00 02");            // 512
	link.update(0);
	assert(link.mtu == ble::WANTED_MTU);
}

fn void refused_notifications_fail_with_a_message() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link, SETUP_NOTIFY);
	defer { link.close(); g.close(); }
	g.send_pdu(x"01 12 0F 00 03");      // Error response: write not permitted
	link.update(0);
	assert(link.state == FAILED);
	assert(link.error.contains("0x03"), "The ATT error code is shown");
	assert(link.fd == -1, "The socket is closed");
}

fn void setup_times_out() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link, SETUP_MTU);
	defer { link.close(); g.close(); }
	link.deadline = 5;
	link.update(4);
	assert(link.state == SETUP_MTU);
	link.update(6);
	assert(link.state == FAILED);
}

fn void notifications_are_queued_in_order() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link);
	defer { link.close(); g.close(); }
	g.notify(x"D0 2C 02");
	g.notify(x"D0 2D 03");
	link.update(0);
	assert(link.pop() == x"D0 2C 02");
	assert(link.pop() == x"D0 2D 03");
	assert(link.pop().len == 0, "Empty when nothing is left");
}

fn void indications_are_confirmed_and_queued() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link);
	defer { link.close(); g.close(); }
	g.send_pdu(x"1D 0E 00 D2 03 01");
	link.update(0);
	assert(g.next_pdu() == x"1E", "An indication must be confirmed");
	assert(link.pop() == x"D2 03 01");
}

fn void answers_the_guitars_mtu_request() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link);
	defer { link.close(); g.close(); }
	g.send_pdu(x"02 F7 00");
	link.update(0);
	assert(g.next_pdu() == x"03 F7 00");
}

fn void unknown_requests_get_an_error_and_commands_are_ignored() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link);
	defer { link.close(); g.close(); }
	g.send_pdu(x"0A 03 00");            // Read request: we host no attributes
	link.update(0);
	assert(g.next_pdu() == x"01 0A 03 00 0A", "Attribute not found");
	g.send_pdu(x"52 03 00 01");         // Write command: no response allowed
	link.update(0);
	assert(g.drain() == 0);
	assert(link.pop().len == 0, "Neither is a notification");
}

fn void empty_notifications_are_dropped() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link);
	defer { link.close(); g.close(); }
	g.send_pdu(x"1B 0E 00");
	link.update(0);
	assert(link.pop().len == 0);
}

fn void long_notifications_are_truncated() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link);
	defer { link.close(); g.close(); }
	char[40] big;
	foreach (i, &b : big) *b = (char)i;
	g.notify(&big);
	link.update(0);
	char[] v = link.pop();
	assert(v.len == ble::MAX_VALUE);
	assert(v == big[:ble::MAX_VALUE]);
}

fn void a_full_queue_drops_new_notifications() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link);
	defer { link.close(); g.close(); }
	for (int i = 0; i < ble::QUEUE_SIZE + 5; i++)
	{
		char[2] v = { 0xD4, (char)i };
		g.notify(&v);
	}
	link.update(0);
	for (int i = 0; i < ble::QUEUE_SIZE; i++)
	{
		char[] v = link.pop();
		assert(v.len == 2 && v[1] == (char)i, "The oldest are kept, in order");
	}
	assert(link.pop().len == 0);
}

fn void queue_wraps_around() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link);
	defer { link.close(); g.close(); }
	for (int round = 0; round < 3; round++)
	{
		for (int i = 0; i < 40; i++)
		{
			char[2] v = { (char)round, (char)i };
			g.notify(&v);
		}
		link.update(0);
		for (int i = 0; i < 40; i++)
		{
			char[] v = link.pop();
			assert(v.len == 2 && v[0] == (char)round && v[1] == (char)i);
		}
	}
}

fn void commands_are_sent_as_write_commands() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link);
	defer { link.close(); g.close(); }
	assert(link.send_command(x"50 2C"));
	assert(g.next_pdu() == x"52 11 00 50 2C", "Write without response to handle 0x0011");
}

fn void commands_need_a_ready_link() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link, SETUP_NOTIFY);
	defer { link.close(); g.close(); }
	assert(!link.send_command(x"50 2C"));
	assert(g.drain() == 0);
}

fn void commands_must_fit_the_mtu() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link);
	defer { link.close(); g.close(); }
	link.mtu = 8;
	assert(link.send_command(x"51 30 01 00 10"), "5 bytes fit an MTU of 8");
	assert(!link.send_command(x"51 30 01 00 10 23"), "6 bytes don't");
	link.mtu = 247;
	char[62] too_long;
	assert(!link.send_command(&too_long), "Never more than the PDU buffer");
	assert(g.drain() == 1);
}

fn void the_guitar_hanging_up_fails_the_link() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link);
	defer link.close();
	g.close();
	link.update(0);
	assert(link.state == FAILED);
	assert(link.error.contains("disconnected"));
	assert(!link.send_command(x"50 2C"));
}

fn void close_forgets_queued_notifications() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link);
	defer g.close();
	g.notify(x"D0 2C 02");
	link.update(0);
	link.close();
	assert(link.state == IDLE && link.fd == -1);
	assert(link.pop().len == 0);
}

fn void a_bad_address_fails_without_a_socket() @test
{
	Link link;
	link.start("not an address", 0);
	assert(link.state == FAILED);
	assert(link.error.contains("not a Bluetooth address"));
	assert(link.fd == -1);
	assert(link.address == "not an address", "The address is kept for the message");
}

fn void idle_and_failed_links_do_nothing() @test
{
	Link link;
	link.update(100);
	assert(link.state == IDLE);
	assert(!link.busy() && !link.ready());
	link.state = FAILED;
	link.update(100);
	assert(link.state == FAILED);
}

fn void parse_address_rejects_malformed_text() @test
{
	char[6] a;
	assert(ble::parse_address(" 12:34:56:78:9A:00 ", &a), "Surrounding spaces are fine");
	assert(a == (char[6]){ 0x00, 0x9A, 0x78, 0x56, 0x34, 0x12 }, "Stored byte-reversed");
	assert(!ble::parse_address("12:34:56:78:9A", &a), "Five parts");
	assert(!ble::parse_address("12:34:56:78:9A:00:11", &a), "Seven parts");
	assert(!ble::parse_address("12:34:56:78:9A:G0", &a), "Not hex");
	assert(!ble::parse_address("12:34:56:78:9A:0", &a), "One digit");
	assert(!ble::parse_address("12:34:56:78:9A:000", &a), "Three digits");
	assert(!ble::parse_address("", &a));
}

fn void a_finished_connection_asks_for_a_bigger_mtu() @test
{
	Link link;
	FakeGuitar g;
	g.attach(&link, CONNECTING);
	defer { link.close(); g.close(); }
	link.update(0);
	assert(link.state == SETUP_MTU);
	assert(g.next_pdu() == x"02 F7 00", "Asks for 247, as the phone app does");
	assert(link.busy());
}

fn void a_connection_that_never_finishes_times_out() @test
{
	Link link;
	link.state = CONNECTING;
	link.fd = -1;
	link.deadline = 5;
	link.update(6);
	assert(link.state == FAILED);
	assert(link.error.contains("didn't answer"));
}

fn void a_retry_wait_reopens_after_its_delay() @test
{
	Link link;
	link.start("bad", 0);              // Sets the address; fails to open
	link.state = RETRY_WAIT;
	link.deadline = 5;
	link.update(4);
	assert(link.state == RETRY_WAIT, "Still waiting");
	link.update(6);
	assert(link.state == FAILED, "Reopened (and the bad address fails again)");
}
