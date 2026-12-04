module http1

import time
import viltrum.driver

struct FakeIo {
mut:
	resumes []driver.DriverResume
}

fn (mut io FakeIo) deadline(fd int, deadline u64) {
	_ = fd
	_ = deadline
}

fn (mut io FakeIo) watch(fd int, read bool, write bool) {
	_ = fd
	_ = read
	_ = write
}

fn (mut io FakeIo) unwatch(fd int) {
	_ = fd
}

fn (mut io FakeIo) wake_at(ns i64) {
	_ = ns
}

fn (mut io FakeIo) resume(t driver.Ticket, val u64) {
	io.resumes << driver.DriverResume{ ticket: t, val: val }
}

struct FakeParked {
	ticket driver.Ticket
	due    i64
	ctx    &Context
}

struct FakeDriver {
mut:
	parked []FakeParked
}

fn (d FakeDriver) id() driver.DriverId {
	return driver.DriverId{ id: 0 }
}

fn (mut d FakeDriver) readable(mut io driver.DriverIo, fd int) {}
fn (mut d FakeDriver) writable(mut io driver.DriverIo, fd int) {}

fn (mut d FakeDriver) tick(mut io driver.DriverIo, now i64) {
	_ = io
	mut remaining := []FakeParked{}
	for p in d.parked {
		if now >= p.due {
			mut c := p.ctx
			c.park_resumed = driver.Resumed{ err: driver.ResumedErr.none, val: 42 }
			c.parking = false
			cb := c.defer_cb
			arg := c.defer_arg
			c.deferred = false
			c.defer_token = 0
			if cb != unsafe { nil } {
				cb(mut c, arg)
			}
		} else {
			remaining << p
		}
	}
	d.parked = remaining
}

fn (mut d FakeDriver) close(mut io driver.DriverIo) {}

fn slow_cb(mut c Context, arg u64) {
	_ = arg
	c.text(200, 'slow ok')
}

fn test_fake_driver_latency() {
	mut c := test_ctx('GET /slow HTTP/1.1\r\nHost: h\r\n\r\n')!
	mut fake := &FakeDriver{}

	ticket := c.park(200, slow_cb, 0)
	assert c.parking
	assert !c.responded

	start := time.now().unix_nano()
	fake.parked << FakeParked{ ticket: ticket, due: start + 50_000_000, ctx: &c }

	// tick before due: must not resume
	mut io := FakeIo{}
	fake.tick(mut io, start)
	assert c.parking
	assert !c.responded

	// tick after due: must resume and run cb
	fake.tick(mut io, start + 60_000_000)
	assert !c.parking
	assert c.responded
	assert c.out.bytestr().contains('slow ok')

	// fast request without park must not be blocked
	mut fast := test_ctx('GET /fast HTTP/1.1\r\nHost: h\r\n\r\n')!
	fast.text(200, 'fast ok')
	assert fast.responded
}