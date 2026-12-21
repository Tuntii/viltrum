#!/bin/bash
# ktls-prof.sh <name> <profile> <server> [env...]: perf profile of the server under wrk load
name=$1; prof=$2; bin=$3; shift 3
case $prof in
json) script=/ha/requests/json-tls-rotate.lua; conns=512 ;;
static) script=/ha/requests/static-rotate.lua; conns=256 ;;
big) script=/tmp/big100.lua; conns=64 ;;
esac
env "$@" taskset -c 0,1 $bin >/tmp/srv.log 2>&1 &
pid=$!
sleep 2
taskset -c 2,3 wrk -t2 -c$conns -d14s -s $script https://127.0.0.1:8081 >/dev/null &
w=$!
sleep 3
sudo perf record -q -g -p $pid -o /tmp/p.data -- sleep 8 2>/dev/null
wait $w
kill $pid; wait $pid 2>/dev/null
echo "===== $name $prof: self"
sudo perf report -i /tmp/p.data --no-children --sort dso,sym --stdio -g none 2>/dev/null | grep -E '^ +[0-9]' | head -40
echo "===== $name $prof: inclusive"
sudo perf report -i /tmp/p.data --children --sort sym --stdio -g none 2>/dev/null | grep -E '^ +[0-9]' | head -60
