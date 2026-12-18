# TLS on kTLS and the entry on libpq: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** TLS over TCP runs mbedtls' handshake with the records on kTLS (mbedtls records as the fallback), and the HttpArena entry's Postgres runs on libpq, so the entry meets the published rules without losing throughput.

**Architecture:** After `mbedtls_ssl_handshake` succeeds on a TLS 1.3 session, the connection installs `TCP_ULP "tls"` with keys expanded from mbedtls' exported traffic secrets and from then on is read and written like a cleartext socket (`recv`, `send`, `sendfile`); non-data records come through `recvmsg` control messages. hs13 over TCP and the userspace record layer (`tls13_linux.c.v`) are removed; QUIC keeps hs13's C code and `aesgcm.h`. The entry's `pg.v` moves to libpq, shape picked by Task 1's measurement.

**Tech Stack:** V 0.5.2 (`-prod`, gcc), C in `engine/*.h`, mbedtls 3.6.6 (V's `thirdparty/mbedtls`), Linux kTLS (`linux/tls.h`), libpq (entry container only).

**Spec:** `docs/design/2.x-arena-rules.md`

## Global Constraints

- viltrum stays zero-deps: no library outside what V ships. libpq is linked by `benches/httparena` only.
- Every TLS handshake over TCP is mbedtls'. No viltrum code seals or opens a TCP TLS record.
- kTLS for TLS 1.3 AES-128-GCM, AES-256-GCM, ChaCha20-Poly1305; TLS 1.2 and any kTLS failure stay on mbedtls records.
- Record sequence numbers handed to the kernel come from mbedtls' context, never assumed 0.
- QUIC is untouched: hs13 C code, `aesgcm.h`, `quic*.v` keep working and their tests pass.
- Linux builds and tests run on hostlab (`PATH=/root/v052/v:$PATH`, repo copy linked at `~/.vmodules/viltrum`); never bind 8080/8081 there; kill bench servers by PID; `V_C_ERROR_BUG_REPORT_DISABLED=1`.
- Commit as Tuntii's noreply identity; work on branch `feat/ktls`; no push to main.

## Review Focus

1. A client that sends its first request in the same segment as its Finished: the request must be answered (it is in the socket, not lost in the BIO). Test in Task 2.
2. A host without the `tls` module (or `TCP_ULP` refused): every TLS test must still pass on mbedtls records. Test in Task 3 via the `ktls_off` test switch.
3. The client closes with close_notify, or sends an alert: the connection ends cleanly, no busy loop on `EIO`. Test in Task 3.
4. A large static file over TLS 1.3 arrives whole and in order through `sendfile` on kTLS. Covered by `test_tls_file_is_streamed_in_order`, run in Task 3.
5. h2 over TLS (ALPN `h2`) and WebSocket over TLS work on a kTLS session. Covered by `test_alpn_h2`, `test_websocket_over_tls`, run in Task 3.

---

### Task 1: Measure Postgres options (spike, hostlab)

**Files:**
- Create (scratch, not committed): `/root/pgab/` on hostlab with three entry builds: `cur` (today's `benches/httparena/pg.v`), `pq` (libpq non-blocking, one query in flight per connection), `pqpipe` (the same with `PQenterPipelineMode`).

**Interfaces:**
- Produces: a table (rps, server CPU µs/request, RSS) for async-db and fortunes per build, and the pick, written into `docs/design/2.x-arena-rules.md` under "The entry".

- [ ] **Step 1:** Start `postgres:18` on `127.0.0.1:5434` with HttpArena's schema and data from `/root/ha-validate` (its DB init files); `DATABASE_URL=postgres://...@127.0.0.1:5434/...`, `DATABASE_MAX_CONN=256`.
- [ ] **Step 2:** Build `cur`, `pq`, `pqpipe` (`libpq-dev` installed for the build; remove exactly that package afterwards). `pq`/`pqpipe`: one poller thread per worker owning that worker's libpq connections (`PQsetnonblocking`, `PQsendQueryPrepared`, epoll on `PQsocket`), results handed back with `app.wake`, as the v2.1.0 entry did with threads.
- [ ] **Step 3:** Each build, server `taskset -c 0-3`, load `-c 4-7` (wrk, built in `/root/wrk-build` if missing), 256 connections, 15 s, async-db (`/async-db?min=10&max=50&limit=20`) and fortunes, 3 alternated runs each. Record mean rps and CPU from `/proc/<pid>/stat`.
- [ ] **Step 4:** Pick: `pq` if within 10% of `cur` (entry stays standard); else bring the numbers to the user to choose between `pq` (standard) and `pqpipe` (entry becomes tuned). Write the pick into the design doc and commit it.

```bash
git add docs/design/2.x-arena-rules.md docs/superpowers/plans/2026-12-18-arena-rules.md
git commit -m "docs(design): TLS on kTLS and the entry on libpq"
```

### Task 2: mbedtls handshake, then kTLS

**Files:**
- Modify: `engine/tls_linux.h` (C helpers), `engine/tls_linux.c.v` (`tls_start`, `handshake`, BIO), `engine/tls13_linux.c.v` (`go_fast` → `go_ktls`)
- Test: `engine/tls_linux_test.v`

**Interfaces:**
- Produces:
  - C: `int viltrum_ktls_install(int fd, mbedtls_ssl_context *ssl, const viltrum_tls_secrets *s)` → 0 on success, -1 when the ULP or either direction is refused (socket left usable for mbedtls).
  - C: `void viltrum_tls_seq(const mbedtls_ssl_context *ssl, uint64_t *rx, uint64_t *tx)`.
  - V: `TlsConn.ktls bool` (true once the kernel has the records).
  - V test switch: `__global ktls_off = false` in `engine/tls_linux.c.v`, read only by `go_ktls`; tests set it to force the fallback.

- [ ] **Step 1: Write the failing tests** in `engine/tls_linux_test.v`:
  - `test_ktls_session_is_kernel`: handshake with `tls_dial`, then on the server side assert the session reports `ktls == true` (expose via a `$if test` counter `ktls_sessions` incremented in `go_ktls`; assert it grew by 1) and the response to `GET /path` is 200.
  - `test_request_with_finished`: `openssl s_client -tls1_3` with the request piped immediately (`openssl_session` helper), assert the HTTP/1.1 200 body arrives.
- [ ] **Step 2: Run on hostlab, verify they fail:** `v -prod -cc gcc test engine/tls_linux_test.v` → `ktls_sessions` assertion fails.
- [ ] **Step 3: Implement.** `tls_start` sets `hs13_off` (no hs13 over TCP). The BIO's recv reads at most the length mbedtls asks for while `handshaking` is set. `go_ktls` (replaces `go_fast`): TLS 1.3 and suite in {0x1301, 0x1302, 0x1303}, secrets present (`have == 3`), `mbedtls_ssl_check_pending == 0`, `ktls_off` false → `viltrum_ktls_install`; on success `t.ktls = true`, `mbed_end()`, `hs_give()`. Key/IV from `viltrum_tls13_expand` (labels `key`, `iv`); `salt = iv[0..4]`, kernel `iv = iv[4..12]`, `rec_seq` big-endian from `viltrum_tls_seq`. ChaCha20: `tls12_crypto_info_chacha20_poly1305` with the 12-byte IV, no salt. Set `TLS_RX_EXPECT_NO_PAD` when defined (ignore its failure).
- [ ] **Step 4: Run on hostlab, verify they pass** plus `test_tls_request_and_alpn`.
- [ ] **Step 5: Commit** `feat(tls): mbedtls does every handshake, the kernel the TLS 1.3 records`.

### Task 3: A kTLS connection is a cleartext connection

**Files:**
- Modify: `engine/tls_linux.c.v` (`read`, `write`, `pending`, `close`), `engine/worker_linux.c.v:890-910` (read/write dispatch), `:984`, `:1016` (direct-write paths), `:1236` (`send_file`)
- Test: `engine/tls_linux_test.v`

**Interfaces:**
- Consumes: `TlsConn.ktls` (Task 2).
- Produces: `fn (c &Conn) plain_io() bool` in `engine/worker_linux.c.v`: true for cleartext and for kTLS sessions; every path that branched on `isnil(c.tls)` for I/O shape (direct write, `sendfile`, ring) uses it.

- [ ] **Step 1: Write the failing tests:**
  - `test_ktls_close_notify`: client sends close_notify (`mbedtls.SSLConn.shutdown`) after a request; assert the server closes the socket within 1 s (read returns 0) and the worker keeps serving a second connection.
  - `test_ktls_fallback`: set `ktls_off = true`, run `test_tls_request_and_alpn`'s body and `test_tls_echo_bodies`' 64 KiB case, assert 200 and equal bodies; reset `ktls_off`.
- [ ] **Step 2: Run, verify `test_ktls_close_notify` fails** (EIO loop or no close).
- [ ] **Step 3: Implement.** `read` on kTLS: `recv`; on `EIO` call `recvmsg` with a `CMSG_SPACE(1)` control buffer, read `TLS_GET_RECORD_TYPE`: 21 with description 0 (close_notify) → return 0; other alerts → -2; 22 (handshake: KeyUpdate) → Task 4's hook, for now -2. `write` on kTLS: `send`. `close` on kTLS: `sendmsg` of the 2-byte alert `{1, 0}` with `TLS_SET_RECORD_TYPE = 21`, ignore errors. `send_file`, the direct-write paths and the ring path use `plain_io()`.
- [ ] **Step 4: Run the whole TLS suite on hostlab:** `v -prod -cc gcc test engine/tls_linux_test.v engine/serve_linux_test.v` → all pass, including `test_tls_file_is_streamed_in_order`, `test_alpn_h2`, `test_websocket_over_tls`, `test_certificate_reload`, `test_tls_hot_path_allocates_nothing`.
- [ ] **Step 5: Commit** `feat(tls): kTLS sessions read, write and sendfile like cleartext`.

### Task 4: KeyUpdate and the record limit

**Files:**
- Modify: `engine/tls_linux.h`, `engine/tls_linux.c.v`
- Test: `engine/tls_linux_test.v`

**Interfaces:**
- Consumes: Task 3's control-record branch.
- Produces: `TlsConn.tx_records u64`.

- [ ] **Step 1: Write the failing test** `test_ktls_client_key_update`: `openssl s_client -tls1_3` sends a request, then `k` (KeyUpdate) and a second request; assert: if the kernel accepted the RX rekey both get 200, otherwise the connection is closed cleanly after the first (no hang past 2 s). Probe support at startup with `viltrum_ktls_can_rekey()` and assert the matching branch.
- [ ] **Step 2: Run, verify it fails.**
- [ ] **Step 3: Implement.** On a handshake record: parse KeyUpdate (type 24, length 1, `update_requested` 0/1); next client secret = HKDF-Expand-Label(secret, "traffic upd", "", hash len) via mbedtls HKDF (`viltrum_tls13_expand`), install with `setsockopt(SOL_TLS, TLS_RX, ...)` where supported; if `update_requested`, rekey TX the same way after sending our KeyUpdate record (`TLS_SET_RECORD_TYPE = 22`). Unsupported → close. Keep the traffic secrets in `TlsConn` (48 bytes each, wiped on close). `tx_records += max(1, n / 16384)` per `send`; at `1 << 24` rekey TX if supported, else close after the response.
- [ ] **Step 4: Run, verify it passes**, plus the Task 3 suite.
- [ ] **Step 5: Commit** `feat(tls): KeyUpdate on kTLS sessions`.

### Task 5: Remove the TCP userspace record layer and TCP hs13

**Files:**
- Delete: `engine/tls13_linux.c.v` record layer (`Tls13`, `GcmCache`, `read13`, `write13`, `seal`, `send`, `close13`, `tls_lend`/`tls_settle`/`tls_inbuf`) and `engine/tls13_linux_test.v`; `engine/aesgcm_linux.c.v`'s TCP-only users.
- Modify: `engine/tls_linux.c.v` (`hs13_step` TCP state machine, `TlsServer.flight`, `TlsConn.hs13`/`hs_out`), worker buffer pools sized for TLS records.
- Keep: `CertPair.own`, `CertPair.rsa`, `hs13_load` and `cert_msg` (QUIC signs with them, `quic_conn_linux.c.v:694,1208`), `engine/hs13.h`, `engine/hs13_linux.c.v` functions QUIC calls, `engine/aesgcm.h`, `engine/x25519.h`.

- [ ] **Step 1:** Delete; `grep -rn 'read13\|write13\|GcmCache\|hs13_step\|tls_lend' engine http1` → nothing.
- [ ] **Step 2: Run on hostlab:** `bash scripts/check.sh` (or the repo's full `v test engine http1`), plus `engine/quic_linux_test.v` and `engine/hs13_linux_test.v` → all pass; `v -prod` build of `examples/http3` succeeds.
- [ ] **Step 3: Commit** `refactor(tls): drop the TCP record layer and hs13 over TCP`.

### Task 6: A/B against v2.11.1 on hostlab

**Files:** scratch only (`/root/ktlsab`).

- [ ] **Step 1:** Build the bench server from `v2.11.1` and from `feat/ktls` (git archive + VMODULES). Alternate 3 runs each, server `taskset -c 0-3`: json-tls (h2load or wrk over TLS, 256 conns), static-tls (`/static/*` mix), baseline-h2 and static-h2 (`h2load --alpn-list=h2`), unary-grpc-tls. Record rps, CPU µs/request, RSS at 4096 TLS connections.
- [ ] **Step 2:** If any cell is >5% worse in CPU/request, profile (`perf` on hostlab, remove after) and fix before Task 7; report the table to the user either way.

### Task 7: Docs

**Files:** `docs/tls.md` (How it works: two layers, kTLS, fallback; Cost: no lent record buffers on kTLS), `README.md` TLS line, `docs/design/2.x-arena-rules.md` status → implemented, `CHANGELOG` if the repo keeps one by hand.

- [ ] **Step 1:** Edit; `grep -rn "viltrum's own AES-GCM\|own TLS 1.3 handshake" docs README.md` → only QUIC mentions remain.
- [ ] **Step 2: Commit** `docs(tls): kTLS`.

### Task 8: The entry on libpq

**Files:**
- Modify: `benches/httparena/pg.v`, `benches/httparena/Dockerfile` (`libpq-dev` build stage, `libpq5` runtime), `benches/httparena/README.md` (Database section, TLS paragraph), `benches/httparena/meta.json` (description: mbedtls handshake + kTLS, libpq; `mode` per Task 1's pick).

**Interfaces:**
- Consumes: Task 1's pick and its adapter from `/root/pgab`.

- [ ] **Step 1:** Port the picked adapter into `pg.v`; pool from `DATABASE_MAX_CONN` (minus 4) shared among workers; every request queries; rows through `c.json` / `c.render`; DB down → `{"items":[],"count":0}` / 503 as today.
- [ ] **Step 2:** HttpArena validation on hostlab (`/root/ha-validate`, `frameworks/viltrumdev` with `COPY viltrum-src`, `scripts/validate-alt.sh viltrumdev`) → all profiles pass, `tls_check` pass. Remove `viltrumdev` dir, image and `site/data/tls/viltrumdev.json` after.
- [ ] **Step 3:** Run the HttpArena MCP `entry_rules` on the new meta.json and check every finding against the code.
- [ ] **Step 4: Commit** `feat(httparena): Postgres on libpq, TLS on mbedtls + kTLS`.

### Task 9: Branch review, release, entry PR (needs the user's go for each outward step)

- [ ] **Step 1:** Whole-branch review (fresh reviewer), fix findings.
- [ ] **Step 2:** Ask the user: open the viltrum PR; after merge, release; then the HttpArena fork branch with `VILTRUM_REF` = the tag and the entry files, and the QUIC issue (draft in the session scratchpad).
