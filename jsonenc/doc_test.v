module jsonenc

import math
import os
import rand
import viltrum.jsondoc

fn write_float_doc(mut out []u8, f f64) {
	p := write_doc_float(mut out, unsafe { &u8(out.data) + out.len }, f)
	unsafe {
		out.len = int(p - &u8(out.data))
	}
}

fn round_trip(src string) ?string {
	mut d := jsondoc.Doc{}
	root := d.parse(src.bytes())?
	mut out := []u8{}
	encode_into(mut out, root)
	return out.bytestr()
}

// A document holds its own copy of every key and string: what it was read from may change
// or go away, and the values stay.
fn test_a_document_outlives_its_source() {
	src := r'{"plain":["text of more than sixteen bytes","","x"],"esc\u0061ped":"a\nb"}'
	mut b := src.bytes()
	mut d := jsondoc.Doc{}
	root := d.parse(b)?
	for i in 0 .. b.len {
		b[i] = `#`
	}
	mut out := []u8{}
	encode_into(mut out, root)
	assert out.bytestr() == r'{"plain":["text of more than sixteen bytes","","x"],"escaped":"a\nb"}'
}

// reorder reverses every array, then rotates it right by k (HttpArena's json profile):
// that is each side of the cut at k mod n reversed in place.
fn reorder(v jsondoc.Value, k i64) {
	match v.kind() {
		.array {
			n := v.len()
			for i in 0 .. n {
				reorder(v.at(i), k)
			}
			if n > 1 {
				r := int(k % i64(n))
				reverse(v, 0, r)
				reverse(v, r, n)
			}
		}
		.object {
			for i in 0 .. v.len() {
				reorder(v.value(i), k)
			}
		}
		else {}
	}
}

fn reverse(v jsondoc.Value, from int, to int) {
	mut i := from
	mut j := to - 1
	for i < j {
		assert v.swap(i, j)
		i++
		j--
	}
}

fn test_doc_round_trips_values_as_they_came() {
	assert round_trip('{"a":1,"b":[true,false,null],"c":"x","d":{},"e":[]}')? == '{"a":1,"b":[true,false,null],"c":"x","d":{},"e":[]}'
	assert round_trip(' [ 1 ,\t2 ,\r\n 3 ] ')? == '[1,2,3]'
	assert round_trip('[9007199254740991,-9007199254740991,0,-0,9223372036854775807,-9223372036854775808]')? == '[9007199254740991,-9007199254740991,0,0,9223372036854775807,-9223372036854775808]'
	assert round_trip('[0.30000000000000004,2.5E-3,1.255E+2,1.0,1e5]')? == '[0.30000000000000004,0.0025,125.5,1.0,100000.0]'
	assert round_trip('"x"')? == '"x"'
	// exponents (printed with two digits by glibc, three by msvcrt) and past i64, a float
	mut d := jsondoc.Doc{}
	back := round_trip('[-1.5e-7,18446744073709551616,5e-324]')?
	root := d.parse(back.bytes())?
	assert root.at(0).as_f64() == -1.5e-7
	assert root.at(1).kind() == .float
	assert root.at(1).as_f64() == 18446744073709551616.0
	assert root.at(2).as_f64() == 5e-324
}

// write_doc keeps 64 open arrays and objects on its own stack and recurses past that.
fn test_doc_writes_documents_deeper_than_its_stack() {
	mut s := ''
	for i in 0 .. 300 {
		s += if i % 2 == 0 { '[1,' } else { '{"a":[],"b":' }
	}
	s += '"x"'
	for i := 299; i >= 0; i-- {
		s += if i % 2 == 0 { ',{}]' } else { '}' }
	}
	assert round_trip(s)? == s
}

fn test_doc_decodes_strings() {
	assert round_trip(r'["Arena","\"\\\/\b\f\n\r\t","é价","🚀","\u0000"]')? == '["Arena","\\"\\\\/\\b\\f\\n\\r\\t","é价","🚀","\\u0000"]'
	assert round_trip(r'{"\\u0041":"\\u0041"}')? == r'{"\\u0041":"\\u0041"}'
	mut d := jsondoc.Doc{}
	root := d.parse('{"Name":1,"name":"\\u0041"}'.bytes())?
	assert root.len() == 2
	assert root.key(0) == 'Name'
	assert root.get('name')?.as_string() == 'A'
	assert root.get('NAME') == none
}

// string_node skips plain text eight bytes a turn, then goes byte by byte: an escape,
// a closing quote or a control byte must be seen at every offset, before and after an
// escape earlier in the same string.
fn test_doc_strings_at_every_offset() {
	for lead in ['', r'\n'] {
		for at in 0 .. 20 {
			a := 'a'.repeat(at)
			z := 'z'.repeat(19 - at)
			mut d := jsondoc.Doc{}
			for esc, want in {
				r'\"':     '"'
				r'\\':     '\\'
				r'\t':     '\t'
				r'\u00e9': 'é'
			} {
				src := '["' + lead + a + esc + z + '"]'
				got := d.parse(src.bytes()) or { panic('refused ${src}') }
				assert got.at(0).as_string() == (if lead == '' {
					''
				} else {
					'\n'
				}) + a + want + z
			}
			plain := d.parse(('["' + lead + a + '"]').bytes()) or { panic('refused plain') }
			assert plain.at(0).as_string() == (if lead == '' {
				''
			} else {
				'\n'
			}) + a
			if _ := d.parse(('["' + lead + a + '\x01' + z + '"]').bytes()) {
				assert false, 'took a control byte at ${at}'
			}
		}
	}
}

fn test_doc_refuses_what_is_not_json() {
	for s in ['', ' ', '[1,]', '{"a":1,}', '[01]', '[1.]', '[.5]', '[1e]', '[-]', '[+1]', "['a']",
		'[NaN]', '[Infinity]', '{"a" 1}', '{1:1}', '[1 2]', '[1', '{"a":[1,2}', '["a\tb"]', r'["\x"]',
		r'["\u12"]', r'["\ud800"]', r'["\udc00"]', r'["\ud800A"]', '[tru]', '[1]x', '[1e999]',
		'[] []', '\xef\xbb\xbf[]', '/* c */ []'] {
		mut d := jsondoc.Doc{}
		if _ := d.parse(s.bytes()) {
			assert false, 'took ${s}'
		}
	}
	mut deep := []u8{len: 100000, init: `[`}
	mut d := jsondoc.Doc{}
	if _ := d.parse(deep) {
		assert false
	}
}

fn test_doc_reorders_arrays_by_k() {
	mut d := jsondoc.Doc{}
	src := '{"version":4,"tags":["a","b","c","d"],"orders":[{"uid":482913077,"lines":[1,2,3]},{"uid":731004512,"lines":[]}]}'
	root := d.parse(src.bytes())?
	reorder(root, 2)
	mut out := []u8{}
	encode_into(mut out, root)
	assert out.bytestr() == '{"version":4,"tags":["b","a","d","c"],"orders":[{"uid":731004512,"lines":[]},{"uid":482913077,"lines":[2,1,3]}]}'
	root1 := d.parse('[1,2,3,4]'.bytes())?
	reorder(root1, 1)
	out.clear()
	encode_into(mut out, root1)
	assert out.bytestr() == '[1,4,3,2]'
	// out of range, or not an array: nothing changes
	assert !root1.swap(0, 4)
	assert !root1.swap(-1, 0)
	assert !root1.at(0).swap(0, 0)
}

const doc_seeds = [
	r'{"a":[1,-2.5e-3,"xé🚀\n",{"b":null,"":[]}],"c":true,"d":false}',
	r'[[[{}]],0,-0,123456789012345678901,1E+2,"\"\\\/"]',
	'{"k":"v","n":[1,2,3,4,5,6,7,8,9]}',
]
const doc_tokens = ['[', ']', '{', '}', ',', ':', '"', '\\', '\\u', 'd83d', '-', '.', 'e', '0',
	'1e999', 'true', 'null', ' ', '\x00', '\xff']

// Mutated documents: the parser must neither crash nor take what it cannot write back;
// what it takes is written as JSON it takes again and writes the same.
fn test_doc_fuzz() {
	iters := os.getenv_opt('VILTRUM_FUZZ_ITERS') or { '20000' }.int()
	rand.seed([u32(0x5eed), 0x7])
	mut d := jsondoc.Doc{}
	mut d2 := jsondoc.Doc{}
	mut out := []u8{}
	mut again := []u8{}
	for _ in 0 .. iters {
		mut b := doc_seeds[rand.intn(doc_seeds.len) or { 0 }].bytes()
		for _ in 0 .. 1 + (rand.intn(4) or { 0 }) {
			pos := rand.intn(b.len + 1) or { 0 }
			match rand.intn(3) {
				0 {
					b.insert(pos, doc_tokens[rand.intn(doc_tokens.len) or { 0 }].bytes())
				}
				1 {
					if pos < b.len { b.delete(pos) }
				}
				else {
					if pos < b.len { b[pos] = u8(rand.intn(256) or { 0 }) }
				}
			} or { 0 }
		}
		root := d.parse(b) or { continue }
		out.clear()
		encode_into(mut out, root)
		root2 := d2.parse(out) or {
			assert false, 'wrote what it does not take: ${out.bytestr()}'
			continue
		}
		again.clear()
		encode_into(mut again, root2)
		assert again == out
	}
}

// The float paths (Clinger's and Eisel-Lemire's on reading, plain decimals and Grisu2
// on writing) against strtod, on decimals of up to 15 and of 16 to 20 digits at every
// scale the table covers and past it, and on doubles from random bits.
// On Linux only: msvcrt's printf and strtod, which the slow paths use, miss some
// roundings (599771929095915e2 is a tie strtod rounds the wrong way).
fn test_doc_floats_read_and_write_exactly() {
	$if !linux {
		return
	}
	iters := os.getenv_opt('VILTRUM_FUZZ_ITERS') or { '20000' }.int()
	rand.seed([u32(0x5eed), 0x8])
	mut d := jsondoc.Doc{}
	mut out := []u8{}
	for n in 0 .. iters {
		mut f := 0.0
		if n % 3 != 2 {
			mut s := ''
			if n % 3 == 0 {
				digits := rand.u64n(1000000000000000) or { 0 }
				s = '${digits}e${(rand.intn(60) or { 0 }) - 30}'
			} else {
				// 16 to 20 significant digits, as 17-digit doubles are written
				hi := rand.u64n(10000000000) or { 0 } + 1
				lo := rand.u64n(1000000000) or { 0 }
				s = '${hi}${lo:09}${'0'.repeat(rand.intn(2) or { 0 })}e${(rand.intn(160) or { 0 }) - 90}'
				if n % 7 == 0 {
					s = '0.${s.replace('e', 'E')}'
				}
			}
			doc := d.parse('[${s}]'.bytes()) or { panic('not taken: ${s}') }
			f = doc.at(0).as_f64()
			assert math.f64_bits(f) == math.f64_bits(C.strtod(&char(s.str), unsafe { nil })), s
		} else {
			f = math.f64_from_bits(rand.u64())
			if math.is_nan(f) || math.is_inf(f, 0) {
				continue
			}
		}
		out.clear()
		out << `[`
		write_float_doc(mut out, f)
		out << `]`
		back := d.parse(out) or { panic('wrote what it does not take: ${out.bytestr()}') }
		assert back.at(0).kind() == .float, out.bytestr()
		assert math.f64_bits(back.at(0).as_f64()) == math.f64_bits(f), out.bytestr()
		text := out[1..out.len - 1].bytestr()
		assert math.f64_bits(C.strtod(&char(text.str), unsafe { nil })) == math.f64_bits(f), text
	}
}

// Doubles at the edges, written by Grisu2 and read back by the parser and by strtod.
fn test_doc_float_edges() {
	mut d := jsondoc.Doc{}
	for s in ['0.30000000000000004', '5e-324', '2.2250738585072014e-308', '1.7976931348623157e308',
		'1e21', '1e22', '123456789012345680000.0', '9007199254740993.5', '0.1', '-2.5E-3', '1.255E+2',
		'-1.5e-7', '4.35e-7', '0.000001', '1e-7', '1234567.8901234567'] {
		doc := d.parse('[${s}]'.bytes()) or { panic('not taken: ${s}') }
		f := doc.at(0).as_f64()
		$if linux {
			assert math.f64_bits(f) == math.f64_bits(C.strtod(&char(s.str), unsafe { nil })), s
		}
		mut out := []u8{}
		write_float_doc(mut out, f)
		back := d.parse(out) or { panic('wrote what it does not take: ${out.bytestr()}') }
		assert back.kind() == .float, out.bytestr()
		assert math.f64_bits(back.as_f64()) == math.f64_bits(f), '${s} -> ${out.bytestr()}'
	}
}

// A float of up to 19 significant digits below 10^308 is kept as the decimal it was read
// as and written back with those digits; others, and floats made in code, as doubles.
fn test_doc_keeps_parsed_floats_as_decimals() {
	mut d := jsondoc.Doc{}
	root := d.parse('[1.50,-0.0,-2.7,1.5e300,4.35e-7,1e308,12345678901234567890.5]'.bytes())?
	m, e, neg, ok := root.at(0).as_decimal()
	assert ok && m == 150 && e == -2 && !neg
	_, _, neg1, ok1 := root.at(1).as_decimal()
	assert ok1 && neg1
	assert math.signbit(root.at(1).as_f64())
	assert root.at(2).as_int() == -2
	assert root.at(3).as_f64() == 1.5e300
	assert root.at(4).as_f64() == 4.35e-7
	_, _, _, ok5 := root.at(5).as_decimal() // 10^308: past where decimals are kept
	assert !ok5 && root.at(5).as_f64() == 1e308
	_, _, _, ok6 := root.at(6).as_decimal() // 21 significant digits
	assert !ok6 && root.at(6).kind() == .float
	_, _, _, ok7 := d.new_float(1.5).as_decimal()
	assert !ok7
	mut out := []u8{}
	encode_into(mut out, root)
	assert out.bytestr().starts_with('[1.50,-0.0,-2.7,1.5e300,4.35e-7,1e308,'), out.bytestr()
	back := d.parse(out)?
	assert back.at(6).as_f64() == 12345678901234567890.5
	// 19 digits and a power of ten come back with zeros past the 19th digit, which still
	// read as the same decimal: written again, the text is the same
	assert round_trip('[1234567901234567890e1]')? == '[12345679012345678900.0]'
	assert round_trip('[12345679012345678900.0]')? == '[12345679012345678900.0]'
}

fn test_doc_parses_again_without_growing() {
	mut d := jsondoc.Doc{}
	src := r'{"a":[1,2.5,"x\n",{"b":null}],"c":true}'.bytes()
	mut out := []u8{cap: 256}
	for _ in 0 .. 3 {
		root := d.parse(src) or { panic('not taken') }
		out.clear()
		encode_into(mut out, root)
	}
	before := gc_heap_usage().bytes_since_gc
	for _ in 0 .. 1000 {
		root := d.parse(src) or { panic('not taken') }
		out.clear()
		encode_into(mut out, root)
	}
	assert gc_heap_usage().bytes_since_gc == before
}
