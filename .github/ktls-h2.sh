#!/bin/bash
# ktls-h2.sh <name> <server> [env]: arena static-h2 (h2load -m 32, br/gzip, 20 files) with 64 connections;
# server CPU per request, syscalls per request
name=$1; bin=$2; shift 2
env "$@" taskset -c 0,1 $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
sed 's#https://localhost:8443#https://127.0.0.1:8443#' /ha/requests/static-h2-uris.txt > /tmp/uris.txt
h() { taskset -c 2,3 h2load -i /tmp/uris.txt -H "Accept-Encoding: br;q=1, gzip;q=0.8" -c 64 -m 32 -t 2 -D $1 2>&1; }
h 3 >/dev/null
cpu() { cat /proc/$pid/task/*/schedstat | awk '{s += $1} END {print s}'; }
sudo perf stat -e 'syscalls:sys_enter_sendto,syscalls:sys_enter_sendmsg,syscalls:sys_enter_writev,syscalls:sys_enter_write,syscalls:sys_enter_sendfile64,syscalls:sys_enter_recvfrom,syscalls:sys_enter_read,syscalls:sys_enter_epoll_pwait2,syscalls:sys_enter_pread64,net:net_dev_xmit,net:netif_receive_skb,skb:consume_skb,skb:kfree_skb,tcp:tcp_retransmit_skb,kmem:mm_page_alloc' -p $pid -o /tmp/stat.txt -- sleep 10 &
sp=$!
c0=$(cpu)
out=$(h 10)
c1=$(cpu)
wait $sp
kill $pid; wait $pid 2>/dev/null
reqs=$(echo "$out" | awk '/^requests:/ {print $4}')
echo "===== $name static-h2: $(echo "$out" | grep -E '^finished in|^traffic:' | tr '\n' ' ')"
echo "  server us/req $(( (c1 - c0) / 1000 / reqs )).$(( (c1 - c0) / 100 / reqs % 10 ))  requests $reqs"
awk -v n=$reqs '/syscalls:|net:|skb:|tcp:|kmem:/ { gsub(",", "", $1); if ($1 > 0) printf "  %-40s %.3f/req\n", $2, $1 / n }' /tmp/stat.txt
