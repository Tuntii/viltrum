module main

fn get(path string) string {
	app := build_app()
	return app.handle_raw('GET ${path} HTTP/1.1\r\nHost: x\r\n\r\n') or { panic(err) }
}

fn test_list_page() {
	out := get('/')
	assert out.starts_with('HTTP/1.1 200 ')
	assert out.contains('Content-Type: text/html; charset=utf-8\r\n')
	// one line per item; not matched across lines, which a CRLF checkout of page.html ends in \r\n
	assert out.contains('<li><a href="/items/1">Tea &amp; cake</a>: 4 EUR</li>')
	assert out.contains('<li><a href="/items/2">Coffee</a>: 3 EUR</li>')
}

fn test_detail_page_escapes_the_script() {
	out := get('/items/3')
	assert out.starts_with('HTTP/1.1 200 ')
	assert out.contains('<p>&lt;script&gt;alert(&#34;pwned&#34;)&lt;/script&gt;</p>')
	assert !out.contains('<script>')
}

fn test_unknown_item() {
	assert get('/items/9').starts_with('HTTP/1.1 404 ')
}
