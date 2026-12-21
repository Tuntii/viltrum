#!/bin/bash
# ktls-ab.sh <name> <profile> <server> [env...]: server on CPUs 0-1, wrk on 2-3 over loopback
# (MTU 1500 as on the arena); prints rps and server CPU microseconds per request.
set -e
name=$1; prof=$2; bin=$3; shift 3
case $prof in
json) script=/ha/requests/json-tls-rotate.lua; conns=512 ;;
static) script=/ha/requests/static-rotate.lua; conns=256 ;;
big) script=/tmp/big100.lua; conns=64 ;;
esac
env "$@" taskset -c 0,1 $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
trap 'echo "failed at line $LINENO"; cat /tmp/srv.log; ls -la /data/ /certs/ | head' ERR
kill -0 $pid
hz=$(getconf CLK_TCK)
taskset -c 2,3 wrk -t2 -c$conns -d4s -s $script https://127.0.0.1:8081 >/dev/null
for i in 1 2 3; do
	read u0 s0 < <(awk '{print $14, $15}' /proc/$pid/stat)
	taskset -c 2,3 wrk -t2 -c$conns -d8s -s $script https://127.0.0.1:8081 >/tmp/wrk.out &
	sleep 5
	est=$(ss -tnH state established '( sport = :8081 )' | wc -l)
	ktls=$(ss -tieH state established '( sport = :8081 )' | grep -c tcp-ulp-tls || true)
	wait $!
	out=$(cat /tmp/wrk.out)
	read u1 s1 < <(awk '{print $14, $15}' /proc/$pid/stat)
	reqs=$(echo "$out" | awk '/requests in/ {print $1}')
	rps=$(echo "$out" | awk '/Requests\/sec/ {print $2}')
	errs=$(echo "$out" | grep -E 'Non-2xx|Socket errors' | tr '\n' ' ')
	awk -v r=$reqs -v rps=$rps -v u=$((u1 - u0)) -v s=$((s1 - s0)) -v hz=$hz -v e="$errs" -v n=$name -v p=$prof -v k="ktls $ktls/$est" \
		'BEGIN { printf "%-8s %-6s rps %9s  us/req %8.2f (user %7.2f sys %7.2f) %s %s\n", n, p, rps, (u+s)*1e6/hz/r, u*1e6/hz/r, s*1e6/hz/r, k, e }'
done
kill $pid
wait $pid 2>/dev/null || true
grep -v listening /tmp/srv.log | head -3 || true
