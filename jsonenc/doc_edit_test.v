module jsonenc

import viltrum.jsondoc

// Changed documents written back (jsondoc edit.v). No floats here, so it runs on every
// OS, unlike doc_test.v.

fn write(v jsondoc.Value) string {
	mut out := []u8{}
	encode_into(mut out, v)
	return out.bytestr()
}

fn test_changed_doc_writes_back() {
	mut d := jsondoc.Doc{}
	root := d.parse(r'{"s":"a\"b\\c\n","list":[1,2],"drop":true}'.bytes()) or { panic('parse') }
	assert root.set('t', d.new_string('tab\there "q" é'))
	assert root.delete('drop')
	list := root.get('list') or { panic('list') }
	assert list.insert(1, d.new_object())
	assert list.push(d.new_null())
	assert write(root) == r'{"s":"a\"b\\c\n","list":[1,{},2,null],"t":"tab\there \"q\" é"}'
	// a Doc built from nothing
	mut b := jsondoc.Doc{}
	o := b.new_object()
	assert o.set('n', b.new_int(-3))
	assert o.set('ok', b.new_bool(true))
	assert o.set('empty', b.new_string(''))
	assert write(o) == '{"n":-3,"ok":true,"empty":""}'
}

// set_k sets member "k" to k on every object at every depth (HttpArena #2027).
fn set_k(mut d jsondoc.Doc, v jsondoc.Value, k i64) {
	match v.kind() {
		.object {
			_ = v.set('k', d.new_int(k))
			for i in 0 .. v.len() {
				set_k(mut d, v.value(i), k)
			}
		}
		.array {
			for i in 0 .. v.len() {
				set_k(mut d, v.at(i), k)
			}
		}
		else {}
	}
}

// rotate reverses every array, then rotates it right by k: each side of the cut at
// k mod n reversed in place, as the json profile does.
fn rotate(v jsondoc.Value, k i64) {
	n := v.len()
	if v.kind() == .object {
		for i in 0 .. n {
			rotate(v.value(i), k)
		}
	}
	if v.kind() != .array {
		return
	}
	for i in 0 .. n {
		rotate(v.at(i), k)
	}
	if n > 1 {
		r := int(k % i64(n))
		flip(v, 0, r)
		flip(v, r, n)
	}
}

fn flip(v jsondoc.Value, from int, to int) {
	mut i := from
	mut j := to - 1
	for i < j {
		assert v.swap(i, j)
		i++
		j--
	}
}

fn arena_json(mut d jsondoc.Doc, src []u8, k i64, mut out []u8) {
	root := d.parse(src) or { panic('parse') }
	set_k(mut d, root, k)
	rotate(root, k)
	out.clear()
	encode_into(mut out, root)
}

fn test_set_k_everywhere_then_reorder() {
	// an existing k of each type (string, object, array, null), a k written as an escape,
	// and keys that are not k ("K", "k ", "kk")
	esc_k := '"\\u006b"' // "k" as a JSON escape
	src := (r'{"a":[{"k":"str"},{"x":1}],' + esc_k +
		r':{"k":[1]},"b":{"c":[null,{"k":null}],"k ":0,"K":[],"kk":1},"d":[[{"y":[1,2,3],"k":[9,8]}]],"s":"q\"\n"}').bytes()
	assert src.bytestr().contains('\\u006b')
	mut d := jsondoc.Doc{}
	mut out := []u8{}
	arena_json(mut d, src, 2, mut out)
	assert out.bytestr() == r'{"a":[{"x":1,"k":2},{"k":2}],"k":2,"b":{"c":[{"k":2},null],"k ":0,"K":[],"kk":1,"k":2},"d":[[{"y":[2,1,3],"k":2}]],"s":"q\"\n"}'
	// the root alone, and a scalar root, which has no object to change
	arena_json(mut d, '{}'.bytes(), 7, mut out)
	assert out.bytestr() == '{"k":7}'
	arena_json(mut d, '[1,2,3]'.bytes(), 1, mut out)
	assert out.bytestr() == '[1,3,2]'
	arena_json(mut d, '"k"'.bytes(), 1, mut out)
	assert out.bytestr() == '"k"'
	// a warm Doc does it without allocating, appends included
	for _ in 0 .. 3 {
		arena_json(mut d, src, 3, mut out)
	}
	before := gc_heap_usage().bytes_since_gc
	for _ in 0 .. 1000 {
		arena_json(mut d, src, 3, mut out)
	}
	assert gc_heap_usage().bytes_since_gc == before
}
