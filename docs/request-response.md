# Request and response

## Request (`Ctx`)

| Call | Returns |
|------|---------|
| `c.method()`, `c.method_name()` | `Method` enum (`.get`, `.post`, …, `.other`) / the method as sent (`'GET'`, `'PROPFIND'`); `Method.name()` gives `'GET'` for an enum value |
| `c.path()`, `c.query()` | raw path (no query) and raw query string |
| `c.param('id')`, `c.param_int('id')` | route params |
| `c.query_param('q')`, `c.query_int('n')` | first query value, `%XX` and `+` decoded |
| `c.header('name')`, `c.header_values('name')` | first field (any case) / iterator over repeated fields |
| `c.cookie('name')` | a request cookie's value (every `Cookie` header searched, quotes removed) |
| `c.body()`, `c.body_text()`, `c.body_int()` | body bytes (chunked bodies arrive decoded) / the same as a string view, for decoders: `json2.decode[User](c.body_text())` (`import x.json2`; V master's json2 slices map keys out of its input, so decode `c.body().bytestr()` when a decoded map outlives the handler) |
| `c.body_json()` | the body parsed as JSON of any shape into the worker's `jsondoc.Value`, none when it is not JSON (see below) |
| `c.form_value('f')`, `c.form_int('n')`, `c.form_file('doc')`, `c.form_parts()` | urlencoded and multipart forms ([forms.md](./forms.md)) |
| `c.read_json(mut v)`, `c.read_query(mut v)`, `c.read_form(mut v)`, `c.read_params(mut v)` | fill a struct from the request, or answer 400 naming the field that did not fit (see below) |
| `c.worker_id()` | index of the worker thread |
| `c.protocol()` | the HTTP version the request came over: `HTTP/1.0`, `HTTP/1.1`, `HTTP/2` or `HTTP/3` |

Every string and slice above is a view into connection buffers, valid until the handler returns. Clone what
you keep. Build with `-d viltrum_debug` to overwrite request bytes after each request, so a kept view shows up
as garbage in tests.

### Typed input

The `read_*` calls fill a struct from the request in one line. When the request does not fit they answer 400
with what was wrong, such as `tags[1]: expected a string, got int`, and return the error, so the handler only
returns. Fields the request leaves out keep what the struct had: set defaults where you make it.

```v
struct NewIssue {
	title string
	tags  []string
	prio  u8 = 3
}

struct IssuePath {
	board i64
}

app.post('/boards/:board/issues', fn (mut c viltrum.Ctx) {
	mut path := IssuePath{}
	c.read_params(mut path) or { return }
	mut issue := NewIssue{}
	c.read_json(mut issue) or { return }
	c.json(201, issue)
})
```

| Call | Reads |
|------|-------|
| `c.read_json(mut v)` | the JSON body, as `c.json` writes it: fields by name or `@[json: 'name']` (`@[skip]` leaves one alone, `@[required]` makes a missing member a 400), embedded and nested structs, arrays, maps with string or integer keys, options (`null` is none), enums by name or number, sum types (an object by its `"_type"`), `time.Time` as RFC 3339; unknown members ignored, `null` leaves other fields as they were |
| `c.read_query(mut v)` | the query string, each field from the parameter of its name; an array field takes every value of a repeated parameter (`?tag=a&tag=b`) |
| `c.read_form(mut v)` | a urlencoded or multipart form body, the same way |
| `c.read_params(mut v)` | the route's `:params`, the same way |

Query, form and params fill strings, bools (`true`, `false`, `1`, `0`, `on`, `off`), integers, floats, enums by
name, `time.Time` (RFC 3339), aliases and options of these (none when absent), and arrays of them. They do not
fill nested structs: urlencoded pairs have no standard way to nest.
Integers are checked against the field's type: `300` for a `u8` is a 400, not a wrapped number. Strings are
copied, so the struct is safe to keep after the handler returns. These calls allocate, unlike the views above;
a route that does not call them pays nothing. They take the struct as an argument because V master does not
resolve `c.read_json[T]()` through the `viltrum.Ctx` alias.

## Response

`c.text(status, s)`, `c.text_int(status, n)`, `c.json(status, value)`, `c.html(status, s)`,
`c.bytes(status, content_type, data)`, `c.no_content(status)`, `c.redirect(status, location)`, `c.file(path)`
(see [files.md](./files.md)). Add headers first with `c.set_header(name, value)` (up to 16), trailer fields with
`c.set_trailer(name, value)` (up to 4; sent over HTTP/2 only, see [http2.md](./http2.md)), and call `c.close()` first
to close the connection after the response. One response per request; a second call is ignored (it panics in
`-d viltrum_debug` builds).

`c.json` writes what `x.json2.encode` writes: strings, bools, numbers, arrays, maps, structs (embedded ones
flattened), enums by name, options, pointers, sum types (a struct variant with `"_type"`), interfaces as `null`
and `time.Time` as RFC 3339. None and nil fields are left out; `@[json: 'name']`, `@[json: '-']`, `@[skip]`,
`@[omitempty]` and `@[json_null]` work as in `x.json2`. A string field marked `@[raw]` holds JSON text, as vlib
`json` decodes into one, and is written as it is (`null` when empty): a `jsonb` column from `c.db_query` goes
out without being decoded.

### JSON of unknown shape

`c.body_json()` reads a body with no struct to go into (`import viltrum.jsondoc`). The parser is strict
RFC 8259 (no trailing commas, comments, leading zeros or lone surrogates; nesting up to 512) and allocates
nothing once the worker's document has grown to the largest body seen. Strings without escapes stay views
into the body, so the value is valid until the handler returns.

```v
app.post('/orders', fn (mut c viltrum.Ctx) {
	doc := c.body_json() or {
		c.text(400, 'invalid JSON')
		return
	}
	// doc.kind(): .null .bool .int .float .string .array .object
	// arrays: len(), at(i); objects: len(), key(i), value(i), get('name') (changing: below)
	// scalars: as_int(), as_f64(), as_bool(), as_string()
	c.json(200, doc)
})
```

A document can be changed like any JSON value. New values are made in the document the value lives in
(`root.doc()`), and every change returns `false`, changing nothing, when it does not apply (wrong kind, index
out of range, a value of another document, or a container put inside itself):

```v
app.post('/orders', fn (mut c viltrum.Ctx) {
	root := c.body_json() or {
		c.text(400, 'invalid JSON')
		return
	}
	mut d := root.doc()
	_ = root.set('status', d.new_string('accepted')) // replaces "status" (and any duplicate), or appends it
	_ = root.delete('draft') // removes every "draft"
	items := root.get('items') or { d.new_array() }
	_ = items.push(d.new_int(42))
	_ = items.insert(0, d.new_bool(true))
	_ = items.remove(1)
	_ = root.set('items', items)
	c.json(200, root)
})
```

| Make (on `Doc`) | Change objects | Change arrays |
|-----------------|----------------|---------------|
| `new_null()`, `new_bool(b)`, `new_int(i)`, `new_float(f)` (NaN and infinities become `null`), `new_string(s)` (copied), `new_array()`, `new_object()` | `set(name, x)`, `delete(name)` | `set_at(i, x)`, `push(x)`, `insert(i, x)` (`i` up to `len`), `remove(i)`, `swap(i, j)` |

A value put in two places is shared, as a reference is. Changes need no allocation once the worker's
document has grown to the largest one seen; the next request's parse resets them.

`c.json` writes a `jsondoc.Value` back as the document it is: integers as integers (`i64`), floats as text
that reads back as the same double (plain decimals when they have few, else 17 significant digits; a `.0`
when whole), members in the order they came.
Outside a handler, `mut d := jsondoc.Doc{}` then `d.parse(bytes)` does the same. Design: [design/2.x-json-doc.md](design/2.x-json-doc.md).

The framework writes `Content-Length`, `Date` (on by default) and `Server` (if `Options.server_header` is set).
HEAD answers keep `Content-Length` and drop the body. A 405 carries `Allow` with the methods the path has.

### HTML, redirects, cookies

```v
app.post('/login', fn (mut c viltrum.Ctx) {
	// ...check the form...
	c.set_cookie(name: 'session', value: token, max_age: 7 * 24 * 3600)
	c.redirect(303, '/items') // 303: the browser follows a form POST with a GET
})

app.get('/items', fn (mut c viltrum.Ctx) {
	token := c.cookie('session') or {
		c.redirect(303, '/login')
		return
	}
	c.html(200, render_items(token))
})

app.post('/logout', fn (mut c viltrum.Ctx) {
	c.clear_cookie(name: 'session')
	c.redirect(303, '/login')
})
```

- `c.html(status, s)` answers `text/html; charset=utf-8`. For pages built from a template, `c.render(status, t, value)` ([templates.md](templates.md)).
- `c.redirect(status, location)` answers 301, 302, 303, 307 or 308 with `Location` and an empty body. A location
  holding CR or LF is dropped, like any header value.
- `c.set_cookie(viltrum.Cookie{...})` adds a `Set-Cookie`. The defaults are the safe ones for a session:
  `Path=/`, `HttpOnly`, `SameSite=Lax`. `max_age` in seconds (0 keeps it a session cookie), `secure`, `domain`,
  `same_site: .strict | .lax | .cross_site | .unset` (`.cross_site` is `SameSite=None` and always sends
  `Secure`, which browsers require for it). A cookie whose name, value, path or domain could not travel in a
  cookie is dropped. `c.clear_cookie(name: ..., path: ...)` sends it again with `Max-Age=0`.

These compose their header values in a 512-byte buffer inside the `Ctx`, so they allocate nothing; a response
whose composed headers exceed it drops the one that did not fit (panics under `-d viltrum_debug`).

## Deferred responses

`c.after(ms, cb, arg)` answers later without holding the worker: the handler returns at once, and no sooner
than `ms` milliseconds on, `cb(mut c, arg)` runs on the same worker and writes the response (it may call
`after` again). `cb` has the type `fn (mut c Ctx, arg u64)`; a plain function or a closure without captures
keeps the path allocation-free.

```v
fn done(mut c viltrum.Ctx, ms u64) {
	c.text_int(200, i64(ms))
}

app.get('/delay/:ms', fn (mut c viltrum.Ctx) {
	ms := c.param_int('ms') or { 0 }
	c.after(int(ms), done, u64(ms))
})
```

By the time `cb` runs the request is gone: path, params, headers and body read empty, and headers set before
`after` are dropped, so pass what `cb` needs in `arg` (a value, or an index into your own per-worker state).
Requests pipelined behind a deferred one wait their turn, the connection's timeouts pause while it waits, and
a connection that closes first simply drops its response. Over HTTP/2 only the request's own stream waits;
the connection's other streams are answered meanwhile ([docs/http2.md](http2.md)). Middleware that runs after `c.next()` sees no
response yet, so a deferred response is not gzipped. `ms <= 0` calls `cb` right away. Timers have millisecond
granularity and round up. A response written in the handler after `after` is dropped: the callback answers the
request.

`c.suspend(token, timeout_ms, cb, arg)` is the same wait, and also ends when `app.wake(token)` is called from
any thread — a query finishing on another thread, for example. `token` is yours: its low 32 bits pick a slot
from 1 to 8191, and the high 32 bits are a generation so a late wake cannot answer the next request that
reused the slot. `0` is not wakeable. `cb` may suspend again. Over HTTP/2 the wake is not delivered and the
timeout still answers.

### Drivers: your own async client on the worker

`app.driver(factory)` lets a client viltrum does not ship (a database or cache protocol, say) run on the
workers' event loops, the way `c.db_query` does for Postgres. `factory(mut io)` runs once per worker at
startup and returns that worker's `driver.Driver`; `app.driver` returns the `driver.DriverId` handlers use.
The driver gets the loop through `io` (a `driver.DriverIo`): `io.watch(fd, read, write)` / `io.unwatch(fd)`
put its sockets in the worker's epoll set, `io.wake_at(ns)` asks for a `tick` at that `time.sys_mono_now()`
time, and the loop calls `readable`, `writable`, `tick` and, when the worker stops, `close`. All of it runs on
that worker: no locks, and `io` is only valid inside these calls.

A handler sends work with `c.driver(id)` (this worker's instance) and answers later with
`t := c.park(timeout_ms, cb, arg)`: hand `t` to the driver, which finishes it with `io.resume(t, val)` or
`io.resume_err(t, err)`. Then `cb(mut c, arg)` runs on this worker with `c.resumed()` (`val` and `err`);
after `timeout_ms` it runs with `err == .timeout` instead, and a resume that comes later is dropped, as is one
for a connection or HTTP/2 stream that is gone. `cb` may park again. It works over HTTP/1.1 and HTTP/2, with
the same rules as `after` above.

## Middleware

`recover`, `gzip`, `request_id`, `cors` and `logger` are plain `fn (mut c Ctx)` middleware. `gzip` compresses text and JSON bodies of 256 bytes or more with viltrum's own DEFLATE encoder (`http1/deflate.v`, no C library), tuned for response-sized bodies. V cannot catch panics: a panic exits the process. `recover` only turns a handler that wrote no response into 500 and closes the connection. Run the server under a supervisor (e.g. systemd `Restart=always`).

`cors(origin)` allows one origin with the defaults below. `cors_with` takes the rest:

```v
app.use(viltrum.cors_with(
	origins:     ['https://app.example', 'https://admin.example']
	methods:     ['GET', 'POST'] // default: GET, POST, PUT, PATCH, DELETE, OPTIONS
	headers:     ['Content-Type', 'X-Token'] // default: Content-Type, Authorization
	credentials: true // sends Access-Control-Allow-Credentials: true
	max_age:     600 // seconds a preflight is cached; default 86400
))
```

With one origin, or `'*'` among them, that value goes in `Access-Control-Allow-Origin` on every response.
With several, the request's `Origin` is echoed only when it is in the list, and every response carries
`Vary: Origin` so caches keep them apart. Browsers refuse credentials with `'*'`. A preflight (`OPTIONS`
with `Access-Control-Request-Method`) is answered 204 without running the routes; any other `OPTIONS`
reaches them. The header values are joined once, when the middleware is built.

`request_id` puts an `X-Request-Id` on every response. A request that brings one of 1 to 128 printable ASCII
characters (0x21 to 0x7e) gets it back; any other gets a new id, a random per-process prefix and a counter
(`5f1c0e9a2b7d4c31-000000000000002a`). Echoing allocates nothing; a new id allocates one 33-byte string.
### Passing values to handlers

Middleware leaves a value for the handlers after it with `c.set_local(name, value)`; they read it with
`c.local(name)`, none when nothing set it. Up to 8 names per request, kept in the worker's context, so nothing is
allocated. The value must stay valid until the response is written, as with `set_header`. Values last for one
request: `after` and `fetch` callbacks see none.

State shared by every request, such as a configuration or a cache, needs no API: a closure captures it.

```v
fn auth(mut c viltrum.Ctx) {
	token := c.header('authorization') or {
		c.text(401, 'no token')
		return
	}
	c.set_local('user', user_for(token) or { 'guest' })
	c.next()
}

mut api := app.group('/api', auth)
api.get('/me', fn (mut c viltrum.Ctx) {
	c.text(200, c.local('user') or { '' })
})
cfg := Config{ greeting: 'hi' }
app.get('/hello', fn [cfg] (mut c viltrum.Ctx) {
	c.text(200, cfg.greeting)
})
```

## Handlers and `-prod`

V 0.5.2 `-prod` builds (with the default Boehm GC) wrap every call statement in a walk over each local struct
or array that holds pointers. Past 32 pointers that walk also takes the GC's global lock, so a handler that
keeps a large array of structs in a local variable and then calls functions serializes all workers. Keep large
data captured by the closure or behind a pointer, and keep handler locals scalar; `benches/httparena/main.v`
shows the shape. The framework's own hot path is checked for this in CI (`scripts/gcpin_check.sh`).
