# gRPC (unary)

A gRPC call is an HTTP/2 POST to `/<package>.<Service>/<Method>` with `content-type: application/grpc`. The
body is one length-prefixed protobuf message, and the call's status goes out as a trailer field after the
response body. Viltrum serves it with an ordinary route; the messages are V structs, encoded and decoded by
`viltrum.protobuf`, generated at compile time (no `.proto` files, no code generator).

```v
import viltrum

// message HelloRequest { string name = 1; }
struct HelloRequest {
	name string
}

// message HelloReply { string message = 1; int32 count = 2; }
struct HelloReply {
	message string
	count   int
}

fn main() {
	mut app := viltrum.new()
	app.post('/helloworld.Greeter/SayHello', say_hello)
	app.serve([
		viltrum.Listener{
			addr:  '0.0.0.0:50051'
			http2: true // cleartext h2c: gRPC clients speak HTTP/2 with prior knowledge
		},
	])!
}

fn say_hello(mut c viltrum.Ctx) {
	mut req := HelloRequest{}
	if !c.grpc_read(mut req) {
		return // answered already: INTERNAL for a malformed message, UNIMPLEMENTED for a compressed one
	}
	if req.name == '' {
		c.grpc_fail(.invalid_argument)
		return
	}
	c.grpc_reply(HelloReply{ message: 'Hello', count: req.name.len })
}
```

| | |
|---|---|
| `c.grpc_read(mut msg) bool` | decodes the request message into `msg`; on a bad body it answers the call and returns false |
| `c.grpc_reply(msg)` | answers with `msg` framed as one gRPC message and `grpc-status: 0` |
| `c.grpc_fail(code)` | answers with no message and `grpc-status: code` (`viltrum.GrpcCode`: `.not_found`, `.internal`, ...) |

All three answer HTTP status 200, as gRPC does: the call's own status is the `grpc-status` trailer. For a
`grpc-message` trailer, call `c.set_trailer('grpc-message', ...)` (percent-encoded) before `c.grpc_fail`.

Over TLS, add `tls: viltrum.TlsOptions{...}` to the listener: gRPC clients agree on `h2` by ALPN
([tls.md](./tls.md)).

## Messages

Fields are numbered as V numbers enum values: the first field is 1, each next one is one more. `@[pb: N]`
gives a field number N and the fields after it go on from N + 1; `@[pb: '-']` keeps a field off the wire.
V 0.5.3 alone refuses the name `pb` under `-prod`; write `@['pb: N']` there, which every version reads the same.

```v
// message Order { int64 id = 1; string note = 2; repeated Item items = 5; bool paid = 6; }
struct Order {
	id    i64
	note  string
	items []Item @[pb: 5]
	paid  bool   // 6
	cache string @[pb: '-'] // not part of the message
}
```

| V | protobuf |
|---|---|
| `int`, `i32` | int32 |
| `i64`, `u32`, `u64`, `bool` | int64, uint32, uint64, bool |
| an enum | enum |
| `f32`, `f64` | float, double |
| `string`, `[]u8` | string, bytes |
| a struct | a message |
| `[]T` | repeated T (numbers packed) |

- A zero or empty field is not sent, as in proto3; a message field always is. Unknown fields are skipped.
- `string` and `[]u8` fields of a decoded request are views into the request body, valid until the handler
  returns. `.clone()` one to keep it.
- Encoding and decoding allocate nothing, except that a repeated field grows its array, and that on V 0.5.2 a
  field that has attributes costs one small allocation per message (it builds the attribute list on every use):
  put `@[pb: N]` only where the numbering has a gap.
- Not supported: sint32/sint64 (zigzag), fixed32/fixed64/sfixed types, maps, oneof, optional field presence,
  the well-known types.

`viltrum.protobuf.encode_into(mut out, msg)` and `viltrum.protobuf.decode(bytes, mut msg)` are the codec on its
own, for protobuf outside a gRPC call.

## What is not served

| | |
|---|---|
| Streaming RPCs (client, server or bidirectional) | trailers are not sent after a streaming response (`c.stream`) |
| Compressed messages (`grpc-encoding`) | `c.grpc_read` answers `12` UNIMPLEMENTED when the flag byte is not 0 |
| gRPC over HTTP/1.1 or HTTP/3 | trailer fields go out over HTTP/2 only ([http3.md](./http3.md)) |
| Deadlines (`grpc-timeout`) | the header reaches the handler (`c.header`); acting on it is up to you |
| Reflection, health checking | not part of viltrum |
