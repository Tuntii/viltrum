module main

// Standalone libpq async-db memory + throughput probe (no viltrum import, builds in
// seconds). Mirrors the entry's pipeline: N workers, each owns conns/workers
// connections, each keeps `depth` prepared queries in flight, drains, repeats, for
// `secs` seconds. Reports peak RSS, Boehm GC heap (0 => not V's memory) and queries/sec.
//
//   pgmt <workers> <total_conns> <depth> <secs>

import os
import sync
import time

#flag -I/usr/include/postgresql
#flag -lpq
#include <libpq-fe.h>

@[typedef]
struct C.PGconn {}

@[typedef]
struct C.PGresult {}

fn C.PQconnectdb(&char) &C.PGconn
fn C.PQstatus(&C.PGconn) int
fn C.PQprepare(&C.PGconn, &char, &char, int, voidptr) &C.PGresult
fn C.PQenterPipelineMode(&C.PGconn) int
fn C.PQsendQueryPrepared(&C.PGconn, &char, int, &&char, &int, &int, int) int
fn C.PQpipelineSync(&C.PGconn) int
fn C.PQflush(&C.PGconn) int
fn C.PQconsumeInput(&C.PGconn) int
fn C.PQgetResult(&C.PGconn) &C.PGresult
fn C.PQclear(&C.PGresult)
fn C.PQsetSingleRowMode(&C.PGconn) int
fn C.PQfinish(&C.PGconn)

const sql = c'SELECT id, name, category, price, quantity, active, tags::text, rating_score, rating_count FROM items WHERE price BETWEEN $1::int AND $2::int LIMIT $3::int'
const url = 'postgres://bench:bench@127.0.0.1:5432/benchmark'

fn rss_mib() int {
	s := os.read_file('/proc/self/status') or { return -1 }
	for line in s.split_into_lines() {
		if line.starts_with('VmRSS:') {
			return line.fields()[1].int() / 1024
		}
	}
	return -1
}

__global (
	g_done shared []u64
	g_peak shared []int
)

fn worker(id int, nconns int, depth int, deadline i64, mut wg sync.WaitGroup) {
	mut vals := [c'1', c'2000', c'50']
	mut lens := [i32(0), 0, 0]
	mut fmts := [i32(0), 0, 0]
	mut conns := []&C.PGconn{}
	for _ in 0 .. nconns {
		mut pg := C.PQconnectdb(&char(url.str))
		for C.PQstatus(pg) != 0 {
			C.PQfinish(pg)
			time.sleep(50 * time.millisecond)
			pg = C.PQconnectdb(&char(url.str))
		}
		C.PQclear(C.PQprepare(pg, c'q', sql, 0, unsafe { nil }))
		C.PQenterPipelineMode(pg)
		conns << pg
	}
	mut n := u64(0)
	for time.sys_mono_now() < deadline {
		for pg in conns {
			for _ in 0 .. depth {
				unsafe { C.PQsendQueryPrepared(pg, c'q', 3, &&char(vals.data), &lens[0], &fmts[0], 0) }
				C.PQsetSingleRowMode(pg)
			}
			C.PQpipelineSync(pg)
		}
		for pg in conns {
			for C.PQflush(pg) != 0 {}
			for {
				C.PQconsumeInput(pg)
				res := C.PQgetResult(pg)
				if isnil(res) {
					break
				}
				C.PQclear(res)
			}
			n += u64(depth)
		}
		r := rss_mib()
		lock g_peak {
			if r > g_peak[0] {
				g_peak[0] = r
			}
		}
	}
	lock g_done {
		g_done[id] = n
	}
	wg.done()
}

fn main() {
	workers := os.args[1].int()
	total := os.args[2].int()
	depth := os.args[3].int()
	secs := if os.args.len > 4 { os.args[4].i64() } else { 5 }
	per := if total / workers < 1 { 1 } else { total / workers }
	deadline := i64(time.sys_mono_now()) + secs * time.second
	mut wg := sync.new_waitgroup()
	wg.add(workers)
	lock g_done {
		g_done = []u64{len: workers}
	}
	lock g_peak {
		g_peak = [0]
	}
	for i in 0 .. workers {
		spawn worker(i, per, depth, deadline, mut wg)
	}
	wg.wait()
	mut peak := 0
	rlock g_peak {
		peak = g_peak[0]
	}
	mut total_q := u64(0)
	rlock g_done {
		for v in g_done {
			total_q += v
		}
	}
	qps := if secs > 0 { total_q / u64(secs) } else { total_q }
	println('[single-row] depth=${depth} workers=${workers} conns=${workers * per}: peak_RSS ${peak} MiB | ${qps} q/s')
}
