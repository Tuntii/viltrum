module engine

import time

struct ProofSource {
	dummy int
}

fn (mut s ProofSource) register(mut _l &Loop) {}
fn (mut s ProofSource) on_readable(mut _l &Loop, _fd int) {}
fn (mut s ProofSource) on_writable(mut _l &Loop, _fd int) {}
fn (mut s ProofSource) on_timer(mut _l &Loop) {}
fn (s ProofSource) next_ns() i64 {
	return max_i64
}
fn (mut s ProofSource) on_close(mut _l &Loop, _fd int) {}

@[heap]
struct ProofWorker {
mut:
	fd_read      int = -1
	fd_write     int = -1
	buf          [4096]u8
	read_n       int
	fired        int
	next         i64
	window       i64
	shared_fired &i64 = unsafe { nil }
	shared_read  &i64 = unsafe { nil }
}

fn (mut w ProofWorker) register(mut l &Loop) {
	// Per-worker state: never store the prototype `&w`.
	// Open a fresh pipe for this worker, add it to epoll, then store
	// the per-worker instance in the map.
	mut fds := [2]int{}
	if C.pipe(&fds[0]) != 0 {
		return
	}
	mut per := &ProofWorker{
		fd_read:      fds[0]
		fd_write:     fds[1]
		window:       w.window
		next:         time.sys_mono_now() + w.window
		shared_fired: w.shared_fired
		shared_read:  w.shared_read
	}
	if !l.ctl(C.EPOLL_CTL_ADD, per.fd_read, u32(C.EPOLLIN)) {
		C.close(per.fd_read)
		C.close(per.fd_write)
		return
	}
	l.add_source_fd(per.fd_read, mut per)
}

fn (mut w ProofWorker) on_readable(mut _l &Loop, fd int) {
	n := C.read(fd, &w.buf[0], u64(w.buf.len))
	if n > 0 {
		w.read_n++
		if w.shared_read != unsafe { nil } {
			unsafe { *w.shared_read = *w.shared_read + 1 }
		}
	}
}

fn (mut w ProofWorker) on_writable(mut _l &Loop, _fd int) {}

fn (mut w ProofWorker) on_timer(mut _l &Loop) {
	w.fired++
	if w.shared_fired != unsafe { nil } {
		unsafe { *w.shared_fired = *w.shared_fired + 1 }
	}
	w.next = time.sys_mono_now() + w.window
	C.write(w.fd_write, 'x'.str, 1)
}

fn (w ProofWorker) next_ns() i64 {
	return w.next
}

fn (mut w ProofWorker) on_close(mut _l &Loop, _fd int) {
	C.close(w.fd_read)
	C.close(w.fd_write)
	w.fd_read = -1
	w.fd_write = -1
}