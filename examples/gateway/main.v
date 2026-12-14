module main

import os
import viltrum
import x.json2

// A gateway: /profile/:id asks the users service at UPSTREAM for /users/:id with c.fetch
// and answers with the user's name, or 502 when the service does not answer
// (docs/client.md). The users service is this same app unless UPSTREAM says otherwise.

struct User {
	id   int
	name string
}

const users = [User{1, 'ada'}, User{2, 'linus'}]

fn main() {
	mut app := viltrum.new()
	// resolved once, here: declare every upstream before listen
	upstream := app.upstream(os.getenv_opt('UPSTREAM') or { 'http://127.0.0.1:8090' }, viltrum.UpstreamOptions{}) or {
		panic(err)
	}

	// the users service
	app.get('/users/:id', fn (mut c viltrum.Ctx) {
		id := c.param_int('id') or { 0 }
		for u in users {
			if u.id == id {
				c.json(200, u)
				return
			}
		}
		c.text(404, 'no such user\n')
	})

	// the gateway: the worker serves other requests until the reply is in
	app.get('/profile/:id', fn [upstream] (mut c viltrum.Ctx) {
		id := c.param_int('id') or {
			c.text(400, 'bad id\n')
			return
		}
		// the target is built from the checked id, not passed through from c.path()
		c.fetch(upstream, .get, '/users/${id}', on_user, u64(id))
	})
	app.listen('127.0.0.1:8090') or { panic(err) }
}

// on_user runs when the reply is in. The request is gone by now: the id comes in arg.
fn on_user(mut c viltrum.Ctx, id u64) {
	r := c.fetched()
	if r.err != .none {
		c.text(502, 'users service: ${r.err}\n')
		return
	}
	if r.status != 200 {
		c.text(r.status, 'no user ${id}\n')
		return
	}
	u := json2.decode[User](r.body.bytestr()) or {
		c.text(502, 'users service: bad reply\n')
		return
	}
	c.text(200, '${u.name}\n')
}
