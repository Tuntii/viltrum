#!/bin/bash
# ktls-8g.sh <name> <server> <rate> [env...]: arena 8gbit (zrk, 10 KB POST /echo over TLS, 512
# connections, paced) at a rate scaled to two server CPUs; server CPU microseconds per request.
name=$1; bin=$2; rate=$3; shift 3
env "$@" taskset -c 0,1 $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
hz=$(getconf CLK_TCK)
z() { taskset -c 2,3 /tmp/zrk -t 2 -c 512 -d $1 -R $rate -m POST -b @/tmp/body.bin -H "Content-Type: application/octet-stream" -k --format json --plain https://127.0.0.1:8081/echo; }
z 4s >/dev/null 2>&1
for i in 1 2; do
	read u0 s0 < <(awk '{print $14, $15}' /proc/$pid/stat)
	out=$(z 10s 2>/dev/null)
	read u1 s1 < <(awk '{print $14, $15}' /proc/$pid/stat)
	echo "$out" | python3 -c "
import json,sys
t=sys.stdin.read(); d=json.loads(t[t.index('{'):])
lat=d.get('latency_us') or d.get('latency') or {}
r=d.get('achieved_rate') or 0; n=r*10
print('%-6s rate %6.0f ratio %.4f  us/req %7.2f (user %6.2f sys %6.2f)  lat %s' % ('$name', r, d.get('rate_ratio') or 0, ($((u1-u0))+$((s1-s0)))*1e6/$hz/n, $((u1-u0))*1e6/$hz/n, $((s1-s0))*1e6/$hz/n, {k: lat.get(k) for k in ('mean','p99','p999') if k in lat}))
" 2>&1 || echo "$out" | tail -5
done
kill $pid; wait $pid 2>/dev/null
grep -v listening /tmp/srv.log | head -3
