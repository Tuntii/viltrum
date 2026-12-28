module main

fn turned(src string, k i64) ?string {
	mut t := &Turner{}
	b := t.turn(src.bytes(), k)?
	return b.bytestr()
}

fn test_arrays_are_reversed_and_rotated_at_every_depth() {
	assert turned('[1,2,3,4]', 0)? == '[4,3,2,1]'
	assert turned('[1,2,3,4]', 1)? == '[1,4,3,2]'
	assert turned('[1,2,3,4]', 6)? == '[2,1,4,3]'
	assert turned('[1,2,3,4]', -1)? == '[3,2,1,4]'
	assert turned('[1,2,3,4]', min_i64)? == '[4,3,2,1]'
	assert turned(' { "a" : [ [1,2] , [] , [3] , {"b":[1,2,3]} ] } ', 0)? == '{"a":[{"b":[3,2,1]},[3],[],[2,1]]}'
}

fn test_values_are_written_from_what_they_mean() {
	assert turned(r'"\u0041\/\"\\\n\u0001\u00e9\ud83d\ude00"', 0)? == r'"A/\"\\\n\u0001é😀"'
	assert turned('[-0,-0.0,0.10,-12.5,900719925474099212]', 0)? == '[900719925474099212,-12.5,0.10,-0.0,0]'
	assert turned('[1e3,2]', 0)? == '[2,1000.0]'
	long := 'x'.repeat(100)
	assert turned('["${long}\\n${long}",true,false,null]', 0)? == '[null,false,true,"${long}\\n${long}"]'
}

fn test_what_is_not_json_is_refused() {
	for src in ['', ' ', '[', '[1', '[1,', '[1,]', '[,1]', '[1 2]', '{', '{"a"', '{"a":', '{"a":1',
		'{"a":1,}', '{a:1}', '{"a" 1}', '[1]]', '1 2', '01', '-', '-a', '1.', '.5', '1e', '1e+',
		'+1', '1.e1', 'tru', 'nulls', '"', '"a', '"\\', '"\\x"', '"\\u12"', '"\\u12g4"', r'"\ud800"',
		r'"\udc00"', r'"\ud800\u0041"', '"a\nb"', '"\x01"', '[1e]', '[1.2.3]', '[1e5e5]', '[1-2]',
		'[12345678901234567890-]'] {
		if got := turned(src, 1) {
			assert false, '${src} was answered with ${got}'
		}
	}
}

fn test_depth_ends_at_512() {
	assert turned('['.repeat(512) + ']'.repeat(512), 1)? == '['.repeat(512) + ']'.repeat(512)
	assert turned('['.repeat(513) + ']'.repeat(513), 1) == none
	assert turned('['.repeat(100000), 1) == none
}

fn test_a_turner_is_used_again() {
	mut t := &Turner{}
	assert t.turn('[1,2]'.bytes(), 0)?.bytestr() == '[2,1]'
	assert t.turn('[[1,2],'.bytes(), 0) == none
	big := '[' + '"abc",'.repeat(300000) + '1]'
	assert t.turn(big.bytes(), 1)?.len == big.len
	assert t.turn('[3,4]'.bytes(), 0)?.bytestr() == '[4,3]'
}
