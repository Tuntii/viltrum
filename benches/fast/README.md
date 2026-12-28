# fast: viltrum speed per commit

Every first-parent commit on `main` since `v1.0.0` is measured on hostlab and shown at
**https://v.tuntii.com/fast/**. Inspired by [fast.vlang.io](https://fast.vlang.io/).
Release commits (`chore(release): …`) only bump the version, so they are not measured; their version is shown
as a badge on the commit before them.

## What is measured

Four scenarios, with the same handlers as viltrum's HttpArena entry (`server.v`):

| Scenario | Request |
|----------|---------|
| baseline | `GET /baseline11?a=1&b=2` |
| json | `GET /json/50?m=1`, `Accept-Encoding: gzip` (jsonenc + the gzip middleware) |
| pipelined | `GET /pipeline`, 16 requests per write |
| json-plain | `GET /json/50?m=1`, no compression: jsonenc alone (added in SETUP 2, after #110 cost it +25% unseen) |

- **Instructions per request (the headline number).** The server runs under callgrind with one worker
  (`VILTRUM_WORKERS=1`) pinned to one CPU. The load client warms up, then the counters are zeroed, a fixed number
  of requests goes over one keep-alive connection (baseline and pipelined 20 000, json and json-plain 2 000), and the total Ir
  is divided by that count. One connection keeps epoll batching, which depends on timing, out of the number.
  Two runs of the same commit give the same values to the instruction.
- **rps ≈.** Four workers on CPUs 0-3, the client on CPUs 4-7 with 64 connections, the median of three 3 s
  runs. hostlab is a shared VM, so this swings about ±10% between runs. Read it as a rough size.

`server.v` uses only API that viltrum has had since `v1.0.0`, so one source builds at every measured commit.
The server is built with `-prod` and V 0.5.2, or V 0.5.3 for the commits after v2.19.0, which 0.5.2 does not
build (`measure.sh` falls back to it and fetches it into `work/`). Most older commits do not build on 0.5.3, so one
compiler cannot cover them all: the step at the first commit after v2.19.0 is the compiler's as well. A commit that
neither builds shows as `build failed`.

## The PR gate

[`perf.yml`](../../.github/workflows/perf.yml) runs on every pull request: `measure.sh` with `FAST_IR_ONLY=1`
(no rps) for the PR's base and head on the same runner, then [`gate.py`](gate.py) compares them. Any scenario
more than 1% above base fails the check; the table is in the job summary. A cost taken on purpose (a feature
that has to pay something) gets the `perf-ok` label and a line in the PR saying why. The runner's numbers are
not hostlab's (another CPU and libc), so only the base/head difference means anything there.

## The SETUP rule

Ir/request depends on more than viltrum: on `server.v`, `load.c`, the request counts and flags in
`measure.sh`, the V version, the dataset and the machine. **Any PR that changes one of these bumps `SETUP`.**
A new `SETUP` makes hostlab measure every commit again, in the background. Until that re-run covers all of
them, the page keeps showing the previous setup, so the chart never mixes two setups.

## Files

| File | Role |
|------|------|
| `server.v` | the bench server (`FAST_ADDR`, `FAST_DATA`) |
| `load.c` | keep-alive load client, our own (`load HOST PORT PATH [-c] [-p] [-n \| -d] [-H]`) |
| `measure.sh` | one commit → one JSON line (`ok`, `build_failed` or `run_failed`) |
| `results.py` | which commits to measure, the result store, what gets published; `test_results.py` |
| `run.sh` | the timer's entry point: fetch, measure what is missing, publish after each commit |
| `page/` | `index.html` + `fast.js` (`node --test page/fast_test.mjs`); `sample.json` is a fixture |
| `smoke.sh` | builds both binaries against a viltrum and checks every scenario answers |
| `deploy/` | systemd units and the nginx locations used on hostlab |

## hostlab

- `/opt/viltrum-fast/`: `repo/` (a clone; `run.sh` checks out `origin/main` and runs from it), `data/dataset.json`
  (HttpArena's file at commit `25f5f411dab3451380d1f93069e8ceac67d6d97b`, not committed here), `store.json`
  (every result of every setup), `www/` (what nginx serves), `work/` (scratch builds), `run.lock`.
- `viltrum-fast.timer` starts `viltrum-fast.service` every 5 minutes; a run that finds the lock held exits.
  The service runs as the system user `viltrum-fast` with only `/opt/viltrum-fast` writable (it builds and
  runs whatever reaches main), `MemoryMax=6G`, and `nice`/`ionice` behind hostlab's live services. V is a
  private copy of 0.5.2 at `/opt/viltrum-fast/v`, and 0.5.3 in `work/v053`. The bench server listens on 127.0.0.1:28090 only (`smoke.sh`
  uses 28091: viltrum binds with `SO_REUSEPORT`, so a second server on the same port would take connections).
- Each measurement has 20 minutes. A `run_failed` (a busy host, a hung server) is retried up to three times;
  a taken port records nothing and waits for the next run.
- nginx: two `location` blocks in `sites-available/v.tuntii.com.conf` (`deploy/nginx-fast.conf`).
- Packages installed for this: `valgrind`, which also pulled in `gdb`, `libc6-dbg`, `libc6-i386`,
  `libbabeltrace1`, `libboost-regex1.74.0`, `libdebuginfod-common`, `libdebuginfod1`, `libipt2`,
  `libsource-highlight-common` and `libsource-highlight4v5`.

Useful commands:

```sh
systemctl start viltrum-fast.service       # run now (oneshot; a backfill takes hours)
journalctl -u viltrum-fast -f              # follow a run
python3 /opt/viltrum-fast/repo/benches/fast/results.py pending --repo /opt/viltrum-fast/repo \
  --results /opt/viltrum-fast/store.json --setup "$(cat /opt/viltrum-fast/repo/benches/fast/SETUP)"
```
