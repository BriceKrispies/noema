-- apply: no (history: audit table and the refund trigger)
-- Quarry 0004: audit_events, and the trigger that writes a negative ledger row
-- when a reservation is cancelled. The trigger is the only writer of 'trigger'
-- rows in fee_ledger; no application code inserts them.
CREATE TABLE IF NOT EXISTS audit_events (
    id          INTEGER PRIMARY KEY,
    at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')),
    kind        TEXT NOT NULL,
    payload     TEXT NOT NULL
);

CREATE TRIGGER IF NOT EXISTS trg_reservation_cancel
AFTER UPDATE OF cancelled ON reservations
WHEN NEW.cancelled = 1 AND OLD.cancelled = 0
BEGIN
    INSERT INTO fee_ledger (reservation_id, member_id, amount_cents, recorded_at, source)
    VALUES (NEW.id, NEW.member_id, -NEW.fee_cents, strftime('%Y-%m-%dT%H:%M:%SZ', 'now'), 'trigger');
    INSERT INTO audit_events (kind, payload)
    VALUES ('reservation.cancelled', json_object('id', NEW.id, 'refund', NEW.fee_cents));
END;
