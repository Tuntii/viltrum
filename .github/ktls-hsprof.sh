#!/bin/bash
# ktls-hsprof.sh <name> <server>: perf profile of the server while zrk opens connections (handshakes only)
name=$1; bin=$2
taskset -c 0,1 $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
sudo perf record -q -g -p $pid -o /tmp/hs.data -- sleep 9 2>/dev/null &
p=$!
sleep 0.5
for i in 1 2 3 4; do
	taskset -c 2,3 /tmp/zrk -t 2 -c 512 -d 1s -R 10 -m POST -b @/tmp/body.bin -H "Content-Type: application/octet-stream" -k --format json --plain https://127.0.0.1:8081/echo >/dev/null 2>&1
done
wait $p
kill $pid; wait $pid 2>/dev/null
echo "===== $name handshake self"
sudo perf report -i /tmp/hs.data --no-children --sort dso,sym --stdio -g none 2>/dev/null | grep -E '^ +[0-9]' | head -30
echo "===== $name handshake inclusive"
sudo perf report -i /tmp/hs.data --children --sort sym --stdio -g none 2>/dev/null | grep -E '^ +[0-9]' | grep -E 'mbedtls|psa|viltrum|ecp|mpi|rsa|sha|x509|hs13|x25519' | head -45
