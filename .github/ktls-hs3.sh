#!/bin/bash
# ktls-hs3.sh <name> <server> <cpus> [env]: CPU, instructions and cycles per handshake over three bursts of 512
name=$1; bin=$2; cpus=$3; shift 3
env "$@" taskset -c $cpus $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
cpu() { cat /proc/$pid/task/*/schedstat | awk '{s += $1} END {print s}'; }
for i in 1 2 3; do
	sudo perf stat -e instructions,cycles -p $pid -o /tmp/ps.txt -- sleep 4 &
	sp=$!
	sleep 0.2
	c0=$(cpu)
	taskset -c 2,3 /tmp/zrk -t 2 -c 512 -d 3s -R 10 -m POST -b @/tmp/body.bin -H "Content-Type: application/octet-stream" -k --format json --plain https://127.0.0.1:8081/echo >/dev/null 2>&1
	c1=$(cpu)
	wait $sp
	ins=$(awk '/instructions/ {gsub(",", "", $1); print $1}' /tmp/ps.txt)
	cyc=$(awk '/cycles/ {gsub(",", "", $1); print $1}' /tmp/ps.txt)
	awk -v v=$name -v c=$cpus -v us=$(( (c1 - c0) / 1000 / 512 )) -v i=$ins -v y=$cyc -v e="$*" \
		'BEGIN { printf "%s cpus=%s %s: %d us/handshake  %.2fM instr  %.2fM cycles  IPC %.2f\n", v, c, e, us, i / 512 / 1e6, y / 512 / 1e6, i / y }'
done
kill $pid; wait $pid 2>/dev/null
