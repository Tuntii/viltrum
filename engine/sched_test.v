module engine

fn test_mask_cpus_and_nth_cpu() {
	// CPUs 1, 3, 64 and 130
	mask := [u64(0b1010), u64(1), u64(0b100)]
	assert mask_cpus(mask) == 4
	assert nth_cpu(mask, 0) == 1
	assert nth_cpu(mask, 1) == 3
	assert nth_cpu(mask, 2) == 64
	assert nth_cpu(mask, 3) == 130
	assert nth_cpu(mask, 4) == -1
	assert mask_cpus([]u64{}) == 0
	assert nth_cpu([]u64{}, 0) == -1
	assert nth_cpu([u64(1) << 63], 0) == 63
}

fn test_a_worker_is_pinned_from_half_busy_and_let_go_below_a_quarter() {
	mut p := Pin{
		on: true
	}
	assert p.moves(1_000, 1_000_000) // started pinned, idle since
	assert !p.on
	assert !p.moves(401_000, 2_000_000) // 40% busy: not yet
	assert p.moves(901_000, 3_000_000) // 50%
	assert p.on
	assert !p.moves(1_151_000, 4_000_000) // 25%: stays
	assert p.moves(1_391_000, 5_000_000) // 24%
	assert !p.on
}

fn test_spin_needs_two_quick_waits_and_one_slow_wait_ends_it() {
	mut s := Spin{
		window: 50_000
	}
	s.after(3, 1000, 21_000) // events within 20 us
	assert !s.hot() // one quick wait may be chance at a low rate
	s.after(1, 30_000, 75_000)
	assert s.hot()
	s.after(1, 80_000, 100_000)
	assert s.hot()
	s.after(1, 100_000, 300_000) // slept 200 us
	assert !s.hot()
	s.after(1, 0, 10_000)
	s.after(0, 10_000, 20_000) // the timeout passed with nothing ready
	assert !s.hot()
}
