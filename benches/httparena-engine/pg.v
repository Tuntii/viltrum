module main

import viltrum

// Postgres for GET /async-db and GET /fortunes through viltrum's own client
// (App.postgres, Ctx.db_query): each worker keeps a few connections and pipelines the
// queries on them; a result resumes its request on the worker that sent it. main.v is
// the framework entry's, which calls pq_items and pq_fortunes.

const pg_sql = r'SELECT id, name, category, price, quantity, active, tags::text, rating_score, rating_count FROM items WHERE price BETWEEN $1::int AND $2::int LIMIT $3::int'

const pg_fortune_sql = 'SELECT id, message FROM fortune'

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

// From V 0.5.3 on .sort and .sort_with_compare take a new buffer the size of the array
// at every call: 6.4 KB of garbage a fortunes page. C's qsort takes none from the GC.
fn C.qsort(base voidptr, n u64, size u64, cb voidptr)

struct DbPage {
mut:
	items []DbItem
	count int
}

struct Db {
	on       bool
	items    viltrum.Statement
	fortunes viltrum.Statement
}

// new_db declares the database at url with conns connections in all; without a url
// async-db answers empty and fortunes 503.
fn new_db(mut app viltrum.App, url string, conns int) Db {
	if url == '' {
		return Db{}
	}
	per_worker := if conns > app.worker_count() { conns / app.worker_count() } else { 1 }
	pg := app.postgres(url, viltrum.PgOptions{ max_conns: per_worker }) or {
		eprintln('async-db: ${err.msg()}')
		return Db{}
	}
	return Db{
		on:       true
		items:    app.prepare(pg, pg_sql) or { panic(err) }
		fortunes: app.prepare(pg, pg_fortune_sql) or { panic(err) }
	}
}

// pq_items queries async-db's rows; items_done answers from them.
fn pq_items(mut c viltrum.Ctx, db Db, min int, max int, limit int, arg u64) {
	c.bind_int(min)
	c.bind_int(max)
	c.bind_int(limit)
	c.db_query(db.items, items_done, arg)
}

// pq_fortunes queries the fortunes; fortunes_done renders the page from them.
fn pq_fortunes(mut c viltrum.Ctx, db Db, arg u64) {
	c.db_query(db.fortunes, fortunes_done, arg)
}

// items_done answers async-db from the rows; a failed query answers the empty page.
// arg is the worker's own page (db_pages), reused as fortunes_done reuses its rows: a
// page allocates nothing once its items have grown. Behind a pointer: no GC lock
// around c.json.
fn items_done(mut c viltrum.Ctx, arg u64) {
	mut r := c.queried()
	if r.err != .none {
		c.json(200, DbPage{})
		return
	}
	mut page := unsafe { &DbPage(voidptr(arg)) }
	page.items.clear()
	for r.next() {
		page.items << DbItem{
			id:       r.col_int(0)
			name:     r.col_text(1)
			category: r.col_text(2)
			price:    r.col_int(3)
			quantity: r.col_int(4)
			active:   r.col_bool(5)
			tags:     r.col_text(6)
			rating:   Rating{
				score: r.col_int(7)
				count: r.col_int(8)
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
	mut r := c.queried()
	if r.err != .none || r.affected == 0 {
		c.text(503, 'database unavailable')
		return
	}
	mut page := unsafe { &FortunesPage(voidptr(arg)) }
	page.rows.clear()
	for r.next() {
		page.rows << Fortune{
			id:      r.col_int(0)
			message: r.col_text(1)
		}
	}
	page.rows << Fortune{0, 'Additional fortune added at request time.'}
	unsafe { C.qsort(page.rows.data, u64(page.rows.len), sizeof(Fortune), by_message) }
	c.render(200, fortunes_tpl, *page)
}

fn by_message(a &Fortune, b &Fortune) int {
	return compare_strings(&a.message, &b.message)
}
