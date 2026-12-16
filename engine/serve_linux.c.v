module engine

import net
import os
import runtime
import sync.stdatomic
import viltrum.router

#include <sched.h>

fn C.sched_getaffinity(pid int, size u64, mask voidptr) int
fn C.sched_setaffinity(pid int, size u64, mask voidptr) int

const listen_backlog = 4096

// ConnCount is the process-wide connection count behind max_conns.
@[heap]
struct ConnCount {
mut:
	active i64
	failed i64 // workers that could not start
}

// try_add takes a slot unless max are taken; approximate under races, which is
// fine for a soft limit.
fn (mut cc ConnCount) try_add(max int) bool {
	if stdatomic.add_i64(&cc.active, 1) > max {
		stdatomic.sub_i64(&cc.active, 1)
		return false
	}
	return true
}

fn (mut cc ConnCount) release() {
	stdatomic.sub_i64(&cc.active, 1)
}

// serve runs one epoll worker per CPU, each with its own SO_REUSEPORT listener, and
// blocks until SIGINT/SIGTERM or opts.stop asks it to stop.
pub fn serve(addr string, r &router.Router, opts Options) ! {
	serve_listeners([Listener{
		addr: addr
	}], r, opts)!
}

// serve_listeners is serve for several addresses at once, cleartext or TLS: every
// worker listens on all of them. Certificates are loaded before any socket opens,
// so a bad path fails here rather than in the workers.
pub fn serve_listeners(listeners []Listener, r &router.Router, opts Options) ! {
	if listeners.len == 0 {
		return error('viltrum: no listeners')
	}
	mut tls := false
	for ln in listeners {
		if t := ln.tls {
			if !tls {
				tls_init()!
				tls = true
			}
			mut probe := new_tls_server(t, false, ln.http2)!
			probe.free()
		}
	}
	n := worker_count(opts.workers)
	mut stop := if isnil(opts.stop) { new_stop() } else { opts.stop }
	mut lns := listeners.clone()
	lfds := open_listeners(mut lns, n)!
	if opts.handle_signals {
		os.signal_opt(.int, fn [mut stop] (_ os.Signal) {
			stop.request()
		}) or {}
		os.signal_opt(.term, fn [mut stop] (_ os.Signal) {
			stop.request()
		}) or {}
	}
	for ln in lns {
		scheme := if _ := ln.tls { 'https' } else { 'http' }
		eprintln('[viltrum] listening on ${scheme}://${ln.addr} (${n} workers)')
	}
	mut hub := if isnil(opts.hub) { new_hub() } else { opts.hub }
	hub.open(n) or {
		for fds in lfds {
			for fd in fds {
				C.close(fd)
			}
		}
		return err
	}
	mut count := &ConnCount{}
	mut threads := []thread{}
	// one worker per CPU of the mask: worker i stays on the i-th, its cache and its
	// connections with it. With fewer workers the scheduler places them.
	mask := affinity()
	pin := opts.pin_workers && env_int('VILTRUM_PIN', 1) != 0 && mask_cpus(mask) == n
	for i in 1 .. n {
		cpu := if pin { nth_cpu(mask, i) } else { -1 }
		threads << spawn run_worker(i, cpu, lfds[i], lns, r, opts, hub, mut stop, mut count)
	}
	cpu0 := if pin { nth_cpu(mask, 0) } else { -1 }
	run_worker(0, cpu0, lfds[0], lns, r, opts, hub, mut stop, mut count)
	if pin {
		set_affinity(mask) // worker 0 ran on the caller's thread: give it its CPUs back
	}
	threads.wait()
	hub.close()
	for fds in lfds {
		for fd in fds {
			C.close(fd)
		}
	}
	if count.failed > 0 {
		return error('viltrum: ${count.failed} worker(s) failed to start epoll')
	}
}

// worker_count resolves Options.workers: an explicit count, else VILTRUM_WORKERS,
// else the CPUs in this process's affinity mask (taskset and cgroup cpusets count).
pub fn worker_count(requested int) int {
	if requested > 0 {
		return requested
	}
	if s := os.getenv_opt('VILTRUM_WORKERS') {
		n := s.int()
		if n > 0 {
			return n
		}
	}
	n := mask_cpus(affinity())
	if n > 0 {
		return n
	}
	return runtime.nr_cpus()
}

// affinity is the calling thread's affinity mask (1024 CPUs), empty when unreadable.
fn affinity() []u64 {
	mut mask := []u64{len: 16}
	if C.sched_getaffinity(0, u64(mask.len * 8), mask.data) != 0 {
		return []u64{}
	}
	return mask
}

// set_affinity moves the calling thread onto the CPUs of mask.
fn set_affinity(mask []u64) {
	if mask.len > 0 {
		C.sched_setaffinity(0, u64(mask.len * 8), mask.data)
	}
}

// pin_cpu keeps the calling thread on one CPU; a refusal (seccomp) leaves it unpinned.
fn pin_cpu(cpu int) {
	mut one := []u64{len: 16}
	one[cpu / 64] = u64(1) << (cpu % 64)
	set_affinity(one)
}

// env_int reads a numeric VILTRUM_* knob, def when unset or not a number.
fn env_int(name string, def int) int {
	s := os.getenv_opt(name) or { return def }
	if s.len == 0 || !s.is_int() {
		return def
	}
	return s.int()
}

// open_listeners opens one SO_REUSEPORT socket per worker and listener: row w holds
// worker w's sockets, in the order of lns. An address with port 0 is rewritten in
// lns to the port the kernel picked for the first worker, so every worker joins
// that port. On error nothing is left open.
fn open_listeners(mut lns []Listener, n int) ![][]int {
	mut lfds := [][]int{}
	for w in 0 .. n {
		mut row := []int{}
		for i, ln in lns {
			fd := listen_reuseport(ln.addr) or {
				for fds in lfds {
					for x in fds {
						C.close(x)
					}
				}
				for x in row {
					C.close(x)
				}
				return err
			}
			row << fd
			if w == 0 {
				lns[i] = Listener{
					...ln
					addr: bound_addr(ln.addr, fd)
				}
			}
		}
		lfds << row
	}
	return lfds
}

// bound_addr is addr with the port the kernel picked for fd when addr asked for port 0.
fn bound_addr(addr string, fd int) string {
	if !addr.ends_with(':0') {
		return addr
	}
	port := net.addr_from_socket_handle(fd).port() or { return addr }
	return addr[..addr.len - 1] + port.str()
}

fn listen_reuseport(addr string) !int {
	mut s := net.new_tcp_socket(.ip)!
	fd := s.handle
	one := i32(1) // C's int: V's int is 64-bit on V master
	if C.setsockopt(fd, C.SOL_SOCKET, C.SO_REUSEPORT, &one, sizeof(i32)) != 0 {
		C.close(fd)
		return error('SO_REUSEPORT setsockopt failed')
	}
	s.bind(addr) or {
		C.close(fd)
		return err
	}
	if C.listen(fd, listen_backlog) != 0 {
		C.close(fd)
		return error('listen failed on ${addr}')
	}
	net.set_blocking(fd, false) or {
		C.close(fd)
		return err
	}
	return fd
}
