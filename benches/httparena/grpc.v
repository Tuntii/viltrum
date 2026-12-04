module main

import viltrum

// unary-grpc (h2c on 8080) and unary-grpc-tls (h2 on 8443): BenchmarkService.GetSum,
// through viltrum's gRPC calls (docs/grpc.md).

// message SumRequest { int32 a = 1; int32 b = 2; }
struct SumRequest {
	a int
	b int
}

// message SumReply { int32 result = 1; }
struct SumReply {
	result int
}

fn grpc_get_sum(mut c viltrum.Ctx) {
	mut req := SumRequest{}
	if !c.grpc_read(mut req) {
		return
	}
	// int32 arithmetic wraps, as it does in the other gRPC entries
	c.grpc_reply(SumReply{ result: req.a + req.b })
}
