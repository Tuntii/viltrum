# Talking to Redis: `c.redis`

A handler binds a command's arguments, calls `c.redis` and answers when the reply comes in. As with
[`c.db_query`](postgres.md), the worker is not held meanwhile: it keeps serving its other connections, and the
callback runs on the same worker. Each worker keeps a few connections to Redis and pipelines its commands on
them, and once the pool is warm a command allocates nothing.

viltrum speaks RESP itself: no hiredis, nothing to install. Linux only, like the rest of the engine.

## Declare the server, then send commands

```v
import viltrum

fn main() {
	mut app := viltrum.new()
	cache := app.redis('redis://:secret@127.0.0.1:6379/0', viltrum.RedisOptions{})!

	app.get('/views/:page', fn [cache] (mut c viltrum.Ctx) {
		c.bind_str('INCR')
		c.bind_str(c.param('page') or { '' })
		c.redis(cache, on_views, 0)
	})
	app.listen(':8080')!
}

fn on_views(mut c viltrum.Ctx, arg u64) {
	r := c.queried()
	if r.err != .none {
		c.text(503, 'redis: ${r.err} ${r.message}')
		return
	}
	c.text(200, r.affected.str())
}
```

- `app.redis(url, opts)` takes `redis://[[user]:password@]host[:port][/db]`: the port defaults to 6379, the
  database to 0, and a password alone is written `redis://:password@host`. The host is resolved at startup,
  and again, on a thread of its own, each time a connection is lost: a Redis that moves (a failover, a managed
  service's new address) is reached by the next connection, and the event loop never waits on DNS. A worker
  connects when its first command needs it.
- `rediss://` is the same over TLS. The server's certificate is always checked, against the system's CAs or
  `RedisOptions.ca_file`, and must name the host in the URL; when it does not check out, no command is sent
  and they answer `.connect`. More under [TLS to Postgres](postgres.md#tls).
- A command is its arguments, bound in order with `c.bind_str`, `c.bind_int` or `c.bind_bool`: the first
  is the command's name. At most 16. Each goes as its own RESP string, so a value cannot change the
  command, and `bind_str` copies its value, so a view of the request is fine. `bind_null` sends an empty
  string.
- `c.redis(db, cb, arg)` sends it. The handler returns at once; `cb(mut c, arg)` runs exactly once, with the
  reply or the error that ended the wait. The callback may answer, send another command, query Postgres,
  `fetch` or call `after`.
- When the URL has a password, each new connection sends `AUTH` first (`AUTH user password` when it names
  a user), then `SELECT` when the database is not 0. A refused `AUTH` or `SELECT` closes the connection, and
  the commands behind it answer `.connect`.

## Reading the reply

The reply is in `c.queried()`, the same `Queried` a Postgres query gives, with the reply laid out as rows:

| Reply | Rows |
|-------|------|
| `+OK`, a string | one row, one column |
| `:42`, an integer | one row, one column; also in `affected` |
| nil (`$-1`, `*-1`) | no rows |
| an array | a row per element; a nil element is a NULL column |
| an array of arrays (`XRANGE`, `EXEC`) | a row per inner array, a column per element |
| an error (`-ERR ...`) | `err` is `.query`, `message` is the error |

So `GET` reads `if r.next() { r.col_text(0) }`, and `MGET` or `LRANGE` reads `for r.next() { ... }`. The
column calls of [Postgres](postgres.md#reading-the-result) work the same, `decode` included; values are views
into the connection's buffer, valid until the callback returns. `col_bool` reads Postgres' `t`, so read a
Redis integer with `col_int`. An array nested a third level deep reads as NULL.

The errors are Postgres' too: `.connect`, `.timeout`, `.closed`, `.too_big`, `.busy`, and `.invalid` for a
command with no arguments or more than 16. A command that fails is never sent again.

## Options

`RedisOptions` has the fields and defaults of [`PgOptions`](postgres.md#options): `max_conns` (4 per
worker), `max_pipeline` (32), `max_queue` (1024), `timeout` (10 s), `max_result` (1 MiB).

## Not yet

`MULTI`/`EXEC` that must stay on one connection (each command runs on whichever connection has room),
`SUBSCRIBE` and `MONITOR` (replies nobody asked for close the connection), RESP3 (`HELLO 3`), TLS. A command
builder is out of scope; one can be a module on top of `c.redis`.

Sentinel, Cluster, or a client of your own: `app.driver` runs it on the same event loops, with its own
connections and protocol, and handlers park on it the way they wait on `c.redis`. See
[driver.md](driver.md).
