module main

import viltrum

fn grpc_call(body []u8) []u8 {
	mut app := viltrum.new()
	app.post('/g', grpc_get_sum)
	raw := 'POST /g HTTP/1.1\r\nHost: x\r\nContent-Length: ${body.len}\r\n\r\n${body.bytestr()}'
	out := app.handle_raw(raw) or { panic(err) }
	return out[out.index('\r\n\r\n') or { panic(out) } + 4..].bytes()
}

fn test_get_sum() {
	// the benchmark's request: SumRequest{a = 1, b = 2}
	assert grpc_call([u8(0), 0, 0, 0, 4, 0x08, 1, 0x10, 2]) == [u8(0), 0, 0, 0, 2, 0x08, 3]
	// multi-byte varints, fields in any order, an unknown field skipped
	assert grpc_call([u8(0), 0, 0, 0, 9, 0x10, 0xe7, 0x07, 0x1a, 1, 0x41, 0x08, 0xac, 0x02]) == [
		u8(0), 0, 0, 0, 3, 0x08, 0x93, 0x0a]
	// a + b = 0 leaves the field out; a negative int32 is ten bytes
	assert grpc_call([u8(0), 0, 0, 0, 0]) == [u8(0), 0, 0, 0, 0]
	assert grpc_call([u8(0), 0, 0, 0, 2, 0x08, 0x7f]).len == 7
	neg := grpc_call([u8(0), 0, 0, 0, 11, 0x08, 0xfe, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
		0xff, 0x01])
	assert neg == [u8(0), 0, 0, 0, 11, 0x08, 0xfe, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
		0x01]
	// malformed: an empty body comes back
	for bad in [[u8(0), 0, 0, 0, 3, 0x08, 1], [u8(0), 0, 0, 0, 2, 0x08, 0x80],
		[u8(1), 0, 0, 0, 2, 0x08, 1], [u8(0), 0, 0, 0, 2, 0x0d, 1]] {
		assert grpc_call(bad) == []u8{}
	}
}
