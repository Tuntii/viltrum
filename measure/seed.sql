CREATE TABLE IF NOT EXISTS items(
  id int primary key, name text, category text, price int, quantity int,
  active bool, tags jsonb, rating_score real, rating_count int);
INSERT INTO items
  SELECT g, 'name'||g, 'cat'||(g%20), (g%3000), g%100, (g%2=0),
         ('["t'||(g%7)||'","t'||(g%11)||'","t'||(g%13)||'"]')::jsonb,
         ((g%500)/10.0)::real, g%1000
  FROM generate_series(1,100000) g
  ON CONFLICT DO NOTHING;
CREATE TABLE IF NOT EXISTS fortune(id int primary key, message text);
INSERT INTO fortune SELECT g, 'fortune message '||g FROM generate_series(1,12) g ON CONFLICT DO NOTHING;
