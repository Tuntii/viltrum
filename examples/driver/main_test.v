module main

import net
import time

// The driver runs on the event loop, so these tests serve for real (Linux only: the engine
// is epoll). The key-value service and the app each take a free port.

fn free_addr() string {
	mut l := net.listen_tcp(.ip, '127.0.0.1:0') or { panic(err) }
	a := l.addr() or { panic(err) }
	l.close() or {}
	return a.str()
}

fn start() string {
	mut kv := net.listen_tcp(.ip, '127.0.0.1:0') or { panic(err) }
	kv_at := (kv.addr() or { panic(err) }).str()
	spawn serve_kv(mut kv)
	addr := free_addr()
	mut app := build_app(kv_at)
	spawn app.listen(addr)
	for _ in 0 .. 100 {
		mut c := net.dial_tcp(addr) or {
			time.sleep(10 * time.millisecond)
			continue
		}
		c.close() or {}
		break
	}
	return addr
}

fn get(addr string, path string) string {
	mut c := net.dial_tcp(addr) or { return '' }
	defer {
		c.close() or {}
	}
	c.write_string('GET ${path} HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n') or { return '' }
	mut out := []u8{}
	mut buf := []u8{len: 4096}
	for {
		n := c.read(mut buf) or { break }
		if n == 0 {
			break
		}
		out << buf[..n]
	}
	return out.bytestr()
}

fn test_driver_answers() {
	$if !linux {
		return
	}
	addr := start()
	a := get(addr, '/kv/ada')
	assert a.starts_with('HTTP/1.1 200 '), a
	assert a.ends_with('\r\n\r\nLovelace\n'), a
	assert get(addr, '/kv/nobody').starts_with('HTTP/1.1 404 ')
	assert get(addr, '/kv/no%20way').starts_with('HTTP/1.1 400 ')
	// past the 100 ms park: .timeout, and the late reply is dropped
	assert get(addr, '/kv/slow').starts_with('HTTP/1.1 504 ')
	time.sleep(400 * time.millisecond)
	// the connection to the service still answers in order after the dropped reply
	b := get(addr, '/kv/linus')
	assert b.ends_with('\r\n\r\nTorvalds\n'), b
}
