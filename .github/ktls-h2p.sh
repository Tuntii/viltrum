#!/bin/bash
# ktls-h2p.sh <name> <server>: perf profile under the arena static-h2 load
name=$1; bin=$2
taskset -c 0,1 $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
sed 's#https://localhost:8443#https://127.0.0.1:8443#' /ha/requests/static-h2-uris.txt > /tmp/uris.txt
taskset -c 2,3 h2load -i /tmp/uris.txt -H "Accept-Encoding: br;q=1, gzip;q=0.8" -c 64 -m 32 -t 2 -D 14 >/dev/null 2>&1 &
w=$!
sleep 3
sudo perf record -q -g -p $pid -o /tmp/h2.data -- sleep 8 2>/dev/null
wait $w
kill $pid; wait $pid 2>/dev/null
echo "===== $name static-h2 self"
sudo perf report -i /tmp/h2.data --no-children --sort dso,sym --stdio -g none 2>/dev/null | grep -E '^ +[0-9]' | head -40
echo "===== $name static-h2 inclusive"
sudo perf report -i /tmp/h2.data --children --sort sym --stdio -g none 2>/dev/null | grep -E '^ +[0-9]' | head -70
