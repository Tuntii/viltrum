module http1

import time
import viltrum.driver

struct FakeIo {
mut:
	resumes     []driver.DriverResume
	calls       []string
	watched_fds []int
}

fn (io FakeIo) is_watched(fd int) bool {
	for f in io.watched_fds {
		if f == fd {
			return true
		}
	}
	return false
}

fn (mut io FakeIo) deadline(fd int, deadline u64) {
	_ = fd
	_ = deadline
}

fn (mut io FakeIo) watch(fd int, read bool, write bool) {
	_ = read
	_ = write
	io.calls << 'watch'
	if !io.is_watched(fd) {
		io.watched_fds << fd
	}
}

fn (mut io FakeIo) unwatch(fd int) {
	io.calls << 'unwatch'
	mut remaining := []int{}
	for f in io.watched_fds {
		if f != fd {
			remaining << f
		}
	}
	io.watched_fds = remaining
}

fn (mut io FakeIo) wake_at(ns u64) {
	_ = ns
}

fn (mut io FakeIo) resume(t driver.Ticket, val u64) {
	io.resumes << driver.DriverResume{
		ticket: t
		val:    val
	}
}

fn (mut io FakeIo) resume_err(t driver.Ticket, err driver.ResumedErr) {
	io.resumes << driver.DriverResume{
		ticket: t
		val:    0
		err:    err
	}
}

struct FakeParked {
	ticket driver.Ticket
	due    i64
	ctx    &Context
	fail   bool
}

struct FakeDriver {
mut:
	parked       []FakeParked
	resume_count int
	close_count  int
	fd           int
	connected    bool
}

fn (d FakeDriver) id() driver.DriverId {
	return driver.DriverId{
		id: 0
	}
}

fn (mut d FakeDriver) ptr() voidptr {
	return voidptr(d)
}

fn (mut d FakeDriver) readable(mut io driver.DriverIo, fd int) {
	_ = io
	_ = fd
}

fn (mut d FakeDriver) writable(mut io driver.DriverIo, fd int) {
	_ = io
	_ = fd
}

fn (mut d FakeDriver) tick(mut io driver.DriverIo, now i64) {
	_ = io
	mut remaining := []FakeParked{}
	for p in d.parked {
		if !p.ctx.parking {
			continue // stale, already timed out / resumed elsewhere, drop
		}
		if now >= p.due {
			d.resume_count++
			mut c := p.ctx
			if p.fail {
				c.park_resumed = driver.Resumed{
					err: driver.ResumedErr.timeout
					val: 0
				}
			} else {
				c.park_resumed = driver.Resumed{
					err: driver.ResumedErr.none
					val: 42
				}
			}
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

fn (mut d FakeDriver) close(mut io driver.DriverIo) {
	if d.fd >= 0 {
		io.unwatch(d.fd)
	}
	d.fd = -1
	d.connected = false
	d.close_count++
}

// problem while connected: fd itself dies midway
fn (mut d FakeDriver) on_fd_error(mut io FakeIo) {
	old_fd := d.fd
	if old_fd >= 0 {
		io.unwatch(old_fd)
	}
	d.connected = false
	d.fd = -1
	for p in d.parked {
		mut c := p.ctx
		if !c.parking {
			continue
		}
		c.park_resumed = driver.Resumed{
			err: driver.ResumedErr.timeout
			val: 0
		}
		c.parking = false
		cb := c.defer_cb
		arg := c.defer_arg
		c.deferred = false
		c.defer_token = 0
		if cb != unsafe { nil } {
			cb(mut c, arg)
		}
	}
	d.parked.clear()
}

fn (mut d FakeDriver) reconnect(mut io FakeIo, new_fd int) {
	d.fd = new_fd
	d.connected = true
	io.watch(new_fd, true, false)
}

fn slow_cb(mut c Context, arg u64) {
	_ = arg
	c.text(200, 'slow ok')
}

fn slow_err_cb(mut c Context, arg u64) {
	_ = arg
	if c.park_resumed.err != driver.ResumedErr.none {
		c.text(200, 'slow err')
		return
	}
	c.text(200, 'slow ok')
}

fn close_drivers_once(mut d FakeDriver, mut io FakeIo) {
	if d.close_count > 0 {
		return
	}
	d.close(mut io)
}

fn test_fake_driver_latency() {
	mut c := test_ctx('GET /slow HTTP/1.1\r\nHost: h\r\n\r\n')!
	mut fake := &FakeDriver{}

	ticket := c.park(200, slow_cb, 0)
	assert c.parking
	assert !c.responded

	start := time.now().unix_nano()
	fake.parked << FakeParked{
		ticket: ticket
		due:    start + 50_000_000
		ctx:    &c
	}

	mut io := FakeIo{}
	fake.tick(mut io, start)
	assert c.parking
	assert !c.responded

	fake.tick(mut io, start + 60_000_000)
	assert !c.parking
	assert c.responded
	assert c.out.bytestr().contains('slow ok')

	mut fast := test_ctx('GET /fast HTTP/1.1\r\nHost: h\r\n\r\n')!
	fast.text(200, 'fast ok')
	assert fast.responded
}

fn test_fake_driver_resume_err_propagates() {
	mut c := test_ctx('GET /slow HTTP/1.1\r\nHost: h\r\n\r\n')!
	mut fake := &FakeDriver{}
	ticket := c.park(200, slow_err_cb, 0)
	start := time.now().unix_nano()
	fake.parked << FakeParked{
		ticket: ticket
		due:    start + 50_000_000
		ctx:    &c
		fail:   true
	}
	mut io := FakeIo{}
	fake.tick(mut io, start + 60_000_000)
	assert !c.parking
	assert c.responded
	assert c.out.bytestr().contains('slow err')
}

fn test_fake_driver_double_tick_does_not_double_resume() {
	mut c := test_ctx('GET /slow HTTP/1.1\r\nHost: h\r\n\r\n')!
	mut fake := &FakeDriver{}
	ticket := c.park(200, slow_cb, 0)
	start := time.now().unix_nano()
	fake.parked << FakeParked{
		ticket: ticket
		due:    start + 50_000_000
		ctx:    &c
	}
	mut io := FakeIo{}
	fake.tick(mut io, start + 60_000_000)
	assert fake.resume_count == 1
	assert c.responded
	fake.tick(mut io, start + 70_000_000)
	assert fake.resume_count == 1
	assert fake.parked.len == 0
}

fn test_fake_driver_stale_park_after_timeout_is_dropped() {
	mut c := test_ctx('GET /slow HTTP/1.1\r\nHost: h\r\n\r\n')!
	mut fake := &FakeDriver{}
	ticket := c.park(200, slow_cb, 0)
	start := time.now().unix_nano()
	fake.parked << FakeParked{
		ticket: ticket
		due:    start + 50_000_000
		ctx:    &c
	}
	c.parking = false
	mut io := FakeIo{}
	fake.tick(mut io, start + 60_000_000)
	assert fake.resume_count == 0
	assert !c.responded
	assert fake.parked.len == 0
}

fn test_fake_driver_lifecycle_close_once_and_unwatch_first() {
	mut fake := &FakeDriver{
		fd: 7
	}
	mut io := FakeIo{}
	io.watch(7, true, false)
	assert io.is_watched(7)
	close_drivers_once(mut fake, mut io)
	close_drivers_once(mut fake, mut io)
	assert fake.close_count == 1
	assert !io.is_watched(7)
	assert fake.fd == -1
}

fn test_fake_driver_factory_failure_cleans_up_created() {
	mut io := FakeIo{}
	mut first := &FakeDriver{
		fd: 7
	}
	io.watch(7, true, false)
	factory_failed := true
	if factory_failed {
		close_drivers_once(mut first, mut io)
	}
	assert first.close_count == 1
	assert !io.is_watched(7)
}

// --- new: removing / reconnect ---

fn test_fake_driver_unwatch_removes_fd_and_allows_reuse() {
	mut io := FakeIo{}
	mut fake := &FakeDriver{
		fd:        7
		connected: true
	}
	io.watch(7, true, false)
	assert io.is_watched(7)

	// driver closes: must unwatch before fd is reused
	fake.close(mut io)
	assert !io.is_watched(7)
	assert fake.fd == -1

	// OS reuses fd 7 for a new HTTP connection, driver must not get its events
	io.watch(7, true, false)
	assert io.is_watched(7)
	assert fake.fd != 7
}

fn test_fake_driver_mid_connection_fd_fails_then_reconnects() {
	mut c := test_ctx('GET /slow HTTP/1.1\r\nHost: h\r\n\r\n')!
	mut io := FakeIo{}
	mut fake := &FakeDriver{
		fd:        7
		connected: true
	}
	io.watch(7, true, false)

	// one request parked while connected
	ticket := c.park(200, slow_err_cb, 0)
	start := time.now().unix_nano()
	fake.parked << FakeParked{
		ticket: ticket
		due:    start + 50_000_000
		ctx:    &c
	}

	// fd dies midway: remove from epoll, fail parked, not forever disconnected
	fake.on_fd_error(mut io)
	assert !io.is_watched(7)
	assert !fake.connected
	assert fake.fd == -1
	assert !c.parking
	assert c.responded
	assert c.out.bytestr().contains('slow err')
	assert fake.parked.len == 0

	// reconnect on a new fd to the same DB server
	fake.reconnect(mut io, 9)
	assert fake.connected
	assert fake.fd == 9
	assert io.is_watched(9)

	// new request on the new fd works
	mut c2 := test_ctx('GET /slow HTTP/1.1\r\nHost: h\r\n\r\n')!
	ticket2 := c2.park(200, slow_cb, 0)
	fake.parked << FakeParked{
		ticket: ticket2
		due:    start + 50_000_000
		ctx:    &c2
	}
	fake.tick(mut io, start + 60_000_000)
	assert c2.responded
	assert c2.out.bytestr().contains('slow ok')
}

// --- new: problems while connected, connection stays ---

fn test_fake_driver_problem_while_connected_one_request_fails_connection_stays() {
	mut io := FakeIo{}
	mut fake := &FakeDriver{
		fd:        7
		connected: true
	}
	io.watch(7, true, false)

	mut c1 := test_ctx('GET /slow HTTP/1.1\r\nHost: h\r\n\r\n')!
	mut c2 := test_ctx('GET /slow HTTP/1.1\r\nHost: h\r\n\r\n')!
	start := time.now().unix_nano()
	t1 := c1.park(200, slow_err_cb, 0)
	t2 := c2.park(200, slow_err_cb, 0)
	fake.parked << FakeParked{
		ticket: t1
		due:    start + 50_000_000
		ctx:    &c1
		fail:   true
	}
	fake.parked << FakeParked{
		ticket: t2
		due:    start + 50_000_000
		ctx:    &c2
		fail:   false
	}

	fake.tick(mut io, start + 60_000_000)
	assert c1.responded
	assert c1.out.bytestr().contains('slow err')
	assert c2.responded
	assert c2.out.bytestr().contains('slow ok')
	// connection itself did not die because one request failed
	assert fake.connected
	assert io.is_watched(7)
	assert fake.fd == 7
}

fn test_fake_driver_problem_while_connected_timeout_does_not_kill_connection() {
	mut io := FakeIo{}
	mut fake := &FakeDriver{
		fd:        7
		connected: true
	}
	io.watch(7, true, false)

	mut c := test_ctx('GET /slow HTTP/1.1\r\nHost: h\r\n\r\n')!
	start := time.now().unix_nano()
	ticket := c.park(200, slow_err_cb, 0)
	fake.parked << FakeParked{
		ticket: ticket
		due:    start + 50_000_000
		ctx:    &c
		fail:   true
	}

	fake.tick(mut io, start + 60_000_000)
	assert c.responded
	assert c.out.bytestr().contains('slow err')
	// timeout is per-request, not per-connection
	assert fake.connected
	assert io.is_watched(7)
	assert fake.fd == 7
}
