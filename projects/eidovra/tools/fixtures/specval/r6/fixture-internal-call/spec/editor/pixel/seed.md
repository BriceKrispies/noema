# Seeded fixture

The fixture has its record FIX-PAINTED.

```noema fixture.seeded
def fixture.painted :: sprite_size -> fixture_sprite.
fixture.painted(Size) := draw.paint(fixture.sprite(Size)).
```

