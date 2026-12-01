ALTER TABLE hosted_account_links ADD COLUMN signup_challenge TEXT;
ALTER TABLE hosted_account_links ADD COLUMN signup_code_hash TEXT;
ALTER TABLE hosted_account_links ADD COLUMN signup_attempts INTEGER NOT NULL DEFAULT 0;
ALTER TABLE hosted_account_links ADD COLUMN signup_transaction TEXT;
CREATE UNIQUE INDEX hosted_account_links_signup_challenge ON hosted_account_links(signup_challenge);
