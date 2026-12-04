module engine
import viltrum.driver

pub struct DriverIo {
mut:
	l   &Loop = unsafe { nil }
	idx int
}

pub fn (mut io DriverIo) deadline(fd int, deadline u64) {
        _ = fd
        io.l.driver_deadlines[io.idx] = i64(deadline)
}

pub fn (mut io DriverIo) watch(fd int, read bool, write bool) {
	mut l := io.l
	for l.driver_by_fd.len <= fd {
		l.driver_by_fd << -1
		l.driver_watched << false
	}
	l.driver_by_fd[fd] = io.idx
	mut events := u32(0)
	if read {
		events |= u32(C.EPOLLIN)
	}
	if write {
		events |= u32(C.EPOLLOUT)
	}
	if l.driver_watched[fd] {
		l.ctl(C.EPOLL_CTL_MOD, fd, events)
	} else {
		l.ctl(C.EPOLL_CTL_ADD, fd, events)
		l.driver_watched[fd] = true
	}
}

pub fn (mut io DriverIo) unwatch(fd int) {
	mut l := io.l
	l.ctl(C.EPOLL_CTL_DEL, fd, 0)
	if fd < l.driver_by_fd.len {
		l.driver_by_fd[fd] = -1
		l.driver_watched[fd] = false
	}
}

pub fn (mut io DriverIo) wake_at(ns i64) {
	io.l.driver_deadlines[io.idx] = ns
}

pub fn (mut io DriverIo) resume(t driver.Ticket, val u64) {
	io.l.driver_resumes << driver.DriverResume{ ticket: t, val: val }
}