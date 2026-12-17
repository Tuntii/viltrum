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
