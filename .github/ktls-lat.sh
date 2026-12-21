#!/bin/bash
# ktls-lat.sh <name> <server> <conns> <rate>: latency at a light load, and a syscall trace of one second
name=$1; bin=$2; conns=$3; rate=$4
taskset -c 0,1 $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
z() { taskset -c 2,3 /tmp/zrk -t 1 -c $conns -d $1 -R $rate -m POST -b @/tmp/body.bin -H "Content-Type: application/octet-stream" -k --format json --plain https://127.0.0.1:8081/echo; }
z 8s >/tmp/z.json 2>/dev/null &
w=$!
sleep 4
sudo timeout 1 strace -f -tt -T -p $pid -e trace=recvfrom,sendto,epoll_pwait2,epoll_wait,epoll_ctl,io_uring_enter,writev,sendmsg,recvmsg -o /tmp/st.txt 2>/dev/null
wait $w
kill $pid; wait $pid 2>/dev/null
python3 -c "
import json; t=open('/tmp/z.json').read(); d=json.loads(t[t.index('{'):]); l=d.get('latency_us') or {}
print('===== $name c=$conns R=$rate lat', {k: l.get(k) for k in ('p50','mean','p90','p99','max')})"
grep -v "resumed>\|unfinished" /tmp/st.txt | head -40 | cut -c1-170
