# sim.sh BRANCH: async-db with gc_pace's limit at 0 collections a second instead of 10, which at this machine's rate is the arena's pressure
set -u
git clone -q --depth 1 -b $1 --filter=blob:none --sparse https://github.com/Tuntii/HttpArena ha
(cd ha && git sparse-checkout set frameworks/viltrum data certs)
gcc -O2 -w -o load .github/mem-load.c -lpthread
docker run -d --rm --name pg --network host --tmpfs /var/lib/postgresql:rw,size=2g -e POSTGRES_USER=bench -e POSTGRES_PASSWORD=bench \
  -e POSTGRES_DB=benchmark -v $PWD/ha/data/pgdb-seed.sql:/docker-entrypoint-initdb.d/seed.sql:ro postgres:18 -c max_connections=256 >/dev/null 2>&1 &
sed -i '/^RUN git clone/a RUN f=/root/.vmodules/viltrum/engine/worker_linux.c.v; sed -i -E "s/^(const gc_max_per_sec = (u64|usize))[(]10[)]/\\1(0)/" $f; grep -E "gc_max_per_sec = (u64|usize).0." $f' ha/frameworks/viltrum/Dockerfile; grep -A1 'RUN git clone' ha/frameworks/viltrum/Dockerfile
docker build -q -t e ha/frameworks/viltrum || exit 1
wait
for i in $(seq 60); do docker exec pg psql -U bench -d benchmark -tAc 'SELECT 1 FROM items LIMIT 1' 2>/dev/null | grep -q 1 && break; sleep 1; done
ulimit -n 65536
I='/async-db?min=10&max=50&limit='
docker run -d --name srv1 --network host --security-opt seccomp=unconfined --ulimit nofile=1048576:1048576 -v $PWD/ha/data/dataset.json:/data/dataset.json:ro \
  -v $PWD/ha/certs:/certs:ro -e DATABASE_URL=postgres://bench:bench@localhost:5432/benchmark -e DATABASE_MAX_CONN=256 e >/dev/null; sleep 2
P=$(docker inspect -f '{{.State.Pid}}' srv1)
./load localhost 8080 1024 2 40 25 ${I}5 ${I}10 ${I}20 ${I}35 ${I}50 > out &
for i in 1 2 3 4 5 6 7 8 9; do sleep 4; docker stats --no-stream --format '{{.MemUsage}}' srv1 | cut -d/ -f1 | tr '\n' ' '; done; echo
wait $!; echo "SIM $1 $(cat out) peak $(($(sudo awk '/VmHWM/{print $2}' /proc/$P/status)/1024)) MiB"
