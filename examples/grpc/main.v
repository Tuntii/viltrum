module main

import viltrum

// A unary gRPC service, helloworld.Greeter/SayHello (helloworld.proto beside this file),
// over cleartext HTTP/2 (h2c) on 50051. The messages are V structs: viltrum encodes and
// decodes them itself, no protobuf library or code generator (docs/grpc.md).

// message HelloRequest { string name = 1; }
struct HelloRequest {
	name string
}

// message HelloReply { string message = 1; }
struct HelloReply {
	message string
}

fn say_hello(mut c viltrum.Ctx) {
	mut req := HelloRequest{}
	// false: answered already, grpc-status 13 (INTERNAL) for a malformed message
	if !c.grpc_read(mut req) {
		return
	}
	c.grpc_reply(HelloReply{ message: 'Hello ${req.name}' })
}

fn build_app() &viltrum.App {
	mut app := viltrum.new()
	app.post('/helloworld.Greeter/SayHello', say_hello)
	return app
}

fn main() {
	app := build_app()
	app.serve([
		viltrum.Listener{
			addr:  '127.0.0.1:50051'
			http2: true // gRPC clients speak HTTP/2 with prior knowledge
		},
	]) or { panic(err) }
}
