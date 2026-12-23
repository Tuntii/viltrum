module jsondoc

// Decoding an object into a map is bounded at max_decoded_map_keys members, so one object
// cannot cost the map an unbounded amount of work. These check the bound with plain keys.

fn object_of(keys []string) string {
	mut parts := []string{cap: keys.len}
	for key in keys {
		parts << '"${key}":1'
	}
	return '{' + parts.join(',') + '}'
}

fn decode_object_to_map(src string) !map[string]int {
	mut d := Doc{}
	v := d.parse(src.bytes()) or { return error('not JSON') }
	mut m := map[string]int{}
	v.decode(mut m)!
	return m
}

// An object past the limit is refused.
fn test_too_many_keys_are_refused() {
	keys := []string{len: max_decoded_map_keys + 1, init: 'user-${index}'}
	if _ := decode_object_to_map(object_of(keys)) {
		assert false, 'decoded an over-limit object'
	}
}

// An object at the limit still decodes.
fn test_keys_at_the_limit_decode() {
	keys := []string{len: max_decoded_map_keys, init: 'user-${index}'}
	m := decode_object_to_map(object_of(keys))!
	assert m.len == max_decoded_map_keys
	assert m['user-0'] == 1
	assert m['user-${max_decoded_map_keys - 1}'] == 1
}
