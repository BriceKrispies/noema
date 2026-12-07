"""Booking claims: POST /api/reservations, availability and cancellation.

Every test books on its own day (env.day) and cancels what it booked, so tests never share a slot and never
hold quota that another test needs. Members 1-3 (tiers 0-2) are used where the quota matters.
"""
import threading
from collections import Counter
from concurrent.futures import ThreadPoolExecutor

from support import (Api, book, cancel, cancel_all, check, expect_booked, expect_refused,
                     refusal_problem, stamp)

ALL_SLOTS = [f"{h:02d}:{m:02d}" for h in range(8, 22) for m in (0, 15, 30, 45)]


def slot_diff(got, want):
    missing = sorted(set(want) - set(got))
    extra = sorted(set(got) - set(want))
    return f"missing {missing}, unexpected {extra}"


def balance(api, member):
    st, js, txt = api.get(f"/api/members/{member}/balance")
    check(st == 200 and isinstance(js, dict) and "balanceCents" in js,
          f"GET balance of member {member}: {st} {txt[:120]!r}")
    return js["balanceCents"]


def create(env):
    cid = "booking.create"
    day = env.day(cid)
    api = env.api
    made = []
    try:
        # Tool 1 is class 0 (25 cents per started 15 minutes). 61 minutes is 5 units = 125 cents.
        # Member 3 is tier 2 (25 % off): 125 * 75 / 100 = 93 with integer division.
        first = expect_booked(book(api, 1, 3, stamp(day, "10:00"), stamp(day, "11:01")), "61 min booking", made)
        want = {"toolId": 1, "memberId": 3, "startsAt": stamp(day, "10:00"), "endsAt": stamp(day, "11:01"),
                "minutes": 61, "flags": 0, "feeCents": 93, "cancelled": False}
        diff = {k: (v, first.get(k)) for k, v in want.items() if first.get(k) != v}
        check(not diff, f"reservation fields differ (expected, actual): {diff}")
        rows = env.query("SELECT amount_cents, source FROM fee_ledger WHERE reservation_id=?", (first["id"],))
        check(rows == [(93, "server")], f"fee_ledger rows for the booking: expected [(93, 'server')], got {rows}")

        # Weekend bit (flag 1): 125 * 120 / 100 = 150, then tier 2: 150 * 75 / 100 = 112.
        second = expect_booked(book(api, 1, 3, stamp(day, "14:00"), stamp(day, "15:01"), flags=1),
                               "61 min weekend booking", made)
        check(second.get("feeCents") == 112 and second.get("minutes") == 61,
              f"weekend 61 min tier 2 booking: expected feeCents 112 minutes 61, "
              f"got feeCents {second.get('feeCents')} minutes {second.get('minutes')}")
    finally:
        cancel_all(api, made)


def no_overlap(env):
    cid = "booking.no-overlap"
    day = env.day(cid)
    api = env.api
    made = []
    try:
        a = expect_booked(book(api, 2, 2, stamp(day, "10:00"), stamp(day, "11:00")), "10:00-11:00", made)
        expect_refused(book(api, 2, 2, stamp(day, "10:30"), stamp(day, "11:30")),
                       409, -10, "10:30-11:30 overlaps 10:00-11:00", made)
        expect_booked(book(api, 2, 2, stamp(day, "11:00"), stamp(day, "12:00")),
                      "11:00-12:00 touches the end of 10:00-11:00", made)
        expect_booked(book(api, 2, 2, stamp(day, "09:00"), stamp(day, "10:00")),
                      "09:00-10:00 touches the start of 10:00-11:00", made)
        expect_refused(book(api, 2, 2, stamp(day, "09:30"), stamp(day, "10:30")),
                       409, -10, "09:30-10:30 overlaps 09:00-10:00 and 10:00-11:00", made)
        # A cancelled reservation frees its time: 10:15-10:45 sits inside the cancelled 10:00-11:00.
        cancel(api, a["id"])
        made.remove(a["id"])
        expect_booked(book(api, 2, 2, stamp(day, "10:15"), stamp(day, "10:45")),
                      "10:15-10:45 inside a cancelled reservation", made)
    finally:
        cancel_all(api, made)


def concurrent_one_wins(env):
    cid = "booking.concurrent-one-wins"
    day = env.day(cid)
    starts, ends = stamp(day, "10:00"), stamp(day, "10:30")
    barrier = threading.Barrier(20)

    def fire(_):
        client = Api(env.server_url)
        try:
            barrier.wait()
            return book(client, 3, 2, starts, ends)
        finally:
            client.close()

    with ThreadPoolExecutor(max_workers=20) as pool:
        answers = list(pool.map(fire, range(20)))

    statuses = Counter(st for st, _, _ in answers)
    check(statuses == Counter({201: 1, 409: 19}),
          f"20 simultaneous bookings of one slot: expected one 201 and nineteen 409, got {dict(statuses)}")
    winners = [js for st, js, _ in answers if st == 201]
    losers = [(st, js) for st, js, _ in answers if st == 409]
    bad = [js for _, js in losers if not (isinstance(js, dict) and js.get("code") == -10)]
    check(not bad, f"the 409 answers must carry code -10, got {bad[:3]}")
    made = [winners[0]["id"]]
    try:
        rows = env.query("SELECT id FROM reservations WHERE tool_id=3 AND cancelled=0 AND starts_at LIKE ?",
                         (day.isoformat() + "%",))
        check(rows == [(winners[0]["id"],)],
              f"reservations on tool 3 that day: expected only the winner {winners[0]['id']}, got {rows}")
    finally:
        cancel_all(env.api, made)


def retired_refused(env):
    cid = "booking.retired-refused"
    day = env.day(cid)
    api = env.api
    expect_refused(book(api, 10, 1, stamp(day, "10:00"), stamp(day, "11:00")), 409, -11, "retired tool 10")
    rows = env.query("SELECT COUNT(*) FROM reservations WHERE tool_id=10 AND starts_at LIKE ?",
                     (day.isoformat() + "%",))
    check(rows == [(0,)], f"a refused booking must write nothing: tool 10 rows on that day {rows}")


def quota(env):
    cid = "booking.quota"
    day = env.day(cid)
    api = env.api
    made = []
    try:
        # Tier 0 (member 1) holds 3, tier 1 (member 2) 5, tier 2 (member 3) 10. Each member books its own tool,
        # one-hour spacing so no slot overlaps; the next booking past the limit is refused with -12.
        for member, tool, limit, tier in ((1, 1, 3, 0), (2, 2, 5, 1), (3, 3, 10, 2)):
            slot = [stamp(day, f"{8 + i:02d}:00") for i in range(limit + 1)]
            ends = [stamp(day, f"{8 + i:02d}:30") for i in range(limit + 1)]
            ids = []
            for i in range(limit):
                ids.append(expect_booked(book(api, tool, member, slot[i], ends[i]),
                                         f"tier {tier} booking {i + 1} of {limit}", made)["id"])
            expect_refused(book(api, tool, member, slot[limit], ends[limit]), 422, -12,
                           f"tier {tier} member {member} booking {limit + 1} of {limit}", made)
            # Cancelling one frees a place: the refused slot is now bookable, and then full again.
            cancel(api, ids[0])
            made.remove(ids[0])
            expect_booked(book(api, tool, member, slot[limit], ends[limit]),
                          f"tier {tier} after cancelling one", made)
            expect_refused(book(api, tool, member, stamp(day, f"{8 + limit + 1:02d}:00"),
                                stamp(day, f"{8 + limit + 1:02d}:30")),
                           422, -12, f"tier {tier} back at the limit", made)
            cancel_all(api, made)
            made.clear()
    finally:
        cancel_all(api, made)


def validation(env):
    cid = "booking.validation"
    day = env.day(cid)
    api = env.api
    made = []
    ds = day.isoformat()
    problems = []

    def case(label, res, status, code):
        problem = refusal_problem(res, status, code)
        if res[0] == 201 and isinstance(res[1], dict) and "id" in res[1]:
            made.append(res[1]["id"])
        if problem is not None:
            problems.append(f"{label}: {problem}")

    try:
        # Row 1: body parses and timestamps have the exact format (400, -15). Checked before row 2.
        case("body is not JSON", api.request("POST", "/api/reservations", "{not json"), 400, -15)
        case("space instead of T", book(api, 1, 1, f"{ds} 10:00:00Z", stamp(day, "11:00")), 400, -15)
        case("no seconds", book(api, 1, 1, f"{ds}T10:00Z", stamp(day, "11:00")), 400, -15)
        case("offset instead of Z", book(api, 1, 1, f"{ds}T10:00:00+00:00", stamp(day, "11:00")), 400, -15)
        case("missing memberId", api.request("POST", "/api/reservations", {
            "toolId": 1, "startsAt": stamp(day, "10:00"), "endsAt": stamp(day, "11:00"), "flags": 0}), 400, -15)
        case("bad timestamp on an unknown tool (row 1 before row 2)",
             book(api, 9999, 1, f"{ds} 10:00:00Z", stamp(day, "11:00")), 400, -15)

        # Row 2: the tool and the member exist (404, -14).
        case("unknown tool", book(api, 9999, 1, stamp(day, "10:00"), stamp(day, "11:00")), 404, -14)
        case("unknown member", book(api, 1, 9999, stamp(day, "10:00"), stamp(day, "11:00")), 404, -14)
        case("unknown tool with end before start (row 2 before row 4)",
             book(api, 9999, 1, stamp(day, "11:00"), stamp(day, "10:00")), 404, -14)

        # Row 3: the tool is not retired (409, -11). Checked before row 4.
        case("retired tool 10", book(api, 10, 1, stamp(day, "10:00"), stamp(day, "11:00")), 409, -11)
        case("retired tool 10 with a bad end (row 3 before row 4)",
             book(api, 10, 1, stamp(day, "11:00"), stamp(day, "10:00")), 409, -11)

        # Row 4: endsAt after startsAt (400, -15).
        case("end equal to start", book(api, 1, 1, stamp(day, "10:00"), stamp(day, "10:00")), 400, -15)
        case("end before start", book(api, 1, 1, stamp(day, "11:00"), stamp(day, "10:00")), 400, -15)

        # Row 5: the fee rule gives a fee (422, the fee error). Minutes 1441 gives -1; unknown flag bits give -4.
        case("1441 minutes", book(api, 1, 1, stamp(day, "00:00"), stamp(day, "00:01", 1)), 422, -1)
        case("flags 4 (unknown bit 2)", book(api, 1, 1, stamp(day, "10:00"), stamp(day, "11:00"), flags=4),
             422, -4)
        case("flags 8 (unknown bit 3)", book(api, 1, 1, stamp(day, "10:00"), stamp(day, "11:00"), flags=8),
             422, -4)

        # Three bookings fill member 1's tier-0 quota (3). Then:
        # a bad fee on an overlapping slot is -4 (row 5 before row 6);
        # an overlapping slot is -10 with the quota full (row 6 before row 7);
        # a free slot with the quota full is -12.
        for hh in ("10", "11", "12"):
            expect_booked(book(api, 1, 1, stamp(day, f"{hh}:00"), stamp(day, f"{int(hh) + 1:02d}:00")),
                          f"setup booking {hh}:00", made)
        case("bad flags on an overlapping slot (row 5 before row 6)",
             book(api, 1, 1, stamp(day, "10:30"), stamp(day, "11:30"), flags=4), 422, -4)
        case("overlap with the quota full (row 6 before row 7)",
             book(api, 1, 1, stamp(day, "10:30"), stamp(day, "11:30")), 409, -10)
        case("free slot with the quota full (row 7)",
             book(api, 1, 1, stamp(day, "13:00"), stamp(day, "14:00")), 422, -12)

        # The refusals wrote nothing: member 1 still holds exactly the three setup bookings of this day.
        st, js, txt = api.get("/api/reservations?member=1")
        active = ([r for r in js if not r.get("cancelled") and str(r.get("startsAt", "")).startswith(ds)]
                  if isinstance(js, list) else None)
        check(st == 200 and active is not None and len(active) == 3,
              f"member 1 active reservations on {ds} after the refusals: expected 3, got {st} {txt[:120]!r}")

        # Bad fee inputs on the quote endpoint: 422 with the fee errors -2 (class), -3 (tier), -1 (minutes), -4 (flags).
        for label, qs, code in (("class 7", "class=7&minutes=15&tier=0&flags=0", -2),
                                ("tier 5", "class=0&minutes=15&tier=5&flags=0", -3),
                                ("minutes 0", "class=0&minutes=0&tier=0&flags=0", -1),
                                ("flags 4", "class=0&minutes=15&tier=0&flags=4", -4)):
            case(f"quote with {label}", api.get(f"/api/quote?{qs}"), 422, code)
    finally:
        cancel_all(api, made)
    check(not problems, "; ".join(problems))


def cancel_refunds(env):
    cid = "booking.cancel-refunds"
    day = env.day(cid)
    api = env.api
    made = []
    try:
        before = balance(api, 2)
        # Member 2 is tier 1. 60 minutes on class 0 is 4 units = 100 cents, less 10 % = 90.
        r = expect_booked(book(api, 1, 2, stamp(day, "10:00"), stamp(day, "11:00")), "60 min booking", made)
        fee = r.get("feeCents")
        check(fee == 90, f"fee of a 60 min class 0 tier 1 booking: expected 90, got {fee}")
        st, c, txt = cancel(api, r["id"])
        check(st == 200 and isinstance(c, dict) and c.get("cancelled") is True,
              f"cancel: expected 200 with cancelled true, got {st} {txt[:120]!r}")
        made.remove(r["id"])
        refund = env.query("SELECT amount_cents FROM fee_ledger WHERE reservation_id=? AND source='trigger'",
                           (r["id"],))
        check(refund == [(-fee,)], f"refund row: expected [(-{fee},)], got {refund}")
        after = balance(api, 2)
        check(after == before, f"balance after booking and cancelling: expected {before}, got {after}")
        expect_refused(cancel(api, r["id"]), 409, -13, "cancelling twice")
    finally:
        cancel_all(api, made)


def free_slots(api, path):
    st, js, txt = api.get(path)
    check(st == 200 and isinstance(js, dict) and isinstance(js.get("freeSlots"), list),
          f"GET {path}: expected 200 with freeSlots, got {st} {txt[:120]!r}")
    return js["freeSlots"]


def availability(env):
    cid = "booking.availability"
    day = env.day(cid)
    api = env.api
    made = []
    path = f"/api/tools/3/availability?day={day.isoformat()}"
    try:
        got = free_slots(api, path)
        check(got == ALL_SLOTS, f"empty day: expected the 56 slots 08:00..21:45, {slot_diff(got, ALL_SLOTS)}")

        expect_booked(book(api, 3, 3, stamp(day, "10:00"), stamp(day, "11:00")), "10:00-11:00", made)
        busy = {"10:00", "10:15", "10:30", "10:45"}
        want = [s for s in ALL_SLOTS if s not in busy]
        got = free_slots(api, path)
        check(got == want, f"after booking 10:00-11:00: {slot_diff(got, want)}")

        cancel_all(api, made)
        made.clear()
        got = free_slots(api, path)
        check(got == ALL_SLOTS, f"after cancelling: {slot_diff(got, ALL_SLOTS)}")
    finally:
        cancel_all(api, made)


CHECKS = {
    "booking.create": create,
    "booking.no-overlap": no_overlap,
    "booking.concurrent-one-wins": concurrent_one_wins,
    "booking.retired-refused": retired_refused,
    "booking.quota": quota,
    "booking.validation": validation,
    "booking.cancel-refunds": cancel_refunds,
    "booking.availability": availability,
}
