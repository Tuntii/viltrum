module main

// json: the body rewritten with every array reordered, in one pass and without a document
// in between, which the engine rules leave to the entry. A string's characters are written
// as they are scanned, its escapes decoded; a number is read into its value and written
// from it; an array's items are written as they come and moved into their new order when
// it ends. A number that is not a plain one goes through viltrum's own JSON document.
import viltrum.jsondoc
import viltrum.jsonenc

#include "@DIR/turn.h"

fn C.turn_copy(to &u8, from &u8, left i64) i64
fn C.turn_digits(p &u8, v u64, n i64)
fn C.turn_near(to &u8, from &u8, n i64)

const turn_depth = 512
const turn_spare = 64 // what the block copies may write past the text
const turn_kept = 1024 * 1024 // buffers that one large body grew past this are let go

// Turner is one worker's: its buffers are kept from request to request.
@[heap]
struct Turner {
mut:
	out    []u8
	side   []u8  // an array's items while they are moved
	starts []u32 // where each item of the open arrays starts in out
	src    &u8 = unsafe { nil }
	end    i64
	doc    jsondoc.Doc // for the numbers left to viltrum
	num    []u8
	// The text so far is out[..at], the open arrays' items are starts[..n].
	at i64
	n  i64
	k  i64
}

// turn is src with every array reversed, then rotated right by k; none when src is not
// JSON. The bytes are valid until the next call.
fn (mut t Turner) turn(src []u8, k i64) ?[]u8 {
	if t.out.len > turn_kept {
		t.out = []u8{}
		t.side = []u8{}
		t.starts = []u32{}
	}
	t.at = 0
	// A string is never longer than it came, nor an integer; a fraction left to viltrum
	// makes its own room.
	t.room(src.len)
	if t.starts.len < src.len + 2 {
		t.starts = []u32{len: src.len + src.len / 2 + 2} // cold: to the largest body
	}
	t.src = src.data
	t.end = src.len
	t.n = 0
	t.k = k
	mut p := t.value(0, 0)
	if p < 0 {
		return none
	}
	p = t.space(p)
	if p != t.end {
		return none
	}
	return unsafe { t.out[..int(t.at)] }
}

// room makes sure more bytes and the spare fit after the text.
fn (mut t Turner) room(more i64) {
	need := t.at + more + turn_spare
	if t.out.len < need {
		mut wider := []u8{len: int(need + need / 2)} // cold: to the largest body
		if t.at > 0 {
			unsafe { C.memcpy(wider.data, t.out.data, t.at) }
		}
		t.out = wider
		t.side = []u8{len: wider.len} // cold: with out
	}
}

// space is where the first byte that is not whitespace is, from p on.
@[inline]
fn (t &Turner) space(from i64) i64 {
	mut p := from
	for p < t.end {
		c := unsafe { t.src[p] }
		if c > ` ` || (c != ` ` && c != `\n` && c != `\r` && c != `\t`) {
			break
		}
		p++
	}
	return p
}

@[inline]
fn (mut t Turner) put(c u8) {
	unsafe {
		(&u8(t.out.data))[t.at] = c
	}
	t.at++
}

// value rewrites the value at from (whitespace first) and returns where it ends, or -1
// when it is not JSON; so do the functions below.
fn (mut t Turner) value(from i64, depth int) i64 {
	p := t.space(from)
	if p >= t.end {
		return -1
	}
	c := unsafe { t.src[p] }
	if c == `"` {
		return t.text(p)
	}
	if c == `-` || (c >= `0` && c <= `9`) {
		return t.number(p)
	}
	if c == `{` {
		return if depth < turn_depth { t.object(p, depth) } else { -1 }
	}
	if c == `[` {
		return if depth < turn_depth { t.array(p, depth) } else { -1 }
	}
	return match c {
		`t` { t.word(p, 'true') }
		`f` { t.word(p, 'false') }
		`n` { t.word(p, 'null') }
		else { -1 }
	}
}

fn (mut t Turner) word(p i64, w string) i64 {
	if t.end - p < w.len || unsafe { C.memcmp(t.src + p, w.str, w.len) } != 0 {
		return -1
	}
	unsafe { C.memcpy(&u8(t.out.data) + t.at, w.str, w.len) }
	t.at += w.len
	return p + w.len
}

fn (mut t Turner) object(from i64, depth int) i64 {
	t.put(`{`)
	mut p := t.space(from + 1)
	if p < t.end && unsafe { t.src[p] } == `}` {
		t.put(`}`)
		return p + 1
	}
	for {
		if p >= t.end || unsafe { t.src[p] } != `"` {
			return -1
		}
		p = t.text(p)
		if p < 0 {
			return -1
		}
		p = t.space(p)
		if p >= t.end || unsafe { t.src[p] } != `:` {
			return -1
		}
		t.put(`:`)
		p = t.value(p + 1, depth + 1)
		if p < 0 {
			return -1
		}
		p = t.space(p)
		if p >= t.end {
			return -1
		}
		c := unsafe { t.src[p] }
		if c == `}` {
			t.put(`}`)
			return p + 1
		}
		if c != `,` {
			return -1
		}
		t.put(`,`)
		p = t.space(p + 1)
	}
	return -1
}

fn (mut t Turner) array(from i64, depth int) i64 {
	t.put(`[`)
	mut p := t.space(from + 1)
	if p < t.end && unsafe { t.src[p] } == `]` {
		t.put(`]`)
		return p + 1
	}
	base := t.n
	for {
		unsafe {
			(&u32(t.starts.data))[t.n] = u32(t.at)
		}
		t.n++
		p = t.value(p, depth + 1)
		if p < 0 {
			return -1
		}
		p = t.space(p)
		if p >= t.end {
			return -1
		}
		c := unsafe { t.src[p] }
		p++
		t.put(`,`)
		if c == `]` {
			break
		}
		if c != `,` {
			return -1
		}
	}
	t.reorder(base)
	unsafe {
		(&u8(t.out.data))[t.at - 1] = `]`
	}
	return p
}

// reorder moves the items from starts[base] on, each with its comma: reversed and then
// rotated right by k, they come in the order r-1 down to 0, then n-1 down to r, with r
// the k mod n.
fn (mut t Turner) reorder(base i64) {
	n := t.n - base
	t.n = base
	if n < 2 {
		return
	}
	unsafe {
		starts := &u32(t.starts.data) + base
		starts[n] = u32(t.at)
		first := i64(starts[0])
		side := &u8(t.side.data)
		C.turn_near(side, &u8(t.out.data) + first, t.at - first)
		mut to := &u8(t.out.data) + first
		mut i := t.k % n
		if i < 0 {
			i += n
		}
		for _ in 0 .. n {
			i = if i == 0 { n - 1 } else { i - 1 }
			size := i64(starts[i + 1]) - i64(starts[i])
			C.turn_near(to, side + (i64(starts[i]) - first), size)
			to += size
		}
	}
}

// text rewrites the string at from (its opening quote): its characters, escaped again
// where JSON asks for it.
fn (mut t Turner) text(from i64) i64 {
	src := t.src
	end := t.end
	mut p := from + 1
	mut to := unsafe { &u8(t.out.data) + t.at }
	unsafe {
		*to = `"`
		to++
	}
	for {
		n := C.turn_copy(to, unsafe { src + p }, end - p)
		p += n
		unsafe {
			to += n
		}
		if p >= end {
			return -1
		}
		c := unsafe { src[p] }
		if c == `"` {
			unsafe {
				*to = `"`
				t.at = i64(to - &u8(t.out.data)) + 1
			}
			return p + 1
		}
		if c != `\\` || p + 1 >= end {
			return -1
		}
		e := unsafe { src[p + 1] }
		p += 2
		mut cp := 0
		match e {
			`"`, `\\`, `/` {
				cp = int(e)
			}
			`b` {
				cp = 0x08
			}
			`f` {
				cp = 0x0c
			}
			`n` {
				cp = 0x0a
			}
			`r` {
				cp = 0x0d
			}
			`t` {
				cp = 0x09
			}
			`u` {
				cp = t.hex4(p)
				p += 4
				if cp >= 0xd800 && cp <= 0xdfff {
					// a surrogate counts only as the high one of a pair
					if cp > 0xdbff || end - p < 6 || unsafe { src[p] != `\\` || src[p + 1] != `u` } {
						return -1
					}
					lo := t.hex4(p + 2)
					if lo < 0xdc00 || lo > 0xdfff {
						return -1
					}
					p += 6
					cp = 0x10000 + (cp - 0xd800) * 1024 + (lo - 0xdc00)
				}
			}
			else {
				return -1
			}
		}

		if cp < 0 {
			return -1
		}
		unsafe {
			to += write_char(to, cp)
		}
	}
	return -1
}

// write_char writes a character as it goes into a string and returns its length.
fn write_char(p &u8, cp int) int {
	unsafe {
		if cp >= 0x80 {
			if cp < 0x800 {
				p[0] = u8(0xc0 | (cp >> 6))
				p[1] = u8(0x80 | (cp & 0x3f))
				return 2
			}
			if cp < 0x10000 {
				p[0] = u8(0xe0 | (cp >> 12))
				p[1] = u8(0x80 | ((cp >> 6) & 0x3f))
				p[2] = u8(0x80 | (cp & 0x3f))
				return 3
			}
			p[0] = u8(0xf0 | (cp >> 18))
			p[1] = u8(0x80 | ((cp >> 12) & 0x3f))
			p[2] = u8(0x80 | ((cp >> 6) & 0x3f))
			p[3] = u8(0x80 | (cp & 0x3f))
			return 4
		}
		if cp >= 0x20 && cp != `"` && cp != `\\` {
			p[0] = u8(cp)
			return 1
		}
		p[0] = `\\`
		p[1] = match cp {
			0x08 { u8(`b`) }
			0x0c { u8(`f`) }
			0x0a { u8(`n`) }
			0x0d { u8(`r`) }
			0x09 { u8(`t`) }
			0x22, 0x5c { u8(cp) }
			else { u8(`u`) }
		}
		if p[1] != `u` {
			return 2
		}
		p[2] = `0`
		p[3] = `0`
		p[4] = `0` + u8(cp >> 4)
		p[5] = '0123456789abcdef'[cp & 15]
		return 6
	}
}

// hex4 is the value of the four hex digits at p, or -1.
fn (t &Turner) hex4(p i64) int {
	if t.end - p < 4 {
		return -1
	}
	mut v := 0
	for i in 0 .. 4 {
		c := unsafe { t.src[p + i] }
		d := if c >= `0` && c <= `9` {
			c - `0`
		} else if (c | 0x20) >= `a` && (c | 0x20) <= `f` {
			(c | 0x20) - `a` + 10
		} else {
			return -1
		}
		v = v * 16 + int(d)
	}
	return v
}

// number rewrites the number at from: an integer or a plain fraction from its value, read
// here; one with an exponent or more digits through viltrum's document and writer.
fn (mut t Turner) number(from i64) i64 {
	src := t.src
	end := t.end
	mut p := from
	neg := unsafe { src[p] } == `-`
	if neg {
		p++
	}
	whole := p
	mut v := u64(0)
	for p < end {
		d := unsafe { src[p] } - `0`
		if d > 9 {
			break
		}
		v = v * 10 + u64(d)
		p++
	}
	n := p - whole
	if n == 0 || (n > 1 && unsafe { src[whole] } == `0`) {
		return -1
	}
	c := if p < end { unsafe { src[p] } } else { u8(0) }
	mut frac := u64(0)
	mut nf := i64(0)
	if c == `.` {
		p++
		for p < end {
			d := unsafe { src[p] } - `0`
			if d > 9 {
				break
			}
			frac = frac * 10 + u64(d)
			nf++
			p++
		}
		if nf == 0 {
			return -1
		}
	}
	if n > 18 || nf > 18 || (p < end && (unsafe { src[p] } | 0x20) == `e`) {
		return t.other_number(from)
	}
	unsafe {
		mut to := &u8(t.out.data) + t.at
		if neg && (v > 0 || nf > 0) {
			*to = `-`
			to++
		}
		C.turn_digits(to, v, n)
		to += n
		if nf > 0 {
			*to = `.`
			C.turn_digits(to + 1, frac, nf)
			to += nf + 1
		}
		t.at = i64(to - &u8(t.out.data))
	}
	return p
}

fn (mut t Turner) other_number(from i64) i64 {
	mut p := from
	for p < t.end {
		c := unsafe { t.src[p] }
		if !(c >= `0` && c <= `9`) && c !in [`-`, `+`, `.`, `e`, `E`] {
			break
		}
		p++
	}
	v := t.doc.parse(unsafe { (t.src + from).vbytes(int(p - from)) }) or { return -1 }
	unsafe {
		t.num.len = 0
	}
	jsonenc.encode_into(mut t.num, v)
	t.room(t.end - p + t.num.len)
	unsafe { C.memcpy(&u8(t.out.data) + t.at, t.num.data, t.num.len) }
	t.at += t.num.len
	return p
}
