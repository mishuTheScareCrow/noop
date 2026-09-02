-- Personal Neon replica. Run via `npm run migrate`.
CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  apple_sub TEXT UNIQUE NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS sync_docs (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  collection TEXT NOT NULL,
  natural_key TEXT NOT NULL,
  updated_at BIGINT NOT NULL,
  deleted_at BIGINT,
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  PRIMARY KEY (user_id, collection, natural_key)
);

CREATE INDEX IF NOT EXISTS idx_sync_docs_user_updated
  ON sync_docs (user_id, updated_at);

-- Defense in depth if a Neon role is ever exposed. The API still filters by JWT user_id.
-- Table owners bypass RLS unless FORCE is set. Do not FORCE here so migrate/admin still work.
ALTER TABLE users ENABLE ROW LEVEL SECURITY;
ALTER TABLE sync_docs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS users_by_id ON users;
CREATE POLICY users_by_id ON users
  USING (id = current_setting('app.user_id', true));

DROP POLICY IF EXISTS sync_docs_by_user ON sync_docs;
CREATE POLICY sync_docs_by_user ON sync_docs
  USING (user_id = current_setting('app.user_id', true))
  WITH CHECK (user_id = current_setting('app.user_id', true));
