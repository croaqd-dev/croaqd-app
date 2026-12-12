// att_linux.c3: Bluetooth LE link to the guitar on Linux, using raw ATT.
//
// Why not BlueZ's normal GATT client? During service discovery BlueZ always
// asks for secondary services, the guitar never answers, and BlueZ drops the
// link after 30 s. Android and iOS don't ask, which is why the phone app
// works. So, like our earlier Python probe, we open a raw L2CAP socket on
// the fixed ATT channel and send only what the phone app sends.
//
// Everything is non-blocking: call Link.update() once per frame and the
// connection moves through its states without freezing the window.
//
// Windows and macOS have no raw ATT sockets. There, croaqd builds without the
// socket code and Link.open() reports that connecting is Linux-only for now;
// a WinRT / CoreBluetooth back end would slot in at the $if blocks below.
//
// The attribute handles below were read from the guitar on firmware 3.3.0.
// If a future firmware moves them, connection setup fails at the
// notification step with a clear error, and we add service discovery.
module croaqd::ble;
import std::io, libc;

// --- Linux socket constants (<sys/socket.h>, <bluetooth/l2cap.h>) ---------------
const CInt AF_BLUETOOTH = 31;
const CInt BTPROTO_L2CAP = 0;
const CInt SOCK_SEQPACKET = 5;
const CInt SOCK_NONBLOCK = 0o4000;
const CInt SOCK_CLOEXEC = 0o2000000;
const char BDADDR_LE_PUBLIC = 1;
const ushort ATT_CID = 4;          // Fixed L2CAP channel for ATT
const CInt SOL_SOCKET = 1;
const CInt SO_ERROR = 4;
const CInt EINPROGRESS = 115;
const CInt ENOSYS = 38;            // Seen when the adapter is still busy with a previous link
const CInt EAGAIN = 11;
const short POLLIN = 0x001;
const short POLLOUT = 0x004;
const short POLLERR = 0x008;
const short POLLHUP = 0x010;

struct SockaddrL2   // struct sockaddr_l2
{
	ushort family;
	ushort psm;
	char[6] bdaddr;   // Stored byte-reversed
	ushort cid;
	char bdaddr_type;
}

struct PollFd
{
	CInt fd;
	short events;
	short revents;
}

extern fn CInt sys_socket(CInt domain, CInt type, CInt protocol) @cname("socket");
extern fn CInt sys_bind(CInt fd, void* addr, uint len) @cname("bind");
extern fn CInt sys_connect(CInt fd, void* addr, uint len) @cname("connect");
extern fn CInt sys_poll(PollFd* fds, ulong nfds, CInt timeout) @cname("poll");
extern fn CInt sys_getsockopt(CInt fd, CInt level, CInt name, void* value, uint* len) @cname("getsockopt");
extern fn long sys_send(CInt fd, void* buf, ulong len, CInt flags) @cname("send");
extern fn long sys_recv(CInt fd, void* buf, ulong len, CInt flags) @cname("recv");
extern fn CInt sys_close(CInt fd) @cname("close");

// --- ATT ------------------------------------------------------------------------
const char ATT_ERROR_RSP = 0x01;
const char ATT_MTU_REQ = 0x02;
const char ATT_MTU_RSP = 0x03;
const char ATT_WRITE_REQ = 0x12;
const char ATT_WRITE_RSP = 0x13;
const char ATT_NOTIFY = 0x1B;
const char ATT_INDICATE = 0x1D;
const char ATT_CONFIRM = 0x1E;
const char ATT_WRITE_CMD = 0x52;
const char ATT_ERR_NOT_FOUND = 0x0A;

// Nordic UART Service handles on the guitar (firmware 3.3.0, confirmed).
const ushort WRITE_HANDLE = 0x0011;   // 6E400002, write without response
const ushort NOTIFY_HANDLE = 0x000E;  // 6E400003
const ushort CCCD_HANDLE = 0x000F;    // Its notification switch

const ushort WANTED_MTU = 247;
const double CONNECT_TIMEOUT = 45;    // The kernel gives up after about 20-40 s
const double SETUP_TIMEOUT = 5;
const int MAX_RETRIES = 3;          // Quick retries for local adapter hiccups (ENOSYS)
const double RETRY_DELAY = 1.0;

// --- Link -----------------------------------------------------------------------

enum LinkState
{
	IDLE,          // Not connected
	CONNECTING,    // Waiting for the LE connection
	SETUP_MTU,     // Sent MTU exchange
	SETUP_NOTIFY,  // Sent the notification switch
	READY,         // Commands can be sent
	FAILED,        // See error()
	RETRY_WAIT,    // Waiting a moment before retrying the connection
}

const int QUEUE_SIZE = 64;
const int MAX_VALUE = 32;   // Guitar notifications are 20 bytes

struct Link
{
	LinkState state;
	CInt fd;          // The socket, or 0 / -1 for none (0 is stdin, never ours)
	double deadline;
	ushort mtu;
	char[160] error_buf;
	String error;
	char[32] address_buf;
	String address;
	int retries;

	// Notification values received, oldest first (ring buffer).
	char[MAX_VALUE][QUEUE_SIZE] queue;
	int[QUEUE_SIZE] queue_len;
	int queue_head;
	int queue_count;
}

fn bool Link.busy(&self) => self.state == CONNECTING || self.state == SETUP_MTU || self.state == SETUP_NOTIFY || self.state == RETRY_WAIT;
fn bool Link.ready(&self) => self.state == READY;

fn void Link.fail(&self, String fmt, args...)
{
	self.error = (String)io::bprintf(&self.error_buf, fmt, ...args) ?? "Bluetooth error";
	self.close_socket();
	self.state = FAILED;
}

fn void Link.close_socket(&self)
{
	$if env::LINUX:
	if (self.fd > 0) sys_close(self.fd);
	$endif
	self.fd = -1;
}

// Disconnect and forget everything.
fn void Link.close(&self)
{
	self.close_socket();
	self.state = IDLE;
	self.queue_count = 0;
}

<*
 Parse "AA:BB:CC:DD:EE:FF" into the byte-reversed form Linux uses.
 @return "false if the text is not a Bluetooth address"
*>
fn bool parse_address(String text, char[6]* out)
{
	String[] parts = text.trim().tsplit(":");
	if (parts.len != 6) return false;
	foreach (i, p : parts)
	{
		int? v = p.to_int(16);
		if (catch v) return false;
		if (p.len != 2 || v < 0 || v > 255) return false;
		(*out)[5 - i] = (char)v;
	}
	return true;
}

<*
 Start connecting to the guitar. Must be in config mode (hold CTRL 6-8 s).
 @param address : "The guitar's Bluetooth address, AA:BB:CC:DD:EE:FF"
 @param now : "Current time in seconds"
*>
fn void Link.start(&self, String address, double now)
{
	self.close();
	int n = address.len < self.address_buf.len ? (int)address.len : (int)self.address_buf.len;
	self.address_buf[:n] = address[:n];
	self.address = (String)self.address_buf[:n];
	self.retries = 0;
	self.open(now);
}

// Open the socket and start the LE connection to self.address.
fn void Link.open(&self, double now)
{
	self.close_socket();
	String address = self.address;
	SockaddrL2 remote = { .family = AF_BLUETOOTH, .cid = ATT_CID, .bdaddr_type = BDADDR_LE_PUBLIC };
	bool ok;
	@pool() { ok = parse_address(address, &remote.bdaddr); };
	if (!ok)
	{
		self.fail("\"%s\" is not a Bluetooth address.", address);
		return;
	}

	$if !env::LINUX:
	self.fail("Connecting to the guitar works on Linux only for now. On this system croaqd can open, edit and save .croaqd files.");
	return;
	$else
	self.fd = sys_socket(AF_BLUETOOTH, SOCK_SEQPACKET | SOCK_NONBLOCK | SOCK_CLOEXEC, BTPROTO_L2CAP);
	if (self.fd < 0)
	{
		self.fail("Could not open a Bluetooth socket (error %d). Is Bluetooth turned on?", (int)libc::errno());
		return;
	}

	// Bind to any local adapter, LE public address, ATT channel.
	SockaddrL2 local = { .family = AF_BLUETOOTH, .cid = ATT_CID, .bdaddr_type = BDADDR_LE_PUBLIC };
	if (sys_bind(self.fd, &local, SockaddrL2::size) != 0)
	{
		self.fail("Could not use the Bluetooth adapter (error %d).", (int)libc::errno());
		return;
	}

	if (sys_connect(self.fd, &remote, SockaddrL2::size) != 0 && (int)libc::errno() != EINPROGRESS)
	{
		self.fail("Could not start connecting (error %d). Check the adapter is powered on.", (int)libc::errno());
		return;
	}
	self.state = CONNECTING;
	self.deadline = now + CONNECT_TIMEOUT;
	self.mtu = 23;
	$endif
}

// Drive the connection and collect notifications. Call once per frame.
fn void Link.update(&self, double now)
{
	switch (self.state)
	{
		case IDLE:
		case FAILED:
			return;
		case RETRY_WAIT:
			if (now >= self.deadline) self.open(now);
			return;
		case CONNECTING:
			if (now > self.deadline)
			{
				self.fail("The guitar didn't answer. Hold CTRL for 6 to 8 seconds, then try again.");
				return;
			}
			CInt err = 0;
			$if env::LINUX:
			PollFd p = { .fd = self.fd, .events = POLLOUT };
			if (sys_poll(&p, 1, 0) <= 0) return;   // Still connecting
			uint len = CInt::size;
			sys_getsockopt(self.fd, SOL_SOCKET, SO_ERROR, &err, &len);
			$endif
			if (err == ENOSYS && self.retries < MAX_RETRIES)
			{
				// The adapter wasn't ready (often right after another link closed).
				self.retries++;
				self.close_socket();
				self.state = RETRY_WAIT;
				self.deadline = now + RETRY_DELAY;
				return;
			}
			if (err != 0)
			{
				self.fail("Connection failed (error %d). Hold CTRL for 6 to 8 seconds, then try again.", err);
				return;
			}
			// Connected: ask for a bigger MTU, as the phone app does.
			char[3] mtu_req = { ATT_MTU_REQ, (char)(WANTED_MTU & 0xFF), (char)(WANTED_MTU >> 8) };
			self.send_pdu(&mtu_req);
			self.state = SETUP_MTU;
			self.deadline = now + SETUP_TIMEOUT;
		default:
			if (self.state != READY && now > self.deadline)
			{
				self.fail("The guitar stopped answering during setup.");
				return;
			}
	}
	self.read_all();
}

// Read and handle every PDU waiting on the socket.
fn void Link.read_all(&self)
{
	$if env::LINUX:
	char[512] buf;
	while (self.fd > 0)
	{
		long n = sys_recv(self.fd, &buf, buf.len, 0);
		if (n < 0)
		{
			if ((int)libc::errno() == EAGAIN) return;
			self.fail("The guitar disconnected (error %d).", (int)libc::errno());
			return;
		}
		if (n == 0)
		{
			self.fail("The guitar disconnected.");
			return;
		}
		self.handle_pdu(buf[:n]);
	}
	$endif
}

fn void Link.handle_pdu(&self, char[] pdu)
{
	switch (pdu[0])
	{
		case ATT_MTU_RSP:
			if (pdu.len >= 3)
			{
				ushort server = (ushort)(pdu[1] | (pdu[2] << 8));
				// ATT's minimum MTU is 23; never trust a smaller one.
				self.mtu = server < 23 ? 23 : (server < WANTED_MTU ? server : WANTED_MTU);
			}
			if (self.state == SETUP_MTU) self.enable_notifications();
		case ATT_WRITE_RSP:
			if (self.state == SETUP_NOTIFY) self.state = READY;
		case ATT_ERROR_RSP:
			// A refused MTU exchange just keeps the default MTU of 23.
			if (self.state == SETUP_MTU && pdu.len >= 2 && pdu[1] == ATT_MTU_REQ)
			{
				self.enable_notifications();
			}
			else if (self.state == SETUP_NOTIFY)
			{
				self.fail("The guitar refused notifications (ATT error 0x%02X). Its firmware may differ from 3.3.0.", pdu.len >= 5 ? pdu[4] : 0);
			}
		case ATT_NOTIFY:
		case ATT_INDICATE:
			if (pdu[0] == ATT_INDICATE) self.send_pdu(&&(char[1]){ ATT_CONFIRM });
			if (pdu.len > 3) self.push(pdu[3..]);
		case ATT_MTU_REQ:
			// The guitar may ask us too; answer with our MTU.
			char[3] rsp = { ATT_MTU_RSP, (char)(WANTED_MTU & 0xFF), (char)(WANTED_MTU >> 8) };
			self.send_pdu(&rsp);
		default:
			// Any other request from the guitar: we host no attributes.
			// The error names the handle the request asked about, if any.
			if ((pdu[0] & 0x01) == 0 && pdu[0] != ATT_WRITE_CMD)
			{
				char lo = pdu.len >= 3 ? pdu[1] : 0;
				char hi = pdu.len >= 3 ? pdu[2] : 0;
				char[5] err = { ATT_ERROR_RSP, pdu[0], lo, hi, ATT_ERR_NOT_FOUND };
				self.send_pdu(&err);
			}
	}
}

// Switch notifications on (write 01 00 to the CCCD); the write response
// makes the link READY.
fn void Link.enable_notifications(&self)
{
	char[5] req = { ATT_WRITE_REQ, (char)(CCCD_HANDLE & 0xFF), (char)(CCCD_HANDLE >> 8), 0x01, 0x00 };
	self.send_pdu(&req);
	self.state = SETUP_NOTIFY;
}

fn void Link.send_pdu(&self, char[] pdu)
{
	$if env::LINUX:
	if (self.fd > 0) sys_send(self.fd, pdu.ptr, pdu.len, 0);
	$endif
}

fn void Link.push(&self, char[] value)
{
	if (self.queue_count == QUEUE_SIZE) return;   // Full: drop (only sensor frames flood)
	int slot = (self.queue_head + self.queue_count) % QUEUE_SIZE;
	int n = (int)(value.len < MAX_VALUE ? value.len : MAX_VALUE);
	self.queue[slot][:n] = value[:n];
	self.queue_len[slot] = n;
	self.queue_count++;
}

<*
 Take the oldest notification value.
 @return "The value, valid until the next update(), or an empty slice"
*>
fn char[] Link.pop(&self)
{
	if (self.queue_count == 0) return {};
	int slot = self.queue_head;
	self.queue_head = (self.queue_head + 1) % QUEUE_SIZE;
	self.queue_count--;
	return self.queue[slot][:self.queue_len[slot]];
}

<*
 Send a command to the guitar (write without response, as the app does).
 @return "false if not connected"
*>
fn bool Link.send_command(&self, char[] command)
{
	if (self.state != READY) return false;
	char[64] pdu;
	// A write without response carries at most MTU - 3 bytes of value.
	if (command.len + 3 > pdu.len || command.len + 3 > self.mtu) return false;
	pdu[0] = ATT_WRITE_CMD;
	pdu[1] = (char)(WRITE_HANDLE & 0xFF);
	pdu[2] = (char)(WRITE_HANDLE >> 8);
	pdu[3:command.len] = command[..];
	self.send_pdu(pdu[:command.len + 3]);
	return true;
}
