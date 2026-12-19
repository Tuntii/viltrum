# Examples

Link the module first (from the repo root): `bash scripts/install.sh`.

| Example | Port | Shows |
|---------|------|-------|
| `hello` | 8080 | text responses, a `:param` |
| `rest` | 8081 | JSON in and out, shared state behind a mutex (handlers run on every worker thread) |
| `features` | 8082 | global middleware (logger, request_id, cors), groups, decoded query params, gzip, `worker_id`, static files (`/static/`), a form with a file upload (`/upload`) |
| `todo_api` | 8086 | CRUD JSON API, grouped routes, status codes, mutex-protected in-memory state, `handle_raw` tests |
| `https` | 8080, 8443 | cleartext and HTTPS listeners on the same workers (`bash scripts/dev-cert.sh` first) |
| `http3` | 8443 (TCP and UDP) | HTTP/1.1, HTTP/2 and HTTP/3 on one port, `c.protocol()` (`bash scripts/dev-cert.sh` first; Linux) |
| `ws_chat` | 8084 | WebSocket rooms: `:param` and query in `on_open`, state in `s.data`, `subscribe` / `publish` across workers, publishing from another thread |
| `sse` | 8085 | Server-Sent Events: a clock from a timer on each stream, a chat topic published from a handler, a CSV body generated as the client takes it (`on_drain`) |
| `grpc` | 50051 | a unary gRPC service over cleartext HTTP/2 (`helloworld.Greeter/SayHello`), messages as V structs, `helloworld.proto` beside it, `handle_raw` tests |
| `gateway` | 8090 | calling another service from a handler with `c.fetch`: `/profile/:id` asks `/users/:id` at `UPSTREAM` (default: itself) and answers with a field of the reply, 502 when the upstream does not answer |
| `templates` | 8087 | HTML pages from Mustache templates with `c.render`: a list (a section over an array of structs), a detail page with a `:param`, a `<script>` field that comes out escaped, `handle_raw` tests |
| `realworld` | 8088 | the [RealWorld](https://realworld-docs.netlify.app/) (Conduit) API on Postgres with `c.db_query`: one SQL statement per endpoint, JWT auth, typed request structs (`c.read_json`, `c.read_query`), `handle_raw` tests; needs a database, see its [README](realworld/README.md) |
| `driver` | 8089 | your own client on the event loop with `app.driver`: `/kv/:key` asks a small key-value service (started in the same process) and parks until the reply; one connection per worker, replies in a per-worker table, writable only while a request is left, reconnect from `tick`, 504 on timeout, tests that serve for real (Linux) |

```bash
v run examples/features
curl -s 'http://127.0.0.1:8082/search?q=caf%C3%A9'
curl -s --compressed -H 'Accept-Encoding: gzip' http://127.0.0.1:8082/big | head -c 40
```

```bash
v run examples/todo_api
curl -s http://127.0.0.1:8086/todos
curl -s -X POST http://127.0.0.1:8086/todos -H 'Content-Type: application/json' -d '{"title":"write tests"}'
curl -s -X PUT http://127.0.0.1:8086/todos/1 -H 'Content-Type: application/json' -d '{"title":"write tests","completed":true}'
curl -i -X DELETE http://127.0.0.1:8086/todos/1
```

```bash
bash scripts/dev-cert.sh && v run examples/https
curl -k https://127.0.0.1:8443/
```

```bash
bash scripts/dev-cert.sh && v run examples/http3
curl -k --http1.1 https://127.0.0.1:8443/     # Hello over HTTP/1.1
curl -k --http2 https://127.0.0.1:8443/       # Hello over HTTP/2
curl -k --http3-only https://127.0.0.1:8443/  # Hello over HTTP/3 (a curl whose `curl -V` lists HTTP3)
```

```bash
v run examples/ws_chat
websocat 'ws://127.0.0.1:8084/chat/lobby?name=ada'   # and a second one as someone else
```

```bash
v run examples/sse                      # then open http://127.0.0.1:8085/ in two tabs
curl -N http://127.0.0.1:8085/events
curl -s http://127.0.0.1:8085/export.csv | tail -1
```

```bash
v run examples/grpc
cd examples/grpc && grpcurl -plaintext -d '{"name":"ada"}' -import-path . -proto helloworld.proto 127.0.0.1:50051 helloworld.Greeter/SayHello
```

```bash
v run examples/gateway
curl -s http://127.0.0.1:8090/users/1     # {"id":1,"name":"ada"}
curl -s http://127.0.0.1:8090/profile/1   # ada, fetched from /users/1
curl -i http://127.0.0.1:8090/profile/3   # 404 from the upstream, passed on
UPSTREAM=http://127.0.0.1:9 v run examples/gateway   # nothing listens on port 9
curl -i http://127.0.0.1:8090/profile/1   # 502 users service: connect
```

```bash
v run examples/templates                # then open http://127.0.0.1:8087/
curl -s http://127.0.0.1:8087/items/3 | grep script   # &lt;script&gt;..., escaped
```

```bash
v run examples/driver
curl -s http://127.0.0.1:8089/kv/ada     # Lovelace
curl -i http://127.0.0.1:8089/kv/slow    # 504: the service answers after 300 ms, the park waits 100
```

Writing a driver for a protocol viltrum does not ship is in [docs/driver.md](../docs/driver.md).

Calling another service from a handler (`c.fetch`) is in [docs/client.md](../docs/client.md); `gateway` runs it.
