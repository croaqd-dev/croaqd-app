// fake_guitar.c3: a stand-in guitar for tests, no Bluetooth needed.
//
// A Link normally talks ATT over an L2CAP socket. Here it gets one end of a
// Unix SEQPACKET socket pair instead (same packet semantics), and the test
// plays the guitar on the other end: it reads what croaqd sent and answers
// with notifications, exactly as the real guitar's ATT PDUs look.
module croaqd::testing;
import croaqd::ble, std::io;

const CInt AF_UNIX = 1;
const CInt SOCK_SEQPACKET = 5;
const CInt SOCK_NONBLOCK = 0o4000;

extern fn CInt c_socketpair(CInt domain, CInt type, CInt protocol, CInt* sv) @cname("socketpair");
extern fn long c_send(CInt fd, void* buf, ulong len, CInt flags) @cname("send");
extern fn long c_recv(CInt fd, void* buf, ulong len, CInt flags) @cname("recv");
extern fn CInt c_close(CInt fd) @cname("close");

struct FakeGuitar
{
	CInt fd;              // The guitar's end
	char[512] buf;
}

<*
 Connect `link` to a new fake guitar.
 @param state : "The state to put the link in; READY skips the handshake"
*>
fn void FakeGuitar.attach(&self, Link* link, LinkState state = READY)
{
	CInt[2] sv;
	assert(c_socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_NONBLOCK, 0, &sv) == 0, "socketpair failed");
	link.close();
	link.fd = sv[0];
	link.state = state;
	link.mtu = 247;
	link.deadline = 1e9;
	self.fd = sv[1];
}

fn void FakeGuitar.close(&self)
{
	if (self.fd > 0) c_close(self.fd);
	self.fd = -1;
}

// Send a raw ATT PDU to croaqd.
fn void FakeGuitar.send_pdu(&self, char[] pdu)
{
	assert(c_send(self.fd, pdu.ptr, pdu.len, 0) == (long)pdu.len, "fake guitar send failed");
}

// Send a notification on the guitar's NUS TX handle (0x000E).
fn void FakeGuitar.notify(&self, char[] value)
{
	char[64] pdu;
	pdu[0] = 0x1B;
	pdu[1] = 0x0E;
	pdu[2] = 0x00;
	pdu[3:value.len] = value[..];
	self.send_pdu(pdu[:value.len + 3]);
}

<*
 The next PDU croaqd sent, or an empty slice if there is none.
 @return "Valid until the next call"
*>
fn char[] FakeGuitar.next_pdu(&self)
{
	long n = c_recv(self.fd, &self.buf, self.buf.len, 0);
	if (n <= 0) return {};
	return self.buf[:n];
}

<*
 The next command croaqd wrote to the guitar (the value of an ATT write
 command to handle 0x0011), or an empty slice if there is none.
*>
fn char[] FakeGuitar.next_command(&self)
{
	char[] pdu = self.next_pdu();
	if (!pdu.len) return {};
	assert(pdu.len >= 3 && pdu[0] == 0x52 && pdu[1] == 0x11 && pdu[2] == 0x00, "Commands are ATT write commands to handle 0x0011");
	return pdu[3..];
}

// Count (and discard) every PDU croaqd has sent so far.
fn int FakeGuitar.drain(&self)
{
	int n = 0;
	while (self.next_pdu().len) n++;
	return n;
}
