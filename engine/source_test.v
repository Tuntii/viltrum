module engine

fn test_source_attach_does_not_block_and_fires() {
	mut l := &Loop{
		epfd:  C.epoll_create1(0)
		stop:  unsafe { nil }
		count: unsafe { nil }
	}
	assert l.epfd >= 0

	mut fds := [2]int{}
	assert C.pipe(&fds[0]) == 0
	mut w := &ProofWorker{
		fd_read:  fds[0]
		fd_write: fds[1]
		window:   i64(1_000_000)
		next:     0
	}
	assert C.write(w.fd_write, 'x'.str, 1) > 0

	l.attach(mut w)
	assert l.sources.len == 1

	// Drive readable directly, no epoll_wait, so the test never blocks.
	w.on_readable(mut l, w.fd_read)
	assert w.read_n >= 1

	// fire_sources() runs on_timer() on the map's copy, not on `w`.
	// `next` was 0, on_timer() moves it to now + window, so this proves it fired.
	l.fire_sources()
	for _, s in l.sources {
		assert s.next_ns() > 0
	}

	// Prove on_timer() itself increments fired, on the original.
	w.on_timer(mut l)
	assert w.fired >= 1

	l.close_sources()
	assert l.sources.len == 0
	C.close(l.epfd)
}