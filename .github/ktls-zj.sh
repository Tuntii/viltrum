#!/bin/bash
# ktls-zj.sh <name> <server> <rate> [env]: the whole zrk JSON summary (bar the histogram) for an arena-like 8gbit run
name=$1; bin=$2; rate=$3; shift 3
env "$@" taskset -c 0,1 $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
cpu() { cat /proc/$pid/task/*/schedstat | awk '{s += $1} END {print s}'; }
c0=$(cpu)
taskset -c 2,3 /tmp/zrk -t 2 -c 512 -d 5s -R $rate -m POST -b @/tmp/body.bin -H "Content-Type: application/octet-stream" -k --format json --plain https://127.0.0.1:8081/echo >/tmp/z.json 2>/tmp/z.err
c1=$(cpu)
kill $pid; wait $pid 2>/dev/null
echo "===== $name rate $rate whole-run server cpu $(( (c1 - c0) / 1000000 )) ms"
python3 -c "
import json; t=open('/tmp/z.json').read(); d=json.loads(t[t.index('{'):])
def strip(x):
  if isinstance(x, dict): return {k: strip(v) for k, v in x.items() if not isinstance(v, list) or len(v) < 8}
  return x
print(json.dumps(strip(d))[:1500])"
tail -3 /tmp/z.err
