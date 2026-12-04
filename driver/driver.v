module driver

pub struct DriverId {
pub:
	id int
}

pub struct Ticket {
pub:
	worker int
	token  u64
}

pub enum ResumedErr {
	none
	timeout
	closed
}

pub struct Resumed {
pub:
	err ResumedErr
	val u64
}

pub struct DriverResume {
pub:
	ticket Ticket
	val    u64
}

pub interface DriverIo {
mut:
	resume(t Ticket, val u64)
	watch(fd int, read bool, write bool)
	unwatch(fd int)
	deadline(fd int, deadline u64)
}

pub interface Driver {
	id() DriverId
mut:
	ptr() voidptr
	readable(mut io DriverIo, fd int)
	writable(mut io DriverIo, fd int)
	tick(mut io DriverIo, now i64)
	close(mut io DriverIo)
}

pub interface DriverFactory {
	create(mut io DriverIo) !Driver
}