# TLS (`https://`)

Viltrum serves HTTPS from the same epoll workers that serve cleartext, and both can run in one process. A
reverse proxy in front stays a first-class deploy (see [deploy.md](./deploy.md)); in-process TLS is for when
you would rather not run one.

## Quick start

```bash
bash scripts/dev-cert.sh          # writes certs/dev.crt + certs/dev.key (self-signed, dev only)
v run examples/https
curl -k https://127.0.0.1:8443/
```

```v
mut app := viltrum.new()
app.get('/', fn (mut c viltrum.Ctx) {
	c.text(200, 'ok\n')
})
app.listen_tls('127.0.0.1:8443', viltrum.TlsOptions{
	cert_file: 'certs/dev.crt'
	key_file:  'certs/dev.key'
})!
```

Cleartext and TLS together, on the same workers:

```v
app.serve([
	viltrum.Listener{
		addr: '0.0.0.0:8080'
	},
	viltrum.Listener{
		addr: '0.0.0.0:8443'
		tls:  viltrum.TlsOptions{
			cert_file: '/etc/viltrum/server.crt'
			key_file:  '/etc/viltrum/server.key'
		}
	},
])!
```

## API

| Symbol | Role |
|--------|------|
| `TlsOptions{ cert_file, key_file }` | PEM certificate chain (leaf first) and unencrypted private key |
| `TlsOptions{ own_stack: true }` | viltrum's own TLS 1.3 handshake and records for the sessions they serve (below) |
| `app.listen_tls(addr, tls)` | serve HTTPS on one address until SIGINT/SIGTERM or `Options.stop` |
| `Listener{ addr, tls }` | one address; `tls` unset means cleartext |
| `app.serve(listeners)` | several listeners, cleartext and TLS, on the same workers |

The certificate and key are loaded and checked against each other before any socket opens, so a wrong path or a
key that does not belong to the certificate fails at startup.

## Certificate reload

Replace the files and new connections get the new certificate within about a second. No signal, nothing to
enable.

- Every worker checks both files once a second (inode, size and mtime). The certificate is picked per
  handshake, so live connections keep the session they have.
- A pair that does not load is skipped, and the last good one keeps serving. That covers a cert and key renamed
  into place one after the other: the moment between the two renames sees a mismatched pair and ignores it.
  The failure is logged once, and the pair is retried when a file changes again.
- Files are opened by path each time, so renaming a new file onto the path (what certbot and most tools do) is
  picked up.

## Policy

| | |
|-|-|
| Versions | TLS 1.3 preferred, TLS 1.2 minimum (mbedtls 3 has no SSLv3, TLS 1.0 or 1.1) |
| Suites | AEAD only: AES-128-GCM, AES-256-GCM, ChaCha20-Poly1305, with ECDHE in TLS 1.2 |
| Groups | x25519, secp256r1, secp384r1 |
| ALPN | `http/1.1`; `h2` first on a listener with `http2` set ([http2.md](./http2.md)); `h3` alone over QUIC with `http3` set ([http3.md](./http3.md)) |
| SNI | not required; the listener's certificate is served either way |
| Session resumption | off: no tickets, every connection does a full handshake |
| Key update | the server rekeys after 2^24 records under one key (RFC 8446 5.5), and when the client asks; a client that asks more than 1024 times on one connection is cut off |
| Close | `close_notify` before the socket closes |

The handshake runs under `Options.read_timeout`, the same clock as a partly received request.

## How it works

TLS runs non-blocking inside the epoll loop: each worker has its own random generator and certificate, and
each pooled connection keeps its TLS session state and reuses it for the next connection. The request path
still allocates nothing; a test in CI holds it to that over TLS too.

Two layers:

- **Every handshake** runs on mbedtls 3.6, the copy that ships with V (`thirdparty/mbedtls`, behind
  `net.mbedtls`). Nothing to install.
- **Records** of a TLS 1.3 session (AES-128-GCM, AES-256-GCM or ChaCha20-Poly1305) go to the kernel once the
  handshake is done (kTLS: Linux 5.2 or later with the `tls` module, 5.11 for ChaCha20): the key and IV come from the traffic
  secrets mbedtls exports, and from then on the socket reads and writes plaintext. Responses go out in one
  `send` as on cleartext, and static files with `sendfile`, sealed by the kernel. TLS 1.2 sessions, and every
  session the kernel does not take (no module, an older kernel, a suite it lacks), keep their records on
  mbedtls. `VILTRUM_NO_KTLS=1` (any value but empty or `0`) keeps them there everywhere. In a container
  the kernel loads the module only for a process with `CAP_NET_ADMIN`, so load it on the host (`modprobe tls`, or a line in
  `/etc/modules-load.d/`); a server that finds no module says so once at its first TLS session.

From Linux 6.14 the kernel takes new keys on an open TLS 1.3 session: a kTLS session follows the client's
KeyUpdate (and answers with its own when asked), and sends its own every 2^24 records, the AES-GCM limit of
RFC 8446 5.5. On older kernels, and on mbedtls, which has no KeyUpdate, the session ends at either instead, and
the client reconnects. Browsers and HTTP clients do not send KeyUpdate on their own.

HTTP/3's QUIC handshake is viltrum's own TLS 1.3 code (`hs13`, RSA certificates), because mbedtls has no QUIC
interface: see [http3.md](./http3.md).

With `own_stack` set (Linux), that code serves TCP too: `hs13` does a TLS 1.3 handshake with X25519 and an
RSA-PSS signature, and viltrum's own AES-GCM record layer (AES-NI and PCLMUL) carries its records, and those of
any TLS 1.3 AES-GCM session mbedtls finished. Whatever they do not serve (ChaCha20, TLS 1.2, other groups or
keys, a CPU without AES-NI) goes to mbedtls and kTLS as above. A handshake costs about a third of mbedtls' CPU.
Off by default: mbedtls and the kernel are the established stacks.

A handshake's expensive step runs one per turn of a worker's loop, with the requests that are ready served in
between, so a burst of new connections does not hold up the open ones.

Design notes and trade-offs: [design/1.x-tls.md](./design/1.x-tls.md).

## Cost

A kTLS connection holds no TLS buffers in viltrum: the kernel keeps its records. A session on mbedtls holds
mbedtls' context and its record buffers (about 33 KB) for as long as it is open. A handshake borrows a read-ahead
buffer from its worker until it is done.

## Not supported

- ACME / Let's Encrypt inside viltrum (use certbot or the proxy's ACME and point `TlsOptions` at the files)
- Client certificates (mTLS)
- Encrypted private keys
