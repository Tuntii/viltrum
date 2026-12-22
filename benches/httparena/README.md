# viltrum

[viltrum](https://github.com/Tuntii/viltrum) is an HTTP framework for V with its own engine (no stdlib
`net.http` underneath). Docs: https://github.com/Tuntii/viltrum/tree/main/docs

This entry runs viltrum with its default configuration (standard mode).

| Profile | Endpoint | Notes |
|---------|----------|-------|
| baseline, limited-conn | `GET/POST /baseline11` | `c.query_int`, `c.body_int` (Content-Length or chunked) |
| pipelined | `GET /pipeline` | the engine batches pipelined responses into one write |
| json | `POST /json?k=` | `c.body_json()` (viltrum's strict parser into its per-worker `jsondoc` document), every array reversed and rotated right by `k` with `swap`, written back by `c.json` |
| json-comp | `GET /json/:count?m=` | `c.json` per request, `viltrum.gzip` middleware |
| async | `GET /delay/:ms` | `c.after` answers from a per-worker timer; the worker is not held while the request waits |
| connections-1m | `GET /baseline11` on 8080 | the baseline handler; nothing is tuned for the fleet (see below) |
| connections-1m-tls | `GET /baseline11` on 8081 | the same over TLS 1.3 |
| json-tls | `GET /json/:count?m=` on 8081 | the json-comp handler; the client sends no `Accept-Encoding`, so nothing is compressed |
| 8gbit | `POST /echo` on 8081 | `c.body()` (Content-Length or chunked) back through `c.bytes` |
| static-tls | `GET /static/*` on 8081 | the static-h2 handler (below) over HTTP/1.1 and TLS 1.3 |
| async-db | `GET /async-db?min=&max=&limit=` | libpq on each worker's event loop (`pg.v`), one query in flight per connection, sized from `DATABASE_MAX_CONN`; the rows go out through `c.json` |
| fortunes | `GET /fortunes` | the async-db connections and parking; the page is rendered on the worker by viltrum's template engine (`fortunes.html`) |
| baseline-h2 | `GET /baseline2` on 8443 | HTTP/2 over TLS, chosen by ALPN; the same handler and `Ctx` as HTTP/1.1 |
| static-h2 | `GET /static/*` on 8443 | `app.static_files` with `precompressed: true`: the `.br` or `.gz` copy on disk to a client that accepts it, from the handler's per-worker cache, which stats the file after the request arrived (requests of one read share that `stat`) |
| baseline-h3 | `GET /baseline2` on 8443 (UDP) | HTTP/3 over viltrum's own QUIC on the same port number as h2; the same handler and `Ctx` |
| static-h3 | `GET /static/*` on 8443 (UDP) | the static-h2 handler over HTTP/3; files read into the stream as the client takes them |
| baseline-h2c | `GET /baseline2` on 8082 | HTTP/2 with prior knowledge; the listener serves HTTP/1.1 too |
| json-h2c | `GET /json/:count?m=` on 8082 | the json-comp handler over h2c |
| unary-grpc, unary-grpc-tls | `POST /benchmark.BenchmarkService/GetSum` on 8080 (h2c) and 8443 | `grpc.v`: `c.grpc_read` and `c.grpc_reply` with the messages as V structs (viltrum.protobuf, docs/grpc.md). 8080 takes HTTP/2 with prior knowledge beside HTTP/1.1 |
| spec (h1, h2, ws) | `/spec`, `/spec/headers` on 8080, 8443, 8082; `/ws` | the compliance route: GET/HEAD text, OPTIONS with `Allow`, POST echo through `c.body()`, the parsed header fields back one per line |

TLS is viltrum's own listener (`app.serve` with a `TlsOptions` listener), on the same epoll workers as
cleartext: TLS 1.3 preferred, 1.2 minimum, AEAD suites only. mbedtls 3.6, the TLS library that ships with V,
does every handshake. A TLS 1.3 session then goes to the Linux kernel (kTLS): viltrum installs the traffic
keys mbedtls derived, and reads, writes and `sendfile` run as on a cleartext socket. Where the kernel has no
`tls` module, mbedtls carries the records (a container cannot load it: the host needs `modprobe tls`, and the
server says once when it is missing). A KeyUpdate from the client ends the session (the kernel cannot
take the new keys before Linux 6.14); browsers and benchmark clients do not send one.
ALPN offers `h2` then `http/1.1` on 8443 and `http/1.1` alone on 8081. Certificates are picked per handshake
and re-read when the files change, which is what `tls_check` exercises on port 9000.

HTTP/2 is viltrum's own as well: HPACK, framing, flow control and the RFC 9113 limits on the same workers,
requests through the same router, middleware and `Ctx` as HTTP/1.1.

The entry is typed `experimental`: viltrum's first commit is from July 2026, so it is new work
that has not proved itself in production yet, which is what that tier is for.

## Held connections

The defaults already fit CON-1M: every listener is on `0.0.0.0`, there is no connection cap
(`max_conns` 0), the keep-alive idle timeout is 60 s, and a connection holds no read or write buffer
while it is quiet (buffers are lent per event from the worker's pools). On an 8-vCPU VM with 4
workers, 100,000 held cleartext connections cost the server about 0.6 KB each, and 30,000 TLS 1.3
connections about 1.4 KB each in the server plus about 4 KB of kernel memory for each kTLS session.

## Database

`async-db` and `fortunes` read `DATABASE_URL` and size the pool from `DATABASE_MAX_CONN` (minus the
handful of connections Postgres reserves), shared out among the workers. `pg.v` uses libpq,
PostgreSQL's client library, in its non-blocking mode as a viltrum driver (`app.driver`): each worker
owns its connections and watches their sockets on its own event loop, both queries are prepared once
per connection, a request parks (`c.park`) while its query runs, one query at a time on a connection
(libpq's default), and the result resumes it on the worker that sent it; the rows are encoded by
`c.json` straight from the `PGresult`. The Dockerfile installs `libpq-dev` to build and `libpq5` to run. With no `DATABASE_URL`, or
when Postgres is down, `async-db` answers `{"items":[],"count":0}` and `fortunes` answers 503.

`fortunes` appends the request-time row, sorts by message in byte order, and renders `fortunes.html`
with viltrum's template engine (`c.render`, [docs/templates.md](https://github.com/Tuntii/viltrum/blob/main/docs/templates.md)):
Mustache syntax, `{{#rows}}` loops and `{{^...}}` conditions, HTML-escaped by default, a separate file embedded at
build time and run per request. It renders into the response buffer without allocating.

The pool's connections pipeline: a connection's thread takes a queued query and the ones queued behind it (up to
16), writes them at once and reads the results back in order.

`main.v` also has the `gateway-64` server behind `benches/httparena/compose.gateway.yml` in the
viltrum repo, but the entry does not subscribe to it.
