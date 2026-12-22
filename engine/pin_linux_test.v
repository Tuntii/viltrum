module engine

// A worker's moves on and off its CPU, and an administrator's taskset in between, which
// the next move must not undo.
fn test_pin_follow() {
	all := affinity()
	if mask_cpus(all) < 2 {
		eprintln('one CPU here: skipped')
		return
	}
	defer {
		set_affinity(all)
	}
	mut p := pin_cpu(nth_cpu(all, 0))
	own := affinity()
	assert mask_cpus(own) == 1
	p.on = false
	p.follow()
	assert affinity() == all
	p.on = true
	p.follow()
	assert affinity() == own

	other := pin_cpu(nth_cpu(all, 1)).own // from outside: taskset -p
	p.on = false
	p.follow()
	assert affinity() == other
	assert p.own.len == 0
}
