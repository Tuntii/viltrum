module http1

struct NewIssue {
	title string
	tags  []string
	prio  u8
}

struct IssueQuery {
	page   int
	limit  u8
	q      string
	open   bool
	ratio  f64
	hidden string @[skip]
}

struct IssuePath {
	id   i64
	slug string
}

fn json_post(body string) !Ctx {
	return test_ctx('POST /i HTTP/1.1\r\nHost: h\r\nContent-Type: application/json\r\nContent-Length: ${body.len}\r\n\r\n${body}')!
}

fn test_read_json() {
	mut c := json_post('{"title":"crash on start","tags":["bug"],"prio":2,"extra":1}')!
	mut got := NewIssue{}
	c.read_json(mut got)!
	assert got == NewIssue{'crash on start', ['bug'], 2}
	assert c.status == 0 // nothing answered
}

fn test_read_json_answers_400() {
	for body, want in {
		'{"title":5}':  'title: expected a string, got int'
		'{"prio":256}': 'prio: integer out of range'
		'not json':     'the body is not JSON'
	} {
		mut c := json_post(body)!
		mut got := NewIssue{}
		if _ := c.read_json(mut got) {
			assert false, '${body} read as ${got}'
		} else {
			assert err.msg() == want
		}
		out := c.out.bytestr()
		assert out.starts_with('HTTP/1.1 400 '), body
		assert out.ends_with(want), body
	}
}

fn test_read_query() {
	mut c :=
		test_ctx('GET /i?page=3&q=disk+full&open=on&ratio=0.5&hidden=x HTTP/1.1\r\nHost: h\r\n\r\n')!
	mut got := IssueQuery{}
	c.read_query(mut got)!
	assert got == IssueQuery{
		page:  3
		q:     'disk full'
		open:  true
		ratio: 0.5
	}
	// missing parameters keep what the struct had
	mut e := test_ctx('GET /i HTTP/1.1\r\nHost: h\r\n\r\n')!
	mut d := IssueQuery{
		page: 1
	}
	e.read_query(mut d)!
	assert d == IssueQuery{
		page: 1
	}
	for q, want in {
		'page=x':     'page: expected an integer'
		'open=maybe': 'open: expected true or false'
		'ratio=1.2x': 'ratio: expected a number'
		'limit=300':  'limit: integer out of range'
	} {
		mut b := test_ctx('GET /i?${q} HTTP/1.1\r\nHost: h\r\n\r\n')!
		mut bad := IssueQuery{}
		if _ := b.read_query(mut bad) {
			assert false, '${q} read as ${bad}'
		} else {
			assert err.msg() == want
		}
		assert b.out.bytestr().starts_with('HTTP/1.1 400 '), q
	}
}

fn test_read_form() {
	body := 'page=2&q=a%26b&open=false'
	mut c :=
		test_ctx('POST /i HTTP/1.1\r\nHost: h\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: ${body.len}\r\n\r\n${body}')!
	mut got := IssueQuery{}
	c.read_form(mut got)!
	assert got.page == 2
	assert got.q == 'a&b'
	assert !got.open
}

fn test_read_params() {
	mut c := test_ctx('GET /issues/42/disk-full HTTP/1.1\r\nHost: h\r\n\r\n')!
	// as the router sets them for /issues/:id/:slug
	c.param_names = ['id', 'slug']
	c.params[0] = Span{12, 2}
	c.params[1] = Span{15, 9}
	c.nparams = 2
	mut got := IssuePath{}
	c.read_params(mut got)!
	assert got == IssuePath{42, 'disk-full'}
}

fn test_read_strings_outlive_the_request() {
	mut c := json_post('{"title":"keep me"}')!
	mut got := NewIssue{}
	c.read_json(mut got)!
	for i in 0 .. c.buf.len {
		c.buf[i] = `x`
	}
	assert got.title == 'keep me'
}
