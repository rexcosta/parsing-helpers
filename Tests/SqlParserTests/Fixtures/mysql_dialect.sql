-- MySQL dialect: backtick identifiers, LIMIT, ON DUPLICATE KEY UPDATE, SHOW, USE
USE `my_database`;

SHOW TABLES;

SELECT `user_id`, `user_name`, `email`
FROM `users`
WHERE `active` = TRUE
ORDER BY `user_name`
LIMIT 10 OFFSET 20;

INSERT INTO `users` (`user_name`, `email`, `active`)
VALUES ('alice', 'alice@example.com', TRUE)
ON DUPLICATE KEY UPDATE `email` = VALUES(`email`);

UPDATE `users`
SET `active` = FALSE
WHERE `last_login` < '2023-01-01'
LIMIT 100;

DELETE FROM `sessions`
WHERE `expires_at` < '2024-01-01'
LIMIT 500;
