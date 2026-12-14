module main

import viltrum

fn mw_ok(mut c viltrum.Ctx) {
	c.text(200, 'ok')
}

fn mw_silent(mut c viltrum.Ctx) {}

fn test_recover() {
	mut a := viltrum.new()
	a.get('/silent', viltrum.recover, mw_silent)
	a.get('/ok', viltrum.recover, mw_ok)
	r1 := a.handle_raw('GET /silent HTTP/1.1\r\nHost: x\r\n\r\n')!
	assert r1.starts_with('HTTP/1.1 500 ') && r1.contains('Connection: close\r\n')
	assert r1.ends_with('\r\n\r\ninternal error')
	r2 := a.handle_raw('GET /ok HTTP/1.1\r\nHost: x\r\n\r\n')!
	assert r2.starts_with('HTTP/1.1 200 ') && !r2.contains('Connection: close')
	assert r2.ends_with('\r\n\r\nok')
}

struct Calls {
mut:
	n int
}

// counting_app runs mw in front of a GET and OPTIONS route that counts its calls.
fn counting_app(mw viltrum.Handler, calls &Calls) &viltrum.App {
	h := fn [calls] (mut c viltrum.Ctx) {
		unsafe {
			calls.n++
		}
		c.text(200, 'ok')
	}
	mut a := viltrum.new()
	a.use(mw)
	a.get('/x', h)
	a.options('/x', h)
	return a
}

fn test_cors() {
	calls := &Calls{}
	a := counting_app(viltrum.cors('https://a.example'), calls)
	r1 := a.handle_raw('GET /x HTTP/1.1\r\nHost: x\r\n\r\n')!
	assert r1.starts_with('HTTP/1.1 200 ')
	assert r1.contains('Access-Control-Allow-Origin: https://a.example\r\n')
	assert !r1.contains('Access-Control-Allow-Methods')
	assert calls.n == 1
	r2 :=
		a.handle_raw('OPTIONS /x HTTP/1.1\r\nHost: x\r\nOrigin: https://a.example\r\nAccess-Control-Request-Method: PUT\r\n\r\n')!
	assert r2.starts_with('HTTP/1.1 204 ')
	assert r2.contains('Access-Control-Allow-Origin: https://a.example\r\n')
	assert r2.contains('Access-Control-Allow-Methods: GET, POST, PUT, PATCH, DELETE, OPTIONS\r\n')
	assert r2.contains('Access-Control-Allow-Headers: Content-Type, Authorization\r\n')
	assert r2.contains('Access-Control-Max-Age: 86400\r\n')
	assert calls.n == 1, 'preflight reached the handler'
	// an OPTIONS that is not a preflight reaches the route
	r3 := a.handle_raw('OPTIONS /x HTTP/1.1\r\nHost: x\r\n\r\n')!
	assert r3.starts_with('HTTP/1.1 200 ') && calls.n == 2
}

fn test_cors_with_several_origins() {
	calls := &Calls{}
	a := counting_app(viltrum.cors_with(
		origins:     ['https://a.example', 'https://b.example']
		methods:     ['GET', 'POST']
		headers:     ['X-Token']
		credentials: true
		max_age:     600
	), calls)
	r1 := a.handle_raw('GET /x HTTP/1.1\r\nHost: x\r\nOrigin: https://b.example\r\n\r\n')!
	assert r1.contains('Access-Control-Allow-Origin: https://b.example\r\n')
	assert r1.contains('Vary: Origin\r\n')
	assert r1.contains('Access-Control-Allow-Credentials: true\r\n')
	r2 := a.handle_raw('GET /x HTTP/1.1\r\nHost: x\r\nOrigin: https://evil.example\r\n\r\n')!
	assert r2.starts_with('HTTP/1.1 200 ') && r2.contains('Vary: Origin\r\n')
	assert !r2.contains('Access-Control-Allow-Origin')
	r3 := a.handle_raw('GET /x HTTP/1.1\r\nHost: x\r\n\r\n')!
	assert !r3.contains('Access-Control-Allow-Origin') && r3.contains('Vary: Origin\r\n')
	r4 :=
		a.handle_raw('OPTIONS /x HTTP/1.1\r\nHost: x\r\nOrigin: https://a.example\r\nAccess-Control-Request-Method: POST\r\n\r\n')!
	assert r4.starts_with('HTTP/1.1 204 ')
	assert r4.contains('Access-Control-Allow-Origin: https://a.example\r\n')
	assert r4.contains('Access-Control-Allow-Methods: GET, POST\r\n')
	assert r4.contains('Access-Control-Allow-Headers: X-Token\r\n')
	assert r4.contains('Access-Control-Max-Age: 600\r\n')
	assert r4.contains('Access-Control-Allow-Credentials: true\r\n')
	assert calls.n == 3
}

fn test_cors_with_defaults_and_star() {
	calls := &Calls{}
	a := counting_app(viltrum.cors_with(origins: ['https://a.example', '*']), calls)
	r := a.handle_raw('GET /x HTTP/1.1\r\nHost: x\r\nOrigin: https://z.example\r\n\r\n')!
	assert r.contains('Access-Control-Allow-Origin: *\r\n') && !r.contains('Vary')
	assert !r.contains('Access-Control-Allow-Credentials')
	d := counting_app(viltrum.cors_with(), calls)
	p :=
		d.handle_raw('OPTIONS /x HTTP/1.1\r\nHost: x\r\nAccess-Control-Request-Method: PUT\r\n\r\n')!
	assert p.starts_with('HTTP/1.1 204 ') && p.contains('Access-Control-Allow-Origin: *\r\n')
	assert p.contains('Access-Control-Allow-Methods: GET, POST, PUT, PATCH, DELETE, OPTIONS\r\n')
}

fn rid_of(r string) string {
	i := r.index('X-Request-Id: ') or { return '' }
	j := r.index_after('\r\n', i) or { return '' }
	return r[i + 14..j]
}

fn test_request_id() {
	calls := &Calls{}
	a := counting_app(viltrum.request_id, calls)
	r1 := a.handle_raw('GET /x HTTP/1.1\r\nHost: x\r\nX-Request-Id: abc-123_~!\r\n\r\n')!
	assert r1.starts_with('HTTP/1.1 200 ') && rid_of(r1) == 'abc-123_~!'
	long := 'a'.repeat(128)
	assert rid_of(a.handle_raw('GET /x HTTP/1.1\r\nHost: x\r\nX-Request-Id: ${long}\r\n\r\n')!) == long
	mut seen := map[string]bool{}
	for req in ['GET /x HTTP/1.1\r\nHost: x\r\n\r\n',
		'GET /x HTTP/1.1\r\nHost: x\r\nX-Request-Id: ${long}a\r\n\r\n',
		'GET /x HTTP/1.1\r\nHost: x\r\nX-Request-Id: has space\r\n\r\n',
		'GET /x HTTP/1.1\r\nHost: x\r\nX-Request-Id: caf\xc3\xa9\r\n\r\n',
		'GET /x HTTP/1.1\r\nHost: x\r\nX-Request-Id:\r\n\r\n', 'GET /x HTTP/1.1\r\nHost: x\r\n\r\n'] {
		id := rid_of(a.handle_raw(req)!)
		assert id.len == 33 && id[16] == `-`, req
		for b in id {
			assert (b >= `0` && b <= `9`) || (b >= `a` && b <= `f`) || b == `-`
		}
		assert id !in seen
		seen[id] = true
	}
	assert calls.n == 8
}

fn test_logger_leaves_the_response_alone() {
	mut plain := viltrum.new()
	plain.get('/ok', mw_ok)
	plain.get('/silent', mw_silent)
	mut logged := viltrum.new()
	logged.use(viltrum.logger)
	logged.get('/ok', mw_ok)
	logged.get('/silent', mw_silent)
	for req in ['GET /ok HTTP/1.1\r\nHost: x\r\n\r\n', 'GET /silent HTTP/1.1\r\nHost: x\r\n\r\n',
		'GET /nope HTTP/1.1\r\nHost: x\r\n\r\n'] {
		want := plain.handle_raw(req)!
		got := logged.handle_raw(req)!
		// the Date header may tick between the two calls
		assert strip_date(got) == strip_date(want)
	}
}

fn strip_date(r string) string {
	i := r.index('Date: ') or { return r }
	j := r.index_after('\r\n', i) or { return r }
	return r[..i] + r[j + 2..]
}
