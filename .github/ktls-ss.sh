#!/bin/bash
# ktls-ss.sh <name> <server> <rate> [url]: steady-state server CPU per request (schedstat ns, handshakes
# excluded: measured from 3 s into a 16 s run, for 10 s)
name=$1; bin=$2; rate=$3; url=${4:-https://127.0.0.1:8081/echo}
taskset -c 0,1 $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
cpu() { cat /proc/$pid/task/*/schedstat | awk '{s += $1} END {print s}'; }
taskset -c 2,3 /tmp/zrk -t 2 -c 512 -d 16s -R $rate -m POST -b @/tmp/body.bin -H "Content-Type: application/octet-stream" -k --format json --plain $url >/tmp/z.json 2>/dev/null &
w=$!
sleep 3
c0=$(cpu)
sudo perf stat -e 'raw_syscalls:sys_enter,context-switches' -p $pid -o /tmp/stat.txt -- sleep 10
c1=$(cpu)
wait $w
kill $pid; wait $pid 2>/dev/null
python3 - $c0 $c1 $rate "$name" "$url" <<'PY'
import json, sys, re
c0, c1, rate = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
t = open('/tmp/z.json').read()
d = json.loads(t[t.index('{'):])
st = open('/tmp/stat.txt').read()
sc = int(re.search(r'([\d,]+)\s+raw_syscalls', st).group(1).replace(',', ''))
cs = int(re.search(r'([\d,]+)\s+context-switches', st).group(1).replace(',', ''))
n = (d.get('achieved_rate') or rate) * 10
lat = d.get('latency_us') or {}
print('%-5s %-32s rate %5d: %6.1f us/req  syscalls %.2f/req  ctxsw %.2f/req  lat mean %s p99 %s' % (sys.argv[4], sys.argv[5], rate, (c1 - c0) / 1000 / n, sc / n, cs / n, lat.get('mean'), lat.get('p99')))
PY
