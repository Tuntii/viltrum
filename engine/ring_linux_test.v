module engine

fn C.socketpair(domain int, typ int, protocol int, sv voidptr) int

// Below the threshold viltrum_ring_batch calls send(), from it on the ring sends. Either
// way every socket gets its own part of the slab, an entry whose connection closed (fd -1)
// is skipped, and a socket that is full has sent 0.
fn test_ring_batch_on_both_sides_of_the_threshold() {
	ring := C.viltrum_ring_new(ring_entries)
	defer {
		C.viltrum_ring_free(ring)
	}
	if isnil(ring) {
		eprintln('no io_uring here, so no worker calls viltrum_ring_batch: skipped')
		return
	}
	for n in [1, 2, 3, 40] {
		mut q := []C.viltrum_send{len: n}
		mut slab := []u8{}
		mut fds := [][2]i32{}
		for i in 0 .. n {
			sv := [2]i32{}
			assert C.socketpair(C.AF_UNIX, C.SOCK_STREAM, 0, &sv[0]) == 0
			fds << sv
			text := 'response ${i};'
			q[i].fd = if i == 1 && n > 2 { -1 } else { int(sv[0]) }
			q[i].off = slab.len
			q[i].len = text.len
			slab << text.bytes()
		}
		if n > 1 {
			junk := []u8{len: 4096}
			for C.send(fds[n - 1][0], junk.data, junk.len, C.MSG_DONTWAIT) > 0 {
			}
		}
		assert C.viltrum_ring_batch(ring, q.data, n, slab.data) == 0
		for i in 0 .. n {
			if i > 0 && (i == 1 || i == n - 1) {
				assert q[i].sent == 0
			} else {
				mut buf := []u8{len: 64}
				got := C.recv(fds[i][1], buf.data, buf.len, C.MSG_DONTWAIT)
				assert buf[..int(got)].bytestr() == 'response ${i};'
				assert q[i].sent == int(got)
			}
			C.close(fds[i][0])
			C.close(fds[i][1])
		}
	}
}
