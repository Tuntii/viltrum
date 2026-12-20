module engine

import time

// A database that is down fails every connection: its name is resolved again at most
// once a second, not once per failure.
fn test_pg_host_resolves_at_most_once_a_second() {
	mut h := &HostAddr{
		name: '127.0.0.1:1'
	}
	h.refresh()
	first := h.last
	assert first != 0
	time.sleep(100 * time.millisecond) // the resolve has finished
	h.refresh()
	assert h.last == first
	// a spec built without a URL has no name: nothing to resolve
	mut bare := &HostAddr{}
	bare.refresh()
	assert bare.last == 0
}
