-- PostgreSQL dialect: :: casts, $$ dollar quoting, RETURNING
SELECT name, age::INTEGER, created_at::DATE
FROM users
WHERE status = 'active'
ORDER BY name
LIMIT 25 OFFSET 0;

INSERT INTO logs (message, level)
VALUES ('System started', 'INFO')
RETURNING id, created_at;

UPDATE accounts
SET balance = balance + 100.50
WHERE account_id = 42
RETURNING account_id, balance;

DELETE FROM expired_tokens
WHERE expires_at < NOW()
RETURNING token_id;

CREATE TABLE notes (
    id SERIAL PRIMARY KEY,
    body TEXT NOT NULL DEFAULT '',
    metadata JSONB,
    tags TEXT[]
);
