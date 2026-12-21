#!/bin/bash
# ktls-hs.sh <name> <server> <conns>: server CPU per TLS handshake (zrk opens <conns>, nearly no requests)
name=$1; bin=$2; conns=$3
taskset -c 0,1 $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
hz=$(getconf CLK_TCK)
for i in 1 2 3; do
	read u0 s0 < <(awk '{print $14, $15}' /proc/$pid/stat)
	taskset -c 2,3 /tmp/zrk -t 2 -c $conns -d 3s -R 10 -m POST -b @/tmp/body.bin -H "Content-Type: application/octet-stream" -k --format json --plain https://127.0.0.1:8081/echo >/dev/null 2>&1
	read u1 s1 < <(awk '{print $14, $15}' /proc/$pid/stat)
	echo "$name $conns conns: $(( ((u1-u0)+(s1-s0)) * 1000000 / hz / conns )) us per handshake (user $(( (u1-u0) * 1000000 / hz / conns )))"
done
kill $pid; wait $pid 2>/dev/null
