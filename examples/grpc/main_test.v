module main

import viltrum

@[heap]
struct Seen {
mut:
	trailers []u8
}

// call sends one framed message to SayHello and returns the response body and its trailer
// fields. handle_raw speaks HTTP/1.1, which carries no trailers, so a wrapper reads the
// ones say_hello set from the Ctx.
fn call(msg []u8) ([]u8, string) {
	mut seen := &Seen{}
	mut app := viltrum.new()
	app.post('/helloworld.Greeter/SayHello', fn [mut seen] (mut c viltrum.Ctx) {
		say_hello(mut c)
		c.write_trailers(mut seen.trailers)
	})
	body := msg.bytestr()
	out := app.handle_raw('POST /helloworld.Greeter/SayHello HTTP/1.1\r\nHost: x\r\nContent-Type: application/grpc\r\nContent-Length: ${body.len}\r\n\r\n${body}') or {
		panic(err)
	}
	assert out.starts_with('HTTP/1.1 200 ')
	assert out.contains('Content-Type: application/grpc\r\n')
	return out[out.index('\r\n\r\n') or { panic(out) } + 4..].bytes(), seen.trailers.bytestr()
}

fn test_say_hello() {
	// HelloRequest{name: "ada"}: field 1, length 3, then the bytes
	body, trailers := call([u8(0), 0, 0, 0, 5, 0x0a, 3, `a`, `d`, `a`])
	mut want := [u8(0), 0, 0, 0, 11, 0x0a, 9]
	want << 'Hello ada'.bytes()
	assert body == want
	assert trailers == 'grpc-status: 0\r\n'
}

fn test_malformed_message_is_internal() {
	// the name says 5 bytes, 1 follows
	body, trailers := call([u8(0), 0, 0, 0, 3, 0x0a, 5, `a`])
	assert body.len == 0
	assert trailers == 'grpc-status: 13\r\n'
}
