# HTTP/3

A TLS listener with `http3: true` also answers HTTP/3 (RFC 9114) over QUIC (RFC 9000) on the same port
number, over UDP. It runs on the same epoll workers as HTTP/1.1 and HTTP/2, through the same router,
middleware and `Ctx`. QUIC, its TLS mapping, loss recovery and QPACK are viltrum's own code: no third-party
library. Linux only.

```v
app.serve([
	viltrum.Listener{
		addr:  '0.0.0.0:8443'
		http2: true
		http3: true
		tls:   viltrum.TlsOptions{
			cert_file: 'certs/dev.crt'
			key_file:  'certs/dev.key'
		}
	},
])!
```

```bash
curl --http3-only -k https://127.0.0.1:8443/   # a curl built with HTTP/3
h2load --alpn-list=h3 -n 1000 -c 10 https://127.0.0.1:8443/
```

The certificate must be RSA: QUIC needs viltrum's own TLS 1.3 handshake (`hs13`), which signs with RSA-PSS,
and has no mbedtls to fall back on. The handshake uses `TLS_AES_128_GCM_SHA256` and X25519.

## What handlers see

The same `Ctx` as for HTTP/1.1: the request's fields arrive as an HTTP/1.1 head, so the same checks run
(host, header count and size, body limit); `c.protocol()` says `HTTP/3` (`examples/http3`). `c.file` and
`app.static_files` stream from disk as the client takes the data.

Not served over HTTP/3 yet (answered `501`): deferred responses (`c.after`, `c.suspend`, `c.fetch`),
streamed responses (`c.stream`, SSE) and WebSocket. Clients reach those routes over HTTP/1.1 or HTTP/2.

## Limits

| | |
|-|-|
| Streams | 128 requests open at once per connection, raised as they finish |
| Flow control | 16 MiB per connection, 1 MiB per request stream |
| Idle timeout | 30 s |
| Timeouts | `read_timeout`: a handshake or a request that has begun must be whole by then. `write_timeout`: the client must acknowledge something of an answer within it. Either way the connection ends, whatever else it sends |
| Connections | `max_conns` counts HTTP/3 connections with the others; 4096 handshakes may be open at once per worker, a client past that waits for one to end |
| Out of order | 1024 pieces kept per stream or handshake; more ends the connection |
| Response memory | a connection stops taking new requests while 512 KiB of answers wait to be sent; they are served as the client reads |
| Workers | each worker has its own UDP socket on the port; a new connection goes to the worker holding the fewest, through a Retry when it reached a busier one, and its connection IDs keep it there (Linux 4.5+; before that the kernel spreads connections by address) |
| QPACK | requests: static table only (we announce capacity 0). Responses: when the client allows a dynamic table, up to 4 KiB of it holds `content-type` and `Date`, and a head refers to them in one byte each once the client has acknowledged them; literals are Huffman coded when shorter, and a `Content-Type` that matches a static entry but for the space after `;` (`text/plain; charset=utf-8`) is sent as that entry |

## Not yet

0-RTT, Retry for address validation (Retry only places connections on workers), connection migration, key update (a key-updated packet is dropped and the connection times
out), `Alt-Svc` announcement on HTTP/1.1 and HTTP/2 responses, server push, trailers in responses. Design and
phases: [design/1.x-http3.md](./design/1.x-http3.md).
