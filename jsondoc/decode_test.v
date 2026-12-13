module jsondoc

struct DecTag {
	name string
	hot  bool
}

struct DecIssue {
	id     int
	title  string @[json: 'issue_title']
	score  f64
	small  u8
	tags   []string
	labels []DecTag
	secret string @[skip]
	keep   string
}

fn decode_issue(src string) !DecIssue {
	mut d := Doc{}
	v := d.parse(src.bytes()) or { return error('not JSON') }
	mut out := DecIssue{
		keep: 'kept'
	}
	v.decode(mut out)!
	return out
}

fn test_decode_fills_a_struct() {
	mut d := Doc{}
	got :=
		decode_issue('{"id":7,"issue_title":"cr\\u00e4sh","score":1.5,"small":200,"tags":["a","b"],"labels":[{"name":"x","hot":true},{"name":"y"}],"secret":"no","keep":null,"extra":{"a":[1]}}')!
	assert got.id == 7
	assert got.title == 'cräsh'
	assert got.score == 1.5
	assert got.small == 200
	assert got.tags == ['a', 'b']
	assert got.labels == [DecTag{'x', true}, DecTag{'y', false}]
	assert got.secret == '' // @[skip]
	assert got.keep == 'kept' // null leaves the field as it was
	// the strings are copies: parsing again does not change them
	_ = d.parse('{"issue_title":"zzzzzz"}'.bytes()) or { panic('parse') }
	assert got.title == 'cräsh'
}

fn test_decode_names_the_bad_field() {
	cases := {
		'{"id":"7"}':               'id: expected an integer, got string'
		'{"id":1.5}':               'id: expected an integer, got float'
		'{"small":300}':            'small: integer out of range'
		'{"small":-1}':             'small: integer out of range'
		'{"tags":["a",1]}':         'tags[1]: expected a string, got int'
		'{"labels":[{"name":2}]}':  'labels[0].name: expected a string, got int'
		'{"labels":{}}':            'labels: expected an array, got object'
		'[1]':                      'expected an object, got array'
		'{"score":"x"}':            'score: expected a number, got string'
		'{"labels":[{"hot":"y"}]}': 'labels[0].hot: expected true or false, got string'
	}
	for src, want in cases {
		if got := decode_issue(src) {
			assert false, '${src} decoded to ${got}'
		} else {
			assert err.msg() == want, src
		}
	}
}
