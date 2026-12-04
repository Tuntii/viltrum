module main

import db.pg
import net.urllib
import sync
import time
import viltrum
import x.json2

// Postgres for GET /async-db and GET /fortunes through V's own driver, db.pg (libpq).
// Its calls block, so each server connection has its own thread and an HTTP worker
// never waits on a query. The worker takes a slot, queues it and parks the request
// (c.suspend); the thread runs the query, writes the rows into the slot and calls
// app.wake, and the worker answers from the slot.

const pg_slots = 4096 // requests in flight at once; below the engine's park_cap

const pg_sql = r'SELECT id, name, category, price, quantity, active, tags::text, rating_score, rating_count FROM items WHERE price BETWEEN $1::int AND $2::int LIMIT $3::int'

const pg_fortune_sql = 'SELECT id, message FROM fortune'

const q_items = u8(0) // async-db

const q_fortunes = u8(1)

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
	tags     []string
	rating   Rating
}

struct DbPage {
	items []DbItem
	count int
}

struct PgSlot {
mut:
	state u8 // 0 free, 1 queued or running, 2 answered, 3 the request gave up
	gen   u32 = 1
	kind  u8 // q_items or q_fortunes
	min   int
	max   int
	limit int
	items []DbItem  // q_items
	rows  []Fortune // q_fortunes; none answers 503
}

@[heap]
struct Pg {
mut:
	mu    &sync.Mutex = sync.new_mutex()
	slots []PgSlot
	free  []int
	jobs  chan int
	app   &viltrum.App = unsafe { nil }
	cfg   pg.Config
	on    bool
}

// new_pg starts conns threads against url. Without a url every query answers empty.
fn new_pg(app &viltrum.App, url string, conns int) &Pg {
	mut p := &Pg{
		app:   app
		slots: []PgSlot{len: pg_slots}
		free:  []int{cap: pg_slots}
		jobs:  chan int{cap: pg_slots}
	}
	for i := pg_slots - 1; i >= 0; i-- {
		p.free << i
	}
	u := urllib.parse(url) or { return p }
	who := u.user or { return p }
	if u.host == '' {
		return p
	}
	p.cfg = pg.Config{
		host:     u.hostname()
		port:     if u.port() == '' { 5432 } else { u.port().int() }
		user:     who.username
		password: who.password
		dbname:   u.path.trim_left('/')
	}
	p.on = true
	for _ in 0 .. conns {
		spawn pg_run(p)
	}
	return p
}

// submit queues a query of kind. 0 when there is no database or no free slot.
fn (mut p Pg) submit(kind u8, min int, max int, limit int) u64 {
	if !p.on {
		return 0
	}
	p.mu.lock()
	if p.free.len == 0 {
		p.mu.unlock()
		return 0
	}
	i := p.free.pop()
	p.slots[i].state = 1
	p.slots[i].kind = kind
	p.slots[i].min = min
	p.slots[i].max = max
	p.slots[i].limit = limit
	token := u64(p.slots[i].gen) << 32 | u64(i + 1)
	p.mu.unlock()
	p.jobs <- i // never blocks: the channel holds every slot
	return token
}

// answer writes the response for token, on the worker that parked it. An answered
// slot belongs to this request until release, so the page is built outside the lock.
fn (mut p Pg) answer(mut c viltrum.Ctx, token u64) {
	i := int(u32(token)) - 1
	p.mu.lock()
	kind := p.slots[i].kind
	if p.slots[i].state != 2 {
		p.slots[i].state = 3 // timed out; the thread frees the slot when it ends
		p.mu.unlock()
		if kind == q_fortunes {
			c.text(503, 'database unavailable')
		} else {
			c.json(200, DbPage{})
		}
		return
	}
	p.mu.unlock()
	if kind == q_fortunes {
		fortunes_answer(mut c, mut p.slots[i].rows)
	} else {
		c.json(200, DbPage{
			items: p.slots[i].items
			count: p.slots[i].items.len
		})
	}
	p.mu.lock()
	p.release(i)
	p.mu.unlock()
}

// release frees slot i; p.mu is held. The new generation keeps a late wake for the
// old request from answering the next one.
fn (mut p Pg) release(i int) {
	p.slots[i].state = 0
	p.slots[i].gen++
	if p.slots[i].gen == 0 {
		p.slots[i].gen = 1
	}
	p.free << i
}

// done hands slot i back from its thread, and wakes the request if it still waits.
fn (mut p Pg) done(i int) {
	p.mu.lock()
	if p.slots[i].state == 3 {
		p.release(i)
		p.mu.unlock()
		return
	}
	p.slots[i].state = 2
	token := u64(p.slots[i].gen) << 32 | u64(i + 1)
	p.mu.unlock()
	p.app.wake(token)
}

// pg_run owns one server connection, with both statements prepared on it, and runs
// one queued query at a time. It reconnects when the connection breaks; a failed
// query answers empty (async-db) or 503 (fortunes).
fn pg_run(pp &Pg) {
	mut p := unsafe { pp }
	for {
		mut db := pg.connect_direct(p.cfg) or {
			time.sleep(100 * time.millisecond)
			continue
		}
		db.prepare('adb', pg_sql, 3) or {}
		// a database without the fortune table still serves async-db
		db.prepare('fts', pg_fortune_sql, 0) or {}
		for !db.is_bad() {
			i := <-p.jobs
			if p.slots[i].kind == q_fortunes {
				p.slots[i].rows = fortunes(db)
			} else {
				p.slots[i].items = items(db, p.slots[i].min, p.slots[i].max, p.slots[i].limit)
			}
			p.done(i)
		}
		db.close() or {}
	}
}

fn items(db &pg.Conn, min int, max int, limit int) []DbItem {
	rows := db.exec_prepared('adb', [min.str(), max.str(), limit.str()]) or { return [] }
	mut out := []DbItem{cap: rows.len}
	for r in rows {
		out << DbItem{
			id:       r.val(0).int()
			name:     r.val(1)
			category: r.val(2)
			price:    r.val(3).int()
			quantity: r.val(4).int()
			active:   r.val(5) == 't'
			tags:     json2.decode[[]string](r.val(6)) or { [] }
			rating:   Rating{
				score: r.val(7).int()
				count: r.val(8).int()
			}
		}
	}
	return out
}

fn fortunes(db &pg.Conn) []Fortune {
	rows := db.exec_prepared('fts', []) or { return [] }
	mut out := []Fortune{cap: rows.len + 1}
	for r in rows {
		out << Fortune{
			id:      r.val(0).int()
			message: r.val(1)
		}
	}
	return out
}
