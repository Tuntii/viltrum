-- The RealWorld (Conduit) schema: psql "$DATABASE_URL" -f schema.sql
-- Drops and recreates everything, so it also resets the data.

DROP TABLE IF EXISTS comments, favorites, follows, articles, users CASCADE;

CREATE TABLE users (
	id       bigserial PRIMARY KEY,
	email    text NOT NULL UNIQUE, -- users_email_key: main.v answers 409 on it
	username text NOT NULL UNIQUE, -- users_username_key
	password text NOT NULL,        -- bcrypt
	bio      text,
	image    text
);

CREATE TABLE follows (
	follower_id bigint REFERENCES users ON DELETE CASCADE,
	followee_id bigint REFERENCES users ON DELETE CASCADE,
	PRIMARY KEY (follower_id, followee_id)
);

CREATE TABLE articles (
	id          bigserial PRIMARY KEY,
	-- from the title, made unique by the id; follows the title when it changes
	slug        text GENERATED ALWAYS AS (
		trim(BOTH '-' FROM lower(regexp_replace(title, '[^a-zA-Z0-9]+', '-', 'g'))) || '-' || id::text
	) STORED UNIQUE,
	title       text NOT NULL,
	description text NOT NULL,
	body        text NOT NULL,
	tags        text[] NOT NULL DEFAULT '{}', -- in the order the author gave them
	author_id   bigint NOT NULL REFERENCES users ON DELETE CASCADE,
	created_at  timestamptz NOT NULL DEFAULT now(),
	updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON articles (author_id);
CREATE INDEX ON articles USING gin (tags);

CREATE TABLE favorites (
	user_id    bigint REFERENCES users ON DELETE CASCADE,
	article_id bigint REFERENCES articles ON DELETE CASCADE,
	PRIMARY KEY (user_id, article_id)
);
CREATE INDEX ON favorites (article_id);

CREATE TABLE comments (
	id         bigserial PRIMARY KEY,
	body       text NOT NULL,
	article_id bigint NOT NULL REFERENCES articles ON DELETE CASCADE,
	author_id  bigint NOT NULL REFERENCES users ON DELETE CASCADE,
	created_at timestamptz NOT NULL DEFAULT now(),
	updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON comments (article_id);

-- iso is a time as the spec writes it: 2016-02-18T03:22:56.637Z
CREATE OR REPLACE FUNCTION iso(t timestamptz) RETURNS text
	LANGUAGE sql STABLE STRICT
	RETURN to_char(t AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
