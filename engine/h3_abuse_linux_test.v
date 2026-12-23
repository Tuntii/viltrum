module engine

import arrays
import os
import rand
import viltrum.http1
import viltrum.http2
import viltrum.router

// What one HTTP/3 client, or a stranger sending datagrams, can make a worker hold or do:
// each test feeds a connection the way QUIC packets would and checks a bound.

struct C.sockaddr_storage {}

fn abuse_quic() &Quic {
	mut r := &router.Router{}
	r.add(.get, '/', [
		fn (mut c http1.Ctx) {
			c.text(200, 'ok')
		},
	]) or { panic(err) }
	r.add(.post, '/', [
		fn (mut c http1.Ctx) {
			c.text(200, '${c.body().len}')
		},
	]) or { panic(err) }
	mut w := new_worker(r, Options{ send_date: false }, 0)
	mut q := new_quic(w, &ConnCount{
		quic_load: [i64(0)]
	}, 0)
	q.fds = [-1]
	q.salt = 0x5eed_5eed_5eed_5eed
	q.now = 1_000_000_000_000
	return q
}

// abuse_conn is a connection past its handshake, its packets sealed with fixed keys and
// sent to no socket.
fn abuse_conn(mut q Quic) &QuicConn {
	mut c := &QuicConn{
		fd:           -1
		idle_ns:      quic_idle_ns
		last_rx:      q.now
		bidi_max:     quic_max_bidi
		rx_max_data:  quic_conn_window
		tx_max_data:  u64(1) << 40
		peer_max_uni: 3
		validated:    true
		hs_done:      true
		key:          7
	}
	secret := [32]u8{}
	for s in 0 .. 3 {
		assert q.install(mut c, s, &secret[0], &secret[0])
	}
	q.conns[c.key] = c
	q.all << c
	return c
}

fn vi(v u64) []u8 {
	mut t := [8]u8{}
	n := qv_put(&t[0], v)
	return unsafe { (&t[0]).vbytes(n).clone() }
}

fn stream_frame(id u64, off u64, data []u8, fin bool) []u8 {
	mut b := [u8(0x0e | if fin { 1 } else { 0 })]
	b << vi(id)
	b << vi(off)
	b << vi(u64(data.len))
	b << data
	return b
}

fn crypto_frame(off u64, data []u8) []u8 {
	mut b := [u8(0x06)]
	b << vi(off)
	b << vi(u64(data.len))
	b << data
	return b
}

// held is what early pieces take, their array's slots and their bytes
fn held(a []QPiece) int {
	mut n := a.cap * int(sizeof(QPiece))
	for p in a {
		n += p.data.cap
	}
	return n
}

fn test_early_stream_pieces_are_bounded() {
	if !aesgcm_supported {
		return
	}
	mut q := abuse_quic()
	mut c := abuse_conn(mut q)
	f := stream_frame(0, 1, [u8(1)], false) // offset 0 never comes
	for _ in 0 .. 4_000 {
		q.frames(mut c, qs_app, f.data, f.len)
	}
	assert held(c.bidi[0].ooo) < 4096
	// no two the same, each one byte apart
	for k in 0 .. 4_000 {
		g := stream_frame(4, u64(2 * k + 1), [u8(1)], false)
		q.frames(mut c, qs_app, g.data, g.len)
	}
	assert c.closing || held(c.bidi[1].ooo) < 256 * 1024
}

fn test_early_crypto_pieces_are_bounded() {
	if !aesgcm_supported {
		return
	}
	mut q := abuse_quic()
	mut c := abuse_conn(mut q)
	f := crypto_frame(1, [u8(1)])
	for _ in 0 .. 4_000 {
		q.frames(mut c, qs_initial, f.data, f.len)
	}
	assert c.closing || held(c.sp[qs_initial].cooo) < 4096
}

fn test_crypto_in_order_is_bounded() {
	if !aesgcm_supported {
		return
	}
	for s in 0 .. 3 {
		mut q := abuse_quic()
		mut c := abuse_conn(mut q)
		if s == qs_initial {
			c.sp[qs_handshake].keys = false // no ServerHello yet
		}
		mut part := []u8{len: 1000}
		if s == qs_initial {
			part[0] = 1
			part[1] = 0xff // a ClientHello of 16 MB
		}
		for k in 0 .. 2_000 {
			f := crypto_frame(u64(k) * 1000, part)
			q.frames(mut c, s, f.data, f.len)
		}
		assert c.sp[s].crx.cap <= 2 * quic_crypto_max, 'space ${s}'
	}
}

fn test_ack_delay_cannot_put_timers_in_the_past() {
	if !aesgcm_supported {
		return
	}
	mut q := abuse_quic()
	mut c := abuse_conn(mut q)
	c.peer_ack_exp = 20
	for _ in 0 .. 12 {
		c.sp[qs_app].ping = true
		q.touch(mut c)
		q.flush()
		q.now += 1_000_000
		mut f := [u8(0x02)]
		f << vi(c.sp[qs_app].next_pn - 1)
		f << vi(u64(1649267441664)) // the delay: << 20 * 1000 is -2^62 in 64 bits
		f << vi(0)
		f << vi(0)
		q.frames(mut c, qs_app, f.data, f.len)
	}
	assert c.srtt > 0 && c.srtt < 10_000_000_000, '${c.srtt}'
	c.sp[qs_app].ping = true
	q.touch(mut c)
	q.flush()
	assert c.timer > q.now, 'a timer already due: ${c.timer - q.now}'
}

fn test_acks_never_acked_are_not_kept() {
	if !aesgcm_supported {
		return
	}
	mut q := abuse_quic()
	mut c := abuse_conn(mut q)
	for _ in 0 .. 5_000 {
		c.sp[qs_app].rcvd = [QRange{0, 0}]
		c.sp[qs_app].ack_due = true // what a PING does
		q.touch(mut c)
		q.flush()
	}
	assert c.sp[qs_app].sent.len < 1000, '${c.sp[qs_app].sent.len}'
}

fn test_finished_uploads_give_their_memory_back() {
	if !aesgcm_supported {
		return
	}
	mut q := abuse_quic()
	mut c := abuse_conn(mut q)
	part := []u8{len: 1000}
	for id in 0 .. 64 {
		for k in 0 .. 1000 {
			f := stream_frame(u64(id) * 4, u64(k) * 1000, part, false)
			q.frames(mut c, qs_app, f.data, f.len)
		}
	}
	for id in 0 .. 64 {
		mut r := [u8(0x04)] // RESET_STREAM
		r << vi(u64(id) * 4)
		r << vi(0)
		r << vi(1_000_000)
		q.frames(mut c, qs_app, r.data, r.len)
	}
	mut kept := 0
	for st in q.pool {
		kept += st.rx.cap
	}
	assert q.pool.len > 0 && kept < 4 << 20, '${kept}'
}

// a request held back while the client does not read, given up by it and its stream lent
// to another connection, must not be served there from what the other one sent
fn test_held_request_is_not_another_clients() {
	if !aesgcm_supported {
		return
	}
	mut q := abuse_quic()
	mut a := abuse_conn(mut q)
	a.unsent = quic_unsent_max // the client reads nothing: requests wait
	mut head := []u8{}
	http2.qpack_begin(mut head)
	http2.qpack_field(mut head, ':method', 'GET')
	http2.qpack_field(mut head, ':scheme', 'https')
	http2.qpack_field(mut head, ':authority', 'x')
	http2.qpack_field(mut head, ':path', '/')
	mut req := [u8(0x01)]
	req << vi(u64(head.len))
	req << head
	f := stream_frame(0, 0, req, true)
	q.frames(mut a, qs_app, f.data, f.len)
	assert a.held.len == 1
	mut stop := [u8(0x05)] // STOP_SENDING
	stop << vi(0)
	stop << vi(0x10c)
	q.frames(mut a, qs_app, stop.data, stop.len)
	q.touch(mut a)
	q.flush() // the RESET_STREAM goes
	mut ack := [u8(0x02)]
	ack << vi(a.sp[qs_app].next_pn - 1)
	ack << vi(0)
	ack << vi(0)
	ack << vi(0)
	q.frames(mut a, qs_app, ack.data, ack.len)
	// another client's request begins on the stream that came back
	mut b := abuse_conn(mut q)
	g := stream_frame(4, 0, req, false)
	q.frames(mut b, qs_app, g.data, g.len)
	mut st := b.bidi[1]
	assert !st.served && st.tx.len == 0
	a.unsent = 0 // the first client reads again
	q.touch(mut a)
	q.flush()
	assert st.tx.len == 0, "the other client's request was served to the first"
	assert a.sendq.len == 0
}

fn test_final_size_below_what_came() {
	if !aesgcm_supported {
		return
	}
	mut q := abuse_quic()
	mut c := abuse_conn(mut q)
	a := stream_frame(0, 0, []u8{len: 100}, false)
	q.frames(mut c, qs_app, a.data, a.len)
	b := stream_frame(0, 0, []u8{len: 10}, true)
	q.frames(mut c, qs_app, b.data, b.len)
	assert c.closing && c.close_err == qe_final_size
}

fn test_window_does_not_overflow() {
	mut c := &QuicConn{}
	for _ in 0 .. 3000 {
		c.cc_ack(1_000_000)
	}
	assert c.cwnd > 0 && c.cwnd < 1 << 30, '${c.cwnd}'
}

// an ACK of ranges far apart has to fit in what the packet has left
fn test_ack_stays_in_its_room() {
	mut q := abuse_quic()
	mut sp := &QuicSpace{}
	for k in 0 .. quic_ack_ranges {
		hi := (u64(1) << 60) - u64(k) * (u64(1) << 40)
		sp.rcvd << QRange{hi - (u64(1) << 31), hi}
	}
	for room in 16 .. 600 {
		mut buf := []u8{len: 2000, init: 0xee}
		sp.ack_due = true
		n := q.put_ack(mut sp, buf.data, room, qs_initial)
		assert n <= room, 'room ${room}: ${n}'
	}
}

fn test_varint_after_a_bad_one() {
	b := [u8(0xc0), 1]
	_, j := qv_get(unsafe { &b[1] }, 1, -1)
	assert j == -1
}

fn ping(mut q Quic, mut c QuicConn) {
	b := [u8(0x01)]
	c.last_rx = q.now // packet does it
	q.frames(mut c, qs_app, b.data, 1)
	q.touch(mut c)
	q.flush()
}

// PINGs keep a connection from being idle, not a request that never ends
fn test_unfinished_request_times_out() {
	if !aesgcm_supported {
		return
	}
	mut q := abuse_quic()
	mut c := abuse_conn(mut q)
	f := stream_frame(0, 0, [u8(1)], false)
	q.frames(mut c, qs_app, f.data, f.len)
	for _ in 0 .. 29 {
		q.now += 1_000_000_000
		ping(mut q, mut c)
		q.tick()
	}
	assert !c.dead
	for _ in 0 .. 3 {
		q.now += 1_000_000_000
		ping(mut q, mut c)
		q.tick()
	}
	assert c.dead && q.all.len == 0 && q.conns.len == 0
}

// nor one that takes no answer
fn test_unread_answer_times_out() {
	if !aesgcm_supported {
		return
	}
	mut q := abuse_quic()
	mut c := abuse_conn(mut q)
	c.tx_max_data = 0
	mut head := []u8{}
	http2.qpack_begin(mut head)
	http2.qpack_field(mut head, ':method', 'GET')
	http2.qpack_field(mut head, ':scheme', 'https')
	http2.qpack_field(mut head, ':authority', 'x')
	http2.qpack_field(mut head, ':path', '/')
	mut req := [u8(0x01)]
	req << vi(u64(head.len))
	req << head
	f := stream_frame(0, 0, req, true)
	q.frames(mut c, qs_app, f.data, f.len)
	assert c.unsent > 0
	for _ in 0 .. 32 {
		q.now += 1_000_000_000
		ping(mut q, mut c)
		q.tick()
	}
	assert c.dead
	// a quiet connection with nothing to send is only idle
	mut d := abuse_conn(mut q)
	for _ in 0 .. 60 {
		q.now += 1_000_000_000
		ping(mut q, mut d)
		q.tick()
	}
	assert !d.dead
}

fn test_strangers_are_limited() {
	if !hs13_supported {
		return
	}
	dir := os.join_path(os.dir(@FILE), 'testdata', 'tls')
	mut q := abuse_quic()
	srv := new_tls_server(TlsOptions{
		cert_file: os.join_path(dir, 'a.crt')
		key_file:  os.join_path(dir, 'a.key')
		own_stack: true
	}, false, false)!
	q.srvs = [srv]
	addr := [128]u8{}
	mut got := 0
	for k in u64(1) .. u64(2 * quic_half_max) {
		q.accept(0, &u8(&k), 8, &u8(&k), 8, &addr[0], 16, unsafe { nil }, 0) or { continue }
		got++
	}
	assert got == quic_half_max && q.half == got
	q.flush()
	assert q.next_ns < max_i64 // a timer runs though none of them sent a packet that opens
	q.now += 31_000_000_000
	q.tick()
	assert q.half == 0 && q.all.len == 0 && q.conns.len == 0
	// max_conns counts HTTP/3 connections too
	q.w = new_worker(q.w.r, Options{ send_date: false, max_conns: 3 }, 0)
	got = 0
	for k in u64(1) .. 10 {
		q.accept(0, &u8(&k), 8, &u8(&k), 8, &addr[0], 16, unsafe { nil }, 0) or { continue }
		got++
	}
	assert got == 3 && q.share.active == 3
	for mut c in q.all {
		q.kill(mut c)
	}
	assert q.share.active == 0 && q.half == 0
}

// connections that come and end at once are let go of before any timer is due
fn test_ended_connections_go() {
	if !hs13_supported {
		return
	}
	dir := os.join_path(os.dir(@FILE), 'testdata', 'tls')
	mut q := abuse_quic()
	srv := new_tls_server(TlsOptions{
		cert_file: os.join_path(dir, 'a.crt')
		key_file:  os.join_path(dir, 'a.key')
		own_stack: true
	}, false, false)!
	q.srvs = [srv]
	addr := [128]u8{}
	mut most := 0
	for k in u64(1) .. 5000 {
		mut c := q.accept(0, &u8(&k), 8, &u8(&k), 8, &addr[0], 16, unsafe { nil }, 0) or {
			panic('refused')
		}
		q.close(mut c, 0x0a, false)
		q.flush()
		if q.now >= q.next_ns { // due, on this test's clock
			q.tick()
		}
		if q.all.len > most {
			most = q.all.len
		}
	}
	assert most < 200, '${most} connections held'
}

// whatever order and overlap the pieces come in, the bytes are the ones sent
fn test_pieces_in_any_order() {
	rand.seed([u32(0x5eed), 0x9])
	mut src := []u8{len: 600, init: u8(index * 7)}
	for _ in 0 .. 3000 {
		mut buf := []u8{}
		mut ooo := []QPiece{}
		mut at := u64(0)
		mut seen := []bool{len: src.len}
		for _ in 0 .. 1 + rand.intn(40)! {
			off := rand.intn(src.len)!
			n := rand.intn(if rand.intn(2)! == 0 { 8 } else { src.len - off + 1 })! % (src.len -
				off + 1)
			for k in off .. off + n {
				seen[k] = true
			}
			at = reasm(mut buf, at, mut ooo, u64(off), unsafe { &u8(src.data) + off }, n)
			mut whole := 0
			for whole < src.len && seen[whole] {
				whole++
			}
			assert at == u64(whole) && buf == src[..whole]
			mut end := at
			for pc in ooo {
				assert pc.off > end || (pc.off == end && end > at), 'overlap'
				end = pc.end()
				assert pc.data == src[int(pc.off)..int(end)]
			}
			mut early_bytes := 0
			for k in whole .. src.len {
				early_bytes += int(seen[k])
			}
			assert arrays.sum(ooo.map(it.data.len)) or { 0 } == early_bytes
		}
	}
}

// Random and mutated QUIC frames on one connection, with timers and acknowledgements
// between: nothing panics, and what the connection holds stays its own and bounded.
fn test_fuzz_frames() {
	if !aesgcm_supported {
		return
	}
	rand.seed([u32(os.getenv('VILTRUM_FUZZ_SEED').int() + 0x5eed), 0xa])
	iters := os.getenv_opt('VILTRUM_FUZZ_ITERS') or { '20000' }.int() / 20
	mut head := []u8{}
	http2.qpack_begin(mut head)
	http2.qpack_field(mut head, ':method', 'POST')
	http2.qpack_field(mut head, ':scheme', 'https')
	http2.qpack_field(mut head, ':authority', 'x')
	http2.qpack_field(mut head, ':path', '/')
	mut req := [u8(0x01)]
	req << vi(u64(head.len))
	req << head
	req << [u8(0), 3, `a`, `b`, `c`, 0x21, 2, 0, 0, 0, 1, `d`]
	mut q := abuse_quic()
	mut answered := 0
	for _ in 0 .. iters {
		mut c := abuse_conn(mut q)
		mut e := abuse_conn(mut q) // a second client whose streams come from the same pool
		c.tx_max_data = u64(rand.intn(5000)!)
		for step in 0 .. 1 + rand.intn(40)! {
			mut x := if rand.intn(4)! == 0 { e } else { c }
			mut b := []u8{}
			for _ in 0 .. 1 + rand.intn(4)! {
				id := u64(rand.intn(6)!) * 4
				b << match rand.intn(14)! {
					0, 1, 2 {
						stream_frame(id, 0, req, true)
					}
					3, 4 {
						k := rand.intn(req.len)!
						m := k + rand.intn(req.len - k + 1)!
						stream_frame(id, u64(k), req[k..m], m == req.len)
					}
					5 {
						stream_frame(2 + 4 * u64(rand.intn(3)!), u64(rand.intn(3)!), [
							[u8(0), 4, 3, 1, 0x50, 0],
							[u8(3), 0x80, 1],
							[u8(2), 0x3f],
							[u8(0x21), 1, 0],
						][rand.intn(4)!], false)
					}
					6 {
						mut t := [u8(0x04)]
						t << vi(id)
						t << vi(1)
						t << vi(u64(rand.intn(100)!))
						t
					}
					7 {
						mut t := [u8(0x05)]
						t << vi(id)
						t << vi(1)
						t
					}
					8 {
						crypto_frame(u64(rand.intn(50)!), []u8{len: rand.intn(30)!, init: 1})
					}
					9 {
						mut t := [u8(0x10)]
						t << vi(u64(rand.intn(100_000)!))
						t
					}
					10 {
						mut t := [u8(0x11)]
						t << vi(id)
						t << vi(u64(rand.intn(100_000)!))
						t
					}
					11, 12 {
						mut t := [u8(0x02)]
						last := x.sp[qs_app].next_pn
						t << vi(if last == 0 { u64(0) } else { last - 1 })
						t << vi(u64(rand.intn(1000)!))
						t << vi(0)
						t << vi(u64(rand.intn(int(last % 5) + 1)!))
						t
					}
					else {
						[]u8{len: rand.intn(12)!, init: u8(rand.intn(256) or { 0 })}
					}
				}
			}
			if rand.intn(3)! == 0 && b.len > 0 {
				b[rand.intn(b.len)!] = u8(rand.intn(256)!)
			}
			if rand.intn(12)! == 0 {
				b = b[..rand.intn(b.len + 1)!].clone()
			}
			pkt := b.clone() // exactly as long as the packet, for AddressSanitizer
			if !x.dead && x.sp[qs_app].keys {
				x.last_rx = q.now
				if q.frames(mut x, qs_app, pkt.data, pkt.len) {
					x.sp[qs_app].ack_due = true
				}
				q.seen(mut x.sp[qs_app], u64(step) * u64(1 + rand.intn(3)!))
				q.touch(mut x)
			}
			if rand.intn(3)! > 0 {
				q.flush()
			}
			if rand.intn(8)! == 0 {
				q.now += i64(rand.intn(3_000_000)!) * 1000
				q.tick()
			}
			for y in [c, e] {
				if y.dead {
					continue
				}
				mut reading := 0
				for st in y.bidi {
					if !isnil(st) {
						assert !st.gone
						reading += int(st.slow)
						answered += int(st.tx_fin)
					}
				}
				assert y.reading == reading && (reading > 0) == (y.read_by > 0)
				assert y.in_flight >= 0 && y.unsent >= 0, '${y.in_flight} ${y.unsent}'
				assert y.held.all(y.bidi[int(it.id >> 2)] == it), 'a held stream is not its own'
				for st in y.sendq {
					assert y.stream(st.id) == st, 'a queued stream is not its own'
				}
			}
		}
		q.flush()
		q.kill(mut c)
		q.kill(mut e)
		q.tick()
		assert q.all.len == 0 && q.conns.len == 0
		mut own := map[voidptr]bool{}
		for st in q.pool {
			own[voidptr(st)] = true
		}
		assert own.len == q.pool.len, 'a stream is in the pool twice'
	}
	assert answered > iters
}

fn ext(typ int, body []u8) []u8 {
	mut b := [u8(typ >> 8), u8(typ), u8(body.len >> 8), u8(body.len)]
	b << body
	return b
}

// h3_hello is a ClientHello a QUIC client with connection ID scid sends, extra bytes of
// padding in it.
fn h3_hello(scid []u8, extra int) []u8 {
	mut tp := [u8(0x04), 4, 0x80, 1, 0, 0, 0x05, 4, 0x80, 1, 0, 0, 0x07, 2, 0x44, 0, 0x09, 1, 3,
		0x0f, u8(scid.len)]
	tp << scid
	mut share := [u8(0), 36, 0, 29, 0, 32]
	share << []u8{len: 32, init: u8(9 + index)}
	mut exts := ext(10, [u8(0), 2, 0, 29])
	exts << ext(13, [u8(0), 2, 8, 4])
	exts << ext(16, [u8(0), 3, 2, `h`, `3`])
	exts << ext(43, [u8(2), 3, 4])
	exts << ext(51, share)
	exts << ext(57, tp)
	exts << ext(21, []u8{len: extra})
	mut m := [u8(3), 3]
	m << []u8{len: 32, init: u8(index)}
	m << [u8(0), 0, 2, 0x13, 1, 1, 0, u8(exts.len >> 8), u8(exts.len)]
	m << exts
	mut b := [u8(1), 0, u8(m.len >> 8), u8(m.len)]
	b << m
	return b
}

// Datagrams from anyone: cut short, changed, sealed with the Initial keys everyone knows.
fn test_fuzz_datagrams() {
	if !hs13_supported {
		return
	}
	rand.seed([u32(os.getenv('VILTRUM_FUZZ_SEED').int() + 0x5eed), 0xb])
	iters := os.getenv_opt('VILTRUM_FUZZ_ITERS') or { '20000' }.int() / 4
	dir := os.join_path(os.dir(@FILE), 'testdata', 'tls')
	mut q := abuse_quic()
	srv := new_tls_server(TlsOptions{
		cert_file: os.join_path(dir, 'a.crt')
		key_file:  os.join_path(dir, 'a.key')
		own_stack: true
	}, false, false)!
	q.srvs = [srv]
	addr := [128]u8{}
	mut opened := 0
	for round in 0 .. iters {
		dcid := []u8{len: 8 + rand.intn(13)!, init: u8(round >> (8 * (index % 4)))}
		scid := []u8{len: rand.intn(21)!, init: u8(index)}
		ch := h3_hello(scid, rand.intn(500)!)
		mut payload := match rand.intn(4)! {
			0 { crypto_frame(0, ch) }
			1 { crypto_frame(u64(rand.intn(70_000)!), ch[..rand.intn(ch.len)!]) }
			2 { []u8{len: 40, init: u8(rand.intn(256) or { 0 })} }
			else { [u8(1), 0, 0, 0] }
		}

		for _ in 0 .. rand.intn(4)! / 2 {
			payload[rand.intn(payload.len)!] = u8(rand.intn(256)!)
		}
		payload << []u8{len: if payload.len < 1162 { 1162 - payload.len } else { 0 }}
		mut hd := [u8(0xc1), 0, 0, 0, 1, u8(dcid.len)]
		hd << dcid
		hd << u8(scid.len)
		hd << scid
		hd << vi(0)
		n := 2 + payload.len + 16
		hd << [u8(0x40 | (n >> 8)), u8(n)]
		hd << [u8(0), u8(round)]
		mut pkt := hd.clone()
		pkt << payload
		pkt << []u8{len: 16}
		client, _ := quic_initial_keys(dcid) or { panic('keys') }
		client.seal(mut pkt, u64(round & 0xff), hd.len, 2, payload.len)
		for _ in 0 .. rand.intn(4)! % 2 {
			pkt[rand.intn(if rand.intn(2)! == 0 { 40 } else { pkt.len })!] = u8(rand.intn(256)!)
		}
		if rand.intn(10)! == 0 {
			pkt = pkt[..rand.intn(pkt.len)!].clone()
		}
		if rand.intn(6)! == 0 {
			pkt << pkt[..rand.intn(pkt.len + 1)!].clone()
		}
		if pkt.len > quic_rx_size {
			pkt = pkt[..quic_rx_size].clone()
		}
		mut exact := pkt.clone()
		if exact.len > 0 {
			q.datagram(0, exact.data, exact.len, &addr[0], 16)
		}
		q.now += i64(rand.intn(20_000_000)!)
		q.flush()
		opened += int(q.all.len > 0 && q.all.last().sp[qs_handshake].keys)
		if round % 16 == 0 {
			q.tick()
		}
		assert q.half <= quic_half_max && q.half >= 0
	}
	assert opened > iters / 40, '${opened} handshakes of ${iters}'
	q.now += 31_000_000_000
	q.tick()
	assert q.all.len == 0 && q.conns.len == 0 && q.half == 0
}
