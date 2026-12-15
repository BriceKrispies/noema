# Harness vocabulary

The fixture `fixture.sprite` has its record FIX-SPRITE.

```noema fx.base
def fx.blank :: int -> fixture_sprite.
fx.blank(N) := FixtureSprite(N).

def fx.effects :: result(int, str) -> array(int).
fx.effects(R) := [].

def fx.stroke_input :: fixture_sprite -> int -> int.
fx.stroke_input(F, N) := N.

def obs.count :: fixture_sprite -> int.
obs.count(F) := 0.

def fixture.sprite :: sprite_size -> fixture_sprite.
fixture.sprite(Size) := fx.blank(0).
```

