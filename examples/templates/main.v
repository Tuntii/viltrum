module main

import viltrum

// HTML pages from Mustache templates (docs/templates.md): page.html lists the items,
// item.html shows one. Both are parsed once, at startup; c.render fills them per request
// and HTML-escapes every {{field}}, so the note of item 3 comes out as text, not a script.

struct Item {
	id    int
	name  string
	price int
	note  string
}

struct ListPage {
	title string
	items []Item
}

const items = [
	Item{1, 'Tea & cake', 4, 'Earl Grey and a slice of lemon cake.'},
	Item{2, 'Coffee', 3, 'Black, no sugar.'},
	Item{3, 'Mystery box', 9, '<script>alert("pwned")</script>'},
]

const page = viltrum.parse_template($embed_file('page.html').to_string()) or { panic(err) }
const item = viltrum.parse_template($embed_file('item.html').to_string()) or { panic(err) }

fn build_app() &viltrum.App {
	mut app := viltrum.new()
	app.get('/', fn (mut c viltrum.Ctx) {
		c.render(200, page, ListPage{
			title: 'Shop'
			items: items
		})
	})
	app.get('/items/:id', fn (mut c viltrum.Ctx) {
		id := c.param_int('id') or { 0 }
		for it in items {
			if it.id == id {
				c.render(200, item, it)
				return
			}
		}
		c.text(404, 'no such item\n')
	})
	return app
}

fn main() {
	app := build_app()
	app.listen('127.0.0.1:8087') or { panic(err) }
}
