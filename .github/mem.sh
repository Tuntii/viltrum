# mem.sh NAME BRANCH REF PROFILE: the entry's own image, started as the arena does; memory split, GC work and who allocates
set -u
(sudo apt-get -qq update; sudo apt-get -qq install -y gdb) >/dev/null 2>&1 &
git clone -q --depth 1 -b $2 --filter=blob:none --sparse https://github.com/Tuntii/HttpArena ha
(cd ha && git sparse-checkout set frameworks/viltrum data certs)
gcc -O2 -w -o load .github/mem-load.c -lpthread
docker run -d --rm --name pg --network host --tmpfs /var/lib/postgresql:rw,size=2g -e POSTGRES_USER=bench -e POSTGRES_PASSWORD=bench \
  -e POSTGRES_DB=benchmark -v $PWD/ha/data/pgdb-seed.sql:/docker-entrypoint-initdb.d/seed.sql:ro postgres:18 -c max_connections=256 >/dev/null 2>&1 &
sed -i 's/-cflags -march=native/-cflags -march=native -cflags -g/' ha/frameworks/viltrum/Dockerfile
docker build -q --build-arg VILTRUM_REF=$3 -t srv ha/frameworks/viltrum || exit 1
docker create --name bin srv >/dev/null; docker cp -q bin:/server ./server
wait
for i in $(seq 60); do docker exec pg psql -U bench -d benchmark -tAc 'SELECT 1 FROM items LIMIT 1' 2>/dev/null | grep -q 1 && break; sleep 1; done
start() {
  docker rm -f srv1 >/dev/null 2>&1
  docker run -d --name srv1 --network host --security-opt seccomp=unconfined --ulimit memlock=-1:-1 --ulimit nofile=1048576:1048576 \
    -v $PWD/ha/data/dataset.json:/data/dataset.json:ro -v $PWD/ha/data/static:/data/static:ro -v $PWD/ha/certs:/certs:ro \
    -e DATABASE_URL=postgres://bench:bench@localhost:5432/benchmark -e DATABASE_MAX_CONN=256 "$@" srv >/dev/null
  for i in $(seq 50); do curl -sf -o /dev/null 'localhost:8080/baseline11?a=1&b=1' && break; sleep 0.1; done
  P=$(docker inspect -f '{{.State.Pid}}' srv1); CG=/sys/fs/cgroup$(sudo cut -d: -f3 /proc/$P/cgroup)
}
ulimit -n 65536
I='/async-db?min=10&max=50&limit='
items="${I}5 ${I}10 ${I}20 ${I}35 ${I}50"
for p in $4; do
  [ $p = items ] && { paths=$items; rpc=25; } || { paths=/fortunes; rpc=0; }
  echo "===== $1 $p"
  start -e GC_PRINT_STATS=1
  ./load localhost 8080 1024 2 8 $rpc $paths > out & L=$!
  for i in 1 2 3 4 5 6 7; do sleep 1; docker stats --no-stream --format '{{.MemUsage}}' srv1 | cut -d/ -f1 | tr '\n' ' '; done; echo
  sudo grep -E '^(anon|file|kernel|sock|slab) ' $CG/memory.stat | awk '{printf "%s %.1f MiB  ",$1,$2/1048576}'; echo
  wait $L; cat out
  sudo grep -E 'VmHWM|VmRSS' /proc/$P/status | tr '\n' ' '; echo
  docker logs srv1 > log 2>&1
  python3 .github/mem-gc.py log out
  start
  sudo timeout -k 3 -s INT 25 gdb -q -batch ./server -p $P -x .github/mem.gdb > trace 2>&1 & G=$!
  for i in $(seq 60); do grep -q READY trace && break; sleep 0.25; done; sleep 0.5
  if [ $p = items ]; then curl -m 20 -s -o /dev/null "localhost:8080${I}[1-50]"; else curl -m 20 -s -o /dev/null 'localhost:8080/fortunes?[1-50]'; fi
  sleep 1; sudo pkill -INT -x gdb; sleep 2; sudo pkill -KILL -x gdb; wait $G; grep -v '^[A#]' trace | tail -5
  python3 .github/mem-trace.py trace 50
done
