// session.c3: talks to a connected guitar one command at a time.
//
// The guitar answers each GET with one notification, about 50-120 ms later,
// and each SET with an echo (D1 + the command). The session keeps a queue of
// commands, sends the next one when the previous reply arrives (or after a
// timeout), and applies every reply to two copies of the settings: the
// app's (what's on screen) and the mirror (what the guitar is known to hold).
//
// Safety: every command is checked with protocol::is_allowed() when queued
// and again just before it is sent, so croaqd can never emit 50 1A
// (firmware update mode) or any other command outside the allow-list.
//
// Writes are checked: a mapping write must be echoed exactly, and a setting
// write is followed by a GET whose value must match. If either fails, the
// write is counted as failed and the guitar's real value ends up on screen.
//
// A read that gets no reply is sent again (up to MAX_TRIES times in all), at
// the back of the queue. GuitarStatus records which values the guitar
// actually answered, so a read that never succeeds is never mistaken for one.
module croaqd::session;
import croaqd::ble, croaqd::protocol, croaqd::model;

const double REPLY_TIMEOUT = 0.6;
const int MAX_PENDING = 256;
const int MAX_COMMAND = 8;
const int MAX_TRIES = 3;        // A read that gets no reply is sent up to this many times

// What finishing a queued command means.
const int TAG_NONE = -1;
const int TAG_SETTINGS = 100;   // Last of the settings reads
const int TAG_WRITE = 200;      // A mapping write (the echo confirms it)
const int TAG_SET = 201;        // A setting write (the verify read confirms it)
const int TAG_VERIFY = 202;     // The read that checks a setting write
// 0 .. TABLE_COUNT-1: last read of that mapping table

struct Pending
{
	char[MAX_COMMAND] bytes;
	int len;
	bool expect_reply;   // Wait for a reply before sending the next command
	int tag;
	int expect;          // TAG_VERIFY: the raw value the write set
	int tries;           // Times this command has been sent before
}

struct Session
{
	Link link;
	Pending[MAX_PENDING] queue;
	int head;
	int count;

	bool waiting;
	Pending sent;          // The command waiting for its reply
	double waiting_since;

	int timeouts;          // Replies that never came, for diagnostics
	int refused;           // Commands dropped by the allow-list
	bool stream_started;

	int writes_queued;     // Writes since connecting
	int writes_confirmed;
	int writes_failed;
}

fn void Session.reset(&self)
{
	self.count = 0;
	self.waiting = false;
	self.timeouts = 0;
	self.refused = 0;
	self.stream_started = false;
	self.writes_queued = 0;
	self.writes_confirmed = 0;
	self.writes_failed = 0;
}

fn void Session.connect(&self, String address, double now)
{
	self.reset();
	self.link.start(address, now);
}

fn void Session.disconnect(&self)
{
	self.link.close();
	self.reset();
}

fn bool Session.connected(&self) => self.link.ready();

// Commands still to send or answer.
fn int Session.remaining(&self) => self.count + (self.waiting ? 1 : 0);

// Writes not yet confirmed or failed.
fn int Session.writes_pending(&self) => self.writes_queued - self.writes_confirmed - self.writes_failed;

fn bool Session.queue_command(&self, char[] bytes, bool expect_reply, int tag = TAG_NONE, int expect = 0)
{
	if (!protocol::is_allowed(bytes))
	{
		self.refused++;
		return false;
	}
	if (self.count == MAX_PENDING || bytes.len > MAX_COMMAND) return false;
	Pending* p = &self.queue[(self.head + self.count) % MAX_PENDING];
	p.bytes[:bytes.len] = bytes[..];
	p.len = (int)bytes.len;
	p.expect_reply = expect_reply;
	p.tag = tag;
	p.expect = expect;
	p.tries = 0;
	self.count++;
	return true;
}

// Is this a plain read that can safely be sent again? (Not a write, and not
// a write's verify read, whose timeout decides that write's outcome.)
fn bool Pending.can_retry(&self)
{
	return self.expect_reply && self.len >= 2 && self.bytes[0] == protocol::GET
		&& self.tag != TAG_VERIFY && self.tries + 1 < MAX_TRIES;
}

// Put a read that timed out back at the end of the queue.
fn bool Session.retry(&self, Pending* p)
{
	if (self.count == MAX_PENDING) return false;
	Pending* slot = &self.queue[(self.head + self.count) % MAX_PENDING];
	*slot = *p;
	slot.tries++;
	self.count++;
	return true;
}

// Read every setting the protocol knows how to read.
fn void Session.read_settings(&self)
{
	foreach (i, cmd : protocol::READ_SETTINGS)
	{
		self.queue_command(cmd, true, i == protocol::READ_SETTINGS.len - 1 ? TAG_SETTINGS : TAG_NONE);
	}
}

// Read all 22 keys of one mapping table (index into model::TABLE_IDS).
fn void Session.read_table(&self, int table)
{
	for (int k = 0; k < model::PKEY_COUNT; k++)
	{
		char[7] cmd = protocol::get_mapping((char)k, model::TABLE_IDS[table]);
		self.queue_command(&cmd, true, k == model::PKEY_COUNT - 1 ? table : TAG_NONE);
	}
}

// Write one key of one mapping table (index into model::TABLE_IDS).
fn bool Session.write_mapping(&self, int table, int pkey, char func1, char func2)
{
	char[7] cmd = protocol::set_mapping((char)pkey, func1, func2, model::TABLE_IDS[table]);
	if (!self.queue_command(&cmd, true, TAG_WRITE)) return false;
	self.writes_queued++;
	return true;
}

// Write one setting (51 <cmd> <raw>), then read it back to check it.
fn bool Session.write_setting(&self, char cmd, char raw)
{
	char[3] set = protocol::set_setting(cmd, raw);
	char[] get = protocol::get_setting(cmd);
	if (!get.len || self.count + 2 > MAX_PENDING) return false;
	if (!self.queue_command(&set, true, TAG_SET)) return false;
	self.queue_command(get, true, TAG_VERIFY, raw);
	self.writes_queued++;
	return true;
}

// Put both tilt limits back to the firmware default (+/-6800 raw, about
// 57 degrees), then read them back.
fn void Session.reset_tilt_limits(&self)
{
	self.queue_command(x"51 34 01", true);
	self.queue_command(x"51 34 00", true);
	self.queue_command(x"50 32", true);
}

// Restore factory settings. The caller re-reads everything afterwards.
fn void Session.factory_reset(&self)
{
	self.queue_command(x"51 15", true);
}

// Start the motion sensor stream (stops by itself on disconnect).
fn void Session.start_stream(&self)
{
	if (self.stream_started) return;
	self.queue_command(protocol::START_STREAM, false);
	self.stream_started = true;
}

fn void Session.finish(&self, int tag, GuitarStatus* st)
{
	if (tag == TAG_SETTINGS) st.settings_read = true;
	if (tag >= 0 && tag < model::TABLE_COUNT) st.table_read[tag] = true;
}

// Does this notification answer the command we're waiting for?
fn bool Session.answers(&self, char[] v)
{
	char[] cmd = self.sent.bytes[:self.sent.len];
	if (cmd[0] == protocol::SET) return protocol::is_set_echo(v, cmd);
	return protocol::is_get_reply(v) && protocol::reply_command(v) == cmd[1];
}

// A write wasn't confirmed: read the value back so both copies show the truth.
fn void Session.write_failed(&self)
{
	self.writes_failed++;
	char[] cmd = self.sent.bytes[:self.sent.len];
	char[7] get = protocol::get_mapping(cmd[3], cmd[6]);
	self.queue_command(&get, true);
}

// Call once per frame. Replies go to the app's settings and to the mirror.
fn void Session.update(&self, double now, GuitarSettings* s, GuitarSettings* mirror, GuitarStatus* st)
{
	self.link.update(now);
	if (!self.link.ready())
	{
		self.waiting = false;
		return;
	}

	// Handle everything the guitar sent.
	while (true)
	{
		char[] v = self.link.pop();
		if (!v.len) break;
		float pitch;
		if (protocol::decode_pitch(v, &pitch))
		{
			st.pitch = pitch;
			st.pitch_valid = true;
			continue;
		}
		protocol::apply_reply(v, s, st);
		protocol::apply_reply(v, mirror, st);
		if (!self.waiting || !self.answers(v)) continue;
		self.waiting = false;
		switch (self.sent.tag)
		{
			case TAG_WRITE:
				self.writes_confirmed++;
			case TAG_VERIFY:
				if (v.len >= 3 && v[2] == (char)self.sent.expect)
				{
					self.writes_confirmed++;
				}
				else
				{
					self.writes_failed++;
				}
		}
		self.finish(self.sent.tag, st);
	}

	if (self.waiting && now - self.waiting_since > REPLY_TIMEOUT)
	{
		self.waiting = false;
		self.timeouts++;
		// A plain read is asked again; it finishes when its last attempt does.
		bool retried = self.sent.can_retry() && self.retry(&self.sent);
		if (!retried)
		{
			switch (self.sent.tag)
			{
				case TAG_WRITE:
					self.write_failed();
				case TAG_SET:
					break;   // No echo. The verify read that follows decides the outcome.
				case TAG_VERIFY:
					self.writes_failed++;
			}
			self.finish(self.sent.tag, st);
		}
	}

	// Send the next command.
	while (!self.waiting && self.count > 0)
	{
		Pending* p = &self.queue[self.head];
		self.head = (self.head + 1) % MAX_PENDING;
		self.count--;
		char[] bytes = p.bytes[:p.len];
		if (!protocol::is_allowed(bytes))
		{
			// Can't happen (checked when queued), but never send it anyway.
			self.refused++;
			continue;
		}
		self.link.send_command(bytes);
		if (p.expect_reply)
		{
			self.waiting = true;
			self.sent = *p;
			self.waiting_since = now;
		}
		else
		{
			self.finish(p.tag, st);
		}
	}
}
