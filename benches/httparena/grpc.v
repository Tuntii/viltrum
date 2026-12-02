module main

import viltrum

// unary-grpc (h2c on 8080) and unary-grpc-tls (h2 on 8443): BenchmarkService.GetSum.
// The request body is one gRPC message (a zero flag byte, a 4-byte big-endian length,
// then SumRequest{int32 a = 1; int32 b = 2} in protobuf); the reply is SumReply{int32
// result = 1} framed the same way, and the call's status goes out as a trailer field.
// V has no gRPC or protobuf library, so the three varints are read and written here.
fn grpc_get_sum(mut c viltrum.Ctx) {
	b := c.body()
	if b.len < 5 || b[0] != 0 {
		// a compressed message: no grpc-encoding was offered, so none is understood
		grpc_fail(mut c, if b.len >= 5 { '12' } else { '13' })
		return
	}
	n := (u32(b[1]) << 24) | (u32(b[2]) << 16) | (u32(b[3]) << 8) | u32(b[4])
	if n != u32(b.len - 5) {
		grpc_fail(mut c, '13')
		return
	}
	mut a := i32(0)
	mut bb := i32(0)
	mut p := 5
	for p < b.len {
		key, k := uvarint(b, p)
		if k < 0 {
			grpc_fail(mut c, '13')
			return
		}
		p = k
		match key & 7 {
			0 {
				v, q := uvarint(b, p)
				if q < 0 {
					grpc_fail(mut c, '13')
					return
				}
				p = q
				if key >> 3 == 1 {
					a = i32(v)
				} else if key >> 3 == 2 {
					bb = i32(v)
				}
			}
			1 {
				p += 8
			}
			5 {
				p += 4
			}
			2 {
				l, q := uvarint(b, p)
				if q < 0 || l > u64(b.len - q) {
					grpc_fail(mut c, '13')
					return
				}
				p = q + int(l)
			}
			else {
				grpc_fail(mut c, '13')
				return
			}
		}
	}
	if p != b.len {
		grpc_fail(mut c, '13')
		return
	}
	sum := a + bb // int32 arithmetic wraps, as it does in the other gRPC entries
	mut out := [16]u8{}
	mut m := 5
	if sum != 0 { // proto3 leaves a zero field out
		out[m] = 0x08
		m++
		mut v := u64(i64(sum)) // a negative int32 is sign-extended: ten bytes
		for v >= 0x80 {
			out[m] = u8(v) | 0x80
			v >>= 7
			m++
		}
		out[m] = u8(v)
		m++
	}
	out[4] = u8(m - 5)
	c.set_trailer('grpc-status', '0')
	c.bytes(200, 'application/grpc', out[..m])
}

fn grpc_fail(mut c viltrum.Ctx, status string) {
	c.set_trailer('grpc-status', status)
	c.bytes(200, 'application/grpc', []u8{})
}

// uvarint reads a protobuf varint at b[p]: its value and the offset past it, -1 when
// b ends inside it or it runs past ten bytes.
fn uvarint(b []u8, p int) (u64, int) {
	mut v := u64(0)
	mut s := u32(0)
	mut i := p
	for i < b.len && i - p < 10 {
		x := b[i]
		v |= u64(x & 0x7f) << s
		i++
		if x < 0x80 {
			return v, i
		}
		s += 7
	}
	return 0, -1
}
