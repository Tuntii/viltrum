module http1

import encoding.hex

struct TRow {
	id      int
	message string
}

struct TPage {
	title string
	rows  []TRow
	admin bool
	tags  []string
	owner TRow
	count u8
}

fn page_of(src string, p TPage) string {
	t := parse_template(src) or { panic(err) }
	mut out := []u8{}
	t.render(mut out, p)
	return out.bytestr()
}

const tricky = '<b>"Tom" & \'Jerry\'</b>'

fn test_fields_are_escaped_unless_raw() {
	p := TPage{
		title: tricky
	}
	assert page_of('{{title}}', p) == '&lt;b&gt;&#34;Tom&#34; &amp; &#39;Jerry&#39;&lt;/b&gt;'
	assert page_of('{{{title}}}|{{& title}}', p) == tricky + '|' + tricky
	assert page_of('a{{! not shown }}b{{ missing }}c', p) == 'abc'
}

// escaped_by_runs is escape_html as it was up to v2.17.0; the pages must stay the same.
fn escaped_by_runs(s string) []u8 {
	mut out := []u8{}
	mut run := 0
	for k in 0 .. s.len {
		e := html_esc[s[k]]
		if e == 0 {
			continue
		}
		out << s[run..k].bytes()
		out << html_entities[e].bytes()
		run = k + 1
	}
	out << s[run..].bytes()
	return out
}

fn escaped(s string) []u8 {
	mut out := []u8{}
	_ = escape_html(mut out, s)
	return out
}

fn test_escape_known_pages() {
	for s, want in {
		'':                                   ''
		'"quoted" and \'quoted\'':            '&#34;quoted&#34; and &#39;quoted&#39;'
		'a & b && c':                         'a &amp; b &amp;&amp; c'
		'&amp; &lt;':                         '&amp;amp; &amp;lt;'
		'<script>alert("x")</script>':        '&lt;script&gt;alert(&#34;x&#34;)&lt;/script&gt;'
		"0123456789abcde<script src='//x'>&": '0123456789abcde&lt;script src=&#39;//x&#39;&gt;&amp;'
	} {
		assert escaped(s).bytestr() == want
		assert escaped_by_runs(s).bytestr() == want
		assert page_of('[{{title}}|{{{title}}}]', TPage{ title: s }) == '[${want}|${s}]'
	}
}

// Broken UTF-8 goes through byte for byte: stray and cut sequences, overlong forms of
// '<', a surrogate, bytes past U+10FFFF, NUL.
fn test_escape_broken_utf8() {
	for h in '80 fffe c0bc e080bc e282 eda080 f4908080 00 e2823c f09f2298'.split(' ') {
		bad := hex.decode(h)!
		for before in 0 .. 34 {
			mut b := []u8{len: before, init: `-`}
			b << bad
			b << '&<tail that fills another sixteen bytes>'.bytes()
			s := b.bytestr()
			assert escaped(s) == escaped_by_runs(s), '${h} after ${before}'
			if bad.all(it !in [`<`, `"`]) {
				assert escaped(s)[..before + bad.len] == b[..before + bad.len]
			}
		}
	}
}

fn test_escape_very_long_value() {
	line := 'plain text, then <b>"bold"</b> & \'more\'; caf\u00e9 \u20ac \U0001f600. '
	for s in [line.repeat(40000), 'x'.repeat(3_000_001), '<'.repeat(1_000_003)] {
		want := escaped_by_runs(s)
		assert escaped(s) == want
		assert page_of('{{title}}', TPage{ title: s }).bytes() == want
	}
}

// Every byte value at every place in the 16-byte turns, and strings past one chunk.
fn test_escape_every_byte_at_every_place() {
	for n in 0 .. 50 {
		for at in 0 .. n {
			for c in 0 .. 256 {
				mut s := []u8{len: n, init: u8(`a` + index % 26)}
				s[at] = u8(c)
				s[n - 1 - at] = `&`
				str := s.bytestr()
				assert escaped(str) == escaped_by_runs(str), '${n} ${at} ${c}'
			}
		}
	}
	for n in [esc_chunk - 1, esc_chunk, esc_chunk + 1, 5 * esc_chunk + 7] {
		for special in [u8(`<`), `x`] {
			s := []u8{len: n, init: if index % 3 == 0 { special } else { u8(`"`) }}
			mut out := 'head'.bytes()
			_ = escape_html(mut out, s.bytestr())
			assert out[..4].bytestr() == 'head' && out[4..] == escaped_by_runs(s.bytestr())
		}
	}
}

fn test_escape_into_a_slice_leaves_what_follows() {
	mut whole := 'ab-----------------------------------------------------------'.bytes()
	mut part := unsafe { whole[..2] }
	_ = escape_html(mut part, '<x>')
	assert part.bytestr() == 'ab&lt;x&gt;'
	assert whole[2..6].bytestr() == '----'
}

fn test_sections_loop_and_test() {
	p := TPage{
		rows:  [TRow{1, 'x<y'}, TRow{2, 'z'}]
		admin: true
		tags:  ['a', 'b&c']
		owner: TRow{7, 'me'}
		count: 3
	}
	src := '<ul>
{{#rows}}
  <li>{{id}}: {{message}}</li>
{{/rows}}
</ul>
{{#admin}}admin{{/admin}}{{^admin}}user{{/admin}}
{{#tags}}[{{.}}]{{/tags}}{{^rows}}none{{/rows}}
{{#owner}}{{id}}={{message}}{{/owner}} {{count}}'
	assert page_of(src, p) == '<ul>
  <li>1: x&lt;y</li>
  <li>2: z</li>
</ul>
admin
[a][b&amp;c]
7=me 3'
	assert page_of('{{^rows}}none{{/rows}}{{#admin}}x{{/admin}}', TPage{}) == 'none'
}

fn test_bad_templates_fail_to_parse() {
	for src in ['{{#rows}}', '{{/rows}}', '{{#a}}{{/b}}', '{{title', '{{}}'] {
		if _ := parse_template(src) {
			assert false, src
		}
	}
}

// A page renders without allocating once the buffer has grown.
fn test_render_does_not_allocate() {
	t := parse_template('{{#rows}}<tr><td>{{id}}</td><td>{{message}}</td></tr>{{/rows}}') or {
		panic(err)
	}
	mut rows := []TRow{}
	for k in 0 .. 200 {
		rows << TRow{k, 'a & b < "c"'}
	}
	p := TPage{
		rows: rows
	}
	mut out := []u8{cap: 64 * 1024}
	t.render(mut out, p)
	before := gc_heap_usage().bytes_since_gc
	for _ in 0 .. 100 {
		unsafe {
			out.len = 0
		}
		t.render(mut out, p)
	}
	assert gc_heap_usage().bytes_since_gc == before
	assert out.len > 200 * 40
}
