module http1

import time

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

enum Sort {
	newest
	top_rated
}

type Page = int

struct ListQuery {
	tag   []string
	ids   []u16
	sort  Sort
	page  Page
	limit ?int
	after ?time.Time
	q     ?string
}

fn test_read_query_lists_options_enums() {
	mut c :=
		test_ctx('GET /i?tag=a&ids=3&tag=b+c&ids=4&sort=top_rated&page=2&after=2026-12-14T10:00:00Z HTTP/1.1\r\nHost: h\r\n\r\n')!
	mut got := ListQuery{}
	c.read_query(mut got)!
	assert got.tag == ['a', 'b c']
	assert got.ids == [u16(3), 4]
	assert got.sort == .top_rated
	assert got.page == 2
	assert got.after?.unix() == 1797242400
	if _ := got.limit {
		assert false, 'an absent parameter leaves an option none'
	}
	for q, want in {
		'ids=1&ids=x':  'ids[1]: expected an integer'
		'ids=70000':    'ids[0]: integer out of range'
		'sort=oldest':  'sort: unknown value "oldest"'
		'limit=many':   'limit: expected an integer'
		'after=monday': 'after: expected an RFC 3339 time'
	} {
		mut b := test_ctx('GET /i?${q} HTTP/1.1\r\nHost: h\r\n\r\n')!
		mut bad := ListQuery{}
		if _ := b.read_query(mut bad) {
			assert false, '${q} read as ${bad}'
		} else {
			assert err.msg() == want
		}
	}
}

fn test_read_form_lists() {
	// urlencoded and multipart both give every value of a repeated field
	body := 'tag=x&q=hi&tag=y'
	mut c :=
		test_ctx('POST /i HTTP/1.1\r\nHost: h\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: ${body.len}\r\n\r\n${body}')!
	mut got := ListQuery{}
	c.read_form(mut got)!
	assert got.tag == ['x', 'y']
	assert got.q? == 'hi'
	mp := '--b\r\nContent-Disposition: form-data; name="tag"\r\n\r\nm1\r\n--b\r\nContent-Disposition: form-data; name="tag"\r\n\r\nm2\r\n--b--\r\n'
	mut m :=
		test_ctx('POST /i HTTP/1.1\r\nHost: h\r\nContent-Type: multipart/form-data; boundary=b\r\nContent-Length: ${mp.len}\r\n\r\n${mp}')!
	mut mg := ListQuery{}
	m.read_form(mut mg)!
	assert mg.tag == ['m1', 'm2']
}
