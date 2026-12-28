# viltrum-engine

[viltrum](https://github.com/Tuntii/viltrum) is an HTTP framework for V with its own engine. Docs:
https://github.com/Tuntii/viltrum/tree/main/docs

The `viltrum` entry runs the framework under the framework rules: mbedtls does every TLS handshake, the
kernel (kTLS) the records, and Postgres goes through libpq. This entry runs the same server on viltrum's
own stacks, which the framework rules do not allow and the engine rules do, so it is typed `engine`:

- **TLS:** `TlsOptions.own_stack` (the listeners are the framework entry's with that one field set). viltrum's own
  TLS 1.3 handshake (X25519, RSA-PSS signatures) and AES-GCM record layer serve the sessions they can;
  the others (ChaCha20, TLS 1.2, a ClientHello it does not handle) go to mbedtls 3.6, whose TLS 1.3 records
  then go to the kernel. Certificates are picked per handshake and re-read when the files change
  (`tls_check`, port 9000).
- **Postgres:** `pg.v` uses viltrum's own client (`app.postgres`, `app.prepare`, `c.db_query`; wire protocol
  v3, SCRAM-SHA-256). Each worker keeps its share of `DATABASE_MAX_CONN` and pipelines the prepared queries
  on them; the request waits deferred and its result resumes it on the worker that sent it. No libpq in the
  image.
- **json:** `turn.v` rewrites the body of `POST /json` in one pass, with no document in between. A string's
  characters go to the answer as they are scanned, escapes decoded and written again where JSON asks for
  them; a number is read into its value and written from it; an array's items are moved into their new order
  when it ends. Fractions it does not cover (exponents, more than 18 digits a side) go through viltrum's own
  document. The framework entry uses `c.body_json()`.

Everything else, the handlers and the profiles they answer, is the framework entry's: see its README for
the endpoint table, HTTP/2, HTTP/3, gRPC, WebSocket and held connections.

The host needs the `tls` kernel module (`modprobe tls`) for sessions mbedtls hands to kTLS; without it
they stay on mbedtls.
