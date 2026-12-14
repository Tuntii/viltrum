module http1

fn test_locals() {
	mut c := test_ctx('GET / HTTP/1.1\r\nHost: h\r\n\r\n')!
	if _ := c.local('user') {
		assert false, 'nothing set yet'
	}
	c.set_local('user', 'ada')
	c.set_local('role', 'admin')
	c.set_local('user', 'grace')
	assert c.local('user')? == 'grace'
	assert c.local('role')? == 'admin'
	// past 8 names a new one is dropped, the others stay
	for i in 0 .. 10 {
		c.set_local('k${i}', 'v')
	}
	assert c.nlocals == 8
	assert c.local('user')? == 'grace'
	if _ := c.local('k9') {
		assert false, 'the ninth name is dropped'
	}
	// the next request starts with none
	c.begin(c.buf)
	if _ := c.local('user') {
		assert false, 'locals last one request'
	}
}
