module jsondoc

import time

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

struct DecCat {
	name string
}

struct DecDog {
	age int
}

type DecPet = DecCat | DecDog | string | int

type DecScore = int

enum DecColor {
	red
	dark_blue  @[json: 'navy']
}

struct DecBase {
	owner string
}

struct DecAll {
	DecBase
	maybe  ?int
	tag    ?DecTag
	gone   ?int = 5
	color  DecColor
	counts map[string]int
	byid   map[int]string
	named  map[string]DecPet
	pets   []DecPet
	score  DecScore
	at     time.Time
	need   string @[required]
}

fn decode_all(src string) !DecAll {
	mut d := Doc{}
	v := d.parse(src.bytes()) or { return error('not JSON') }
	mut out := DecAll{
		need: ''
	}
	v.decode(mut out)!
	return out
}

fn test_decode_every_kind_of_field() {
	got :=
		decode_all('{"owner":"ada","maybe":3,"tag":{"name":"t"},"gone":null,"color":"navy","counts":{"a":1,"b":2},"byid":{"7":"x"},"pets":[{"name":"tom","_type":"DecCat"},{"age":4,"_type":"DecDog"},{"name":"felix"},"rex",9],"score":11,"at":"2026-12-14T10:00:00Z","need":"y","named":{"a":{"age":1,"_type":"DecDog"}}}')!
	assert got.owner == 'ada'
	assert got.maybe? == 3
	assert got.tag?.name == 't'
	if _ := got.gone {
		assert false, 'null leaves an option none'
	}
	assert got.color == .dark_blue
	assert got.counts == {
		'a': 1
		'b': 2
	}
	assert got.byid == {
		7: 'x'
	}
	assert got.pets == [DecPet(DecCat{'tom'}), DecPet(DecDog{4}), DecPet(DecCat{'felix'}),
		DecPet('rex'), DecPet(9)]
	assert got.named == {
		'a': DecPet(DecDog{1})
	}
	assert got.score == 11
	assert got.at.unix() == 1797242400
	// enums by number too; a missing option stays none
	n := decode_all('{"color":0,"need":""}')!
	assert n.color == .red
	if _ := n.maybe {
		assert false
	}
}

fn test_decode_every_kind_names_the_bad_field() {
	cases := {
		'{}':                                    'need: required'
		'{"need":"","color":"blue"}':            'color: unknown value "blue"'
		'{"need":"","color":7}':                 'color: unknown value 7'
		'{"need":"","color":true}':              'color: expected a name, got bool'
		'{"need":"","maybe":"x"}':               'maybe: expected an integer, got string'
		'{"need":"","byid":{"x":"y"}}':          'byid.x: expected an integer key'
		'{"need":"","counts":{"a":"b"}}':        'counts.a: expected an integer, got string'
		'{"need":"","pets":[{"_type":"Fish"}]}': 'pets[0]: unknown _type "Fish"'
		'{"need":"","pets":[true]}':             'pets[0]: expected one of jsondoc.DecPet, got bool'
		'{"need":"","at":"today"}':              'at: expected an RFC 3339 time'
		'{"need":"","owner":1}':                 'owner: expected a string, got int'
	}
	for src, want in cases {
		if got := decode_all(src) {
			assert false, '${src} decoded to ${got}'
		} else {
			assert err.msg() == want, src
		}
	}
}
