CREATE TABLE IF NOT EXISTS votes (
    voter_id TEXT PRIMARY KEY,
    choice   TEXT NOT NULL,
    voted_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
