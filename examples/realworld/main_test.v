module main

import encoding.base64
import time

// These run without Postgres: every request here is answered before a query goes out.
// No connection opens until a query needs one, so the app builds with no database up.

fn send(method string, path string, headers string, body string) string {
	app := build_app('postgres://conduit:conduit@127.0.0.1:5432/conduit') or { panic(err) }
	return app.handle_raw('${method} ${path} HTTP/1.1\r\nHost: x\r\n${headers}Content-Type: application/json\r\nContent-Length: ${body.len}\r\n\r\n${body}') or {
		panic(err)
	}
}

fn token_header(token string) string {
	return 'Authorization: Token ${token}\r\n'
}

fn test_token_round_trip() {
	assert verify(sign(42)) or { 0 } == 42
	assert verify(sign(7)) or { 0 } == 7
}

fn test_hs256_matches_the_jwt_io_example() {
	data := 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkpvaG4gRG9lIiwiaWF0IjoxNTE2MjM5MDIyfQ'
	assert mac('your-256-bit-secret', data) == 'SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c'
}

fn test_bad_tokens_are_refused() {
	good := sign(42)
	dot := good.last_index('.') or { 0 }
	// another user's claims under the first signature
	forged := '${jwt_header}.${base64.url_encode_str('{"sub":1,"exp":9999999999}')}${good[dot..]}'
	assert verify(forged) == none
	assert verify(good[..good.len - 2]) == none
	assert verify('') == none
	assert verify('a.b.c') == none
	// alg none, signed or not
	none_header := base64.url_encode_str('{"alg":"none","typ":"JWT"}')
	claims := base64.url_encode_str('{"sub":42,"exp":9999999999}')
	assert verify('${none_header}.${claims}.') == none
	assert verify('${none_header}.${claims}.${mac(secret, '${none_header}.${claims}')}') == none
	// expired, though signed with our secret
	old := base64.url_encode_str('{"sub":42,"exp":${time.now().unix() - 1}}')
	assert verify('${jwt_header}.${old}.${mac(secret, '${jwt_header}.${old}')}') == none
}

fn test_missing_or_bad_token_is_401() {
	missing := send('GET', '/api/user', '', '')
	assert missing.starts_with('HTTP/1.1 401 ')
	assert missing.ends_with('\r\n\r\n{"errors":{"token":["is missing"]}}')
	bad := send('GET', '/api/user', token_header('nope'), '')
	assert bad.starts_with('HTTP/1.1 401 ')
	assert bad.ends_with('{"errors":{"token":["is invalid"]}}')
	bearer := send('GET', '/api/user', 'Authorization: Bearer ${sign(1)}\r\n', '')
	assert bearer.starts_with('HTTP/1.1 401 ')
	for method, path in {
		'POST':   '/api/articles'
		'PUT':    '/api/articles/a-1'
		'DELETE': '/api/articles/a-1/comments/1'
	} {
		assert send(method, path, '', '{}').ends_with('{"errors":{"token":["is missing"]}}')
	}
	assert send('GET', '/api/articles/feed', '', '').starts_with('HTTP/1.1 401 ')
	// open endpoints take no token, but refuse a bad one
	assert send('GET', '/api/articles', token_header('nope'), '').starts_with('HTTP/1.1 401 ')
}

fn test_register_validation_is_422() {
	cases := {
		'{"user":{"username":"","email":"a@b.c","password":"password123"}}':      '{"username":["can\'t be blank"]}'
		'{"user":{"username":"ada","email":"","password":"password123"}}':        '{"email":["can\'t be blank"]}'
		'{"user":{"username":"ada","email":"ada.b.c","password":"password123"}}': '{"email":["is invalid"]}'
		'{"user":{"username":"ada","email":"ada@","password":"password123"}}':    '{"email":["is invalid"]}'
		'{"user":{"username":"ada","email":"a@b.c","password":""}}':              '{"password":["can\'t be blank"]}'
		'{"user":{"username":"ada","email":"a@b.c","password":"short7c"}}':       '{"password":["is too short (minimum is 8 characters)"]}'
		'{"user":{"username":"ada","email":"a@b.c"}}':                            '{"password":["can\'t be blank"]}'
	}
	for body, errors in cases {
		out := send('POST', '/api/users', '', body)
		assert out.starts_with('HTTP/1.1 422 '), body
		assert out.ends_with('\r\n\r\n{"errors":${errors}}'), body
	}
}

fn test_login_validation_is_422() {
	out := send('POST', '/api/users/login', '', '{"user":{"email":"a@b.c","password":""}}')
	assert out.starts_with('HTTP/1.1 422 ')
	assert out.ends_with('{"errors":{"password":["can\'t be blank"]}}')
	assert send('POST', '/api/users/login', '', '{"user":{"email":"","password":"x"}}').ends_with('{"errors":{"email":["can\'t be blank"]}}')
}

fn test_update_user_refuses_null_and_short_values() {
	auth := token_header(sign(1))
	for body in ['{"user":{"email":null}}', '{"user":{"email":""}}', '{"user":{"username":null}}',
		'{"user":{"password":null}}', '{"user":{"password":"short7c"}}', '{"user":{"email":"nope"}}',
		'{"nouser":{}}'] {
		assert send('PUT', '/api/user', auth, body).starts_with('HTTP/1.1 422 '), body
	}
}

fn test_article_validation_is_422() {
	auth := token_header(sign(1))
	created := send('POST', '/api/articles', auth,
		'{"article":{"title":"","description":"d","body":"b"}}')
	assert created.starts_with('HTTP/1.1 422 ')
	assert created.ends_with('{"errors":{"title":["can\'t be blank"]}}')
	assert send('POST', '/api/articles', auth,
		'{"article":{"title":"t","description":" ","body":"b"}}').ends_with('{"errors":{"description":["can\'t be blank"]}}')
	for body in ['{"article":{"tagList":null}}', '{"article":{"tagList":[1]}}',
		'{"article":{"body":""}}', '{"article":{"title":null}}'] {
		assert send('PUT', '/api/articles/a-1', auth, body).starts_with('HTTP/1.1 422 '), body
	}
	comment := send('POST', '/api/articles/a-1/comments', auth, '{"comment":{"body":""}}')
	assert comment.ends_with('{"errors":{"body":["can\'t be blank"]}}')
}

fn test_a_comment_id_that_is_no_number_is_404() {
	out := send('DELETE', '/api/articles/a-1/comments/x', token_header(sign(1)), '')
	assert out.starts_with('HTTP/1.1 404 ')
	assert out.ends_with('{"errors":{"comment":["not found"]}}')
}
