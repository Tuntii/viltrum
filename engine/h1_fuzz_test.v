module engine

import os
import rand
import viltrum.http1
import viltrum.router

// Mutation fuzzer for HTTP/1.1 requests as they reach a connection: pipelined, with
// Content-Length and chunked bodies, cut into reads at any byte.

const h1_fuzz_seeds = [
	'GET /a?x=1&y=%20 HTTP/1.1\r\nHost: x\r\n\r\n',
	'POST /echo HTTP/1.1\r\nHost: x\r\nContent-Length: 5\r\n\r\nhello',
	'POST /echo HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n3;a=b\r\nabc\r\n0\r\n\r\n',
	'POST /echo HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: chunked\r\n\r\nA;n="q\\"s"\r\n0123456789\r\n0\r\nX-T: v\r\n\r\n',
	'POST /echo HTTP/1.1\r\nHost: x\r\nExpect: 100-continue\r\nContent-Length: 2\r\n\r\nok',
	'HEAD /a HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n',
	'GET /a HTTP/1.0\r\nConnection: keep-alive\r\n\r\n',
]

const h1_fuzz_tokens = '\r\n|\r|\n|\r\n\r\n| |\t|:|;|=|"|\\|\x00|\xff|0\r\n\r\n|0|f|ffffffff|100000000|-1|+5|0x5|%|/../'.split('|')

const h1_fuzz_lines = ['Content-Length: 3\r\n', 'Transfer-Encoding: chunked\r\n', 'HTTP/1.1',
	'Transfer-Encoding: gzip\r\n', 'Connection: close\r\n', 'Expect: 100-continue\r\n']

fn h1_fuzz_worker() &Worker {
	mut r := &router.Router{}
	r.add(.get, '/a', [
		fn (mut c http1.Ctx) {
			c.text(200, c.query_param('x') or { '-' })
		},
	]) or { panic(err) }
	r.add(.post, '/echo', [
		fn (mut c http1.Ctx) {
			c.bytes(200, 'text/plain', c.body())
		},
	]) or { panic(err) }
	return new_worker(r, Options{
		send_date: false
		limits:    http1.Limits{
			max_body_bytes: 64
		}
	}, 0)
}

fn h1_mutate(b []u8) []u8 {
	mut out := b.clone()
	pos := rand.intn(out.len + 1) or { 0 }
	op := rand.intn(5) or { 0 }
	match op {
		0 {
			if pos < out.len {
				out[pos] = u8(rand.intn(256) or { 0 })
			}
		}
		1 {
			if pos < out.len {
				out.delete(pos)
			}
		}
		2, 3 {
			// a local, not inline: see mutate in http1/fuzz_test.v
			from := if op == 2 { h1_fuzz_tokens } else { h1_fuzz_lines }
			tok := from[rand.intn(from.len) or { 0 }].bytes()
			out.insert(pos, tok)
		}
		else {
			end := pos + (rand.intn(16) or { 0 })
			out = out[..pos].clone()
			out << b[if end < b.len { end } else { b.len }..]
		}
	}

	return out
}

// h1_answers feeds b to a fresh connection in the reads that end at cuts and returns what
// it wrote, whether it closes, and what it still holds.
fn h1_answers(mut w Worker, mut c Conn, b []u8, cuts []int) (string, bool, string) {
	c.reset(3)
	mut at := 0
	for cut in cuts {
		unsafe { c.io.rbuf.push_many(&u8(b.data) + at, cut - at) }
		at = cut
		for {
			before := c.io.rbuf.len
			w.process(mut c)
			if c.close_after || c.io.rbuf.len == 0 || c.io.rbuf.len == before {
				break
			}
		}
		if c.close_after {
			break
		}
	}
	return c.io.wbuf.bytestr(), c.close_after, if c.close_after {
		''
	} else {
		c.io.rbuf.bytestr()
	}
}

// h1_known is out without the interim answer, which goes out only when the body is not in
// the same read, and without the words of a refusal: a head whole in one read may be
// refused for its first fault, one in pieces for the fault that shows first.
fn h1_known(out string) string {
	s := out.replace('HTTP/1.1 100 Continue\r\n\r\n', '')
	last := s.last_index('HTTP/1.1 ') or { return s }
	return if s[last + 9..].starts_with('4') { s[..last + 12] } else { s }
}

// Invariants: no panic, and where the reads fall changes nothing: the same answers, the
// same bytes left over, the connection closed or kept alike.
fn test_fuzz_requests_in_pieces() {
	iters := os.getenv_opt('VILTRUM_FUZZ_ITERS') or { '20000' }.int()
	rand.seed([u32(0x5eed), 0x6])
	mut w := h1_fuzz_worker()
	mut c := new_conn()
	mut served := 0
	for _ in 0 .. iters {
		mut b := []u8{}
		for _ in 0 .. 1 + (rand.intn(3) or { 0 }) {
			b << h1_fuzz_seeds[rand.intn(h1_fuzz_seeds.len) or { 0 }].bytes()
		}
		for _ in 0 .. rand.intn(4) or { 0 } {
			b = h1_mutate(b)
		}
		if b.len == 0 {
			continue
		}
		out, closed, left := h1_answers(mut w, mut c, b, [b.len])
		mut cuts := []int{}
		mut at := 0
		small := rand.intn(2) or { 0 } == 0
		for at < b.len {
			at += 1 + (rand.intn(if small { 3 } else { b.len }) or { 0 })
			cuts << if at < b.len { at } else { b.len }
		}
		out2, closed2, left2 := h1_answers(mut w, mut c, b, cuts)
		assert h1_known(out2) == h1_known(out), '${b.bytestr()} ${cuts}'
		assert closed2 == closed && left2 == left, '${b.bytestr()} ${cuts}'
		served += int(out.contains(' 200 OK'))
	}
	assert served > iters / 4
}
