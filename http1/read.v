module http1

import strconv

// Typed input in one call, for handlers that would rather not read fields one by one:
//
//	mut issue := NewIssue{}
//	c.read_json(mut issue) or { return }
//
// Each read fills a struct from the request; fields the request leaves out keep the
// values the struct had, so defaults go where it is made. When the request does not
// fit, it answers 400 with what was wrong (`title: expected a string, got int`) and
// returns the error, so the handler only has to return. Nothing here runs unless a
// handler calls it; the strings it fills in are copies, safe to keep after the request.
// The struct is an argument, not a type parameter (`c.read_json[T]()`): V master does
// not resolve an explicit type argument on a method called through an alias such as
// viltrum.Ctx.

// read_json fills out from the JSON body: fields by name or @[json: 'name'], nested
// structs and arrays too (see jsondoc.Value.decode).
pub fn (mut c Context) read_json[T](mut out T) ! {
	v := c.body_json() or {
		c.text(400, 'the body is not JSON')
		return error('the body is not JSON')
	}
	v.decode(mut out) or {
		c.text(400, err.msg())
		return err
	}
}

// read_query fills out's fields from the query string, each from the parameter of its
// name: strings, bools (true, false, 1, 0, on, off), integers and floats.
pub fn (mut c Context) read_query[T](mut out T) ! {
	c.read_pairs(mut out, .query)!
}

// read_form fills out's fields from a urlencoded or multipart form body, as read_query
// does from the query string.
pub fn (mut c Context) read_form[T](mut out T) ! {
	c.read_pairs(mut out, .form)!
}

// read_params fills out's fields from the route's parameters (`/issues/:id` sets id),
// as read_query does from the query string.
pub fn (mut c Context) read_params[T](mut out T) ! {
	c.read_pairs(mut out, .params)!
}

enum PairSource {
	query
	form
	params
}

// shortcut: fields are matched by their own name and only scalars are read, no arrays
// (repeated keys) or nested structs; add them when someone needs them.
fn (mut c Context) read_pairs[T](mut out T, src PairSource) ! {
	$for field in T.fields {
		// name, not field.name, in the or block: V 0.5.2 does not declare field inside it
		name := field.name
		if 'skip' !in field.attrs {
			// if, not a match expression: V 0.5.2 miscompiles a match of options in $for
			mut raw := ?string(none)
			if src == .query {
				raw = c.query_param(name)
			} else if src == .form {
				raw = c.form_value(name)
			} else {
				raw = c.param(name)
			}
			if s := raw {
				scalar(mut out.$(field.name), s) or {
					msg := '${name}: ${err.msg()}' // cold: an error
					c.text(400, msg)
					return error(msg)
				}
			}
		}
	}
}

fn scalar[T](mut out T, s string) ! {
	$if T is string {
		out = s.clone() // cold: read copies, so the value outlives the request
	} $else $if T is bool {
		out = match s {
			'true', '1', 'on' { true }
			'false', '0', 'off' { false }
			else { return error('expected true or false') }
		}
	} $else $if T is $int {
		n := parse_i64(s) or { return error('expected an integer') }
		x := T(n)
		if i64(x) != n || (n < 0 && x > 0) {
			return error('integer out of range')
		}
		out = x
	} $else $if T is $float {
		out = T(strconv.atof64(s) or { return error('expected a number') })
	} $else {
		return error('unsupported field type ${T.name}') // cold: an error
	}
}
