#!/bin/bash
# ktls-8gp.sh <name> <server>: syscalls per request and a perf profile under the arena 8gbit load
name=$1; bin=$2
taskset -c 0,1 $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
z() { taskset -c 2,3 /tmp/zrk -t 2 -c 512 -d $1 -R 8000 -m POST -b @/tmp/body.bin -H "Content-Type: application/octet-stream" -k --format json --plain https://127.0.0.1:8081/echo; }
z 4s >/dev/null 2>&1
tids=$(ls /proc/$pid/task | paste -sd,)
sudo perf stat -e 'syscalls:sys_enter_sendto,syscalls:sys_enter_recvfrom,syscalls:sys_enter_epoll_pwait2,syscalls:sys_enter_epoll_wait,syscalls:sys_enter_epoll_ctl,syscalls:sys_enter_io_uring_enter,syscalls:sys_enter_sendmsg,syscalls:sys_enter_recvmsg,syscalls:sys_enter_writev,syscalls:sys_enter_futex,syscalls:sys_enter_madvise,syscalls:sys_enter_mmap,syscalls:sys_enter_munmap' -t $tids -o /tmp/stat.txt -- sleep 8 &
sp=$!
z 8s >/dev/null 2>&1
wait $sp
echo "===== $name 8gbit syscalls per request (8000/s x 8 s)"
awk '/syscalls:/ { gsub(",", "", $1); if ($1 > 0) printf "  %-40s %.2f/req\n", $2, $1 / 64000 }' /tmp/stat.txt
z 12s >/dev/null 2>&1 &
w=$!
sleep 2
sudo perf record -q -g -p $pid -o /tmp/p.data -- sleep 8 2>/dev/null
wait $w
kill $pid; wait $pid 2>/dev/null
echo "===== $name 8gbit self"
sudo perf report -i /tmp/p.data --no-children --sort dso,sym --stdio -g none 2>/dev/null | grep -E '^ +[0-9]' | head -35
echo "===== $name 8gbit user inclusive"
sudo perf report -i /tmp/p.data --children --sort sym --stdio -g none 2>/dev/null | grep -E '^ +[0-9]' | grep -E '\[\.\]' | head -40
