# RealWorld (Conduit) API

The [RealWorld](https://realworld-docs.netlify.app/) backend: users and JWT login, profiles and follows,
articles with tags, favorites, a feed and comments, on Postgres through viltrum's own client
([docs/postgres.md](../../docs/postgres.md)). Port 8088, all routes under `/api`.

Each endpoint is one prepared SQL statement (`main.v`, the `sql_` constants): a query callback gets only a
`u64` back and no transaction spans two callbacks, so a write and the read that answers it go together in a
`WITH`. `schema.sql` holds the tables.

- Auth is `Authorization: Token <jwt>`, HS256 written here with vlib's `crypto.hmac` and `crypto.sha256`.
  Set `JWT_SECRET`; the default is for development only. Tokens last 30 days.
- Passwords are hashed with vlib's `crypto.bcrypt` at its default cost. That takes about 50 ms and runs on
  the worker, so registering, logging in and changing a password hold that worker meanwhile.
- Errors are `{"errors":{"<field>":["<message>"]}}`: 401 without a valid token, 403 for someone else's article
  or comment, 404, 409 for a taken email or username, 422 for a field that fails validation. A body that is
  not JSON gets a plain-text 400 from `c.read_json`.
- Slugs come from the title plus the article's id, so equal titles still get distinct slugs; a new title
  gives the article a new slug.

## Run

Serving is Linux only (the engine runs on epoll).

```bash
docker run -d --name conduit-pg -p 5432:5432 \
  -e POSTGRES_USER=conduit -e POSTGRES_PASSWORD=conduit -e POSTGRES_DB=conduit postgres:17
psql postgres://conduit:conduit@127.0.0.1:5432/conduit -f examples/realworld/schema.sql
v run examples/realworld        # DATABASE_URL=postgres://... and JWT_SECRET=... to change them
```

`schema.sql` drops and recreates the tables, so running it again empties the database. It needs Postgres 14
or later.

```bash
curl -s -X POST http://127.0.0.1:8088/api/users -H 'Content-Type: application/json' \
  -d '{"user":{"username":"ada","email":"ada@example.com","password":"password123"}}'
curl -s 'http://127.0.0.1:8088/api/articles?limit=5'
```

## The spec's API tests

The tests live in [realworld-apps/realworld](https://github.com/realworld-apps/realworld) under `specs/api`, as
[Hurl](https://hurl.dev) files; they replaced the Postman collection and its `run-api-tests.sh`. With `hurl`
installed and the app running:

```bash
git clone --depth 1 https://github.com/realworld-apps/realworld
HOST=http://127.0.0.1:8088 realworld/specs/api/run-api-tests-hurl.sh
```

`HOST` has no `/api`: the test files add it.

`v test examples/realworld` runs the tests that need no database: tokens, and the answers given before a
query goes out (401s and validation).
