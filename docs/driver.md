# Drivers: your own client on the event loop

A driver puts a client viltrum does not ship (a cache or database protocol, Redis Sentinel or Cluster, a
service of your own) on the workers' event loops, the way `c.db_query` and `c.redis` run. A handler hands
the driver its request and parks; the worker serves other connections meanwhile; when the reply is in, the
driver resumes the request and a callback answers it on the same worker.

A working example is [examples/driver](../examples/driver/main.v): a small key-value service and a driver
that talks to it, with `handle`-free tests that serve for real.

## The flow

```
handler                       driver (same worker)                  callback (same worker)
-------                       --------------------                  ----------------------
d := c.driver(id)
t := c.park(ms, cb, arg)
d.send(t, ...)       ---->    writes the request
                              ... the reply arrives ...
                              readable(mut io, fd)
                              io.resume(t, val)          ---->     cb(mut c, arg)
                                                                   c.resumed() -> {err, val}
```

1. `id := app.driver(factory)` registers the driver before `listen`. `factory(mut io) !driver.Driver` runs
   once per worker, on that worker, at startup, and returns that worker's instance. An error from it stops
   the server: `listen` returns an error.
2. In a handler, `c.driver(id)` is this worker's instance, as the `driver.Driver` interface: `if mut d is
   MyDriver { ... }` gets yours back.
3. `t := c.park(timeout_ms, cb, arg)` defers the response and returns a `driver.Ticket`. Give `t` to the
   driver with the request.
4. The driver finishes the ticket with `io.resume(t, val)` or `io.resume_err(t, err)`.
5. `cb(mut c, arg)` runs on the worker that parked, with `c.resumed()`: `.err` and `.val`. After
   `timeout_ms` it runs with `.err == .timeout` instead. A negative `timeout_ms` sets no timer: the driver
   keeps its own deadlines and must resume every ticket it takes. `viltrum.pg` parks this way, because a
   timer per query outlives almost every query and the timer heap grows with the request rate.

The request is gone by the time `cb` runs, as with `c.after`: what `cb` needs comes in `arg` or through the
driver. `cb` may park again.

## The driver

`driver.Driver` is four methods; the worker calls them, never from another thread:

| Method | Called |
|--------|--------|
| `readable(mut io, fd)` | a socket it watches has data, or was closed |
| `writable(mut io, fd)` | a socket it watches for writing has room |
| `tick(mut io, now)` | at the time it asked for with `io.wake_at`; `now` is `time.sys_mono_now()` |
| `close(mut io)` | the worker stops: close the sockets (parked requests have answered `.closed`; `watch` and `wake_at` do nothing now) |

`io` (a `driver.DriverIo`) is the worker's loop. Each driver gets one `io` for the worker's life: the same
one in the factory and in every call, so a driver may keep it and use it from handlers and callbacks on its
worker too (never from another thread):

| Call | Does |
|------|------|
| `io.watch(fd, read, write)` | adds `fd` to the worker's epoll set, or changes what it waits for |
| `io.unwatch(fd)` | takes `fd` out; call it before closing `fd`. Both ignore an `fd` below 0 |
| `io.resume(t, val)` | answers ticket `t` with `val` |
| `io.resume_err(t, err)` | answers ticket `t` with `.closed` or `.timeout` |
| `io.wake_at(ns)` | asks for one `tick` at `time.sys_mono_now()` time `ns`; `0` means this turn |

Each worker has its own instance and its own sockets, so a driver needs no locks. Nothing in it may block:
no DNS, no blocking connect or read. A blocked driver stops every connection on its worker.

## Results: an index into the worker's table

A resume carries one `u64`. A reply that does not fit in one (a string, a row, an error message) goes in a
table on the driver, and the `u64` is its index:

```v
fn (mut d KvDriver) readable(mut io driver.DriverIo, fd int) {
	// ... for each whole reply, in the order the requests went out:
	t := d.waiting[0]
	d.waiting.delete(0)
	d.replies << line
	io.resume(t, u64(d.replies.len - 1))
	// ...
	io.wake_at(0) // tick this turn
}

fn (mut d KvDriver) tick(mut io driver.DriverIo, now u64) {
	d.replies.clear()
}

fn on_value(mut c viltrum.Ctx, id u64) {
	r := c.resumed()
	if r.err != .none {
		c.text(504, '${r.err}\n')
		return
	}
	mut d := c.driver(driver.DriverId{ id: int(id) }) // the handler passed id.id as arg
	if mut d is KvDriver {
		c.text(200, d.replies[int(r.val)])
	}
}
```

This works because of the order of a loop turn: the worker handles its events (`readable` queues the
resumes), then runs the callbacks of every resume queued this turn, then the `tick`s that are due. By the time
`tick` empties the table, every callback that wanted a reply has read it. A resume the engine drops (the
request timed out, the client left, the HTTP/2 stream was reset) leaves its slot behind, and `tick` takes it
with the rest: nothing to free per request, and no slot that a late reply could overwrite for someone else.
Keep the table on the driver, not in a global: the instance is per worker, so the table is too.

## Writing: writable only while something is left

The example sends from the handler what the socket takes right away and keeps the rest. `readable` and
`writable` send the rest, and watch the socket for writing only while there is some. A socket with room is
always writable, so watching it then would wake the loop every turn:

```v
fn (mut d KvDriver) arm(mut io driver.DriverIo) {
	want := d.out.len > 0
	if want != d.armed {
		io.watch(d.fd, true, want)
		d.armed = want
	}
}

fn (mut d KvDriver) writable(mut io driver.DriverIo, fd int) {
	d.flush()
	d.arm(mut io)
}
```

A request that cannot be sent is not lost: a socket only fills up while replies to earlier requests are on
their way, and the `readable` they cause sends the rest.

A driver that keeps its `io` can send once per turn instead of once per request: the handler appends the
request and asks for a `tick` this turn, and `tick`, which runs after every handler and callback of the turn,
sends everything at once. Many requests then cost one `send`:

```v
fn (mut d KvDriver) get(t driver.Ticket, key string) {
	d.waiting << t
	d.out << 'GET ${key}\n'.bytes()
	d.io.wake_at(0) // d.io is the io the factory got
}

fn (mut d KvDriver) tick(mut io driver.DriverIo, now u64) {
	d.flush()
	d.arm(mut io)
	// ... and whatever else tick does; ask again for the next deadline if there is one
}
```

## Timers: wake_at and tick

A driver has one deadline. `io.wake_at(ns)` sets it (a later call replaces it), and the worker calls `tick`
once it is due, then forgets it: a `tick` that wants another one calls `wake_at` again. Every driver gets a
first `tick` on the worker's first turn. Use it for reconnecting after a delay, for a driver's own timeouts,
for pings and for emptying the reply table (`wake_at(0)`). The example keeps both in one deadline: a lost
connection asks for `tick` this turn, and `tick` empties the table and then asks again for the retry time.

A ticket resumed from `tick` (a driver's own timeout, a failed reconnect) is answered at the start of the
next turn, without waiting for an event.

## When the connection is lost

Answer every ticket waiting on it with `io.resume_err(t, .closed)`, `unwatch` and close the socket, and plan
the reconnect in `tick`. A handler that finds the driver down answers right away (`503` in the example)
instead of parking.

## Limits

- **HTTP/1.1 and HTTP/2.** Over HTTP/3 a parked request is answered `501`, as every deferred response is
  ([http3.md](http3.md)).
- **`ResumedErr` is `.none`, `.timeout` or `.closed`.** A driver's own errors (a refused command, a reply that
  is an error) go in its reply table, with `.none`.
- **A resume is one `u64`.** Anything larger goes through the driver, as above.
- **A late resume is dropped without a word.** After the timeout, or for a connection or HTTP/2 stream that
  is gone, the engine drops the resume; the driver cannot tell. Free per-request state in `tick`, not in the
  callback.
- Linux only, like the engine.
