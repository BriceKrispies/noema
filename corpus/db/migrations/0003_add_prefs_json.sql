-- apply: no (history: members gained free-form preferences)
-- Quarry 0003: members.prefs_json holds free-form JSON read by the frontend only.
-- The server parses it for GET /api/members/{id} and never writes it.
ALTER TABLE members ADD COLUMN prefs_json TEXT NOT NULL DEFAULT '{}';
