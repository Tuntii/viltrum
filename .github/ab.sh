# ab.sh: fortunes with .sort (base) and C.qsort (new), V 0.5.3, turning order; server CPU per request, memory, GC
set -u
git clone -q --depth 1 -b viltrum-next --filter=blob:none --sparse https://github.com/Tuntii/HttpArena ha
(cd ha && git sparse-checkout set frameworks/viltrum data certs)
gcc -O2 -w -o load .github/mem-load.c -lpthread
docker run -d --rm --name pg --network host --tmpfs /var/lib/postgresql:rw,size=2g -e POSTGRES_USER=bench -e POSTGRES_PASSWORD=bench \
  -e POSTGRES_DB=benchmark -v $PWD/ha/data/pgdb-seed.sql:/docker-entrypoint-initdb.d/seed.sql:ro postgres:18 -c max_connections=256 >/dev/null 2>&1 &
cp -r ha/frameworks/viltrum new
python3 - <<'P'
p='new/pg.v'; s=open(p).read(); a='\tpage.rows.sort(a.message < b.message)\n'; assert s.count(a)==1
open(p,'w').write(s.replace(a,'\tunsafe { C.qsort(page.rows.data, uint(page.rows.len), sizeof(Fortune), by_message) }\n')+'''
fn C.qsort(base voidptr, n uint, size uint, cb voidptr)

fn by_message(a &Fortune, b &Fortune) int {
	return compare_strings(&a.message, &b.message)
}
''')
P
docker build -q -t e-base ha/frameworks/viltrum & B=$!
docker build -q -t e-new new || exit 1
wait $B || exit 1
wait
for i in $(seq 60); do docker exec pg psql -U bench -d benchmark -tAc 'SELECT 1 FROM fortune LIMIT 1' 2>/dev/null | grep -q 1 && break; sleep 1; done
docker exec pg psql -U bench -d benchmark -tAc 'SELECT count(*) FROM fortune'
start() { i=$1; shift
  docker rm -f srv1 >/dev/null 2>&1
  docker run -d --name srv1 --network host --security-opt seccomp=unconfined --ulimit nofile=1048576:1048576 \
    -v $PWD/ha/data/dataset.json:/data/dataset.json:ro -v $PWD/ha/data/static:/data/static:ro -v $PWD/ha/certs:/certs:ro \
    -e DATABASE_URL=postgres://bench:bench@localhost:5432/benchmark -e DATABASE_MAX_CONN=256 "$@" e-$i >/dev/null
  for k in $(seq 50); do curl -sf -o /dev/null 'localhost:8080/baseline11?a=1&b=1' && break; sleep 0.1; done
  P=$(docker inspect -f '{{.State.Pid}}' srv1); }
ulimit -n 65536
for i in base new; do start $i; curl -s localhost:8080/fortunes > body-$i; done
cmp body-base body-new && echo "same body, $(wc -c < body-new) bytes"
for i in base new new base base new new base; do
  start $i; a=$(awk '{print $14+$15}' /proc/$P/stat)
  ./load localhost 8080 1024 2 6 0 /fortunes > out; b=$(awk '{print $14+$15}' /proc/$P/stat)
  rps=$(sed -E 's/rps ([0-9]+).*/\1/' out)
  echo "$i $(cat out) cpu/req $(awk -v a=$a -v b=$b -v r=$rps 'BEGIN{printf "%.1f us",(b-a)*10000/(r*6)}') peak $(($(sudo awk '/VmHWM/{print $2}' /proc/$P/status)/1024)) MiB"
done
for i in base new; do start $i -e GC_PRINT_STATS=1; ./load localhost 8080 1024 2 8 0 /fortunes > out; docker logs srv1 > log 2>&1; echo "$i"; python3 .github/mem-gc.py log out; done
