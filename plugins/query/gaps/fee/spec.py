"""The fee rule of corpus/CONTRACT.md, written once more from the contract's text (WG-6553).

An independent computation, not an import of any Quarry code: it is the reference every build and every copy is compared
with.  `points()` is the contract's whole sweep in a fixed order: classes 0-4, tiers 0-3, flags 0-4, minutes 0-1441.
"""

BASE = [25, 75, 200, 350]
DISCOUNT = [0, 10, 25]


def spec(tool_class, minutes, tier, flags):
    if not (1 <= minutes <= 1440):
        return -1
    if tool_class > 3:
        return -2
    if tier > 2:
        return -3
    if flags & ~3:
        return -4
    units = -(-minutes // 15)
    subtotal = units * BASE[tool_class]
    if flags & 2:
        return 0
    if flags & 1:
        subtotal = subtotal * 120 // 100
    return subtotal * (100 - DISCOUNT[tier]) // 100


def points():
    for c in range(5):
        for t in range(4):
            for f in range(5):
                for m in range(1442):
                    yield (c, m, t, f)


TABLE = [(0, 15, 0, 0, 25), (1, 16, 0, 0, 150), (2, 60, 1, 0, 720), (3, 90, 2, 1, 1890), (1, 45, 1, 1, 243),
         (0, 1440, 2, 0, 1800), (2, 10, 0, 2, 0), (1, 7, 1, 1, 81), (0, 15, 2, 0, 18), (1, 15, 2, 1, 67),
         (0, 0, 0, 0, -1), (3, 1441, 0, 0, -1), (7, 15, 0, 0, -2), (0, 15, 5, 0, -3), (0, 15, 0, 4, -4)]
