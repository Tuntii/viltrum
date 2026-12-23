#!/usr/bin/env bash
# Temporary (tmp/measure-tls-db): perf-based TLS cost + libpq single-row. No kill-under-trace.
set -uo pipefail
export V_C_ERROR_BUG_REPORT_DISABLED=1
V="${V:-v}"; MARCH="-cflags -march=native"; W="$(nproc)"
sudo sysctl -w kernel.perf_event_paranoid=-1 >/dev/null 2>&1 || true
sudo modprobe tls 2>/dev/null || true
echo "perf: $(which perf || echo MISSING); kTLS: $([ -d /sys/module/tls ] && echo on || echo off)"

echo "############ build"
$V -prod $MARCH -cc gcc -o /tmp/tlssrv measure/tlssrv.v 2>&1 | grep -i error | head || true
$V -prod $MARCH -enable-globals -cc gcc -o /tmp/pgmt  measure/pgmt.v  2>&1 | grep -i error | head || true
$V -prod $MARCH -enable-globals -cc gcc -o /tmp/pgmts measure/pgmts.v 2>&1 | grep -i error | head || true
for b in tlssrv pgmt pgmts; do test -x /tmp/$b && echo "built $b" || echo "$b FAILED"; done
mkdir -p /tmp/static; head -c 32768 /dev/urandom | base64 | head -c 32768 > /tmp/static/f

perf_tls() { # $1 label $2 h2load-extra $3 streams
  /tmp/tlssrv /tmp/static engine/testdata/tls/a.crt engine/testdata/tls/a.key >/tmp/s.log 2>&1 & local srv=$!
  sleep 2
  ( for i in $(seq 1 100); do timeout 20 h2load $2 -n 200000 -c 64 -m $3 https://127.0.0.1:8443/static/f >/tmp/hl_$1.txt 2>&1; done ) & local gen=$!
  sleep 2
  sudo perf stat -p $srv -e syscalls:sys_enter_sendto,syscalls:sys_enter_sendmsg,syscalls:sys_enter_write -- sleep 10 2>/tmp/stat_$1.txt || echo "  perf stat failed"
  sudo perf record -q -g -o /tmp/perf_$1.data -p $srv -- sleep 6 2>/dev/null || echo "  perf record failed"
  kill $gen 2>/dev/null; pkill -f h2load 2>/dev/null || true
  echo "  [$1] last h2load: $(grep -E 'finished in|req/s' /tmp/hl_$1.txt | head -1)"
  echo "  [$1] requests line: $(grep -E 'requests:' /tmp/hl_$1.txt | head -1)"
  echo "  [$1] syscalls/10s:"; grep -E 'sys_enter_(sendto|sendmsg|write)' /tmp/stat_$1.txt | sed 's/^/      /'
  echo "  [$1] top functions:"; sudo perf report -i /tmp/perf_$1.data --stdio 2>/dev/null | grep -E '^[ ]+[0-9]+\.[0-9]+%' | head -12 | sed 's/^/      /'
  kill -9 $srv 2>/dev/null; wait 2>/dev/null || true
}
echo "############ static-h2 (m=32)"; perf_tls static-h2 "" 32
echo "############ static-tls (h1)"; perf_tls static-tls "--h1" 1
echo "############ DB single-row vs plain (depth 16, 3 rounds): req/s + peak RSS"
for r in 1 2 3; do /tmp/pgmt "$W" 64 16 5 || echo "pgmt fail"; /tmp/pgmts "$W" 64 16 5 || echo "pgmts fail"; done
echo "############ DONE"
