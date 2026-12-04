module engine

import net
import time
import viltrum.http1
import viltrum.router

fn h_source_hello(mut c http1.Ctx) {
	c.text(200, c.path())
}

fn make_source_router() &router.Router {
	mut r := &router.Router{}
	r.add(.get, '/p/*rest', [http1.Handler(h_source_hello)]) or { panic(err) }
	return r
}

fn free_addr() string {
	mut l := net.listen_tcp(.ip, '127.0.0.1:0') or { panic(err) }
	a := l.addr() or { panic(err) }
	s := a.str()
	l.close() or {}
	return s
}

fn start(opts Options) (string, &Stop) {
	addr := free_addr()
	mut stop := new_stop()
	o := Options{
		...opts
		workers:        2
		handle_signals: false
		stop:           stop
		send_date:      false
	}
	r := make_source_router()
	ls := [Listener{
		addr:  addr
		http2: false
	}]
	spawn fn [ls, r, o] () {
		serve_listeners(ls, r, o) or { eprintln(err) }
	}()
	for _ in 0 .. 100 {
		mut c := net.dial_tcp(addr) or {
			time.sleep(20 * time.millisecond)
			continue
		}
		c.close() or {}
		break
	}
	time.sleep(50 * time.millisecond)
	return addr, stop
}

fn dial(addr string) &net.TcpConn {
	mut c := net.dial_tcp(addr) or { panic(err) }
	c.set_read_timeout(5 * time.second)
	c.set_write_timeout(5 * time.second)
	return c
}

struct Reader {
mut:
	buf []u8
}

fn (mut r Reader) fill(mut conn net.TcpConn) ! {
	mut tmp := []u8{len: 64 * 1024}
	n := conn.read(mut tmp)!
	if n <= 0 {
		return error('eof')
	}
	r.buf << tmp[..n]
}

fn head_end(b []u8) int {
	for i := 0; i + 3 < b.len; i++ {
		if b[i] == `\r` && b[i + 1] == `\n` && b[i + 2] == `\r` && b[i + 3] == `\n` {
			return i + 4
		}
	}
	return -1
}

fn (mut r Reader) response(mut conn net.TcpConn) !(int, string) {
	for {
		end := head_end(r.buf)
		if end < 0 {
			r.fill(mut conn)!
			continue
		}
		cl := http1.header_value(r.buf[..end], 'content-length')
		n := if cl.found() { r.buf[cl.start..cl.start + cl.len].bytestr().int() } else { 0 }
		if r.buf.len < end + n {
			r.fill(mut conn)!
			continue
		}
		status := r.buf[9..12].bytestr().int()
		body := r.buf[end..end + n].bytestr()
		r.buf = r.buf[end + n..].clone()
		return status, body
	}
	return error('unreachable')
}

fn test_source_http_together() {
	mut fired := i64(0)
	mut read_n := i64(0)
	mut proto := &ProofWorker{
		window:       5_000_000
		shared_fired: &fired
		shared_read:  &read_n
	}
	mut opts := Options{}
	opts.attach(proto)

	addr, mut stop := start(opts)
	defer {
		stop.request()
	}

	mut c := dial(addr)
	c.write('GET /p/hello HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n'.bytes()) or { panic(err) }
	mut r := Reader{}
	st, body := r.response(mut c) or { panic(err) }
	assert st == 200
	assert body == '/p/hello'
	c.close() or {}

	time.sleep(50 * time.millisecond)

	mut c2 := dial(addr)
	c2.write('GET /p/world HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n'.bytes()) or { panic(err) }
	mut r2 := Reader{}
	st2, body2 := r2.response(mut c2) or { panic(err) }
	assert st2 == 200
	assert body2 == '/p/world'
	c2.close() or {}

	assert fired > 0
	assert read_n > 0
}

fn test_source_http_perf_not_regressed() {
	// Baseline: no Source, 100 requests.
	addr0, mut stop0 := start(Options{})
	defer {
		stop0.request()
	}
	mut sw0 := time.new_stopwatch()
	for i in 0 .. 100 {
		mut c := dial(addr0)
		c.write('GET /p/${i} HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n'.bytes()) or { panic(err) }
		mut r := Reader{}
		st, body := r.response(mut c) or { panic(err) }
		assert st == 200
		assert body == '/p/${i}'
		c.close() or {}
	}
	base_ms := sw0.elapsed().milliseconds()

	// With Source attached, same 100 requests.
	mut fired := i64(0)
	mut proto := &ProofWorker{
		window:       5_000_000
		shared_fired: &fired
	}
	mut opts := Options{}
	opts.attach(proto)
	addr1, mut stop1 := start(opts)
	defer {
		stop1.request()
	}
	mut sw1 := time.new_stopwatch()
	for i in 0 .. 100 {
		mut c := dial(addr1)
		c.write('GET /p/${i} HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n'.bytes()) or { panic(err) }
		mut r := Reader{}
		st, body := r.response(mut c) or { panic(err) }
		assert st == 200
		assert body == '/p/${i}'
		c.close() or {}
	}
	with_ms := sw1.elapsed().milliseconds()

	// Loose on purpose so CI doesn't flake: attach must not make HTTP
	// catastrophically slower, and the Source must still have fired.
	assert with_ms < base_ms * 3 + 1000
	assert fired > 0
}

fn test_source_batching_coalesces_reads() {
	// 100 bytes written at once are drained in one on_readable call.
	// One syscall for N events in the window, not N syscalls.
	mut fds := [2]int{}
	assert C.pipe(&fds[0]) == 0
	mut w := &ProofWorker{
		fd_read:  fds[0]
		fd_write: fds[1]
		window:   i64(1_000_000)
		next:     0
	}
	assert C.write(w.fd_write, 'x'.repeat(100).str, 100) == 100

	mut l := &Loop{
		epfd:  C.epoll_create1(0)
		stop:  unsafe { nil }
		count: unsafe { nil }
	}
	w.on_readable(mut l, w.fd_read)
	assert w.read_n == 1
	C.close(w.fd_read)
	C.close(w.fd_write)
	C.close(l.epfd)
}