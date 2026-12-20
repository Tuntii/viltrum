module pg

import viltrum.http1

// The bytes on the wire: Postgres frontend messages and RESP commands.

// pg_msg starts a frontend message of type t; pg_seal writes its length.
fn pg_msg(mut b []u8, t u8) int {
	b << t
	at := b.len
	pg_put32(mut b, 0)
	return at
}

fn pg_seal(mut b []u8, at int) {
	n := b.len - at
	b[at] = u8(n >> 24)
	b[at + 1] = u8(n >> 16)
	b[at + 2] = u8(n >> 8)
	b[at + 3] = u8(n)
}

fn pg_put32(mut b []u8, v int) {
	b << u8(v >> 24)
	b << u8(v >> 16)
	b << u8(v >> 8)
	b << u8(v)
}

fn pg_put16(mut b []u8, v int) {
	b << u8(v >> 8)
	b << u8(v)
}

// pg_put_name writes statement i's name, NUL-terminated: v0, v1, ...
fn pg_put_name(mut b []u8, i int) {
	b << `v`
	http1.append_int(mut b, i)
	b << 0
}

fn pg_put_cstr(mut b []u8, s string) {
	http1.append_str(mut b, s)
	b << 0
}

fn pg_put_startup(mut b []u8, s &Spec) {
	at := b.len
	pg_put32(mut b, 0)
	pg_put32(mut b, 196608) // protocol 3.0
	pg_put_cstr(mut b, 'user')
	pg_put_cstr(mut b, s.user)
	pg_put_cstr(mut b, 'database')
	pg_put_cstr(mut b, s.database)
	pg_put_cstr(mut b, 'client_encoding')
	pg_put_cstr(mut b, 'UTF8')
	b << 0
	pg_seal(mut b, at)
}

// pg_put_query appends Bind, Execute and Sync for statement idx with the parameters
// x bound, all in text.
fn pg_put_query(mut b []u8, x &http1.Ctx, idx int) {
	mut at := pg_msg(mut b, `B`)
	b << 0 // the unnamed portal
	pg_put_name(mut b, idx)
	pg_put16(mut b, 0) // parameters in text
	pg_put16(mut b, x.nq)
	mut off := 0
	for i in 0 .. x.nq {
		l := x.qlens[i]
		pg_put32(mut b, l)
		if l > 0 {
			http1.put(mut b, unsafe { &u8(x.qparams.data) + off }, l)
			off += l
		}
	}
	pg_put16(mut b, 0) // results in text
	pg_seal(mut b, at)
	at = pg_msg(mut b, `E`)
	b << 0
	pg_put32(mut b, 0) // every row
	pg_seal(mut b, at)
	pg_seal(mut b, pg_msg(mut b, `S`))
}

// rd_put_cmd appends the command x bound as a RESP array of bulk strings; a NULL
// argument goes as an empty string.
fn rd_put_cmd(mut b []u8, x &http1.Ctx) {
	rd_put_len(mut b, `*`, x.nq)
	mut off := 0
	for i in 0 .. x.nq {
		l := if x.qlens[i] < 0 { 0 } else { x.qlens[i] }
		rd_put_len(mut b, `$`, l)
		if l > 0 {
			http1.put(mut b, unsafe { &u8(x.qparams.data) + off }, l)
			off += l
		}
		b << `\r`
		b << `\n`
	}
}

// rd_put_len appends a RESP type line: `*` and an array's length, or `$` and a string's.
fn rd_put_len(mut b []u8, t u8, n int) {
	b << t
	http1.append_int(mut b, n)
	b << `\r`
	b << `\n`
}

fn rd_put_arg(mut b []u8, s string) {
	rd_put_len(mut b, `$`, s.len)
	http1.append_str(mut b, s)
	b << `\r`
	b << `\n`
}
