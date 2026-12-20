module main

import net
import time
import viltrum
import viltrum.driver

fn C.send(fd i32, buf voidptr, len usize, flags i32) i32
fn C.recv(fd i32, buf voidptr, len usize, flags i32) i32

// A driver: a client viltrum does not ship, on the workers' event loops (docs/driver.md).
// /kv/:key asks a small key-value service for the key and answers with its value, 404
// when it has none, 504 when the service is slow and 503 or 502 when it is down. The
// service runs in this process, on a thread of its own, so the example needs nothing else.

const kv_addr = '127.0.0.1:7389'
const kv_data = {
	'ada':   'Lovelace'
	'linus': 'Torvalds'
}

fn main() {
	mut l := net.listen_tcp(.ip, kv_addr) or { panic(err) }
	spawn serve_kv(mut l)
	mut app := build_app(kv_addr)
	app.listen('127.0.0.1:8089') or { panic(err) }
}

fn build_app(addr string) &viltrum.App {
	mut app := viltrum.new()
	// the factory runs once per worker, on that worker, before it serves
	kv := app.driver(fn [addr] (mut io driver.DriverIo) !driver.Driver {
		mut d := &KvDriver{
			addr: addr
		}
		d.dial(mut io) // a service that is not up yet is dialed again from tick
		return d
	})
	app.get('/kv/:key', fn [kv] (mut c viltrum.Ctx) {
		key := c.param('key') or { '' }
		// the key goes into a line of the service's protocol: letters and digits only
		if key.len == 0 || key.len > 64 || !key.bytes().all(it.is_alnum()) {
			c.text(400, 'a key is 1 to 64 letters or digits\n')
			return
		}
		mut d := c.driver(kv) // this worker's KvDriver
		if mut d is KvDriver {
			if d.fd < 0 {
				c.text(503, 'the key-value service is down\n')
				return
			}
			// the request waits without holding the worker; the driver id rides in arg
			t := c.park(100, on_value, u64(kv.id))
			d.get(t, key)
		}
	})
	return app
}

// on_value runs on the worker that parked, once the driver resumed the ticket or the
// 100 ms ran out. The request is gone by now: what it needs comes in arg and c.resumed().
fn on_value(mut c viltrum.Ctx, id u64) {
	r := c.resumed()
	match r.err {
		.timeout {
			c.text(504, 'the key-value service did not answer in time\n')
			return
		}
		.closed {
			c.text(502, 'the key-value service went away\n')
			return
		}
		.none {}
	}

	mut d := c.driver(driver.DriverId{ id: int(id) })
	if mut d is KvDriver {
		// a resumed value is one u64: here an index into this turn's replies
		reply := d.replies[int(r.val)]
		if reply.starts_with('+') {
			c.text(200, '${reply[1..]}\n')
		} else {
			c.text(404, 'no such key\n')
		}
	}
}

// KvDriver is one worker's client: a connection to the service, the tickets of the
// requests sent on it oldest first (the service answers in order), and this turn's
// replies. It runs only on its worker, so nothing in it needs a lock.
struct KvDriver {
	addr string
mut:
	conn     &net.TcpConn = unsafe { nil }
	fd       int          = -1
	armed    bool            // watched for writable: out has bytes the socket did not take
	out      []u8            // requests not yet sent
	inb      []u8            // the start of a reply line not read whole yet
	waiting  []driver.Ticket // one per request sent or queued, oldest first
	replies  []string        // this turn's replies; tick empties it
	retry_at u64             // when to dial again, after the service went away
}

// get queues `GET key` and sends what the socket takes; whatever is left goes out from
// readable and writable. A driver that keeps its io can instead send once per turn
// from tick (docs/driver.md, "Writing").
fn (mut d KvDriver) get(t driver.Ticket, key string) {
	d.waiting << t
	d.out << 'GET ${key}\n'.bytes()
	d.flush()
}

// flush sends what it can. An error other than a full socket is left for readable,
// which sees the connection end and fails the requests waiting on it.
fn (mut d KvDriver) flush() {
	for d.out.len > 0 {
		n := C.send(i32(d.fd), d.out.data, usize(d.out.len), 0)
		if n <= 0 {
			return
		}
		d.out.delete_many(0, n)
	}
}

// arm watches the socket for writable only while out has bytes left: a socket with
// room is writable all the time, and watching it then would wake the loop every turn.
fn (mut d KvDriver) arm(mut io driver.DriverIo) {
	want := d.out.len > 0
	if want != d.armed {
		io.watch(d.fd, true, want)
		d.armed = want
	}
}

fn (mut d KvDriver) readable(mut io driver.DriverIo, fd int) {
	mut buf := [4096]u8{}
	mut ended := false
	for {
		n := C.recv(i32(fd), &buf[0], usize(buf.len), 0)
		if n > 0 {
			d.inb << buf[..n]
			continue
		}
		if n < 0 && C.errno == C.EINTR {
			continue
		}
		// 0: the service closed the connection; anything but EAGAIN: it broke
		ended = n == 0 || C.errno != C.EAGAIN
		break
	}
	// the whole replies read before the end still answer their requests
	mut start := 0
	for i, b in d.inb {
		if b != `\n` {
			continue
		}
		if d.waiting.len == 0 {
			d.lost(mut io) // a reply nobody asked for: nothing on this connection can be trusted
			return
		}
		t := d.waiting[0]
		d.waiting.delete(0)
		d.replies << d.inb[start..i].bytestr()
		io.resume(t, u64(d.replies.len - 1))
		start = i + 1
	}
	d.inb.delete_many(0, start)
	if d.replies.len > 0 {
		io.wake_at(0) // tick this turn, after the callbacks have read their replies
	}
	if ended {
		d.lost(mut io)
		return
	}
	d.flush()
	d.arm(mut io)
}

fn (mut d KvDriver) writable(mut io driver.DriverIo, fd int) {
	d.flush()
	d.arm(mut io)
}

// tick runs after this turn's resumes: every callback that wanted a reply has read it,
// so the table starts over. A stale ticket (its request timed out or its client left)
// was dropped by the engine and its reply goes with the rest.
fn (mut d KvDriver) tick(mut io driver.DriverIo, now u64) {
	d.replies.clear()
	if d.fd < 0 {
		if now >= d.retry_at {
			d.dial(mut io)
		}
		if d.fd < 0 {
			d.retry_at = now + 1_000_000_000
			io.wake_at(d.retry_at)
		}
	}
}

fn (mut d KvDriver) close(mut io driver.DriverIo) {
	if d.fd >= 0 {
		io.unwatch(d.fd)
		d.conn.close() or {}
		d.fd = -1
	}
}

fn (mut d KvDriver) dial(mut io driver.DriverIo) {
	// shortcut: dial_tcp blocks this worker while it connects, fine for a service on this
	// host; a remote one wants a non-blocking connect watched for writable
	mut conn := net.dial_tcp(d.addr) or { return }
	net.set_blocking(conn.sock.handle, false) or {
		conn.close() or {}
		return
	}
	d.conn = conn
	d.fd = conn.sock.handle
	io.watch(d.fd, true, false)
}

// lost fails every request waiting on the connection with .closed and closes it; tick
// dials again a second later.
fn (mut d KvDriver) lost(mut io driver.DriverIo) {
	for t in d.waiting {
		io.resume_err(t, .closed)
	}
	d.waiting.clear()
	d.out.clear()
	d.inb.clear()
	d.close(mut io)
	d.armed = false
	d.retry_at = time.sys_mono_now() + 1_000_000_000
	io.wake_at(0) // tick empties this turn's replies, then waits for retry_at
}

// serve_kv is the key-value service: a line protocol on its own threads, standing in for
// a cache or a database. `GET key` answers `+value` or `-`; the key `slow` answers after
// 300 ms, past the handler's 100 ms.
fn serve_kv(mut l net.TcpListener) {
	for {
		mut conn := l.accept() or { continue }
		spawn kv_conn(mut conn)
	}
}

fn kv_conn(mut conn net.TcpConn) {
	defer {
		conn.close() or {}
	}
	for {
		line := conn.read_line()
		if line == '' {
			return
		}
		key := line.trim_space().all_after('GET ')
		if key == 'slow' {
			time.sleep(300 * time.millisecond)
		}
		reply := if v := kv_data[key] { '+${v}\n' } else { '-\n' }
		conn.write_string(reply) or { return }
	}
}
