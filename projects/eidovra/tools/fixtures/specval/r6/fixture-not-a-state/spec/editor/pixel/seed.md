# Seeded fixture

The fixture has its record FIX-COLOUR.

```noema fixture.seeded
def fixture.colour :: int -> pixel_value.
fixture.colour(N) := Gray(Gray8(N, 255)).
```

