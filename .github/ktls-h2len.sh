#!/bin/bash
# ktls-h2len.sh <name> <server>: size histogram of loopback packets under static-h2
name=$1; bin=$2
taskset -c 0,1 $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
sed 's#https://localhost:8443#https://127.0.0.1:8443#' /ha/requests/static-h2-uris.txt > /tmp/uris.txt
taskset -c 2,3 h2load -i /tmp/uris.txt -H "Accept-Encoding: br;q=1, gzip;q=0.8" -c 64 -m 32 -t 2 -D 8 >/dev/null 2>&1 &
w=$!
sleep 3
sudo perf record -q -e net:net_dev_xmit -a -o /tmp/len.data -- sleep 2 2>/dev/null
wait $w
kill $pid; wait $pid 2>/dev/null
echo "===== $name packet sizes (lo mtu $(cat /sys/class/net/lo/mtu))"
sudo perf script -i /tmp/len.data 2>/dev/null | grep -o 'len=[0-9]*' | cut -d= -f2 | awk '
{ n++; s += $1; b = $1 < 100 ? "<100" : $1 < 2000 ? "<2K" : $1 < 8000 ? "<8K" : $1 < 17000 ? "<17K" : $1 < 33000 ? "<33K" : ">=33K"; c[b]++; by[b] += $1 }
END { printf "  packets %d  mean %d B\n", n, s / n; for (k in c) printf "  %-6s %6.1f%% of packets  %5.1f%% of bytes\n", k, 100 * c[k] / n, 100 * by[k] / s }' | sort
