# Parity gaps: colour management (ICC profiles, assign and convert, working space, display)

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-1050 to REQ-PXL-1056 and TEST-PXL-1050 to TEST-PXL-1056. Decisions: ADR-1248.
This file completes `classic-gaps/transfer-profile.md` section 4, which stored only the profiles none and sRGB with a fixed gamma and said that ICC conversion "is not offered".

Sources, read 2026-12-12. The pixel editor Color Profile page (https://www.pixel-editor.org/docs/color-profile/) says that PNG and JPEG files can embed an ICC profile with a gamut and a gamma, that `.pixel-editor` files can store profiles since 1.2.10-beta2, that profiles are managed per sprite, that a sprite's profile is assigned or converted from Sprite Properties, and that the behaviour is configured in Edit, Preferences, Color. The page and the Preferences page give no details of the options. The details below are read from the pixel editor's source repository (https://github.com/pixel-editor/pixel-editor): the strings `data/strings/en.ini` ("Color Management", "Window Color Profile", "Use Current Monitor Color Profile", "Use sRGB Color Profile", "Working RGB space:", "Files with profile:", "Missing profile:", "Don't handle color", "Use embedded profile", "Convert to working RGB space", "Assign working RGB space", "Ask", "Assign Color Profile", "Convert Color Profile", "The sprite contains a color profile.", "The sprite doesn't contain a color profile."), the option defaults of `data/pref.xml` (section `color`), `src/app/color_spaces.cpp`, `src/app/cmd/assign_color_profile.cpp`, `src/app/cmd/convert_color_profile.cpp`, `src/app/commands/cmd_sprite_properties.cpp`, `src/app/file/file.cpp` (the open-time policy) and `src/app/file/png_format.cpp` (the PNG chunks). pixel editor delegates the arithmetic to the operating system and Skia; the arithmetic below is therefore an Eidovra decision (ADR-1248) that keeps the same behaviour: the same steps, the same preferences, the same defaults and the same refusals of nothing.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-1050 | The ICC profile value: parse, validation, evaluability and limits |
| Requirement | REQ-PXL-1051 | The conversion arithmetic (matrix and tone curves), exact |
| Requirement | REQ-PXL-1052 | Assign and Convert with every profile, and the Sprite Properties rules |
| Requirement | REQ-PXL-1053 | The colour management preferences |
| Requirement | REQ-PXL-1054 | Files: the open-time policy and the profile in PNG and `.pixel-editor` files |
| Requirement | REQ-PXL-1055 | The display transform |
| Requirement | REQ-PXL-1056 | New sprites take the working RGB space |
| Type | type:IccProfile, type:IccCurve, type:IccMat3 | the values of sections 2 and 3 |
| Error | err:sprite.profile_invalid, err:sprite.profile_too_large | table of section 8 |

## 2. What a profile is

`ColourProfile` of `classic-gaps/transfer-profile.md` section 4 gains one variant. The other two are unchanged.

```rust
pub enum ColourProfile {
    None,                          // no profile: values are read as sRGB
    Srgb { gamma: Option<u32> },   // sRGB primaries; gamma is 16.16 fixed point, any value 1..=1_048_576; None is the sRGB curve
    Icc { profile: IccProfile },   // an ICC profile; stored as the reserved sprite key eidovra.colour_profile.icc (below)
}
```

### type:IccCurve

- **Owner:** PXL

```rust
pub enum IccCurve {
    Identity,                                                          // `curv` with count 0
    Srgb,                                                              // the built-in sRGB curve: `profile.srgb_decode` forward and `profile.srgb_encode` back, exactly
    Gamma(f64),                                                        // `curv` with count 1
    Table(Vec<u16>),                                                   // `curv` with 2 or more entries, each divided by 65535
    Para { kind: u8, g: f64, a: f64, b: f64, c: f64, d: f64, e: f64, f: f64 },   // `para` function types 0 to 4; unused parameters are 0.0
}
```

### type:IccMat3

- **Owner:** PXL

```rust
pub struct IccMat3 { pub m00: f64, pub m01: f64, pub m02: f64, pub m10: f64, pub m11: f64, pub m12: f64, pub m20: f64, pub m21: f64, pub m22: f64 }   // row major
```

### type:IccProfile

- **Owner:** PXL

```rust
pub struct IccProfile {
    pub name: String,        // the profile description, at most 255 UTF-8 bytes; the PNG iCCP keyword or the 'desc' text, else "ICC profile"
    pub bytes: Vec<u8>,      // the ICC bytes exactly as read, never rewritten
}
```

`limit.icc_profile_bytes_max` is 4,194,304 bytes. The model derived from `bytes` by `cm.parse` (section 3) is a pure function of the bytes; it is never stored. `name` is derived from the bytes as well (`cm.name`: the `desc` text, else "ICC profile") and is not stored.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.icc_profile_bytes_max` | `4194304` | bytes | `REQ-PXL-1050` |
| `limit.icc_tag_count_max` | `256` | tags | `REQ-PXL-1050` |
| `limit.icc_table_entries_max` | `65536` | entries of a `curv` table | `REQ-PXL-1050` |
| `limit.icc_bisection_steps` | `64` | iterations | `REQ-PXL-1051` |

**Stored form of `Icc` (decided by the owner 2026-12-12 as recommended, ADR-1248).** The profile persists as the reserved sprite key `eidovra.colour_profile.icc`, a `Blob` property (`structure/types.md` §10; `formats/pxl-chunks.md` §3.3) holding `bytes` exactly, together with the sprite key `eidovra.colour_profile` equal to `icc`. The two keys are written together and removed together by `cmd:sprite.assign_profile` and `cmd:sprite.convert_profile` (a change of profile kind removes the Blob; converting to an `Icc` profile writes it); a sprite whose `eidovra.colour_profile` is `icc` and whose Blob is missing, or whose Blob fails `cm.parse`, is refused on load of a project object as a corrupt sprite, and on import of a file gives `none` with `IccProfileInvalid`. The `.pixel-editor` `0x2007` chunk of type 2 round-trips the bytes exactly (`formats/pxl-chunks.md` §3) and PNG `iCCP` is written from them (section 7.2). No other persisted shape exists: there is no project-level profile library, and a profile is shared between sprites by value (equal bytes, equal content hash of the property). AC-PXL-1054.3 is the criterion.

## 3. The model of a profile and the arithmetic

`cm.parse(bytes)` classifies the bytes into one of: invalid (`err:sprite.profile_invalid`), valid and **evaluable**, or valid and **not evaluable**. pixel editor hands the bytes to the system's colour engine and a profile that the engine cannot use gives no conversion (its conversion object is empty and the pixels are copied unchanged); Eidovra keeps the bytes of every valid profile and evaluates the ones below exactly.

**Valid** means all of: `bytes.len` is at least 132 and at most `limit.icc_profile_bytes_max`; the size field (bytes 0 to 3, big endian) equals `bytes.len`; the signature at bytes 36 to 39 is `acsp`; the major version (byte 8) is 2 or 4; the colour space (bytes 16 to 19) is any four bytes; the tag count (bytes 128 to 131) is at most `limit.icc_tag_count_max`; the 12-byte tag records follow, and every tag has `offset + size <= bytes.len` and `size >= 8`. For a tag signature that occurs twice the first record is used.

**Evaluable** means valid and one of:

- **RGB matrix and tone curves:** colour space `RGB ` , PCS (bytes 20 to 23) `XYZ `, the tags `rXYZ`, `gXYZ`, `bXYZ` of type `XYZ ` (20 bytes: type, 4 reserved, three s15Fixed16 values) and `rTRC`, `gTRC`, `bTRC` each of type `curv` or `para` and well formed, and the colorant matrix has a non-zero determinant.
- **Gray:** colour space `GRAY` and PCS `XYZ ` or `Lab `, and a well-formed `kTRC` of type `curv` or `para`. A gray profile is evaluable only for a Grayscale sprite (REQ-PXL-1051) and for the display of one; an RGB sprite with a gray profile is not evaluable.

**Not evaluable:** a valid profile with a lookup-table pipeline (`A2B0` and `B2A0`, types `mft1`, `mft2`, `mAB `), a CMYK or Lab data space, a PCS of Lab without colorants, or a missing or malformed tag of the evaluable forms. It is kept, written back unchanged, shown by name, and treated as pixel editor does (section 4). No colour-management library is used and none is added (decided by the owner 2026-12-12 as recommended, ADR-1248): such a profile is never evaluated, and assigning, converting to or converting from it changes no pixel and records the warning `ProfileNotEvaluable`.

**Tone curves** (`type:IccCurve`). `curv`: count 0 is the identity; count 1 is a pure gamma `g = u8Fixed8 / 256`; count `n` in `2..=limit.icc_table_entries_max` is a table of `n` big-endian `u16`, each value divided by 65535. `para`: function type 0 to 4 and 1, 3, 4, 5 or 7 s15Fixed16 parameters respectively, read as `g, a, b, c, d, e, f`:

| Type | Parameters | `Y(X)` |
|---|---|---|
| 0 | `g` | `X^g` |
| 1 | `g a b` | `(a X + b)^g` for `X >= -b / a`, else 0 |
| 2 | `g a b c` | `(a X + b)^g + c` for `X >= -b / a`, else `c` |
| 3 | `g a b c d` | `(a X + b)^g` for `X >= d`, else `c X` |
| 4 | `g a b c d e f` | `(a X + b)^g + e` for `X >= d`, else `c X + f` |

An s15Fixed16 value is the signed 32-bit integer divided by 65536 (exact in `f64`). The built-in profiles are: **sRGB** (the primaries `R (0.64, 0.33)`, `G (0.30, 0.60)`, `B (0.15, 0.06)`, white `(0.3127, 0.3290)`, the sRGB curve, which is `profile.srgb_decode` forward and `profile.srgb_encode` back and equals the `para` type 3 curve with `g = 2.4`, `a = 1/1.055`, `b = 0.055/1.055`, `c = 1/12.92`, `d = 0.04045`) and **sRGB with gamma `q`** (the same primaries and the curve type 0 with `g = q / 65536`). `None` is sRGB.

```noema cm.model
def cm.mat_vec :: icc_mat3 -> f64 -> f64 -> f64 -> (f64, f64, f64).
cm.mat_vec(M, X, Y, Z) :=
    ( (m00(M) * X + m01(M) * Y) + m02(M) * Z,
      (m10(M) * X + m11(M) * Y) + m12(M) * Z,
      (m20(M) * X + m21(M) * Y) + m22(M) * Z ).

def cm.det :: icc_mat3 -> f64.
cm.det(M) :=
    ( m00(M) * (m11(M) * m22(M) - m12(M) * m21(M))
      - m01(M) * (m10(M) * m22(M) - m12(M) * m20(M)) )
    + m02(M) * (m10(M) * m21(M) - m11(M) * m20(M)).

def cm.inverse :: icc_mat3 -> icc_mat3.
cm.inverse(M) :=
    D is cm.det(M),
    IccMat3((m11(M) * m22(M) - m12(M) * m21(M)) / D, (m02(M) * m21(M) - m01(M) * m22(M)) / D, (m01(M) * m12(M) - m02(M) * m11(M)) / D,
         (m12(M) * m20(M) - m10(M) * m22(M)) / D, (m00(M) * m22(M) - m02(M) * m20(M)) / D, (m02(M) * m10(M) - m00(M) * m12(M)) / D,
         (m10(M) * m21(M) - m11(M) * m20(M)) / D, (m01(M) * m20(M) - m00(M) * m21(M)) / D, (m00(M) * m11(M) - m01(M) * m10(M)) / D).

def cm.mat_mul :: icc_mat3 -> icc_mat3 -> icc_mat3.
cm.mat_mul(A, B) :=
    IccMat3((m00(A) * m00(B) + m01(A) * m10(B)) + m02(A) * m20(B), (m00(A) * m01(B) + m01(A) * m11(B)) + m02(A) * m21(B), (m00(A) * m02(B) + m01(A) * m12(B)) + m02(A) * m22(B),
         (m10(A) * m00(B) + m11(A) * m10(B)) + m12(A) * m20(B), (m10(A) * m01(B) + m11(A) * m11(B)) + m12(A) * m21(B), (m10(A) * m02(B) + m11(A) * m12(B)) + m12(A) * m22(B),
         (m20(A) * m00(B) + m21(A) * m10(B)) + m22(A) * m20(B), (m20(A) * m01(B) + m21(A) * m11(B)) + m22(A) * m21(B), (m20(A) * m02(B) + m21(A) * m12(B)) + m22(A) * m22(B)).

def cm.clamp01 :: f64 -> f64.
cm.clamp01(X) := ( X < 0.0 -> 0.0 ; ( X > 1.0 -> 1.0 ; X ) ).

def cm.table_eval :: array(int) -> f64 -> f64.
cm.table_eval(T, X) :=
    N is array.len(T),
    P is cm.clamp01(X) * f64.of_int(N - 1),
    I is f64.to_int(f64.floor(P)),
    ( I >= N - 1 -> f64.of_int(array.get(T, N - 1)) / 65535.0
    ; ( f64.of_int(array.get(T, I)) / 65535.0
        + (f64.of_int(array.get(T, I + 1)) / 65535.0 - f64.of_int(array.get(T, I)) / 65535.0) * (P - f64.floor(P)) ) ).

def cm.para_eval :: int -> f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> f64.
cm.para_eval(K, G, A, B, C, D, E, F, X) :=
    ( K == 0 -> f64.pow(X, G)
    ; K == 1 -> ( X >= 0.0 - B / A -> f64.pow(A * X + B, G) ; 0.0 )
    ; K == 2 -> ( X >= 0.0 - B / A -> f64.pow(A * X + B, G) + C ; C )
    ; K == 3 -> ( X >= D -> f64.pow(A * X + B, G) ; C * X )
    ; ( X >= D -> f64.pow(A * X + B, G) + E ; C * X + F ) ).

def cm.curve_eval :: icc_curve -> f64 -> f64.
cm.curve_eval(C, X) :=
    case(C, [ Identity() => X,
              Srgb() => profile.srgb_decode(X),
              Gamma(G) => f64.pow(X, G),
              Table(T) => cm.table_eval(T, X),
              Para(K, G, A, B, Cc, D, E, F) => cm.para_eval(K, G, A, B, Cc, D, E, F, X) ]).

def cm.curve_inverse :: icc_curve -> f64 -> f64.
cm.curve_inverse(C, Y) :=
    case(C, [ Srgb() => profile.srgb_encode(Y),
              Identity() => Y,
              Gamma(G) => f64.pow(Y, 1.0 / G),
              _ => cm.curve_inverse_search(C, Y) ]).

def cm.curve_inverse_search :: icc_curve -> f64 -> f64.
cm.curve_inverse_search(C, Y) :=
    ( Y =< cm.curve_eval(C, 0.0) -> 0.0
    ; Y >= cm.curve_eval(C, 1.0) -> 1.0
    ; cm.bisect(C, Y, 0.0, 1.0, limit.icc_bisection_steps) ).

def cm.bisect :: icc_curve -> f64 -> f64 -> f64 -> int -> f64.
cm.bisect(C, Y, Lo, Hi, N) :=
    ( N == 0 -> (Lo + Hi) / 2.0
    ; ( cm.curve_eval(C, (Lo + Hi) / 2.0) < Y -> cm.bisect(C, Y, (Lo + Hi) / 2.0, Hi, N - 1) ; cm.bisect(C, Y, Lo, (Lo + Hi) / 2.0, N - 1) ) ).
```

**The pipeline** (REQ-PXL-1051). For a source profile `S` and a target profile `T`, each evaluable RGB, and an 8-bit straight RGB value `(R, G, B)`:

1. `lin_c = cm.curve_eval(TRC_S_c, V_c / 255)` for each channel `c`.
2. When the colorant matrices of `S` and `T` are equal (always for the built-in profiles of one primaries set) steps 2 and 4 are skipped. Otherwise `xyz = M_S · lin`, with `M_S` the matrix whose columns are the `rXYZ`, `gXYZ`, `bXYZ` colorants of `S` (for a built-in profile the D50 matrix of `cm.primaries_matrix`, below).
3. `lin' = clamp01(M_T^(-1) · xyz)` per channel (or `clamp01(lin)` when steps 2 and 4 are skipped).
4. `out_c = round_half_even(255 · cm.curve_inverse(TRC_T_c, lin'_c))`, an integer in `0..=255`.

A curve is inverted analytically when it is the built-in sRGB curve (`profile.srgb_encode`), the identity, or a pure gamma (`Y^(1/g)`); every other curve is inverted by `cm.curve_inverse`, a bisection of `limit.icc_bisection_steps` steps on `[0, 1]` of the forward function (monotone non-decreasing), which returns 0 when `Y` is at most the value at 0 and 1 when it is at least the value at 1. Both PCS values are D50, so no further adaptation applies (the colorants are already adapted, as the ICC specification requires). The rendering intent is relative colorimetric without black point compensation. Alpha is never changed; a fully transparent pixel is not converted. A Grayscale pixel with value `v` is converted as `(v, v, v)` and the output value is the result of the G channel; the alpha is untouched.

```noema cm.builtin
def cm.primaries_matrix :: f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> icc_mat3.
cm.primaries_matrix(Wx, Wy, Rx, Ry, Gx, Gy, Bx, By) :=
    Cols is IccMat3(Rx / Ry, Gx / Gy, Bx / By, 1.0, 1.0, 1.0, (1.0 - Rx - Ry) / Ry, (1.0 - Gx - Gy) / Gy, (1.0 - Bx - By) / By),
    W is ( Wx / Wy, 1.0, (1.0 - Wx - Wy) / Wy ),
    S is cm.mat_vec(cm.inverse(Cols), fst3(W), snd3(W), thd3(W)),
    Scaled is IccMat3(m00(Cols) * fst3(S), m01(Cols) * snd3(S), m02(Cols) * thd3(S),
                   m10(Cols) * fst3(S), m11(Cols) * snd3(S), m12(Cols) * thd3(S),
                   m20(Cols) * fst3(S), m21(Cols) * snd3(S), m22(Cols) * thd3(S)),
    cm.mat_mul(cm.bradford_to_d50(fst3(W), snd3(W), thd3(W)), Scaled).

def cm.bradford_to_d50 :: f64 -> f64 -> f64 -> icc_mat3.
cm.bradford_to_d50(Sx, Sy, Sz) :=
    B is IccMat3(0.8951, 0.2664, 0.0 - 0.1614, 0.0 - 0.7502, 1.7135, 0.0367, 0.0389, 0.0 - 0.0685, 1.0296),
    Src is cm.mat_vec(B, Sx, Sy, Sz),
    Dst is cm.mat_vec(B, 0.9642, 1.0, 0.8249),
    Scale is IccMat3(fst3(Dst) / fst3(Src), 0.0, 0.0, 0.0, snd3(Dst) / snd3(Src), 0.0, 0.0, 0.0, thd3(Dst) / thd3(Src)),
    cm.mat_mul(cm.inverse(B), cm.mat_mul(Scale, B)).

def cm.srgb_matrix :: icc_mat3.
cm.srgb_matrix := cm.primaries_matrix(0.3127, 0.3290, 0.64, 0.33, 0.30, 0.60, 0.15, 0.06).

def cm.builtin_curve :: colour_profile -> icc_curve.
cm.builtin_curve(P) :=
    case(P, [ Srgb(G) => case(G, [ Some(Q) => Gamma(f64.of_int(Q) / 65536.0),
                                    None() => Srgb() ]),
              None() => Srgb(),
              _ => unreachable("cm.builtin_curve.icc") ]).

def cm.builtin_map :: colour_profile -> colour_profile -> int -> int.
cm.builtin_map(A, B, V) :=
    f64.to_int(f64.round_half_even(255.0 * cm.curve_inverse(cm.builtin_curve(B), cm.curve_eval(cm.builtin_curve(A), f64.of_int(V) / 255.0)))).
```

(The `Scale` matrix of `cm.bradford_to_d50` is the diagonal of the ratios of the destination and source cone responses. `fst3`, `snd3` and `thd3` are the components of a triple.)

## 4. Assign and Convert (REQ-PXL-1052)

The two commands of `classic-gaps/transfer-profile.md` section 4 take any `ColourProfile`, including `Icc`.

- **Assign** (`cmd:sprite.assign_profile`) replaces the sprite's profile and changes no pixel, palette or property other than the profile; the document's version number increases, so views refresh (the pixel editor's `AssignColorProfile`). Undo restores the old profile.
- **Convert** (`cmd:sprite.convert_profile`) converts, by the pipeline of section 3 from the sprite's profile to the target, every image cel of an RGBA or Grayscale sprite (never a tilemap cel) and every tile image (Eidovra decision: pixel editor converts cel images only and leaves tiles unconverted, which is a defect that the spec does not copy), and, for an RGBA or Indexed sprite, every entry of every palette of every frame (the RGB channels; alpha untouched); an Indexed sprite's pixel indices stay; a Grayscale sprite's palette is not touched. It then sets the profile. A Convert to the profile that the sprite already has changes nothing and is still one history entry (pixel editor disables the button in that case; the command is idempotent). Undo restores profile, images and palettes.
- **A profile that is not evaluable** (source or target, section 3): Convert behaves as the pixel editor's does (its conversion object is empty): no pixel is changed and the target profile is set, so it equals Assign, and the result carries the warning `ProfileNotEvaluable` in the third component of `ok(...)`. This replaces the error the former unsupported-conversion error of the earlier text, which is removed (ADR-1248). A gray profile on an RGB sprite is also not evaluable.
- **Derived layers** are refused as before (`err:image.derived_layer`).
- **Sprite Properties** (the UI of both commands): the field "Color Profile:" lists, in this order, None, sRGB, the profile the sprite has now (when it is not one of those, by its name), and every profile the host offers (section 6). The buttons "Assign Color Profile" and "Convert Color Profile" are enabled only when the selected entry differs from the sprite's current profile (by equality of the model: two profiles are equal when their kind and gamma are equal, or their bytes are equal), and the OK button is enabled only when they are not (pixel editor does the same). "Load profile file..." reads an ICC file through the host's file port (size at most `limit.icc_profile_bytes_max`, `err:sprite.profile_too_large` otherwise) and adds it to the list for this dialog.
- The label of the history entry is "Color Profile" as before; the pixel editor's two labels, "Assign Color Profile" and "Convert Color Profile", are the labels of the two buttons and are used for the two history entries (Eidovra decision: the earlier text used one label).

## 5. The preferences (REQ-PXL-1053)

The group `color` of `classic/part-d-preferences.md` section 1.4 gains these keys and its key `color.colour_management` changes its default (the pixel editor's defaults are from `data/pref.xml`).

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `color.colour_management` | bool | label "Color Management" | on | S-PREFS (the `color.manage` option of `pref.xml`, true); was off |
| `color.working_rgb_space` | text | `sRGB` or the name of a profile of section 6 | `sRGB` | S-PREFS (`working_rgb_space`) |
| `color.files_with_profile` | enum | `disable`, `embedded`, `convert`, `assign`, `ask` | `embedded` | S-PREFS ("Files with profile:" with "Don't handle color", "Use embedded profile", "Convert to working RGB space", "Assign working RGB space", "Ask") |
| `color.missing_profile` | enum | `disable`, `assign`, `ask` | `assign` | S-PREFS ("Missing profile:") |
| `color.window_profile` | enum | `monitor`, `srgb`, `specific` | `monitor` | S-PREFS ("Window Color Profile": "Use Current Monitor Color Profile", "Use sRGB Color Profile", "Use {name}") |
| `color.window_profile_name` | text | a profile name of section 6, used when `window_profile` is `specific` | empty | S-PREFS |

When `color.colour_management` is off: no profile is read from a file, every opened sprite has profile None, the working RGB space is None, PNG files are written without profile chunks, and the display transform is the identity (the pixel editor flag `preserveColorProfile` is false and `get_working_rgb_space_from_preferences` returns none). The preferences are UI-stored, as the rest of the group; a change applies to files opened after it and to the display at once.

## 6. The host's profiles (REQ-PXL-1053, REQ-PXL-1055)

The list of profiles pixel editor shows is what the operating system reports. Eidovra reads it through two operations of the host port (`platforms/`: a capability row, reversible): `host.colour_profiles() -> Vec<ProfileName>` (the installed profiles, names at most 255 bytes, at most 256 entries) and `host.colour_profile_bytes(name) -> Option<Vec<u8>>` (at most `limit.icc_profile_bytes_max`; the host returns only the bytes of a profile it lists, never an arbitrary path). `host.display_profile(window) -> Option<Vec<u8>>` returns the profile of the monitor that shows the window. A host that cannot answer (the browser host) returns an empty list and `None`; the preference `monitor` then behaves as `srgb`. The returned bytes are untrusted input: they go through `cm.parse` like any file.

## 7. Files, new sprites and display

### 7.1 Opening a file (REQ-PXL-1054)

The profile the file carries is: an `iCCP` chunk (an `Icc` profile); an `sRGB` chunk (sRGB); a `cHRM` chunk with or without `gAMA` (a synthesised `Icc` profile of section 7.3); `gAMA` alone (sRGB with gamma `round_half_even(65536 / g)` where `g = gAMA / 100000`, kept only when the result is in `1..=limit.profile_gamma_max`, else treated as no profile with warning `PngGammaIgnored`); or the `0x2007` chunk of an `.pixel-editor` file (type 1 gives sRGB with its gamma, type 2 gives `Icc`, type 0 none). A PNG with none of these has no embedded profile (pixel editor then assumes sRGB for PNG until the policy below decides). After decoding, with `color.colour_management` on, the policy is:

| The file | `color.files_with_profile` / `color.missing_profile` | Result |
|---|---|---|
| has a profile | `disable` | profile None |
| has a profile | `embedded` | the file's profile is kept |
| has a profile | `convert` | converted to the working RGB space (no change when the profiles are equal) |
| has a profile | `assign` | the working RGB space is assigned, pixels unchanged |
| has a profile | `ask` | the dialog titled "Color Profile" with the text "The sprite contains a color profile." and the four choices (use the embedded profile, convert, assign, do not handle); with no UI (CLI, MCP) the choice is `embedded` |
| has no profile | `disable` | profile None |
| has no profile | `assign` | the working RGB space is assigned |
| has no profile | `ask` | the dialog with the text "The sprite doesn't contain a color profile." and the two choices assign and do not handle; with no UI the choice is `assign` |

With the preference off the result is always profile None. The same table applies to every import that carries a profile (PNG, `.pixel-editor`, and the formats that carry none behave as "has no profile"). The CLI never asks (`classic-gaps/sequence-cli.md`).

### 7.2 Saving a file

An `.pixel-editor` file writes the `0x2007` chunk from the sprite's profile (type 0, 1 or 2; the stored-form clause of section 2 decides type 2). PNG export writes `sRGB` for an sRGB profile, `iCCP` for an `Icc` profile and nothing for None (the chunk list of `export/raster-maps.md` §2.1, extended by ADR-1248 with `gAMA` for sRGB with a gamma, written instead of `sRGB`, `100000 / g` rounded half even), only when `color.colour_management` is on. The profile name is the `iCCP` keyword (Latin-1, at most 79 bytes; characters outside Latin-1 become `?`).

### 7.3 A synthesised profile from `cHRM`

A PNG with `cHRM` (and `gAMA` or the sRGB gamma curve when absent) gets an `Icc` profile built by `cm.synth_icc`: a version 2.4 matrix profile, 128-byte header, seven tags (`wtpt`, `rXYZ`, `gXYZ`, `bXYZ`, `rTRC`, `gTRC`, `bTRC`; the three TRC records share one 16-byte `para` type 0 element), in that tag order, with every other header byte zero. Header fields: size; version `0x02400000`; class `mntr`; colour space `RGB `; PCS `XYZ `; signature `acsp`; illuminant `(0.9642, 1.0, 0.8249)`. The colorants are the columns of `cm.primaries_matrix(W, R, G, B)` (the D50-adapted matrix of section 3) in s15Fixed16 round half even, and `wtpt` is the white point adapted to D50, `(0.9642, 1.0, 0.8249)`. The name is `PNG cHRM`. The bytes are a pure function of the chunk values.

### 7.4 New sprites (REQ-PXL-1056)

`cmd:sprite.create` and every command that creates a sprite from nothing set the profile to the working RGB space of `color.working_rgb_space` (None when management is off), as the pixel editor's new file does. A sprite pasted as new or made from a selection takes the source sprite's profile.

### 7.5 The display transform (REQ-PXL-1055)

With `color.colour_management` on, the viewport and every thumbnail that shows sprite colours convert each displayed RGB value from the sprite's profile (None is sRGB) to the window profile (`monitor`: the profile of `host.display_profile`, or sRGB when none; `srgb`; `specific`: the named profile) by the pipeline of section 3. A window profile that is not evaluable gives the identity. The conversion changes only what is drawn: never the document, an export or a command result. The reference is `cm.convert_rgb` (the exact pipeline); a GPU path may use a precomputed 3-D table and may differ from it by at most 1 in any 8-bit channel (approximate class). The colour picker and the Eyedropper read document values, never converted ones (pixel editor converts the chosen colour for display only). A screenshot taken by the application is written in the display profile with the label "(Display Color Profile)" or in sRGB with "(sRGB Color Profile)" in the file name suffix, as the pixel editor's screenshot commands do (the commands exist as in `classic-gaps/session-help.md`).

## 8. Error codes

| Code | Meaning | Returned by |
|---|---|---|
| `err:sprite.profile_invalid` | The ICC bytes fail the validity rules of section 3 | `cmd:sprite.assign_profile`, `cmd:sprite.convert_profile` |
| `err:sprite.profile_too_large` | The ICC bytes exceed `limit.icc_profile_bytes_max` | `cmd:sprite.assign_profile`, `cmd:sprite.convert_profile` |

On import the same failures are warnings, not errors: the embedded profile is dropped, the sprite takes profile None and the warning `IccProfileInvalid` is recorded, so a damaged profile never prevents opening a file.

## 9. Requirements and criteria

### REQ-PXL-1050 — The ICC profile value: parse, validation, evaluability and limits

- **Statement:** `cm.parse` is a total pure function of the bytes that returns invalid, evaluable or not evaluable by the rules of section 3, within the limits; a valid profile's bytes are kept unchanged.
- **Priority:** must

#### AC-PXL-1050.1 — Parse classification

- **Criterion:** For 2,000 generated byte strings (valid RGB matrix profiles, gray profiles, lookup-table profiles, and strings damaged by one change of a size, signature, version, tag offset or tag size) `cm.parse` returns invalid exactly for the damaged ones, evaluable exactly for the matrix and gray forms, not evaluable for the lookup-table ones, and never fails to terminate or read past the end. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_icc_case,
        holds(cm.parse(bytes(C)) == cm.reference_class(bytes(C)))).
evidence := sampled(gen.IccCase, 2000).
```

#### AC-PXL-1050.2 — Limits

- **Criterion:** A byte string of 4,194,305 bytes returns `err:sprite.profile_too_large`, one of 4,194,304 valid bytes is accepted, and a tag count of 257 is invalid. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cmd.apply(pxl.fixture_state(), pxl.assign_icc_of_size(4194305)) == Err("sprite.profile_too_large"))
    & holds(result.is_ok(cmd.apply(pxl.fixture_state(), pxl.assign_icc_of_size(4194304))))
    & holds(cm.parse(pxl.icc_with_tag_count(257)) == Invalid()).
evidence := [concrete, concrete, concrete].
```

### REQ-PXL-1051 — The conversion arithmetic

- **Statement:** The conversion of an RGB value between two evaluable profiles is the pipeline of section 3 in `f64` by the float rule, the built-in pairs are the per-channel map `cm.builtin_map`, and an RGBA pixel's alpha and a fully transparent pixel never change.
- **Priority:** must

#### AC-PXL-1051.1 — Built-in pairs

- **Criterion:** For each ordered pair of sRGB and the gammas 1.0, 1.8, 2.2 and 3.0 and each of the 256 channel values, the converted value equals `cm.builtin_map`; converting sRGB to the same profile is the identity on every value; and the sRGB to gamma 2.2 to sRGB round trip returns every value within 1. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(A, builtin_profile, all(B, builtin_profile, all(V, u8,
        holds(cm.convert_channel(A, B, V) == cm.builtin_map(A, B, V))
        & (holds(A == B) => holds(cm.convert_channel(A, B, V) == V)))))
    & all(V, u8, holds(f64.abs(f64.of_int(cm.convert_channel(Srgb(Some(144179)), Srgb(None()), cm.convert_channel(Srgb(None()), Srgb(Some(144179)), V))) - f64.of_int(V)) =< 1.0)).
evidence := [exhaustive, exhaustive].
```

#### AC-PXL-1051.2 — Matrix and curve profiles

- **Criterion:** For 1,000 generated evaluable RGB profiles (random colorants of non-zero determinant, `curv` gamma, `curv` table and `para` types 0 to 4) and 1,000 random colours each, `cm.convert_rgb` equals the independent reference of the four steps of section 3, and a conversion from a profile to itself and back is within 1 in every channel for the profiles whose curves are strictly increasing. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_icc_pipeline_case,
        holds(cm.convert_rgb(src(C), dst(C), rgb(C)) == cm.reference_convert(src(C), dst(C), rgb(C)))).
evidence := sampled(gen.IccPipelineCase, 1000).
```

#### AC-PXL-1051.3 — Alpha, transparent pixels and Grayscale

- **Criterion:** For 500 generated sprites of each colour mode converted between two evaluable profiles, every alpha value is unchanged, every pixel with alpha 0 is unchanged, an Indexed sprite's indices are unchanged and its palette entries equal the converted colours, and a Grayscale value equals the G channel of the conversion of `(v, v, v)`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, color_mode, all(S, sprite,
        holds(pxl.alpha_and_transparent_index(pxl.converted_by_profile(S)) == pxl.alpha_and_transparent_index(S)
              and pxl.transparent_pixels(pxl.converted_by_profile(S)) == pxl.transparent_pixels(S)
              and pxl.converted_gray_values(S) == pxl.reference_gray_values(S)))).
evidence := sampled_each(gen.SpriteOfMode, 500).
```

### REQ-PXL-1052 — Assign and Convert with every profile, and the Sprite Properties rules

- **Statement:** Assign sets any valid profile and changes no pixel; Convert converts cel images, tile images and palettes and sets the profile, is idempotent for the same profile, and for a profile that is not evaluable changes no pixel, sets the profile and warns; both are one undo entry.
- **Priority:** must

#### AC-PXL-1052.1 — Assign and Convert, undo and the non-evaluable case

- **Criterion:** For 300 generated sprites and profiles of every kind (None, sRGB, sRGB with a gamma, an evaluable ICC profile, a profile that is not evaluable), Assign leaves the content hash unchanged except the profile; Convert to a not-evaluable profile or from one gives the same pixels as Assign and the warning `ProfileNotEvaluable`; Convert to the sprite's own profile changes no byte; one undo restores the content hash and the profile before the call. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(document.object_hash(document_of(cmd.next(cmd:history.undo(document(command(K)), actor(K), cmd.after(state(K), command(K)))), document(command(K)))) == document.object_hash(document_of(state(K), document(command(K))))))
    & all(K, pxl_unevaluable_profile_case,
        holds(pxl.pixels_after(K) == pxl.pixels_before(K) and pxl.warnings_of(K) == [ProfileNotEvaluable()])).
evidence := [sampled(gen.ProfileCommandCase, 300), sampled(gen.UnevaluableProfileCase, 300)].
```

#### AC-PXL-1052.2 — Sprite Properties buttons

- **Criterion:** In the application, the buttons Assign Color Profile and Convert Color Profile are disabled while the selected entry equals the sprite's profile and enabled when it differs, OK is enabled only while they are disabled, the list order is None, sRGB, the current profile, then the host's profiles, and a file larger than 4,194,304 bytes chosen with Load profile file is refused with `err:sprite.profile_too_large`. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite with the sRGB profile"), host_profiles(["Display P3", "Adobe RGB"]), file("large.icc", 4194305)].
do := [click("ui:menu.sprite.properties"), select_entry("Color Profile", "sRGB"), select_entry("Color Profile", "Display P3"), click("Load profile file...")].
expect := [buttons_enabled_after_same_entry == false, ok_enabled_after_same_entry == true, buttons_enabled_after_other_entry == true, ok_enabled_after_other_entry == false, list_order == ["None", "sRGB", "sRGB", "Display P3", "Adobe RGB"], load_error == "sprite.profile_too_large"].
```

### REQ-PXL-1053 — The colour management preferences

- **Statement:** The group `color` has the six keys of section 5 with the defaults of pixel editor; with management off no profile is read, every sprite has profile None and the display transform is the identity.
- **Priority:** must

#### AC-PXL-1053.1 — Defaults and the off state

- **Criterion:** The defaults are management on, working space `sRGB`, files with profile `embedded`, missing profile `assign`, window profile `monitor`; with management off, opening a file that carries each of the profile kinds gives profile None and exports write no profile chunk. Zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [defaults("color"), files_with_each_profile_kind(["icc", "srgb", "chrm", "gamma", "none"])].
do := [read_defaults(), set("color.colour_management", "off"), open_each_file(), export_each_sprite_as_png()].
expect := [default("color.colour_management") == "on", default("color.working_rgb_space") == "sRGB", default("color.files_with_profile") == "embedded", default("color.missing_profile") == "assign", default("color.window_profile") == "monitor", profile_after_open_with_management_off == "none", png_profile_chunks_with_management_off == 0].
```

### REQ-PXL-1054 — Files: the open-time policy and the profile in PNG and `.pixel-editor` files

- **Statement:** An opened file gets the profile its policy row of section 7.1 gives; a PNG with `iCCP`, `sRGB`, `cHRM` or `gAMA` carries the profile of section 7.1; saving writes the chunks of section 7.2.
- **Priority:** must

#### AC-PXL-1054.1 — The policy table

- **Criterion:** For each of the 5 options of the first preference and the 3 of the second, each with and without a profile in the file, and each of the 4 answers of the dialog, the resulting profile and pixels equal the table of section 7.1 (convert changes pixels, assign and the others do not), and with no UI the choice is `embedded` or `assign`. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(O, open_policy_case,
        holds(pxl.opened_profile(O) == pxl.reference_open_profile(O))
        & holds(pxl.opened_pixels(O) == pxl.reference_open_pixels(O))).
evidence := exhaustive.
```

#### AC-PXL-1054.2 — PNG chunks

- **Criterion:** For 500 generated PNG files carrying each of the chunk combinations `iCCP`, `sRGB`, `cHRM` with `gAMA`, `cHRM` alone, `gAMA` alone and none, the decoded profile is the one of section 7.1, the synthesised profile for `cHRM` equals `cm.synth_icc` of the chunk values byte for byte, and exporting the sprite writes `sRGB`, `iCCP`, `gAMA` or nothing as section 7.2 states. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, png_with_profile_chunks)].
forward := [import_png(), export_png()].
backward := [import_png()].
expect := [profile_after_import == reference_profile, synthesised_bytes_equal_cm_synth_icc, exported_chunks == reference_chunks, profile_after_reimport_equivalent == true].
samples := 500.
```

#### AC-PXL-1054.3 — The `.pixel-editor` profile chunk

- **Criterion:** 200 files whose `0x2007` chunk has type 2 and a valid ICC profile of 132 to 4,194,304 bytes decode to an `Icc` profile with the same bytes (stored as `eidovra.colour_profile.icc`) and encode back to a chunk with type 2 and the same bytes. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(200, pixel-editor_with_icc_chunk(1, 4194304))].
forward := [decode_pixel-editor()].
backward := [encode_pixel-editor()].
expect := [chunk_type == 2, chunk_bytes_equal == true, mismatches == 0].
samples := 200.
```

### REQ-PXL-1055 — The display transform

- **Statement:** With management on, drawn colours go from the sprite's profile to the window profile by `cm.convert_rgb` (the identity when the window profile is not evaluable), without changing any document value, export or command result.
- **Priority:** must

#### AC-PXL-1055.1 — Display only

- **Criterion:** For 300 sprites and window profiles of each kind (monitor, sRGB, specific, not evaluable), the drawn value of each sampled pixel is within 1 in every 8-bit channel of `cm.convert_rgb` of its document value (exactly equal for the reference renderer), the identity for a not-evaluable window profile, and the document hash, the export bytes and every command result are identical with the transform on and off. Zero differences.
- **Verification:** golden-image
- **Class:** approximate (1 per 8-bit channel)

```test
kind := golden_image.
given := [generated(300, sprites_with_window_profiles)].
golden := "cm.convert_rgb reference".
tolerance := max_channel_diff(1).
do := [render_viewport_with_management_on(), render_viewport_with_management_off(), export_png_both()].
expect := [document_hash_equal == true, export_bytes_equal == true, command_results_equal == true].
```

### REQ-PXL-1056 — New sprites take the working RGB space

- **Statement:** A sprite created from nothing has the profile of `color.working_rgb_space` (None when management is off).
- **Priority:** must

#### AC-PXL-1056.1 — New sprite profile

- **Criterion:** For each working space (`sRGB` and a named profile) and each state of the management preference, `cmd:sprite.create` gives the profile of section 7.4. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(W, working_space_case,
        holds(sprite.profile_of(cmd.next(cmd:sprite.create(state(W), pxl.new_sprite_options(W))), document_created_by(W), sprite_created_by(W)) == pxl.reference_new_profile(W))).
evidence := exhaustive.
```

## 10. Tests

### TEST-PXL-1050 — Verification of the profile value

- **Verifies:** AC-PXL-1050.1, AC-PXL-1050.2
- **Method:** property test against a reference parser written in the test from the ICC specification, plus unit cases at the limits.

### TEST-PXL-1051 — Verification of the arithmetic

- **Verifies:** AC-PXL-1051.1, AC-PXL-1051.2, AC-PXL-1051.3
- **Method:** exhaustive comparison of the built-in map; property tests against an independent reference of the four steps; the hardware-independence of the float rule is checked by running on two targets.

### TEST-PXL-1052 — Verification of assign and convert

- **Verifies:** AC-PXL-1052.1, AC-PXL-1052.2
- **Method:** property test with undo; UI interaction test of the Sprite Properties dialog.

### TEST-PXL-1053 — Verification of the preferences

- **Verifies:** AC-PXL-1053.1
- **Method:** integration test of defaults and of the off state.

### TEST-PXL-1054 — Verification of files

- **Verifies:** AC-PXL-1054.1, AC-PXL-1054.2, AC-PXL-1054.3
- **Method:** exhaustive policy table; round-trip tests over generated PNG and `.pixel-editor` files.

### TEST-PXL-1055 — Verification of the display transform

- **Verifies:** AC-PXL-1055.1
- **Method:** golden-image comparison against the reference renderer, with the document, export and command results compared byte for byte.

### TEST-PXL-1056 — Verification of new sprites

- **Verifies:** AC-PXL-1056.1
- **Method:** unit test over the working spaces.

## 11. Changes to other files

`classic-gaps/transfer-profile.md` section 4 (the model, the decision tables of both commands, the conversion rule, REQ-PXL-816 and its criteria, the error table, the surfaces); `formats/pxl-chunks.md` §3 row `0x2007` and `formats/types.md` (the `Icc` mapping row, the warnings `ProfileNotEvaluable` and `IccProfileInvalid`); `formats/png-gif.md` §2.3 rows `iCCP`, `gAMA` and `cHRM`; `export/raster-maps.md` §2.1 (`gAMA`); `classic/part-d-preferences.md` §1.4; `classic/part-d-session.md` (colour management); and the audit rows M49 and F40 cite this file. ADR-1153's sentence that no ICC library takes part is superseded for the profile kinds by ADR-1248: no library takes part, because the evaluator of section 3 is part of the specification (the owner decided 2026-12-12 not to add one).
