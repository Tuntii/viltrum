module main

import viltrum

// an auth middleware leaves the user for the handler, as Actix's extensions do
fn auth(mut c viltrum.Ctx) {
	token := c.header('authorization') or {
		c.text(401, 'no token')
		return
	}
	c.set_local('user', if token == 'Bearer t1' { 'ada' } else { 'guest' })
	c.next()
}

fn me(mut c viltrum.Ctx) {
	c.text(200, c.local('user') or { 'nobody' })
}

fn test_locals_pass_from_middleware_to_handler() {
	mut a := viltrum.new()
	mut api := a.group('/api', auth)
	api.get('/me', me)
	a.get('/open', me)
	r := a.handle_raw('GET /api/me HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer t1\r\n\r\n')!
	assert r.starts_with('HTTP/1.1 200 ') && r.ends_with('\r\n\r\nada')
	r2 := a.handle_raw('GET /api/me HTTP/1.1\r\nHost: x\r\n\r\n')!
	assert r2.starts_with('HTTP/1.1 401 ')
	// a route without the middleware sees no value
	r3 := a.handle_raw('GET /open HTTP/1.1\r\nHost: x\r\n\r\n')!
	assert r3.ends_with('\r\n\r\nnobody')
}
