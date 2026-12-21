#!/bin/bash
# ktls-low.sh <name> <server> <rate> <url>: perf profile of the server under a low paced load
name=$1; bin=$2; rate=$3; url=$4
taskset -c 0,1 $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
z() { taskset -c 2,3 /tmp/zrk -t 2 -c 512 -d $1 -R $rate -m POST -b @/tmp/body.bin -H "Content-Type: application/octet-stream" -k --format json --plain $url; }
z 4s >/dev/null 2>&1
hz=$(getconf CLK_TCK)
z 14s >/dev/null 2>&1 &
w=$!
sleep 2
read u0 s0 < <(awk '{print $14, $15}' /proc/$pid/stat)
sudo perf stat -e 'raw_syscalls:sys_enter,sched:sched_switch,sched:sched_wakeup,context-switches' -p $pid -o /tmp/stat.txt -- sleep 5
read u1 s1 < <(awk '{print $14, $15}' /proc/$pid/stat)
echo "===== $name $url rate $rate: cpu $(( ((u1-u0)+(s1-s0)) * 100 / hz / 5 ))% of one CPU; per second:"
awk '/raw_syscalls|sched:|context/ { gsub(",", "", $1); printf "  %-30s %.0f/s\n", $2, $1 / 5 }' /tmp/stat.txt
sudo perf record -q -g -p $pid -o /tmp/p.data -- sleep 5 2>/dev/null
wait $w
kill $pid; wait $pid 2>/dev/null
sudo perf report -i /tmp/p.data --no-children --sort dso,sym --stdio -g none 2>/dev/null | grep -E '^ +[0-9]' | head -25
echo "----- $name callers"
sudo perf report -i /tmp/p.data --children --sort sym --stdio -g none 2>/dev/null | grep -E '^ +[0-9]' | head -45
