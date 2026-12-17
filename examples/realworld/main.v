module main

import crypto.bcrypt
import crypto.hmac
import crypto.sha256
import encoding.base64
import os
import time
import viltrum
import viltrum.jsondoc
import x.json2

// The RealWorld ("Conduit") backend API (https://realworld-docs.netlify.app/) on Postgres,
// through viltrum's own client (docs/postgres.md). A query callback gets back only a u64
// and no transaction spans two callbacks, so each endpoint is one SQL statement: a write
// and the read that answers it go together in a WITH. The tables are in schema.sql.

const secret = os.getenv_opt('JWT_SECRET') or { 'dev-secret-change-me' }
const token_ttl = 30 * 24 * 3600
const jwt_header = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9' // {"alg":"HS256","typ":"JWT"}

// Replies. A @[raw] field is JSON text from Postgres (to_json, array_to_json), written as
// it is; empty, which is how SQL NULL reads, it writes null.

struct User {
	email    string
	token    string
	username string
	bio      string @[raw]
	image    string @[raw]
}

struct UserReply {
	user User
}

struct Profile {
	username  string
	bio       string @[raw]
	image     string @[raw]
	following bool
}

struct ProfileReply {
	profile Profile
}

struct Article {
	slug            string
	title           string
	description     string
	body            string @[omitempty] // lists leave it out (the spec since 2024-08)
	tag_list        string @[json: 'tagList'; raw]
	created_at      string @[json: 'createdAt']
	updated_at      string @[json: 'updatedAt']
	favorited       bool
	favorites_count i64 @[json: 'favoritesCount']
	author          Profile
}

struct ArticleReply {
	article Article
}

struct ArticlesReply {
mut:
	articles       []Article
	articles_count i64 @[json: 'articlesCount']
}

struct Comment {
	id         i64
	created_at string @[json: 'createdAt']
	updated_at string @[json: 'updatedAt']
	body       string
	author     Profile
}

struct CommentReply {
	comment Comment
}

struct CommentsReply {
mut:
	comments []Comment
}

struct TagsReply {
	tags string @[raw]
}

// Requests. Updates read the body with c.body_json instead: there a member left out
// keeps its column and a null clears it, which a struct cannot tell apart.

struct Signup {
	username string
	email    string
	password string
}

struct SignupRequest {
	user Signup
}

struct Credentials {
	email    string
	password string
}

struct LoginRequest {
	user Credentials
}

struct NewArticle {
	title       string
	description string
	body        string
	tag_list    []string @[json: 'tagList']
}

struct NewArticleRequest {
	article NewArticle
}

struct NewComment {
	body string
}

struct NewCommentRequest {
	comment NewComment
}

struct ListQuery {
	tag       ?string
	author    ?string
	favorited ?string
	limit     int = 20
	offset    int
}

// SQL. $1 is always the user the token names, 0 for nobody.

const user_cols = 'id, email, username, to_json(bio), to_json(image)'
const follows_u = 'EXISTS (SELECT 1 FROM follows WHERE follower_id = $1 AND followee_id = u.id)'

// user u as a profile, following: whether $1 follows them
const profile_cols = 'u.username, to_json(u.bio), to_json(u.image), ${follows_u}'

// article_cols selects article a by u (14 columns); fav and favs are favorited and
// favoritesCount. A statement does not see its own writes, so the ones that change them
// pass what they wrote, as follow and unfollow do for following.
fn article_cols(body string, fav string, favs string) string {
	return 'a.slug, a.title, a.description, ${body}, array_to_json(a.tags), iso(a.created_at), iso(a.updated_at), ${fav}, ${favs}, ${profile_cols}'
}

const fav_mine = 'EXISTS (SELECT 1 FROM favorites WHERE article_id = a.id AND user_id = $1)'
const fav_count = '(SELECT count(*) FROM favorites WHERE article_id = a.id)'
const article_full = article_cols('a.body', fav_mine, fav_count)
const article_listed = article_cols('NULL', fav_mine, fav_count)
const article_faved = article_cols('a.body', 'true', fav_count + ' + (SELECT count(*) FROM f)')
const article_unfaved = article_cols('a.body', 'false', fav_count + ' - (SELECT count(*) FROM f)')
const by_author = 'JOIN users u ON u.id = a.author_id'
const comment_cols = 'c.id, iso(c.created_at), iso(c.updated_at), c.body, ${profile_cols}'
// $5, the tagList as JSON, as an array in the order given
const tags_from = 'ARRAY(SELECT tag FROM json_array_elements_text($5::json) WITH ORDINALITY x(tag, n) ORDER BY n)'

const sql_register = 'INSERT INTO users (email, username, password) VALUES ($1, $2, $3) RETURNING ${user_cols}'
const sql_login = 'SELECT ${user_cols}, password FROM users WHERE email = $1'
const sql_current = 'SELECT ${user_cols} FROM users WHERE id = $1'
// a set bio or image that is '' (or null) becomes NULL
const sql_update_user = "UPDATE users SET email = coalesce($2::text, email), username = coalesce($3::text, username),
	password = coalesce($4::text, password),
	bio = CASE WHEN $5::bool THEN nullif($6::text, '') ELSE bio END,
	image = CASE WHEN $7::bool THEN nullif($8::text, '') ELSE image END
	WHERE id = $1 RETURNING ${user_cols}"
const sql_profile = 'SELECT ${profile_cols} FROM users u WHERE username = $2'
const sql_follow = 'WITH u AS (SELECT * FROM users WHERE username = $2),
	f AS (INSERT INTO follows SELECT $1::bigint, id FROM u ON CONFLICT DO NOTHING)
	SELECT u.username, to_json(u.bio), to_json(u.image), true FROM u'

const sql_unfollow = 'WITH u AS (SELECT * FROM users WHERE username = $2),
	f AS (DELETE FROM follows WHERE follower_id = $1 AND followee_id IN (SELECT id FROM u))
	SELECT u.username, to_json(u.bio), to_json(u.image), false FROM u'

// rows of the total and an article; the total is taken before the page, so a page past
// the end still has it, in one row with a NULL article
const sql_articles = 'WITH m AS (SELECT * FROM articles a
	WHERE ($2::text IS NULL OR a.tags @> ARRAY[$2::text])
	AND ($3::text IS NULL OR a.author_id IN (SELECT id FROM users WHERE username = $3))
	AND ($4::text IS NULL OR a.id IN (SELECT article_id FROM favorites JOIN users ON id = user_id WHERE username = $4))
	AND (NOT $7::bool OR a.author_id IN (SELECT followee_id FROM follows WHERE follower_id = $1)))
	SELECT n.total, p.* FROM (SELECT count(*) AS total FROM m) n
	LEFT JOIN LATERAL (SELECT ${article_listed}, a.id AS ord
	FROM m a ${by_author} ORDER BY a.id DESC LIMIT $5 OFFSET $6) p ON true ORDER BY p.ord DESC'
// single articles: a first column that says whether $1 may have it, then the article
const sql_article = 'SELECT true, ${article_full} FROM articles a ${by_author} WHERE a.slug = $2'
const sql_create_article = 'WITH a AS (INSERT INTO articles (title, description, body, tags, author_id)
	VALUES ($2, $3, $4, ${tags_from}, $1) RETURNING *)
	SELECT true, ${article_full} FROM a ${by_author}'
const sql_update_article = 'WITH t AS (SELECT id, author_id FROM articles WHERE slug = $2),
	a AS (UPDATE articles SET title = coalesce($3::text, title),
	description = coalesce($4::text, description), body = coalesce($6::text, body),
	tags = CASE WHEN $5::json IS NULL THEN tags ELSE ${tags_from} END, updated_at = now()
	WHERE id IN (SELECT id FROM t WHERE author_id = $1) RETURNING *)
	SELECT t.author_id = $1, p.* FROM t LEFT JOIN (SELECT ${article_full} FROM a ${by_author}) p ON true'
const sql_favorite = 'WITH a AS (SELECT * FROM articles WHERE slug = $2),
	f AS (INSERT INTO favorites SELECT $1::bigint, id FROM a ON CONFLICT DO NOTHING RETURNING 1)
	SELECT true, ${article_faved} FROM a ${by_author}'
const sql_unfavorite = 'WITH a AS (SELECT * FROM articles WHERE slug = $2),
	f AS (DELETE FROM favorites WHERE user_id = $1 AND article_id IN (SELECT id FROM a) RETURNING 1)
	SELECT true, ${article_unfaved} FROM a ${by_author}'
// deletes: no row is no such article, NULL no such comment on it, else whether $1 wrote it
const sql_delete_article = 'WITH t AS (SELECT id, author_id FROM articles WHERE slug = $2),
	d AS (DELETE FROM articles WHERE id IN (SELECT id FROM t WHERE author_id = $1))
	SELECT author_id = $1 FROM t'

const sql_delete_comment = 'WITH a AS (SELECT id FROM articles WHERE slug = $2),
	c AS (SELECT id, author_id FROM comments WHERE id = $3 AND article_id IN (SELECT id FROM a)),
	d AS (DELETE FROM comments WHERE id IN (SELECT id FROM c WHERE author_id = $1))
	SELECT (SELECT author_id = $1 FROM c) FROM a'

// one row with a NULL comment when the article has none
const sql_comments = 'SELECT ${comment_cols} FROM articles a
	LEFT JOIN comments c ON c.article_id = a.id LEFT JOIN users u ON u.id = c.author_id
	WHERE a.slug = $2 ORDER BY c.id'
const sql_add_comment = 'WITH c AS (INSERT INTO comments (body, article_id, author_id)
	SELECT $3::text, id, $1::bigint FROM articles WHERE slug = $2 RETURNING *)
	SELECT ${comment_cols} FROM c JOIN users u ON u.id = c.author_id'
const sql_tags = 'SELECT coalesce(json_agg(DISTINCT t ORDER BY t), json_build_array()) FROM articles, unnest(tags) t'

struct Queries {
	register       viltrum.Statement
	login          viltrum.Statement
	current        viltrum.Statement
	update_user    viltrum.Statement
	profile        viltrum.Statement
	follow         viltrum.Statement
	unfollow       viltrum.Statement
	articles       viltrum.Statement
	article        viltrum.Statement
	create_article viltrum.Statement
	update_article viltrum.Statement
	delete_article viltrum.Statement
	favorite       viltrum.Statement
	unfavorite     viltrum.Statement
	comments       viltrum.Statement
	add_comment    viltrum.Statement
	delete_comment viltrum.Statement
	tags           viltrum.Statement
}

fn prepare(mut app viltrum.App, db viltrum.Postgres) !Queries {
	return Queries{
		register:       app.prepare(db, sql_register)!
		login:          app.prepare(db, sql_login)!
		current:        app.prepare(db, sql_current)!
		update_user:    app.prepare(db, sql_update_user)!
		profile:        app.prepare(db, sql_profile)!
		follow:         app.prepare(db, sql_follow)!
		unfollow:       app.prepare(db, sql_unfollow)!
		articles:       app.prepare(db, sql_articles)!
		article:        app.prepare(db, sql_article)!
		create_article: app.prepare(db, sql_create_article)!
		update_article: app.prepare(db, sql_update_article)!
		delete_article: app.prepare(db, sql_delete_article)!
		favorite:       app.prepare(db, sql_favorite)!
		unfavorite:     app.prepare(db, sql_unfavorite)!
		comments:       app.prepare(db, sql_comments)!
		add_comment:    app.prepare(db, sql_add_comment)!
		delete_comment: app.prepare(db, sql_delete_comment)!
		tags:           app.prepare(db, sql_tags)!
	}
}

fn build_app(db_url string) !&viltrum.App {
	mut app := viltrum.new()
	q := prepare(mut app, app.postgres(db_url, viltrum.PgOptions{})!)!
	mut api := app.group('/api')

	api.post('/users', fn [q] (mut c viltrum.Ctx) {
		mut req := SignupRequest{}
		c.read_json(mut req) or { return }
		u := req.user
		if blank(mut c, 'username', u.username) || blank(mut c, 'email', u.email)
			|| bad_email(mut c, u.email) || bad_password(mut c, u.password) {
			return
		}
		hash := bcrypt.generate_from_password(u.password.bytes(), bcrypt.default_cost) or {
			fail(mut c, 500, 'password', 'could not be hashed')
			return
		}
		c.bind_str(u.email)
		c.bind_str(u.username)
		c.bind_str(hash)
		c.db_query(q.register, on_user, 201)
	})
	api.post('/users/login', fn [q] (mut c viltrum.Ctx) {
		mut req := LoginRequest{}
		c.read_json(mut req) or { return }
		u := req.user
		if blank(mut c, 'email', u.email) || bad_email(mut c, u.email)
			|| blank(mut c, 'password', u.password) {
			return
		}
		c.bind_str(u.email)
		// on_login needs the password after the request is gone: arg points at a copy,
		// which the GC keeps, as it scans the connection that holds arg
		c.db_query(q.login, on_login, u64(voidptr(&Credentials{
			password: u.password
		})))
	})
	api.get('/user', fn [q] (mut c viltrum.Ctx) {
		uid := auth(mut c) or { return }
		c.bind_int(uid)
		c.db_query(q.current, on_user, 200)
	})
	api.put('/user', fn [q] (mut c viltrum.Ctx) {
		uid := auth(mut c) or { return }
		u := member_object(mut c, 'user') or { return }
		email := member(u, 'email')
		username := member(u, 'username')
		password := member(u, 'password')
		if blank_if_set(mut c, 'email', email) || blank_if_set(mut c, 'username', username) {
			return
		}
		if e := email {
			if bad_email(mut c, e) {
				return
			}
		}
		mut hash := ?string(none)
		if p := password {
			if bad_password(mut c, p) {
				return
			}
			hash = bcrypt.generate_from_password(p.bytes(), bcrypt.default_cost) or {
				fail(mut c, 500, 'password', 'could not be hashed')
				return
			}
		}
		bio := member(u, 'bio')
		image := member(u, 'image')
		c.bind_int(uid)
		bind_opt(mut c, email)
		bind_opt(mut c, username)
		bind_opt(mut c, hash)
		c.bind_bool(bio != none)
		bind_opt(mut c, bio)
		c.bind_bool(image != none)
		bind_opt(mut c, image)
		c.db_query(q.update_user, on_user, 200)
	})

	api.get('/profiles/:username', fn [q] (mut c viltrum.Ctx) {
		uid := viewer(mut c) or { return }
		query_name(mut c, uid, 'username', q.profile, on_profile, 0)
	})
	api.post('/profiles/:username/follow', fn [q] (mut c viltrum.Ctx) {
		uid := auth(mut c) or { return }
		query_name(mut c, uid, 'username', q.follow, on_profile, 0)
	})
	api.delete('/profiles/:username/follow', fn [q] (mut c viltrum.Ctx) {
		uid := auth(mut c) or { return }
		query_name(mut c, uid, 'username', q.unfollow, on_profile, 0)
	})

	api.get('/articles', fn [q] (mut c viltrum.Ctx) {
		uid := viewer(mut c) or { return }
		list_articles(mut c, q.articles, uid, false)
	})
	api.get('/articles/feed', fn [q] (mut c viltrum.Ctx) {
		uid := auth(mut c) or { return }
		list_articles(mut c, q.articles, uid, true)
	})
	api.get('/articles/:slug', fn [q] (mut c viltrum.Ctx) {
		uid := viewer(mut c) or { return }
		query_name(mut c, uid, 'slug', q.article, on_article, 200)
	})
	api.post('/articles', fn [q] (mut c viltrum.Ctx) {
		uid := auth(mut c) or { return }
		mut req := NewArticleRequest{}
		c.read_json(mut req) or { return }
		a := req.article
		if blank(mut c, 'title', a.title) || blank(mut c, 'description', a.description)
			|| blank(mut c, 'body', a.body) {
			return
		}
		c.bind_int(uid)
		c.bind_str(a.title)
		c.bind_str(a.description)
		c.bind_str(a.body)
		c.bind_str(json2.encode(a.tag_list))
		c.db_query(q.create_article, on_article, 201)
	})
	api.put('/articles/:slug', fn [q] (mut c viltrum.Ctx) {
		uid := auth(mut c) or { return }
		a := member_object(mut c, 'article') or { return }
		title := member(a, 'title')
		description := member(a, 'description')
		body := member(a, 'body')
		if blank_if_set(mut c, 'title', title) || blank_if_set(mut c, 'description', description)
			|| blank_if_set(mut c, 'body', body) {
			return
		}
		mut tags := ?string(none)
		if t := a.get('tagList') {
			tags = tag_list(t) or {
				fail(mut c, 422, 'tagList', 'must be a list of strings')
				return
			}
		}
		c.bind_int(uid)
		c.bind_str(c.param('slug') or { '' })
		bind_opt(mut c, title)
		bind_opt(mut c, description)
		bind_opt(mut c, tags)
		bind_opt(mut c, body)
		c.db_query(q.update_article, on_article, 200)
	})
	api.delete('/articles/:slug', fn [q] (mut c viltrum.Ctx) {
		uid := auth(mut c) or { return }
		query_name(mut c, uid, 'slug', q.delete_article, on_deleted, 0)
	})
	api.post('/articles/:slug/favorite', fn [q] (mut c viltrum.Ctx) {
		uid := auth(mut c) or { return }
		query_name(mut c, uid, 'slug', q.favorite, on_article, 200)
	})
	api.delete('/articles/:slug/favorite', fn [q] (mut c viltrum.Ctx) {
		uid := auth(mut c) or { return }
		query_name(mut c, uid, 'slug', q.unfavorite, on_article, 200)
	})

	api.get('/articles/:slug/comments', fn [q] (mut c viltrum.Ctx) {
		uid := viewer(mut c) or { return }
		query_name(mut c, uid, 'slug', q.comments, on_comments, 200)
	})
	api.post('/articles/:slug/comments', fn [q] (mut c viltrum.Ctx) {
		uid := auth(mut c) or { return }
		mut req := NewCommentRequest{}
		c.read_json(mut req) or { return }
		if blank(mut c, 'body', req.comment.body) {
			return
		}
		c.bind_int(uid)
		c.bind_str(c.param('slug') or { '' })
		c.bind_str(req.comment.body)
		c.db_query(q.add_comment, on_comments, 201)
	})
	api.delete('/articles/:slug/comments/:id', fn [q] (mut c viltrum.Ctx) {
		uid := auth(mut c) or { return }
		id := c.param_int('id') or {
			fail(mut c, 404, 'comment', 'not found')
			return
		}
		c.bind_int(uid)
		c.bind_str(c.param('slug') or { '' })
		c.bind_int(id)
		c.db_query(q.delete_comment, on_deleted, 1)
	})

	api.get('/tags', fn [q] (mut c viltrum.Ctx) {
		c.db_query(q.tags, on_tags, 0)
	})
	return app
}

fn main() {
	app := build_app(os.getenv_opt('DATABASE_URL') or {
		'postgres://conduit:conduit@127.0.0.1:5432/conduit'
	}) or { panic(err) }
	app.listen('127.0.0.1:8088') or { panic(err) }
}

// Handler helpers.

// fail answers the spec's error shape: {"errors":{"email":["is invalid"]}}.
fn fail(mut c viltrum.Ctx, status int, field string, msg string) {
	c.json(status, {
		'errors': {
			field: [msg]
		}
	})
}

fn blank(mut c viltrum.Ctx, field string, s string) bool {
	if s.trim_space() == '' {
		fail(mut c, 422, field, "can't be blank")
		return true
	}
	return false
}

// blank_if_set is blank for a member an update may leave out.
fn blank_if_set(mut c viltrum.Ctx, field string, s ?string) bool {
	if v := s {
		return blank(mut c, field, v)
	}
	return false
}

fn bad_email(mut c viltrum.Ctx, s string) bool {
	at := s.index_u8(`@`)
	if at <= 0 || at == s.len - 1 || s.count('@') != 1 || s.contains(' ') {
		fail(mut c, 422, 'email', 'is invalid')
		return true
	}
	return false
}

// bad_password applies NIST 800-63B's length rules, which the spec's tests follow; bcrypt
// reads at most 72 bytes.
fn bad_password(mut c viltrum.Ctx, p string) bool {
	msg := if p == '' {
		"can't be blank"
	} else if p.len < 8 {
		'is too short (minimum is 8 characters)'
	} else if p.len > 72 {
		'is too long (maximum is 72 bytes)'
	} else {
		return false
	}
	fail(mut c, 422, 'password', msg)
	return true
}

// member_object is the object under name in the JSON body, or answers 422.
fn member_object(mut c viltrum.Ctx, name string) ?jsondoc.Value {
	doc := c.body_json() or {
		fail(mut c, 422, 'body', 'is not JSON')
		return none
	}
	if v := doc.get(name) {
		if v.kind() == .object {
			return v
		}
	}
	fail(mut c, 422, name, "can't be blank")
	return none
}

// member is o's string member name: none when it is left out, '' when it is null.
fn member(o jsondoc.Value, name string) ?string {
	v := o.get(name)?
	return v.as_string()
}

// tag_list is a tagList member as the JSON text Postgres takes; none if it is not a list
// of strings (null included).
fn tag_list(t jsondoc.Value) ?string {
	if t.kind() != .array {
		return none
	}
	mut tags := []string{cap: t.len()}
	for i in 0 .. t.len() {
		if t.at(i).kind() != .string {
			return none
		}
		tags << t.at(i).as_string()
	}
	return json2.encode(tags)
}

fn bind_opt(mut c viltrum.Ctx, s ?string) {
	if v := s {
		c.bind_str(v)
	} else {
		c.bind_null()
	}
}

// query_name runs stmt with the user and the route's parameter param.
fn query_name(mut c viltrum.Ctx, uid i64, param string, stmt viltrum.Statement, cb fn (mut c viltrum.Ctx, arg u64), arg u64) {
	c.bind_int(uid)
	c.bind_str(c.param(param) or { '' })
	c.db_query(stmt, cb, arg)
}

fn list_articles(mut c viltrum.Ctx, stmt viltrum.Statement, uid i64, feed bool) {
	mut f := ListQuery{}
	c.read_query(mut f) or { return }
	c.bind_int(uid)
	bind_opt(mut c, f.tag)
	bind_opt(mut c, f.author)
	bind_opt(mut c, f.favorited)
	c.bind_int(if f.limit < 0 || f.limit > 100 { 20 } else { f.limit })
	c.bind_int(if f.offset < 0 { 0 } else { f.offset })
	c.bind_bool(feed)
	c.db_query(stmt, on_articles, 0)
}

// Authentication: `Authorization: Token <JWT>`, a JWT signed with HS256.

// auth is the user the request's token names; without a valid token it answers 401.
fn auth(mut c viltrum.Ctx) ?i64 {
	h := c.header('authorization') or {
		fail(mut c, 401, 'token', 'is missing')
		return none
	}
	if h.starts_with('Token ') {
		if uid := verify(h[6..]) {
			return uid
		}
	}
	fail(mut c, 401, 'token', 'is invalid')
	return none
}

// viewer is who reads an endpoint open to all: 0 without a token, as auth with one.
fn viewer(mut c viltrum.Ctx) ?i64 {
	c.header('authorization') or { return 0 }
	return auth(mut c)
}

struct Claims {
	sub i64
	exp i64
}

fn sign(uid i64) string {
	claims := base64.url_encode_str('{"sub":${uid},"exp":${time.now().unix() + token_ttl}}')
	return '${jwt_header}.${claims}.${mac(secret, '${jwt_header}.${claims}')}'
}

fn mac(key string, data string) string {
	return base64.url_encode(hmac.new(key.bytes(), data.bytes(), sha256.sum, sha256.block_size))
}

// verify is the user a token names, none unless it is ours (HS256 with our secret, the
// header we write) and not expired. The claims are decoded only once the signature holds.
fn verify(token string) ?i64 {
	dot := token.last_index('.') or { return none }
	data := token[..dot]
	if !data.starts_with(jwt_header + '.')
		|| !hmac.equal(token[dot + 1..].bytes(), mac(secret, data).bytes()) {
		return none
	}
	claims := json2.decode[Claims](base64.url_decode_str(data[jwt_header.len + 1..])) or {
		return none
	}
	if claims.sub <= 0 || claims.exp < time.now().unix() {
		return none
	}
	return claims.sub
}

// Query callbacks. The request is gone by now: what they need comes in arg.

// db_failed answers a query that did not run: 409 for a taken email or username (the
// unique constraints schema.sql names), 500 for the rest.
fn db_failed(mut c viltrum.Ctx, r viltrum.Queried) bool {
	if r.err == .none {
		return false
	}
	if r.message.contains('users_email_key') {
		fail(mut c, 409, 'email', 'has already been taken')
	} else if r.message.contains('users_username_key') {
		fail(mut c, 409, 'username', 'has already been taken')
	} else {
		eprintln('database: ${r.err} ${r.message}')
		fail(mut c, 500, 'database', '${r.err}')
	}
	return true
}

fn user_at(r viltrum.Queried) UserReply {
	return UserReply{User{
		token:    sign(r.col_i64(0))
		email:    r.col_text(1)
		username: r.col_text(2)
		bio:      r.col_text(3)
		image:    r.col_text(4)
	}}
}

fn profile_at(r viltrum.Queried, i int) Profile {
	return Profile{
		username:  r.col_text(i)
		bio:       r.col_text(i + 1)
		image:     r.col_text(i + 2)
		following: r.col_bool(i + 3)
	}
}

fn article_at(r viltrum.Queried, i int) Article {
	return Article{
		slug:            r.col_text(i)
		title:           r.col_text(i + 1)
		description:     r.col_text(i + 2)
		body:            r.col_text(i + 3)
		tag_list:        r.col_text(i + 4)
		created_at:      r.col_text(i + 5)
		updated_at:      r.col_text(i + 6)
		favorited:       r.col_bool(i + 7)
		favorites_count: r.col_i64(i + 8)
		author:          profile_at(r, i + 9)
	}
}

fn comment_at(r viltrum.Queried) Comment {
	return Comment{
		id:         r.col_i64(0)
		created_at: r.col_text(1)
		updated_at: r.col_text(2)
		body:       r.col_text(3)
		author:     profile_at(r, 4)
	}
}

// on_user answers with the user's row and a new token; arg is the status.
fn on_user(mut c viltrum.Ctx, status u64) {
	mut r := c.queried()
	if db_failed(mut c, r) {
		return
	}
	if !r.next() {
		fail(mut c, 404, 'user', 'not found')
		return
	}
	c.json(int(status), user_at(r))
}

// on_login checks the password arg points at against the row's bcrypt hash.
fn on_login(mut c viltrum.Ctx, arg u64) {
	sent := unsafe { &Credentials(voidptr(arg)) }
	mut r := c.queried()
	if db_failed(mut c, r) {
		return
	}
	if !r.next() || !password_matches(sent.password, r.col_text(5)) {
		fail(mut c, 401, 'credentials', 'invalid')
		return
	}
	c.json(200, user_at(r))
}

fn password_matches(password string, hash string) bool {
	bcrypt.compare_hash_and_password(password.bytes(), hash.bytes()) or { return false }
	return true
}

fn on_profile(mut c viltrum.Ctx, _ u64) {
	mut r := c.queried()
	if db_failed(mut c, r) {
		return
	}
	if !r.next() {
		fail(mut c, 404, 'profile', 'not found')
		return
	}
	c.json(200, ProfileReply{profile_at(r, 0)})
}

// on_article answers with one article. Its first column is whether the user may have
// it (false: 403); no row is 404.
fn on_article(mut c viltrum.Ctx, status u64) {
	mut r := c.queried()
	if db_failed(mut c, r) {
		return
	}
	if !r.next() {
		fail(mut c, 404, 'article', 'not found')
		return
	}
	if !r.col_bool(0) {
		fail(mut c, 403, 'article', 'forbidden')
		return
	}
	c.json(int(status), ArticleReply{article_at(r, 1)})
}

// on_articles answers a page: rows of the total and an article, the article NULL when
// the page is empty.
fn on_articles(mut c viltrum.Ctx, _ u64) {
	mut r := c.queried()
	if db_failed(mut c, r) {
		return
	}
	mut page := ArticlesReply{}
	for r.next() {
		page.articles_count = r.col_i64(0)
		if !r.is_null(1) {
			page.articles << article_at(r, 1)
		}
	}
	c.json(200, page)
}

// on_comments answers the comment just added (status 201) or the article's comments.
fn on_comments(mut c viltrum.Ctx, status u64) {
	mut r := c.queried()
	if db_failed(mut c, r) {
		return
	}
	if !r.next() {
		fail(mut c, 404, 'article', 'not found')
		return
	}
	if status == 201 {
		c.json(201, CommentReply{comment_at(r)})
		return
	}
	mut list := CommentsReply{}
	for {
		if !r.is_null(0) {
			list.comments << comment_at(r)
		}
		if !r.next() {
			break
		}
	}
	c.json(200, list)
}

// on_deleted answers a delete of an article (arg 0) or a comment (1): the row says
// whether the user wrote it, NULL that the article has no such comment.
fn on_deleted(mut c viltrum.Ctx, what u64) {
	mut r := c.queried()
	if db_failed(mut c, r) {
		return
	}
	if !r.next() {
		fail(mut c, 404, 'article', 'not found')
	} else if r.is_null(0) {
		fail(mut c, 404, 'comment', 'not found')
	} else if !r.col_bool(0) {
		fail(mut c, 403, if what == 1 { 'comment' } else { 'article' }, 'forbidden')
	} else {
		c.no_content(204)
	}
}

fn on_tags(mut c viltrum.Ctx, _ u64) {
	mut r := c.queried()
	if db_failed(mut c, r) {
		return
	}
	r.next()
	c.json(200, TagsReply{r.col_text(0)})
}
