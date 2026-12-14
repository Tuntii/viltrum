<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/logo-white.svg">
    <img src="assets/logo.svg" alt="Viltrum" width="140" height="140">
  </picture>
</p>

<h1 align="center">Viltrum</h1>

<p align="center">
  <strong>A web framework for V that owns the wire.</strong><br>
  Its own HTTP/1.1, HTTP/2, HTTP/3, WebSocket and TLS 1.3 engine. One epoll worker per CPU. No allocation per request.
</p>

> viltrum is part of V's standard library as [vlib/viltrum](https://github.com/vlang/v/tree/master/vlib/viltrum) since December 13, 2026 ([vlang/v#34097](https://github.com/vlang/v/pull/34097)). On a recent V, `import viltrum` works without installing anything.

<p align="center">
  <a href="https://github.com/Tuntii/viltrum/actions/workflows/ci.yml"><img src="https://github.com/Tuntii/viltrum/actions/workflows/ci.yml/badge.svg" alt="ci"></a>
  <a href="https://github.com/Tuntii/viltrum/releases"><img src="https://img.shields.io/github/v/release/Tuntii/viltrum" alt="release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/Tuntii/viltrum" alt="MIT license"></a>
  <a href="https://github.com/vlang/v/tree/master/vlib/viltrum"><img src="https://img.shields.io/badge/vlib-viltrum-5d87ff" alt="in vlib"></a>
  <a href="https://http-arena.com/frameworks/viltrum/"><img src="https://img.shields.io/endpoint?url=https://http-arena.com/badge/viltrum/h1.json" alt="HttpArena HTTP/1.1"></a>
  <a href="https://http-arena.com/frameworks/viltrum/"><img src="https://img.shields.io/endpoint?url=https://http-arena.com/badge/viltrum/h2.json" alt="HttpArena HTTP/2"></a>
  <a href="https://http-arena.com/frameworks/viltrum/"><img src="https://img.shields.io/endpoint?url=https://http-arena.com/badge/viltrum/ws.json" alt="HttpArena WebSocket"></a>
</p>

<p align="center">
  <a href="https://github.com/Tuntii/viltrum/wiki">Documentation</a> ·
  <a href="examples/README.md">Examples</a> ·
  <a href="#benchmarks">Benchmarks</a> ·
  <a href="https://github.com/users/Tuntii/projects/3">Roadmap</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="https://v.rustapi.cloud">Live demo</a> ·
  <a href="https://discord.gg/NbMmHHUAyM">Discord</a>
</p>

---

**First on WebSocket, short-lived connections and latency at 10K req/s, second on HTTP/1.1 and HTTP/2** in
[HttpArena](https://http-arena.com/frameworks/viltrum/)'s Experimental category (December 2026). On 2026-10-14 the
same benchmark had Viltrum 99th of 151 on its baseline. Everything between the two is in this repository: a new
engine, its own TLS 1.3 records and handshake, its own DEFLATE encoder, HTTP/2, HTTP/3, and a CI gate that fails if a
request allocates a single byte.

<p align="center">
  <a href="https://v.rustapi.cloud/fast/"><img src="https://v.rustapi.cloud/fast/chart.svg" width="600" alt="Instructions per request on GET /baseline11 for every commit on main since v1.0.0"></a><br>
  <sub>Every commit on <code>main</code>, measured with callgrind: <a href="https://v.rustapi.cloud/fast/">v.rustapi.cloud/fast</a></sub>
</p>

## Quick start

On V master, `import viltrum` is enough and nothing needs installing. On V 0.5.2:

```bash
v install Tuntii.Viltrum
```

```v
module main

import tuntii.viltrum

struct Hello {
	message string
	name    string
}

fn main() {
	mut app := viltrum.new()
	app.use(viltrum.recover)
	app.get('/', fn (mut c viltrum.Ctx) {
		c.text(200, 'ok\n')
	})
	app.get('/hi/:name', fn (mut c viltrum.Ctx) {
		c.json(200, Hello{
			message: 'hello'
			name:    c.param('name') or { 'world' }
		})
	})
	app.listen('127.0.0.1:8080') or { panic(err) }
}
```

```console
$ v run . &
$ curl localhost:8080/hi/ada
{"message":"hello","name":"ada"}
```

Requires [V](https://vlang.io) 0.5.2; CI also builds and tests on V master. Serving needs Linux (the engine is
epoll). On macOS and Windows the framework builds and its unit tests run, so handlers can be written and tested
there with `app.handle_raw`.

Working on Viltrum itself? Clone it and link the checkout as `import viltrum`:

```bash
git clone https://github.com/Tuntii/viltrum.git && cd viltrum
bash scripts/install.sh      # ~/.vmodules/viltrum -> this tree
v run examples/hello
```

## Why Viltrum

**The engine is the framework.** The accept loop, the HTTP/1.1 parser, HTTP/2 with HPACK, HTTP/3 with QUIC and
QPACK, WebSocket framing, the TLS 1.3 record layer and the common TLS 1.3 handshake (X25519, RSA-PSS) are written here, not wrapped. The rest of
the crypto comes from mbedtls, which ships with V. `v.mod` lists no dependencies.

**No allocation per request, enforced.** Tests run each request shape 10,000 times and fail if the GC heap grows by
one byte, on HTTP/1.1, HTTP/2, TLS, WebSocket, streaming, static files and deferred responses. Request strings are
views into the connection's buffer; `.clone()` what you keep past the handler.

**One model for every protocol.** The same router, middleware chain and `Ctx` answer HTTP/1.1, HTTP/2 over TLS and
cleartext h2c on the same port, and HTTP/3 over UDP on the same port number. WebSocket upgrades go through the same middleware. Streaming and Server-Sent Events
work over HTTP/1.1 and HTTP/2.

**Held to the specs.** The network parsers are fuzzed in CI, 500,000 mutations each: HTTP/1.1, HPACK, HTTP/2
frames, WebSocket frames and the TLS handshake. [h2spec](docs/http2.md#how-it-is-checked) passes 145
of 146 over TLS. [Autobahn|Testsuite](benches/AUTOBAHN.md) reports no failures in any section Viltrum implements.

## What you get

| Area | |
|------|---|
| HTTP/1.1 | keep-alive, pipelining (responses batched into one write), `Expect: 100-continue`, HEAD. Ambiguous framing (TE+CL, duplicate or non-digit CL, obs-fold, bare CR/LF) answers **400** |
| Engine | one `SO_REUSEPORT` epoll worker per CPU (cpuset-aware), backpressure, read/idle/write timeouts, `max_conns`, buffers lent per event so an idle connection holds none, SIGINT/SIGTERM stop accepting and close open connections within a second |
| Routing | `:param`, trailing `*rest`, groups, global and per-route middleware (`c.next()`), values passed from middleware to handlers (`c.set_local`, `c.local`) |
| Middleware | `recover`, `gzip` (on Viltrum's own DEFLATE encoder), `request_id`, `cors` / `cors_with`, `logger` |
| JSON | `c.json(200, value)`: encoder generated per type at compile time, no reflection |
| TLS | `app.listen_tls`, or `app.serve` for cleartext and TLS listeners together: TLS 1.3, certificates reloaded from disk without a restart ([TLS](docs/tls.md)) |
| HTTP/2 | `Listener{ addr, http2: true }`: over TLS (ALPN) and cleartext h2c, beside HTTP/1.1 on the same port; flow control and the RFC 9113 limits ([HTTP/2](docs/http2.md)) |
| HTTP/3 | `Listener{ addr, http3: true, tls: ... }`: QUIC over UDP on the TLS listener's port number, on the same workers; loss recovery, QPACK, UDP GSO ([HTTP/3](docs/http3.md)) |
| gRPC (unary) | trailer fields over HTTP/2 (`c.set_trailer`), so a route can answer a gRPC call ([gRPC](docs/grpc.md)) |
| Templates | `c.render(status, tpl, value)`: Mustache syntax, parsed once at startup, HTML-escaped by default, no allocation per page ([Templates](docs/templates.md)) |
| WebSocket | `app.ws(pattern, handler)`: RFC 6455, `ws://` and `wss://`, topics with `subscribe` / `publish` across workers ([WebSocket](docs/ws.md)) |
| Streaming and SSE | `c.stream`, `c.sse`: bodies written from timers, from any thread, or as the client reads them (`on_drain`); many streams per HTTP/2 connection ([Streaming](docs/streaming.md)) |
| Static files | `app.static_files`, `c.file`: ETag, Last-Modified, 304, byte ranges, precompressed `.br`/`.gz`, `sendfile` ([Static files](docs/files.md)) |
| Forms | `c.form_value`, `c.form_file`, `c.form_parts`: urlencoded and multipart, parsed in place ([Forms](docs/forms.md)) |
| Typed input | `c.read_json(mut v)`, `c.read_query`, `c.read_form`, `c.read_params`: fill a struct, or answer 400 naming the field that did not fit ([Typed input](docs/request-response.md#typed-input)) |
| Deferred responses | `c.after(ms, cb, arg)`: answer later from a per-worker timer without holding a thread |
| HTTP client | `c.fetch(upstream, method, target, cb, arg)`: call another HTTP service from a handler without holding the worker; keep-alive pools per worker, no allocation per fetch ([Client](docs/client.md)) |
| Postgres | `app.postgres`, `app.prepare`, `c.db_query(stmt, cb, arg)`: the protocol on the workers, no libpq; queries pipelined on a few connections per worker, bound parameters, rows read in place ([Postgres](docs/postgres.md)) |
| Redis | `app.redis`, `c.redis(db, cb, arg)`: RESP on the same per-worker pools, commands pipelined, arguments bound, replies read in place ([Redis](docs/redis.md)) |
| Testing | `app.handle_raw(raw)` serves a raw request in-process |

> **Panics.** V cannot catch a panic: it exits the process. `recover` turns a handler that wrote nothing into a 500
> and closes the connection. Run the server under a supervisor such as systemd with `Restart=always`.

Not yet: `https://` upstreams for the HTTP client, and serving off Linux.

## Benchmarks

[HttpArena](https://http-arena.com) runs every entry on the same machine (AMD Threadripper PRO 3995WX, 64 cores)
with the same load generator. Medals in the Experimental category, as shown on
[http-arena.com/frameworks/viltrum](https://http-arena.com/frameworks/viltrum/) on 2026-12-04 (each row links to its
board):

| | Board | Place |
|:-:|-------|------:|
| 🥇 | [WebSocket composite](https://http-arena.com/board/websocket/#type=experimental&tuned=0) | 1 / 26 |
| 🥇 | [Short-lived connections](https://http-arena.com/board/short-lived/#type=experimental&tuned=0) | 1 / 36 |
| 🥇 | [Latency at 10K req/s](https://http-arena.com/board/latency-10k/#type=experimental&tuned=0) | 1 / 34 |
| 🥇 | [WebSocket echo, pipelined](https://http-arena.com/board/echo-ws-pipeline/#type=experimental&tuned=0) | 1 / 26 |
| 🥇 | [WebSocket echo, short-lived](https://http-arena.com/board/echo-ws-limited/#type=experimental&tuned=0) | 1 / 24 |
| 🥈 | [HTTP/1.1 composite](https://http-arena.com/#type=experimental&tuned=0) | 2 / 36 |
| 🥈 | [HTTP/2 composite](https://http-arena.com/board/http2/#type=experimental&tuned=0) | 2 / 21 |
| 🥈 | [HTTP/2 static files](https://http-arena.com/board/static-h2/#type=experimental&tuned=0) | 2 / 20 |
| 🥈 | [WebSocket echo](https://http-arena.com/board/echo-ws/#type=experimental&tuned=0) | 2 / 26 |
| 🥈 | [JSON over TLS](https://http-arena.com/board/json-tls/#type=experimental&tuned=0) | 2 / 33 |
| 🥉 | [Async (`/delay`)](https://http-arena.com/board/async/#type=experimental&tuned=0) | 3 / 32 |
| 🥉 | [1M connections](https://http-arena.com/board/connections-1m/#type=experimental&tuned=0) | 3 / 11 |
| 🥉 | [HTTP/2 baseline, over TLS](https://http-arena.com/board/baseline-h2/#type=experimental&tuned=0) | 3 / 20 |
| 🥉 | [HTTP/2 baseline, cleartext (h2c)](https://http-arena.com/board/baseline-h2c/#type=experimental&tuned=0) | 3 / 21 |
| 🥉 | [JSON over h2c](https://http-arena.com/board/json-h2c/#type=experimental&tuned=0) | 3 / 21 |
| 🥉 | [JSON, gzip](https://http-arena.com/board/json-compressed/#type=experimental&tuned=0) | 3 / 33 |

Latency profiles are scored on CPU per request and latency at a fixed rate, and JSON, gzip on throughput and bytes
per response together, so their places do not follow the req/s order.

Between HttpArena runs, every commit on `main` is measured on its own: callgrind instructions per request on one
worker and one keep-alive connection, which do not move with machine noise, at
[v.rustapi.cloud/fast](https://v.rustapi.cloud/fast/). Pull requests get the same measurement against their base and
fail if a scenario is more than 1% slower.

**Experimental** is HttpArena's category for young frameworks without much production use yet; its default
leaderboard shows flagship and emerging entries, so tick Experimental to see Viltrum there. The entry's source is
[benches/httparena](benches/httparena), and the method notes are in [benches/RESULTS.md](benches/RESULTS.md).
Viltrum is also entered in [the-benchmarker/web-frameworks](https://github.com/the-benchmarker/web-frameworks).

## Examples

| Example | Shows |
|---------|-------|
| [hello](examples/hello) | text responses and a `:param` |
| [rest](examples/rest) | JSON in and out, shared state behind a mutex |
| [features](examples/features) | middleware, groups, query params, gzip, static files, a file upload |
| [https](examples/https) | cleartext and HTTPS listeners on the same workers |
| [ws_chat](examples/ws_chat) | WebSocket rooms, `subscribe` / `publish` across workers |
| [sse](examples/sse) | Server-Sent Events: a timer clock, a chat topic, a CSV generated at the client's pace |

Ports and `curl` lines for each are in [examples/README.md](examples/README.md).

For a whole application (API, UI, login, CRUD in one process), start from
**[full-stack-viltrum-template](https://github.com/Tuntii/full-stack-viltrum-template)**. It runs the
[live demo](https://v.rustapi.cloud).

## Documentation

The guides live in [`docs/`](docs/README.md) and are mirrored to the [wiki](https://github.com/Tuntii/viltrum/wiki).

| Read when | Guide |
|-----------|-------|
| Your first hour | [Getting started](docs/getting-started.md) |
| Writing handlers and middleware | [Request and response](docs/request-response.md) |
| Tuning workers, limits and timeouts | [Connections](docs/connection.md) |
| Serving HTTPS, HTTP/2 or HTTP/3 | [TLS](docs/tls.md), [HTTP/2](docs/http2.md), [HTTP/3](docs/http3.md) |
| Rendering HTML pages | [Templates](docs/templates.md) |
| Real-time features | [WebSocket](docs/ws.md), [Streaming and SSE](docs/streaming.md) |
| Calling other services, serving gRPC | [Client](docs/client.md), [gRPC](docs/grpc.md) |
| Going to production | [Deploy](docs/deploy.md) |
| Coming from 1.x | [Upgrading](docs/upgrading.md) |

Design notes for the larger pieces: [TLS](docs/design/1.x-tls.md),
[the TLS 1.3 handshake](docs/design/1.x-tls-handshake.md), [HTTP/2](docs/design/1.x-http2.md),
[streaming](docs/design/1.x-streaming.md), [the HTTP client](docs/design/1.x-client.md),
[HTTP/3](docs/design/1.x-http3.md).

## Roadmap

Open work is on the [project board](https://github.com/users/Tuntii/projects/3): `https://` upstreams for the
HTTP client, WebSocket over HTTP/2, and metrics. Each feature gets its own
decision before it starts; the plan, its principles and what Viltrum will not do are in [ROADMAP.md](ROADMAP.md).

## Contributing

Bug reports, questions and pull requests are welcome; for questions and ideas there is also the
[Discord server](https://discord.gg/NbMmHHUAyM). [CONTRIBUTING.md](CONTRIBUTING.md) covers setup, the checks
CI runs and the commit style; releases are cut by [semantic-release](docs/releasing.md) from conventional commits
on `main`. Cards on the [project board](https://github.com/users/Tuntii/projects/3) marked *Known gaps* are small,
self-contained places to start. Everyone taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

Found a security problem? Report it privately as described in [SECURITY.md](SECURITY.md), not in a public issue.

## License

[MIT](LICENSE)
