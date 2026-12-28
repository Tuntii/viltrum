# Querying Postgres: `c.db_query`

A handler that needs a database binds its parameters, calls `c.db_query` and answers when the rows come in.
The worker is not held meanwhile: it goes on serving its other connections, and the query's callback runs on
the same worker, like the callback of [`c.fetch`](client.md). Each worker keeps a few connections to the
database and pipelines its queries on them, and once the pool is warm a query allocates nothing.

viltrum speaks the Postgres protocol itself: no libpq, nothing to install. Linux only, like the rest of the
engine. Connections are cleartext unless the URL asks for [TLS](#tls).

## Declare the database and its queries, then query

```v
import viltrum

struct Item {
	id    int
	name  string
	price int
}

fn main() {
	mut app := viltrum.new()
	db := app.postgres('postgres://app:secret@127.0.0.1:5432/shop', viltrum.PgOptions{})!
	by_price := app.prepare(db, 'SELECT id, name, price FROM items WHERE price BETWEEN $1 AND $2 LIMIT 20')!

	app.get('/items', fn [by_price] (mut c viltrum.Ctx) {
		c.bind_int(c.query_int('min') or { 0 })
		c.bind_int(c.query_int('max') or { 100 })
		c.db_query(by_price, on_items, 0)
	})
	app.listen(':8080')!
}

fn on_items(mut c viltrum.Ctx, arg u64) {
	mut r := c.queried()
	if r.err != .none {
		c.text(503, 'database: ${r.err} ${r.message}')
		return
	}
	mut items := []Item{cap: int(r.affected)}
	for r.next() {
		mut it := Item{}
		r.decode(mut it)
		items << it
	}
	c.json(200, items)
}
```

- `app.postgres(url, opts)` takes `postgres://user:password@host[:port]/database` (`postgresql://` too; the
  port defaults to 5432, the database to the user's name). The host is resolved at startup, and
  again, on a thread of its own, each time a connection is lost, so a database that moves (a failover, a
  managed service's new address) is reached by the next connection; the event loop never waits on DNS. No
  connection opens then: a worker connects when its first query needs one, so the app starts even while the
  database is still coming up.
- `app.prepare(db, sql)` declares a query with parameters `$1`, `$2`, ... Every connection parses it once,
  when it opens; a query then sends only its parameters. Declare every query before `listen`.
- `c.bind_int`, `c.bind_str`, `c.bind_bool` and `c.bind_null` bind `$1`, `$2`, ... in order, at most 16.
  Values are **bound, never spliced into the SQL**, so they cannot change the query. `bind_str` copies its
  value, so a view of the request (`c.param`, `c.header`) is fine.
- `c.db_query(stmt, cb, arg)` sends the query. The handler returns at once; `cb(mut c, arg)` runs exactly
  once, with the result or with the error that ended the wait. As with `c.after`, the request is gone by then:
  pass what the callback needs in `arg`.
- The callback may answer, query again, `fetch` or call `after`.

## TLS

```v
db := app.postgres('postgres://app:secret@db.example.com/shop?sslmode=require', viltrum.PgOptions{})!
// a managed database whose certificate its provider's own CA signed (Amazon RDS, for one)
rds := app.postgres('postgres://app:secret@shop.abc.eu-west-1.rds.amazonaws.com/shop?sslmode=verify-full',
	viltrum.PgOptions{
	ca_file: '/etc/myapp/rds-ca.pem'
})!
```

| `sslmode` | |
|-----------|---|
| none, `disable`, `allow`, `prefer` | cleartext. `prefer` does not try TLS, as libpq would |
| `require`, `verify-ca`, `verify-full` | TLS, with the certificate always checked |

The three that ask for TLS mean the same here: the server's certificate must chain to a trusted CA, be valid
today, and name the host in the URL. That is stricter than libpq's `require`, which takes any certificate, and
there is no switch that turns the check off: for a self-signed certificate, or a CA of your own, name it in
`ca_file`. When the check fails, or the server has TLS off, no password and no query is sent, the queries
answer `.connect`, and the reason goes to stderr.

The rest is as for [https upstreams](client.md#https-upstreams): which CAs are trusted, TLS 1.3 and 1.2 on
mbedtls, no client certificates, about 65 KB more memory per open connection. Other parameters in the URL
(`channel_binding`, `sslrootcert`, ...) are ignored, so a URL copied from a provider works, but SCRAM runs
without channel binding.

## Reading the result

`c.queried()` is a `Queried`: `err`, `message` (the server's own message when it refused the query),
`affected` (the row count from the server: rows returned for a `SELECT`, changed for an `UPDATE`), and a
cursor over the rows.

| Call | What |
|------|------|
| `r.next()` | moves to the next row; false past the last |
| `r.cols()` | columns in the current row |
| `r.col_text(i)`, `r.col_bytes(i)` | column `i` as text, a view |
| `r.col_int(i)`, `r.col_i64(i)`, `r.col_f64(i)`, `r.col_bool(i)` | column `i` parsed; 0 or false for NULL |
| `r.is_null(i)` | whether column `i` is NULL |
| `r.decode(mut v)` | the row into a struct: its fields take the columns **in order** |

Values come in Postgres' text format, read where they arrived: strings are views into the connection's
buffer, valid until the callback returns. Clone one to keep it (`.clone()`). `decode` fills `string`, `bool`,
integer and float fields; a field of another type (an array, a struct) is left alone, so read that column with
`col_text` and decode it yourself, as for a `jsonb` column.

| `err` | Meaning |
|-------|---------|
| `.none` | the query ran |
| `.query` | the server refused it (a syntax error, a constraint): `message` says why; the connection goes on |
| `.connect` | the database could not be reached, its TLS did not check out, or it refused the login (the reason is printed once per worker) |
| `.timeout` | no whole result within `timeout`; the connection is closed |
| `.closed` | the connection closed before the result was whole |
| `.too_big` | the result is past `max_result` |
| `.busy` | every connection was full and the queue too |
| `.invalid` | an unknown statement, or more than 16 parameters |

A query that fails is never sent again: nothing tells a read from a write.

## Options

`PgOptions`, per worker:

| Field | Default | |
|-------|---------|---|
| `max_conns` | 4 | connections to the database. Postgres gives out far fewer connections than an HTTP upstream: workers × `max_conns` must stay under its `max_connections` |
| `max_pipeline` | 32 | queries in flight on one connection |
| `max_queue` | 1024 | queries waiting for room past that; more answer `.busy` |
| `timeout` | 10 s | from the query to its whole result; checked once a second |
| `max_result` | 1 MiB | one query's result |
| `ca_file` | the system's CAs | a PEM file with the CAs a [TLS](#tls) server's certificate must chain to, read at startup |

A worker opens a new connection when every one it has is busy, up to `max_conns`; past that, queries share
the connections, up to `max_pipeline` each, sent together when they come in on the same loop turn. Results
come back in the order the queries went out.

## Logging in

The client answers what the server asks for: no password (`trust`), `password`, `md5` or SCRAM-SHA-256 (the
default since Postgres 14). SCRAM's key derivation runs once per worker and salt, not per connection. The
password is not SASLprep-normalised, which only matters for non-ASCII passwords.

## Not yet

Transactions spanning callbacks (each query runs on whichever connection has room), `LISTEN`/`NOTIFY`, `COPY`,
binary results, TLS client certificates. A query builder or ORM is out of scope; one can be a module on top of
`c.db_query`.
