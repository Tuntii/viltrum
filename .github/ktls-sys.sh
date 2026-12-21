#!/bin/bash
# ktls-sys.sh <name> <server> <rate>: arena 8gbit at <rate>; CPU us/req and syscalls per request
name=$1; bin=$2; rate=$3
taskset -c 0,1 $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
hz=$(getconf CLK_TCK)
z() { taskset -c 2,3 /tmp/zrk -t 2 -c 512 -d $1 -R $rate -m POST -b @/tmp/body.bin -H "Content-Type: application/octet-stream" -k --format json --plain https://127.0.0.1:8081/echo; }
z 4s >/dev/null 2>&1
tids=$(ls /proc/$pid/task | paste -sd,)
read u0 s0 < <(awk '{print $14, $15}' /proc/$pid/stat)
sudo perf stat -e 'syscalls:sys_enter_sendto,syscalls:sys_enter_recvfrom,syscalls:sys_enter_epoll_pwait2,syscalls:sys_enter_epoll_wait,syscalls:sys_enter_epoll_pwait,syscalls:sys_enter_io_uring_enter,syscalls:sys_enter_futex,syscalls:sys_enter_sched_yield,syscalls:sys_enter_nanosleep,syscalls:sys_enter_clock_nanosleep' -t $tids -o /tmp/stat.txt -- sleep 10 &
sp=$!
out=$(z 10s 2>/dev/null)
wait $sp
read u1 s1 < <(awk '{print $14, $15}' /proc/$pid/stat)
kill $pid; wait $pid 2>/dev/null
n=$(echo "$out" | python3 -c "import json,sys; t=sys.stdin.read(); d=json.loads(t[t.index('{'):]); print(int((d.get('achieved_rate') or 1)*10))")
echo "===== $name rate $rate: $n requests, us/req $(( ((u1-u0)+(s1-s0)) * 1000000 / hz / n )) (threads $(echo $tids | tr ',' '\n' | wc -l))"
awk -v n=$n '/syscalls:/ { gsub(",", "", $1); if ($1 > 0) printf "  %-40s %.2f/req\n", $2, $1 / n }' /tmp/stat.txt
