-- API keys for authenticating REST clients (X-API-Key header).
-- Raw keys are NEVER stored — only their SHA-256 hex digest (see ApiKeyService).
-- pgcrypto provides digest() so the dev key below can be hashed inline.
CREATE EXTENSION IF NOT EXISTS pgcrypto SCHEMA public; -- one copy, found from every module's schema

CREATE TABLE IF NOT EXISTS api_keys (
    id          BIGSERIAL   PRIMARY KEY,
    key_hash    VARCHAR(64) NOT NULL UNIQUE,   -- SHA-256 hex of the raw key
    label       VARCHAR(100),                  -- human-friendly name for the key's owner
    enabled     BOOLEAN     NOT NULL DEFAULT TRUE,
    expires_at  TIMESTAMPTZ,                   -- NULL = never expires
    last_used   TIMESTAMPTZ,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_api_keys_key_hash ON api_keys (key_hash);

INSERT INTO api_keys (key_hash, label, enabled)
VALUES (encode(digest('llm-audio-dev-key-2026', 'sha256'), 'hex'), 'Development Key', TRUE);
