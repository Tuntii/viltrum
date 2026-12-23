module http2

import encoding.hex
import os
import rand

fn qfields(src []u8) ([]string, int) {
	mut out := []u8{}
	mut fs := Fields{}
	r := qpack_decode(src, mut out, mut fs, 1 << 20)
	mut got := []string{}
	for k in 0 .. fs.n {
		f := fs.f[k]
		got << out[f.name_off..f.name_off + f.name_len].bytestr() + ': ' +
			out[f.value_off..f.value_off + f.value_len].bytestr()
	}
	return got, r
}

fn test_qpack_rfc9204_b1() {
	// RFC 9204 B.1: a literal with a static name reference
	src := hex.decode('0000510b2f696e6465782e68746d6c') or { panic(err) }
	got, r := qfields(src)
	assert r == qpack_ok
	assert got == [':path: /index.html']
}

fn test_qpack_roundtrip() {
	mut b := []u8{}
	qpack_begin(mut b)
	qpack_field(mut b, ':status', '200')
	qpack_field(mut b, ':status', '418')
	qpack_field(mut b, 'Content-Type', 'text/plain;charset=utf-8')
	qpack_field(mut b, 'content-length', '42')
	qpack_field(mut b, 'X-Custom', 'v')
	assert b[2] == 0xc0 | 25 // :status 200 is static entry 25
	got, r := qfields(b)
	assert r == qpack_ok
	assert got == [':status: 200', ':status: 418', 'content-type: text/plain;charset=utf-8',
		'content-length: 42', 'x-custom: v']
}

fn test_qpack_huffman_and_static() {
	// :method GET, :scheme https, :path / , then www.example.com Huffman coded as :authority
	src := hex.decode('0000d1d7c1508cf1e3c2e5f23a6ba0ab90f4ff') or { panic(err) }
	got, r := qfields(src)
	assert r == qpack_ok
	assert got == [':method: GET', ':scheme: https', ':path: /', ':authority: www.example.com']
}

fn test_qpack_refuses_dynamic() {
	for s in ['0100d1', '0000' + '10', '0000' + '00', '0000' + '81', '00', '0000' + '5f'] {
		src := hex.decode(s) or { panic(err) }
		_, r := qfields(src)
		assert r == qpack_bad, s
	}
}

fn test_huff_encode_rfc7541() {
	// RFC 7541 C.4 and C.6
	cases := {
		'www.example.com':               'f1e3c2e5f23a6ba0ab90f4ff'
		'no-cache':                      'a8eb10649cbf'
		'custom-key':                    '25a849e95ba97d7f'
		'custom-value':                  '25a849e95bb8e8b4bf'
		'302':                           '6402'
		'private':                       'aec3771a4b'
		'Mon, 21 Oct 2013 20:13:21 GMT': 'd07abe941054d444a8200595040b8166e082a62d1bff'
		'https://www.example.com':       '9d29ad171863c78f0b97c8e9ae82ae43d3'
	}
	for s, want in cases {
		mut b := []u8{}
		huff_encode(mut b, s, false)
		assert hex.encode(b) == want, s
		assert huff_size(s, false) == b.len, s
	}
	mut b := []u8{}
	huff_encode(mut b, 'WWW.Example.COM', true)
	assert hex.encode(b) == 'f1e3c2e5f23a6ba0ab90f4ff'
}

fn test_huff_encode_every_byte() {
	mut all := []u8{len: 256, init: u8(index)}
	s := all.bytestr()
	mut b := []u8{}
	huff_encode(mut b, s, false)
	assert b.len == huff_size(s, false)
	mut back := []u8{}
	assert huff_decode(b, 0, b.len, mut back)
	assert back == all
}

fn test_qpack_baseline_bytes() {
	// what /baseline11 answers over HTTP/3: before Huffman and the media type match it
	// was 65 bytes (content-type a 27-byte literal, date a 31-byte one); the date is now
	// 24 of the 32
	mut b := []u8{}
	qpack_begin(mut b)
	qpack_field(mut b, ':status', '200')
	qpack_field(mut b, 'Content-Type', 'text/plain; charset=utf-8')
	qpack_field(mut b, 'Content-Length', '42')
	qpack_field(mut b, 'Date', 'Wed, 10 Dec 2026 12:00:00 GMT')
	got, r := qfields(b)
	assert r == qpack_ok
	assert got == [':status: 200', 'content-type: text/plain;charset=utf-8', 'content-length: 42',
		'date: Wed, 10 Dec 2026 12:00:00 GMT']
	assert b[3] == 0xc0 | 54 // the static entry, not a literal
	assert b.len == 32
	// application/json is static entry 46
	b.clear()
	qpack_field(mut b, 'content-type', 'application/json')
	assert b == [u8(0xc0 | 46)]
}

fn test_qpack_literal_names_huffman() {
	mut b := []u8{}
	qpack_begin(mut b)
	qpack_field(mut b, 'X-Custom', 'Some Value')
	qpack_field(mut b, 'x-a', '')
	assert b[2] & 0xe8 == 0x28 // literal name, Huffman coded
	got, r := qfields(b)
	assert r == qpack_ok
	assert got == ['x-custom: Some Value', 'x-a: ']
}

fn test_media_eq() {
	assert media_eq('text/plain; charset=utf-8', 'text/plain;charset=utf-8')
	assert media_eq('text/html;charset=utf-8', 'text/html; charset=utf-8')
	assert media_eq('text/plain', 'text/plain')
	assert !media_eq('text/plain; charset=utf-8', 'text/plain')
	assert !media_eq('text/plain', 'text/plain;charset=utf-8')
	assert !media_eq('text/plain ;charset=utf-8', 'text/plain;charset=utf-8')
	assert !media_eq('text/plain; charset=latin1', 'text/plain;charset=utf-8')
}

fn test_qpack_static_table() {
	assert qpack_names[qpack_ct_first] == 'content-type'
	assert qpack_names[qpack_ct_first - 1] != 'content-type'
	assert qpack_names[qpack_ct_last] == 'content-type'
	assert qpack_names[qpack_ct_last + 1] != 'content-type'
	assert qpack_names.len == qpack_static_len
	assert qpack_values.len == qpack_static_len
	assert qpack_names[25] == ':status' && qpack_values[25] == '200'
	assert qpack_names[54] == 'content-type' && qpack_values[54] == 'text/plain;charset=utf-8'
	assert qpack_names[98] == 'x-frame-options' && qpack_values[98] == 'sameorigin'
}

// Mutated field sections never upset the decoder, and what it gives stays in bounds.
fn test_qpack_mutation_fuzz() {
	n := os.getenv('VILTRUM_FUZZ_ITERS').int()
	mut seeds := [][]u8{}
	for lines in [':method GET;:path /;:scheme https;:authority a.b',
		':method POST;content-type application/json;x-long ${'v'.repeat(300)}',
		'cookie \x00\xff="";accept */*;x '] {
		mut b := []u8{}
		qpack_begin(mut b)
		for l in lines.split(';') {
			qpack_field(mut b, l.all_before(' '), l.all_after(' '))
		}
		seeds << b
	}
	iters := if n > 0 { n } else { 20000 }
	mut ok := 0
	for it in 0 .. iters {
		mut b := seeds[it % seeds.len].clone()
		for _ in 0 .. rand.intn(5)! {
			match rand.intn(4)! {
				0 {
					b[rand.intn(b.len)!] = u8(rand.intn(256)!)
				}
				1 {
					b = b[..1 + rand.intn(b.len)!].clone()
				}
				2 {
					b.insert(rand.intn(b.len + 1)!, u8(0xff)) // the longest integers
				}
				else {
					b.insert(rand.intn(b.len + 1)!, u8(rand.intn(256)!))
				}
			}
		}
		max := 1 + rand.intn(1000)!
		mut out := []u8{}
		mut fs := Fields{}
		r := qpack_decode(b, mut out, mut fs, max)
		assert r in [qpack_ok, qpack_bad, qpack_too_large]
		assert fs.n <= max_block_fields && fs.size <= max
		mut size := 0
		for k in 0 .. fs.n {
			f := fs.f[k]
			assert f.name_off >= 0 && f.name_len >= 0 && f.value_len >= 0
			assert f.name_off + f.name_len == f.value_off && f.value_off + f.value_len <= out.len
			size += f.name_len + f.value_len + entry_overhead
		}
		assert size == fs.size
		ok += int(r == qpack_ok)
	}
	assert ok > 0
}
