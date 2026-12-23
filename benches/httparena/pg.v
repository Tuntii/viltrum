module main

import time
import viltrum
import viltrum.driver

// Postgres for GET /async-db and GET /fortunes through libpq, PostgreSQL's own client
// library, in its non-blocking mode on each worker's event loop (App.driver): every
// worker owns its share of the connections, a request parks (Ctx.park) until its
// result arrives, and the callback answers from the PGresult on the same worker. One
// query at a time on a connection, libpq's default; built with -d pqpipe, each
// connection runs in libpq's pipeline mode instead (up to 16 queries in flight).

#flag -I/usr/include/postgresql
#flag -lpq
#include <libpq-fe.h>

@[typedef]
struct C.PGconn {}

@[typedef]
struct C.PGresult {}

fn C.PQconnectStart(conninfo &char) &C.PGconn
fn C.PQconnectPoll(conn &C.PGconn) int
fn C.PQsendPrepare(conn &C.PGconn, name &char, query &char, n int, types voidptr) int
fn C.PQsendQuery(conn &C.PGconn, query &char) int
fn C.PQconnectdb(conninfo &char) &C.PGconn
fn C.PQexec(conn &C.PGconn, query &char) &C.PGresult
fn C.PQstatus(conn &C.PGconn) int
fn C.PQerrorMessage(conn &C.PGconn) &char
fn C.PQresultStatus(res &C.PGresult) int
fn C.PQclear(res &C.PGresult)
fn C.PQsetnonblocking(conn &C.PGconn, arg int) int
fn C.PQsocket(conn &C.PGconn) int
fn C.PQsendQueryPrepared(conn &C.PGconn, name &char, n int, values &&char, lengths &int, formats &int, result_format int) int
fn C.PQflush(conn &C.PGconn) int
fn C.PQconsumeInput(conn &C.PGconn) int
fn C.PQisBusy(conn &C.PGconn) int
fn C.PQgetResult(conn &C.PGconn) &C.PGresult
fn C.PQntuples(res &C.PGresult) int
fn C.PQgetvalue(res &C.PGresult, row int, col int) &char
fn C.PQgetlength(res &C.PGresult, row int, col int) int
fn C.PQenterPipelineMode(conn &C.PGconn) int
fn C.PQpipelineSync(conn &C.PGconn) int
fn C.PQfinish(conn &C.PGconn)

// From V 0.5.3 on .sort and .sort_with_compare take a new buffer the size of the array
// at every call: 6.4 KB of garbage a fortunes page. C's qsort takes none from the GC.
fn C.qsort(base voidptr, n uint, size uint, cb voidptr)

const pg_sql = r'SELECT id, name, category, price, quantity, active, tags::text, rating_score, rating_count FROM items WHERE price BETWEEN $1::int AND $2::int LIMIT $3::int'

const pg_fortune_sql = 'SELECT id, message FROM fortune'

const q_items = u8(0)
const q_fortunes = u8(1)

// A parked request waits at most this long, then answers as if the query failed; the
// server gives up on a query after as long (statement_timeout), so one that hangs does
// not hold its connection for good.
const pq_wait_ms = 10000

// tick runs at least this often: it flushes what a handler left half sent.
const pq_beat = u64(time.second)

const pq_depth = $if pqpipe ? { 16 } $else { 1 }

// what a new connection sends before it takes queries (pq_setup_send), one at a time
const pq_steps = 3

// PqConn.step of a connection whose connect is still under way (reconnect)
const pq_connecting = -1

struct Fortune {
	id      int
	message string
}

// DbItem is a row of async-db's answer: the dataset's item without its total.
struct DbItem {
	id       int
	name     string
	category string
	price    int
	quantity int
	active   bool
	tags     string @[raw] // the jsonb column's text, written as it is
	rating   Rating
}

struct DbPage {
mut:
	items []DbItem
	count int
}

struct Db {
	on bool
	id driver.DriverId
}

struct PqQuery {
	kind   u8
	p      [3]int
	ticket driver.Ticket
	at     u64 // time.sys_mono_now() when it was submitted
}

struct PqConn {
mut:
	pg       &C.PGconn = unsafe { nil }
	fd       int
	inflight []PqQuery // sent, oldest first
	got      bool      // the oldest has its result; its NULL ends it
	writing  bool
	unsent   bool // libpq holds output a handler could not flush (submit)
	step     int  // 0: takes queries; pq_connecting, or the setup statement it waits for
}

fn (pc &PqConn) ready() bool {
	return !isnil(pc.pg) && pc.step == 0
}

// PqDriver is one worker's connections and the queries waiting for one of them.
struct PqDriver {
	url string
mut:
	conns   []PqConn
	queue   []PqQuery
	head    int
	nums    [3][16]u8 // the parameters as text, copied by libpq when sent
	vals    [3]voidptr
	resumed []&C.PGresult // handed to callbacks this turn, cleared in tick after them
	unsent  bool          // some connection is unsent
	beat    u64           // the next tick that flushes unsent connections
}

// new_db declares the database at url with conns connections in all; without a url
// async-db answers empty and fortunes 503.
fn new_db(mut app viltrum.App, url string, conns int) Db {
	if url == '' {
		return Db{}
	}
	per_worker := if conns > app.worker_count() { conns / app.worker_count() } else { 1 }
	id := app.driver(fn [url, per_worker] (mut io driver.DriverIo) !driver.Driver {
		return new_pq(mut io, url, per_worker)
	})
	return Db{
		on: true
		id: id
	}
}

// new_pq connects a worker's n connections. The benchmark starts the server once
// Postgres is ready and seeded, so these connect before the worker serves; one that
// fails, or later breaks, is opened again by reconnect.
fn new_pq(mut io driver.DriverIo, url string, n int) &PqDriver {
	mut d := &PqDriver{
		url:     url
		conns:   []PqConn{cap: n}
		queue:   []PqQuery{cap: 1024}
		resumed: []&C.PGresult{cap: 64}
	}
	for _ in 0 .. n {
		d.conns << PqConn{
			inflight: []PqQuery{cap: pq_depth}
		}
		// behind a pointer: a local PqConn would pin the GC (scripts/gcpin_check.sh)
		mut pc := &d.conns[d.conns.len - 1]
		pg := C.PQconnectdb(&char(url.str))
		if C.PQstatus(pg) == C.CONNECTION_OK {
			for step in 1 .. pq_steps + 1 {
				if pq_setup_send(pg, step) {
					for { // blocking: each result as it comes
						res := C.PQgetResult(pg)
						if isnil(res) {
							break
						}
						C.PQclear(res)
					}
				}
			}
			pc.pg = pg
			d.ready(mut io, mut pc)
		} else {
			eprintln('async-db: ${unsafe { cstring_to_vstring(C.PQerrorMessage(pg)) }}')
			C.PQfinish(pg)
		}
	}
	io.wake_at(0) // tick reconnects what failed here, even if no request comes
	return d
}

// pq_setup_send sends a new connection's setup statement number step. A statement
// that fails still counts as sent: a database without the fortune table serves async-db.
fn pq_setup_send(pg &C.PGconn, step int) bool {
	return match step {
		1 { C.PQsendPrepare(pg, c'adb', &char(pg_sql.str), 0, unsafe { nil }) == 1 }
		2 { C.PQsendPrepare(pg, c'fts', &char(pg_fortune_sql.str), 0, unsafe { nil }) == 1 }
		else { C.PQsendQuery(pg, c'SET statement_timeout = 10000') == 1 } // pq_wait_ms
	}
}

// ready makes a set-up connection take queries: non-blocking, read side watched.
fn (mut d PqDriver) ready(mut io driver.DriverIo, mut pc PqConn) {
	C.PQsetnonblocking(pc.pg, 1)
	$if pqpipe ? {
		C.PQenterPipelineMode(pc.pg)
	}
	pc.step = 0
	pc.writing = false
	pc.fd = C.PQsocket(pc.pg)
	io.watch(pc.fd, true, false)
}

// reconnect starts a new connection in each slot whose connection failed or broke,
// without blocking the worker: connect_step goes on as its socket is ready. tick calls
// it every pq_beat, so a database that is down is tried once a second.
// shortcut: PQconnectStart resolves a host name blocking (getaddrinfo); fine for the
// benchmark's localhost, use hostaddr= in the url if a slow DNS ever stalls a worker.
fn (mut d PqDriver) reconnect(mut io driver.DriverIo) {
	for mut pc in d.conns {
		if !isnil(pc.pg) {
			continue
		}
		pg := C.PQconnectStart(&char(d.url.str))
		if isnil(pg) {
			continue
		}
		if C.PQstatus(pg) == C.CONNECTION_BAD {
			C.PQfinish(pg)
			continue
		}
		pc.pg = pg
		pc.step = pq_connecting
		pc.fd = C.PQsocket(pg)
		if pc.fd >= 0 {
			io.watch(pc.fd, false, true) // as if PQconnectPoll had asked to write
		} else {
			d.connect_step(mut io, mut pc) // no socket yet: the first poll opens it
		}
	}
}

// connect_step moves a reconnecting connection on when its socket is ready: through
// PQconnectPoll, then its setup statements one by one, then ready.
fn (mut d PqDriver) connect_step(mut io driver.DriverIo, mut pc PqConn) {
	if pc.step == pq_connecting {
		// libpq may close the socket and open another, even under the same number, so
		// it is watched afresh after every poll
		if pc.fd >= 0 {
			io.unwatch(pc.fd)
		}
		r := C.PQconnectPoll(pc.pg)
		pc.fd = C.PQsocket(pc.pg)
		if pc.fd >= 0 && (r == C.PGRES_POLLING_READING || r == C.PGRES_POLLING_WRITING) {
			io.watch(pc.fd, r == C.PGRES_POLLING_READING, r == C.PGRES_POLLING_WRITING)
			return
		}
		if r != C.PGRES_POLLING_OK {
			d.broken(mut io, mut pc)
			return
		}
		C.PQsetnonblocking(pc.pg, 1)
		io.watch(pc.fd, true, false)
		pc.step = 0
	} else {
		if C.PQflush(pc.pg) == -1 || C.PQconsumeInput(pc.pg) == 0 {
			d.broken(mut io, mut pc)
			return
		}
		for {
			if C.PQisBusy(pc.pg) == 1 {
				// the statement's results are still coming
				return
			}
			res := C.PQgetResult(pc.pg)
			if isnil(res) {
				break
			}
			C.PQclear(res)
		}
	}
	pc.step++
	if pc.step > pq_steps {
		d.ready(mut io, mut pc)
		d.dispatch(mut io)
		return
	}
	if !pq_setup_send(pc.pg, pc.step) {
		d.broken(mut io, mut pc)
		return
	}
	io.watch(pc.fd, true, C.PQflush(pc.pg) == 1)
}

// live is whether any connection can take a query.
fn (d &PqDriver) live() bool {
	for pc in d.conns {
		if pc.ready() {
			return true
		}
	}
	return false
}

// submit runs on the worker in a handler, without the loop's io: it sends q on a
// connection with room, or queues it for dispatch, which runs when a result comes in.
// Behind queued queries it queues too: they go first.
fn (mut d PqDriver) submit(q PqQuery) {
	if d.head < d.queue.len {
		d.queue << q
		return
	}
	for mut pc in d.conns {
		if !pc.ready() || pc.inflight.len >= pq_depth {
			continue
		}
		$if pqpipe ? {
			if pc.inflight.len > 0 {
				continue // a batch is out; the queue is sent with the next one
			}
		}
		if d.send(mut pc, q) {
			pc.inflight << q
			$if pqpipe ? {
				C.PQpipelineSync(pc.pg)
			}
			if C.PQflush(pc.pg) == 1 {
				// cold: a full socket. A handler has no io to wait for it with, so the
				// next readable or tick (within pq_beat) sends the rest
				pc.unsent = true
				d.unsent = true
			}
			return
		}
	}
	d.queue << q
}

// dispatch sends queued queries to connections with room for them, oldest first; one
// whose request has already timed out is dropped instead. Then it flushes what
// handlers left unsent.
fn (mut d PqDriver) dispatch(mut io driver.DriverIo) {
	now := time.sys_mono_now()
	for mut pc in d.conns {
		if d.head == d.queue.len {
			break
		}
		if pc.inflight.len >= pq_depth || !pc.ready() {
			continue
		}
		mut sent := 0
		for d.head < d.queue.len && pc.inflight.len < pq_depth {
			q := d.queue[d.head]
			if now - q.at >= u64(pq_wait_ms) * u64(time.millisecond) {
				io.resume_err(q.ticket, .timeout) // dropped if its request has answered
				d.head++
				continue
			}
			if !d.send(mut pc, q) {
				io.resume_err(q.ticket, .closed)
			} else {
				pc.inflight << q
				sent++
			}
			d.head++
		}
		$if pqpipe ? {
			if sent > 0 {
				C.PQpipelineSync(pc.pg)
			}
		}
		d.flush(mut io, mut pc)
	}
	if d.head == d.queue.len {
		d.queue.clear()
		d.head = 0
	} else if d.head > 1024 && d.head * 2 > d.queue.len {
		d.queue.delete_many(0, d.head) // cold: a queue that never empties keeps its size
		d.head = 0
	}
	if d.unsent {
		d.unsent = false
		for mut pc in d.conns {
			if pc.unsent && pc.ready() {
				pc.unsent = false
				d.flush(mut io, mut pc)
			}
		}
	}
}

fn (mut d PqDriver) send(mut pc PqConn, q PqQuery) bool {
	if q.kind == q_fortunes {
		return C.PQsendQueryPrepared(pc.pg, c'fts', 0, unsafe { nil }, unsafe { nil },
			unsafe { nil }, 0) == 1
	}
	for i in 0 .. 3 {
		d.vals[i] = put_int(mut d.nums[i], q.p[i])
	}
	return C.PQsendQueryPrepared(pc.pg, c'adb', 3, unsafe { &&char(&d.vals[0]) }, unsafe { nil },
		unsafe { nil }, 0) == 1
}

// put_int writes v as decimal text with a NUL into buf, and returns buf.
fn put_int(mut buf [16]u8, v int) voidptr {
	mut x := if v < 0 { u64(-i64(v)) } else { u64(v) }
	mut tmp := [16]u8{}
	mut n := 0
	for {
		tmp[n] = u8(`0` + x % 10)
		n++
		x /= 10
		if x == 0 {
			break
		}
	}
	mut j := 0
	if v < 0 {
		buf[0] = `-`
		j = 1
	}
	for n > 0 {
		n--
		buf[j] = tmp[n]
		j++
	}
	buf[j] = 0
	return unsafe { &buf[0] }
}

fn (mut d PqDriver) flush(mut io driver.DriverIo, mut pc PqConn) {
	want := C.PQflush(pc.pg) == 1
	if want != pc.writing {
		pc.writing = want
		io.watch(pc.fd, true, want)
	}
}

fn (mut d PqDriver) conn_of(fd int) int {
	for i, pc in d.conns {
		if pc.fd == fd && !isnil(pc.pg) {
			return i
		}
	}
	return -1
}

fn (mut d PqDriver) readable(mut io driver.DriverIo, fd int) {
	i := d.conn_of(fd)
	if i < 0 {
		return
	}
	mut pc := &d.conns[i]
	if pc.step != 0 {
		d.connect_step(mut io, mut pc)
		return
	}
	if C.PQconsumeInput(pc.pg) == 0 {
		d.broken(mut io, mut pc)
		return
	}
	for C.PQisBusy(pc.pg) == 0 {
		res := C.PQgetResult(pc.pg)
		if isnil(res) {
			if !pc.got {
				break // nothing more has arrived
			}
			pc.got = false
			pc.inflight.delete(0)
			continue
		}
		$if pqpipe ? {
			if C.PQresultStatus(res) == C.PGRES_PIPELINE_SYNC {
				C.PQclear(res)
				continue
			}
		}
		if pc.inflight.len == 0 || pc.got {
			C.PQclear(res) // a second result for one query: not ours to answer
			continue
		}
		pc.got = true
		// the callback reads the result in place; tick clears it once this turn's
		// resumes have run, including one dropped for a request that timed out or
		// whose client left
		d.resumed << res
		io.resume(pc.inflight[0].ticket, u64(voidptr(res)))
		io.wake_at(0)
	}
	d.dispatch(mut io)
}

fn (mut d PqDriver) broken(mut io driver.DriverIo, mut pc PqConn) {
	for q in pc.inflight {
		io.resume_err(q.ticket, .closed)
	}
	pc.inflight.clear()
	if pc.fd >= 0 {
		io.unwatch(pc.fd)
	}
	C.PQfinish(pc.pg)
	pc.pg = unsafe { nil }
	pc.unsent = false
	pc.writing = false
	pc.step = 0
	if d.live() {
		d.dispatch(mut io) // the queue moves to the connections left
		return
	}
	for d.head < d.queue.len {
		io.resume_err(d.queue[d.head].ticket, .closed)
		d.head++
	}
	d.queue.clear()
	d.head = 0
}

fn (mut d PqDriver) writable(mut io driver.DriverIo, fd int) {
	i := d.conn_of(fd)
	if i < 0 {
		return
	}
	mut pc := &d.conns[i]
	if pc.step != 0 {
		d.connect_step(mut io, mut pc)
		return
	}
	d.flush(mut io, mut pc)
}

// tick runs after this turn's resumes (wake_at(0) in readable): their callbacks are
// done with the results. At least every pq_beat it also reconnects what is lost and
// sends what handlers left unsent and queries that wait.
fn (mut d PqDriver) tick(mut io driver.DriverIo, now u64) {
	for res in d.resumed {
		C.PQclear(res)
	}
	d.resumed.clear()
	if now >= d.beat {
		d.beat = now + pq_beat
		d.reconnect(mut io)
		d.dispatch(mut io)
	}
	io.wake_at(d.beat)
}

fn (mut d PqDriver) close(mut io driver.DriverIo) {
	for res in d.resumed {
		C.PQclear(res)
	}
	d.resumed.clear()
	for mut pc in d.conns {
		if !isnil(pc.pg) {
			io.unwatch(pc.fd)
			C.PQfinish(pc.pg)
			pc.pg = unsafe { nil }
		}
	}
}

// pq_items answers async-db through this worker's connections: the empty page when it
// has none.
fn pq_items(mut c viltrum.Ctx, db Db, min int, max int, limit int, arg u64) {
	mut d := c.driver(db.id)
	if mut d is PqDriver {
		if d.live() {
			t := c.park(pq_wait_ms, items_done, arg)
			d.submit(PqQuery{
				kind:   q_items
				p:      [min, max, limit]!
				ticket: t
				at:     time.sys_mono_now()
			})
			return
		}
	}
	c.json(200, DbPage{})
}

// pq_fortunes answers fortunes through this worker's connections: 503 when it has none.
fn pq_fortunes(mut c viltrum.Ctx, db Db, arg u64) {
	mut d := c.driver(db.id)
	if mut d is PqDriver {
		if d.live() {
			t := c.park(pq_wait_ms, fortunes_done, arg)
			d.submit(PqQuery{
				kind:   q_fortunes
				ticket: t
				at:     time.sys_mono_now()
			})
			return
		}
	}
	c.text(503, 'database unavailable')
}

// pq_rows is the rows a parked request was resumed with, or nil after an error. The
// driver clears the result after the callback.
fn pq_rows(mut c viltrum.Ctx) &C.PGresult {
	r := c.resumed()
	if r.err != .none || r.val == 0 {
		return unsafe { nil }
	}
	res := unsafe { &C.PGresult(voidptr(r.val)) }
	if C.PQresultStatus(res) != C.PGRES_TUPLES_OK {
		return unsafe { nil }
	}
	return res
}

// pq_text is a view of a column, valid until the result is cleared.
fn pq_text(res &C.PGresult, row int, col int) string {
	return unsafe { tos(&u8(C.PQgetvalue(res, row, col)), C.PQgetlength(res, row, col)) }
}

fn pq_int(res &C.PGresult, row int, col int) int {
	p := unsafe { &u8(C.PQgetvalue(res, row, col)) }
	n := C.PQgetlength(res, row, col)
	mut v := 0
	mut i := 0
	neg := n > 0 && unsafe { p[0] } == `-`
	if neg {
		i = 1
	}
	for i < n {
		v = v * 10 + int(unsafe { p[i] } - `0`)
		i++
	}
	return if neg { -v } else { v }
}

// items_done answers async-db from the rows; a failed query answers the empty page.
// arg is the worker's own page (db_pages), reused as fortunes_done reuses its rows: a
// page allocates nothing once its items have grown. Behind a pointer: no GC lock
// around c.json.
fn items_done(mut c viltrum.Ctx, arg u64) {
	res := pq_rows(mut c)
	if isnil(res) {
		c.json(200, DbPage{})
		return
	}
	mut page := unsafe { &DbPage(voidptr(arg)) }
	page.items.clear()
	for i in 0 .. C.PQntuples(res) {
		page.items << DbItem{
			id:       pq_int(res, i, 0)
			name:     pq_text(res, i, 1)
			category: pq_text(res, i, 2)
			price:    pq_int(res, i, 3)
			quantity: pq_int(res, i, 4)
			active:   unsafe { C.PQgetvalue(res, i, 5)[0] } == u8(`t`)
			tags:     pq_text(res, i, 6)
			rating:   Rating{
				score: pq_int(res, i, 7)
				count: pq_int(res, i, 8)
			}
		}
	}
	page.count = page.items.len
	c.json(200, *page)
}

// fortunes_done adds the request-time row to the rows, sorts them by message in byte
// order and renders fortunes.html. The messages are views of the result, valid here.
// arg is the worker's own page (fortunes_pages): its rows are reused, so a page
// allocates nothing once they have grown, and the GC does not stop the workers for
// them. The rows stay behind a pointer: as a local array, V -prod would walk all of
// them around every call statement and, past 32, under the GC's global lock (see
// docs/request-response.md).
fn fortunes_done(mut c viltrum.Ctx, arg u64) {
	res := pq_rows(mut c)
	if isnil(res) || C.PQntuples(res) == 0 {
		c.text(503, 'database unavailable')
		return
	}
	mut page := unsafe { &FortunesPage(voidptr(arg)) }
	page.rows.clear()
	for i in 0 .. C.PQntuples(res) {
		page.rows << Fortune{
			id:      pq_int(res, i, 0)
			message: pq_text(res, i, 1)
		}
	}
	page.rows << Fortune{0, 'Additional fortune added at request time.'}
	unsafe { C.qsort(page.rows.data, uint(page.rows.len), sizeof(Fortune), by_message) }
	c.render(200, fortunes_tpl, *page)
}

fn by_message(a &Fortune, b &Fortune) int {
	return compare_strings(&a.message, &b.message)
}
