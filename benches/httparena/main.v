module main

import net
import os
import viltrum
import viltrum.jsondoc
import x.json2

struct Rating {
	score int
	count int
}

struct Item {
	id       int
	name     string
	category string
	price    int
	quantity int
	active   bool
	tags     []string
	rating   Rating
mut:
	total i64
}

struct Page {
	items []Item
	count int
}

struct TlsPort {
	dir   string
	port  int
	http2 bool
}

fn main() {
	dataset := json2.decode[[]Item](os.read_file('/data/dataset.json') or { '[]' }) or { []Item{} }
	mut app := viltrum.new()
	// async-db and fortunes: DATABASE_MAX_CONN, less the few Postgres keeps for the
	// superuser, shared out among the workers
	db := new_db(mut app, os.getenv('DATABASE_URL'),
		(os.getenv_opt('DATABASE_MAX_CONN') or { '64' }).int() - 4)
	// One copy of the dataset per worker: totals are written per request, and a
	// worker only touches its own copy.
	mut copies := [][]Item{}
	for _ in 0 .. app.worker_count() {
		copies << dataset.clone()
	}
	app.get('/baseline11', baseline)
	app.post('/baseline11', baseline)
	// async-db: like fortunes, each worker fills its own page (items_done)
	mut db_pages := []&DbPage{}
	for _ in 0 .. app.worker_count() {
		db_pages << &DbPage{
			items: []DbItem{cap: 64}
		}
	}
	app.get('/async-db', fn [db, db_pages] (mut c viltrum.Ctx) {
		if !db.on {
			c.json(200, DbPage{})
			return
		}
		c.bind_int(db_i(mut c, 'min', 10))
		c.bind_int(db_i(mut c, 'max', 50))
		c.bind_int(db_limit(mut c))
		c.db_query(db.items, items_done, u64(voidptr(db_pages[c.worker_id()])))
	})
	// fortunes: the page is rendered on the worker when the rows are in (fortunes_done),
	// into that worker's own page
	mut fortunes_pages := []&FortunesPage{}
	for _ in 0 .. app.worker_count() {
		fortunes_pages << &FortunesPage{
			rows: []Fortune{cap: 256}
		}
	}
	app.get('/fortunes', fn [db, fortunes_pages] (mut c viltrum.Ctx) {
		if !db.on {
			c.text(503, 'database unavailable')
			return
		}
		c.db_query(db.fortunes, fortunes_done, u64(voidptr(fortunes_pages[c.worker_id()])))
	})
	// the HTTP/2 profiles' baseline, on 8082 (h2c) and 8443 (h2)
	app.get('/baseline2', baseline)
	// static-h2: the files from disk, their .br and .gz copies to clients that accept them
	app.static_files('/static', '/data/static', precompressed: true)
	app.get('/pipeline', fn (mut c viltrum.Ctx) {
		c.text(200, 'ok')
	})
	// Only scalars are local here: V -prod pins every local struct or array around each
	// call statement (see docs/request-response.md), so the dataset stays captured.
	app.get('/json/:count', viltrum.gzip, fn [mut copies] (mut c viltrum.Ctx) {
		w := c.worker_id()
		mut n := int(c.param_int('count') or { 0 })
		if n < 0 {
			n = 0
		} else if n > copies[w].len {
			n = copies[w].len
		}
		m := c.query_int('m') or { 1 }
		for i in 0 .. n {
			copies[w][i].total = i64(copies[w][i].price) * i64(copies[w][i].quantity) * m
		}
		c.json(200, Page{
			items: first(copies[w], n)
			count: n
		})
	})
	// json: the body parsed into viltrum's JSON document, every array in it reordered by
	// k, and the document written back
	app.post('/json', fn (mut c viltrum.Ctx) {
		k := c.query_int('k') or { 0 }
		root := c.body_json() or {
			c.text(400, 'invalid JSON')
			return
		}
		_ = reorder(root, k)
		c.json(200, root)
	})
	// The worker is not held while a request waits: after() answers it from a timer.
	app.get('/delay/:ms', fn (mut c viltrum.Ctx) {
		ms := c.param_int('ms') or { -1 }
		if ms < 0 {
			c.text(400, 'bad delay')
			return
		}
		c.after(int(ms), delay_done, u64(ms))
	})
	// 8gbit: the body comes back through the framework's body and response API.
	app.post('/echo', fn (mut c viltrum.Ctx) {
		c.bytes(200, 'application/octet-stream', c.body())
	})
	// /spec: the route the compliance suites (Http11Probe, h2spec) run against. HEAD
	// falls back to GET and the engine drops the body.
	app.get('/spec', fn (mut c viltrum.Ctx) {
		c.text(200, 'spec ok')
	})
	app.post('/spec', fn (mut c viltrum.Ctx) {
		c.bytes(200, 'application/octet-stream', c.body())
	})
	app.options('/spec', fn (mut c viltrum.Ctx) {
		_ = c.body()
		c.set_header('Allow', 'GET, HEAD, POST, OPTIONS')
		c.text(200, '')
	})
	app.post('/benchmark.BenchmarkService/GetSum', grpc_get_sum)
	app.get('/spec/headers', spec_headers)
	app.post('/spec/headers', spec_headers)
	// echo-ws: each message comes back as it came, text or binary, from the worker
	// that owns the connection.
	app.ws('/ws', viltrum.WsHandler{
		on_message: fn (mut s viltrum.Ws, m viltrum.WsMessage) {
			if m.binary {
				s.send_binary(m.data)
			} else {
				s.send_text(m.text())
			}
		}
	})
	mut listeners := []viltrum.Listener{}
	// gateway-64's server: plain HTTP on PROXY_PORT, and 8080 when it is free so the
	// benchmark's readiness probe has something to ask. No TLS here; the proxy holds 8443.
	if port := os.getenv_opt('PROXY_PORT') {
		listeners << viltrum.Listener{
			addr: '0.0.0.0:${port}'
		}
		if probe := os.getenv_opt('H1_PROBE_PORT') {
			if probe != port && can_listen('0.0.0.0:${probe}') {
				listeners << viltrum.Listener{
					addr: '0.0.0.0:${probe}'
				}
			}
		}
	} else {
		// HTTP/1.1, and HTTP/2 with prior knowledge for unary-grpc
		listeners << viltrum.Listener{
			addr:  '0.0.0.0:8080'
			http2: true
		}
		// baseline-h2c and json-h2c: HTTP/2 with prior knowledge on 8082, and nothing else
		listeners << viltrum.Listener{
			addr:    '0.0.0.0:8082'
			http2:   true
			h2_only: true
		}
	}
	// json-tls, static-tls and 8gbit on 8081 (HTTP/1.1 only); baseline-h2 and static-h2
	// on 8443, HTTP/2 chosen by ALPN; the TLS hardening check on 9000 with its own pair,
	// which it replaces on disk while the server runs. The gateway server skips these:
	// the proxy owns 8443, and binding it here would share the port.
	if os.getenv_opt('PROXY_PORT') == none {
		for l in [TlsPort{'/certs', 8081, false}, TlsPort{'/certs', 8443, true},
			TlsPort{'/certs-tls', 9000, false}] {
			if os.exists('${l.dir}/server.crt') {
				listeners << viltrum.Listener{
					addr:  '0.0.0.0:${l.port}'
					http2: l.http2
					http3: l.port == 8443 // baseline-h3 and static-h3: QUIC on the same port
					tls:   viltrum.TlsOptions{
						cert_file: '${l.dir}/server.crt'
						key_file:  '${l.dir}/server.key'
					}
				}
			}
		}
	}
	app.serve(listeners) or { panic(err) }
}

fn can_listen(addr string) bool {
	mut l := net.listen_tcp(.ip, addr) or { return false }
	l.close() or {}
	return true
}

fn db_i(mut c viltrum.Ctx, name string, def int) int {
	n := c.query_int(name) or { return def }
	if n > 2147483647 {
		return 2147483647
	}
	if n < -2147483647 {
		return -2147483647
	}
	return int(n)
}

fn db_limit(mut c viltrum.Ctx) int {
	n := int(c.query_int('limit') or { 50 })
	if n < 1 {
		return 1
	}
	if n > 50 {
		return 50
	}
	return n
}

// first is a view of a's first n items; safe because n <= a.len and jsonenc only reads.
// reorder reverses every array in v, at every depth, then rotates it right by k mod its
// length: that is each side of the cut at k mod n reversed in place.
fn reorder(v jsondoc.Value, k i64) bool {
	match v.kind() {
		.array {
			n := v.len()
			for i in 0 .. n {
				_ = reorder(v.at(i), k)
			}
			if n > 1 {
				r := int(k % i64(n))
				_ = reverse(v, 0, r)
				_ = reverse(v, r, n)
			}
		}
		.object {
			for i in 0 .. v.len() {
				_ = reorder(v.value(i), k)
			}
		}
		else {}
	}

	return true
}

// reverse reverses items from .. to-1 of the array v.
fn reverse(v jsondoc.Value, from int, to int) bool {
	mut i := from
	mut j := to - 1
	for i < j {
		_ = v.swap(i, j)
		i++
		j--
	}
	return true
}

fn first(a []Item, n int) []Item {
	mut v := unsafe { a }
	unsafe {
		v.len = n
	}
	return v
}

// fortunes_tpl is fortunes.html, parsed once; viltrum's template engine escapes
// {{message}} and renders straight into the response buffer.
const fortunes_tpl = viltrum.parse_template($embed_file('fortunes.html').to_string()) or {
	panic(err)
}

struct FortunesPage {
mut:
	rows []Fortune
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
	page.rows.sort(a.message < b.message)
	c.render(200, fortunes_tpl, *page)
}

fn delay_done(mut c viltrum.Ctx, ms u64) {
	c.text_int(200, i64(ms))
}

// spec_headers lists the request's fields as the parser stored them, one `Name: Value` a line.
fn spec_headers(mut c viltrum.Ctx) {
	_ = c.body()
	mut out := []u8{cap: 1024}
	for k in 0 .. c.head.nfields {
		f := c.head.fields[k]
		out << c.buf[f.name.start..f.name.start + f.name.len]
		out << ': '.bytes()
		out << c.buf[f.value.start..f.value.start + f.value.len]
		out << `\n`
	}
	c.bytes(200, 'text/plain', out)
}

fn baseline(mut c viltrum.Ctx) {
	sum := (c.query_int('a') or { 0 }) + (c.query_int('b') or { 0 }) + (c.body_int() or { 0 })
	c.text_int(200, sum)
}
