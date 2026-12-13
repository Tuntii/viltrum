module jsondoc

// decode fills out from the value: struct fields from object members by name (or the
// field's @[json: 'name']; @[skip] leaves a field alone), arrays item by item, strings,
// numbers and bools as they are. A member that is missing or null leaves its field as
// it was; an unknown member is ignored. The error names where the value did not fit,
// such as `tags[2]: expected a string`. Strings are copied, so out outlives the Doc.
// shortcut: no option, map, enum or sum type fields; add them when someone needs them.
pub fn (v Value) decode[T](mut out T) ! {
	decode_value(v, mut out, '')!
}

fn decode_value[T](v Value, mut out T, path string) ! {
	k := v.kind()
	$if T is string {
		if k != .string {
			return mismatch(path, 'a string', k)
		}
		out = v.as_string().clone() // cold: decode copies, so the value outlives the Doc
	} $else $if T is bool {
		if k != .bool {
			return mismatch(path, 'true or false', k)
		}
		out = v.as_bool()
	} $else $if T is $int {
		if k != .int {
			return mismatch(path, 'an integer', k)
		}
		n := v.as_int()
		x := T(n)
		// it must convert back to the same number, and an unsigned type takes no sign
		if i64(x) != n || (n < 0 && x > 0) {
			return error(at(path, 'integer out of range'))
		}
		out = x
	} $else $if T is $float {
		if k != .int && k != .float {
			return mismatch(path, 'a number', k)
		}
		out = T(v.as_f64())
	} $else $if T is $array {
		if k != .array {
			return mismatch(path, 'an array', k)
		}
		decode_array(v, mut out, path)!
	} $else $if T is $struct {
		if k != .object {
			return mismatch(path, 'an object', k)
		}
		$for field in T.fields {
			name, skip := json_name(field.name, field.attrs)
			if !skip {
				if fv := v.get(name) {
					if fv.kind() != .null {
						decode_value(fv, mut out.$(field.name), if path == '' {
							name
						} else {
							path + '.' + name // cold: only on the field path, decode is opt-in
						})!
					}
				}
			}
		}
	} $else {
		return error(at(path, 'unsupported field type ${T.name}')) // cold: an error
	}
}

fn decode_array[E](v Value, mut out []E, path string) ! {
	n := v.len()
	mut items := []E{len: n} // cold: decode builds what it returns
	for i in 0 .. n {
		decode_value(v.at(i), mut items[i], '${path}[${i}]')! // cold: decode is opt-in
	}
	unsafe {
		out = items // items is new and not kept, so no copy is needed
	}
}

// json_name is a field's member name and whether @[skip] leaves it out, read as
// jsonenc reads them for writing.
fn json_name(name string, attrs []string) (string, bool) {
	mut key := name
	for a in attrs {
		if a == 'skip' {
			return name, true
		}
		if a.starts_with('json:') {
			key = a[5..].trim(' ') // cold: attributes, not request data
			if key.len > 1 && (key[0] == `'` || key[0] == `"`) && key[key.len - 1] == key[0] {
				key = key[1..key.len - 1] // cold: attributes, not request data
			}
			if key == '-' {
				return name, true
			}
		}
	}
	return key, false
}

fn mismatch(path string, want string, got Kind) IError {
	return error(at(path, 'expected ${want}, got ${got}')) // cold: an error
}

fn at(path string, msg string) string {
	return if path == '' { msg } else { '${path}: ${msg}' } // cold: an error
}
