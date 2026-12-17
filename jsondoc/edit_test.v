module jsondoc

// show writes v compactly, for comparing (jsonenc writes the real thing; jsondoc cannot
// import it). Strings go out unescaped and floats with V's str.
fn show(v Value) string {
	return match v.kind() {
		.null {
			'null'
		}
		.bool {
			v.as_bool().str()
		}
		.int {
			v.as_int().str()
		}
		.float {
			v.as_f64().str()
		}
		.string {
			'"' + v.as_string() + '"'
		}
		.array {
			mut parts := []string{}
			for i in 0 .. v.len() {
				parts << show(v.at(i))
			}
			'[' + parts.join(',') + ']'
		}
		.object {
			mut parts := []string{}
			for i in 0 .. v.len() {
				parts << '"' + v.key(i) + '":' + show(v.value(i))
			}
			'{' + parts.join(',') + '}'
		}
	}
}

fn parsed(mut d Doc, src string) Value {
	return d.parse(src.bytes()) or { panic('not JSON: ' + src) }
}

fn test_new_values() {
	mut d := Doc{}
	assert show(d.new_null()) == 'null'
	assert show(d.new_bool(true)) == 'true'
	assert show(d.new_bool(false)) == 'false'
	assert d.new_int(-9223372036854775807 - 1).as_int() == -9223372036854775807 - 1
	assert d.new_float(1.5).as_f64() == 1.5
	assert d.new_float(1.5).kind() == .float
	nan := d.new_float(0.0 / zero())
	assert nan.kind() == .null
	assert d.new_float(1.0 / zero()).kind() == .null
	assert show(d.new_string('')) == '""'
	assert show(d.new_array()) == '[]'
	assert show(d.new_object()) == '{}'
}

fn zero() f64 {
	return 0
}

fn test_build_from_nothing() {
	mut d := Doc{}
	root := d.new_object()
	assert root.set('a', d.new_int(1))
	list := d.new_array()
	for i in 0 .. 10 {
		assert list.push(d.new_int(i))
	}
	assert root.set('list', list)
	assert root.set('b', d.new_bool(true))
	assert show(root) == '{"a":1,"list":[0,1,2,3,4,5,6,7,8,9],"b":true}'
	assert root.doc() == &d
}

fn test_set_replaces_or_appends() {
	mut d := Doc{}
	root := parsed(mut d, '{"a":1,"b":{"c":2},"a":3}')
	mut doc := root.doc()
	assert root.set('a', doc.new_string('x'))
	// the first "a" is replaced where it is; the duplicate parse kept is removed
	assert show(root) == '{"a":"x","b":{"c":2}}'
	assert root.get('a')?.as_string() == 'x'
	assert root.set('new', doc.new_null())
	assert show(root) == '{"a":"x","b":{"c":2},"new":null}'
	// keys compare decoded and exactly
	esc := parsed(mut d, '{"\\u006b":1,"K":2,"kk":3,"k ":4,"k":5}')
	assert esc.set('k', d.new_int(9))
	assert show(esc) == '{"k":9,"K":2,"kk":3,"k ":4}'
	root2 := parsed(mut d, '{"a":1,"b":{"c":2},"a":3}')
	doc = root2.doc()
	assert root2.set('a', doc.new_string('x'))
	assert root2.set('new', doc.new_null())
	// nested: an object inside, appended to many times, moves and keeps its members
	b := root2.get('b')?
	for i in 0 .. 20 {
		assert b.set('k' + i.str(), doc.new_int(i))
	}
	assert b.len() == 21
	assert b.get('c')?.as_int() == 2
	assert b.get('k19')?.as_int() == 19
	assert root2.len() == 3
	assert show(root2).starts_with('{"a":"x","b":{"c":2,"k0":0,"k1":1,')
	assert show(root2).ends_with('"k19":19},"new":null}')
}

fn test_set_copies_the_name() {
	mut d := Doc{}
	root := parsed(mut d, '{}')
	mut name := []u8{len: 3, init: `k`}
	assert root.set(name.bytestr(), d.new_int(1))
	assert root.set(unsafe { tos(name.data, name.len) }, d.new_int(2))
	name[0] = `z` // the key in the document is a copy
	assert show(root) == '{"kkk":2}'
	// a key the document itself holds, while strs grows
	assert root.set(root.key(0) + '!', d.new_string('long'.repeat(100)))
	assert root.key(1) == 'kkk!'
}

fn test_delete() {
	mut d := Doc{}
	root := parsed(mut d, '{"a":1,"b":2,"a":3,"c":4}')
	assert !root.delete('missing')
	assert show(root) == '{"a":1,"b":2,"a":3,"c":4}'
	assert root.delete('a') // every "a"
	assert show(root) == '{"b":2,"c":4}'
	assert root.get('a') == none
	assert root.delete('c')
	assert root.delete('b')
	assert show(root) == '{}'
	assert !root.delete('b')
	// the room freed is used again
	assert root.set('z', d.new_int(9))
	assert show(root) == '{"z":9}'
}

fn test_array_changes() {
	mut d := Doc{}
	root := parsed(mut d, '[[1,2,3],"s"]')
	a := root.at(0)
	assert a.set_at(1, d.new_string('two'))
	assert show(a) == '[1,"two",3]'
	assert a.insert(0, d.new_int(0))
	assert a.insert(4, d.new_int(4)) // at len: appends
	assert a.insert(2, d.new_bool(false))
	assert show(a) == '[0,1,false,"two",3,4]'
	assert a.remove(2)
	assert a.remove(0)
	assert a.remove(a.len() - 1)
	assert show(a) == '[1,"two",3]'
	assert a.push(d.new_null())
	assert show(root) == '[[1,"two",3,null],"s"]'
	for a.len() > 0 {
		assert a.remove(0)
	}
	assert show(root) == '[[],"s"]'
	assert a.push(d.new_int(5))
	// the root's run is last in kids, so it grows in place
	assert root.push(d.new_int(6))
	assert show(root) == '[[5],"s",6]'
}

fn test_out_of_range_and_wrong_kind_change_nothing() {
	mut d := Doc{}
	root := parsed(mut d, '{"a":[1,2],"s":"x","n":1}')
	a := root.get('a')?
	x := d.new_int(9)
	assert !a.set_at(-1, x)
	assert !a.set_at(2, x)
	assert !a.insert(-1, x)
	assert !a.insert(3, x)
	assert !a.remove(-1)
	assert !a.remove(2)
	assert !root.push(x) // not an array
	assert !root.remove(0)
	assert !root.set_at(0, x)
	assert !a.set('k', x) // not an object
	assert !a.delete('k')
	s := root.get('s')?
	assert !s.set('k', x)
	assert !s.push(x)
	assert !root.get('n')?.insert(0, x)
	assert show(root) == '{"a":[1,2],"s":"x","n":1}'
}

fn test_refuses_cycles_and_other_documents() {
	mut d := Doc{}
	root := parsed(mut d, '{"a":{"b":[1]}}')
	a := root.get('a')?
	b := a.get('b')?
	assert !root.set('self', root)
	assert !b.push(b)
	assert !b.push(root) // root holds b
	assert !b.insert(0, a)
	assert !b.set_at(0, a)
	assert !a.set('up', root)
	mut other := Doc{}
	assert !b.push(other.new_int(1))
	assert !b.push(Value{})
	assert show(root) == '{"a":{"b":[1]}}'
	// a value in two places is shared
	both := d.new_array()
	assert root.set('x', both)
	assert root.set('y', both)
	assert both.push(d.new_int(1))
	assert show(root) == '{"a":{"b":[1]},"x":[1],"y":[1]}'
}

fn test_values_stay_valid_across_growth() {
	mut d := Doc{}
	root := parsed(mut d, '{"keep":"a\\nb","list":[1,2]}')
	keep := root.get('keep')?
	list := root.get('list')?
	for i in 0 .. 1000 {
		assert list.push(d.new_string('item'))
		assert root.set('k' + i.str(), d.new_int(i))
	}
	assert keep.as_string() == 'a\nb'
	assert list.len() == 1002
	assert list.at(1).as_int() == 2
	assert list.at(1001).as_string() == 'item'
	assert root.len() == 1002
}

fn test_parse_again_resets_changes() {
	mut d := Doc{}
	root := parsed(mut d, '[1]')
	for _ in 0 .. 100 {
		assert root.push(d.new_string('xxxxxxxx'))
	}
	again := parsed(mut d, '[1,[2]]')
	assert show(again) == '[1,[2]]'
	assert again.at(1).push(d.new_int(3))
	assert show(again) == '[1,[2,3]]'
}

fn test_reused_doc_does_not_allocate_once_warm() {
	mut d := Doc{}
	src := '{"a":[1,2,3],"b":{"c":"d\\u00e9"}}'.bytes()
	edit := fn (mut d Doc, src []u8) {
		root := d.parse(src) or { panic('parse') }
		a := root.get('a') or { panic('a') }
		_ = a.push(d.new_int(4))
		_ = a.insert(0, d.new_string('zero'))
		_ = a.remove(1)
		_ = root.set('e', d.new_object())
		_ = root.delete('b')
		_ = root.get('e') or { panic('e') }.set('f', d.new_float(2.5))
	}
	for _ in 0 .. 3 {
		edit(mut d, src)
	}
	before := gc_heap_usage().bytes_since_gc
	for _ in 0 .. 1000 {
		edit(mut d, src)
	}
	assert gc_heap_usage().bytes_since_gc == before
}
