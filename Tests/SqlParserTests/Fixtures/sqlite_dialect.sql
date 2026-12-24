-- SQLite dialect: PRAGMA, INSERT OR REPLACE, VACUUM
PRAGMA journal_mode;

PRAGMA foreign_keys = 1;

CREATE TABLE IF NOT EXISTS items (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL,
    value REAL DEFAULT 0.0
);

INSERT OR REPLACE INTO items (id, name, value)
VALUES (1, 'Widget', 9.99);

SELECT * FROM items WHERE id = 1;

VACUUM;
