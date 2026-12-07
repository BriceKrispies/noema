-- apply: after-schema
-- Quarry 0005: the member's reservation list (GET /api/reservations?member=)
-- and the fee reports both filter by member and cancelled flag. schema.sql does
-- not carry this index, so seed.py applies this file after it.
CREATE INDEX IF NOT EXISTS idx_reservations_member
    ON reservations (member_id, cancelled);
