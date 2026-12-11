module eid.impl.

def $colour.canonicalise :: arrow(adt(type:Rgba8, []), [], adt(type:Rgba8, [])).
$colour.canonicalise(Mk(R, G, B, A)) :=
    ( prim(iCmp(eq, u8), [A, lit(u8(0))])
      -> con(type:Rgba8, [], 'Mk', [lit(u8(0)), lit(u8(0)), lit(u8(0)), lit(u8(0))])
      ;  con(type:Rgba8, [], 'Mk', [R, G, B, A]) ).

def $palette.canonicalise_entry :: arrow(adt(type:PaletteEntry, []), [], adt(type:PaletteEntry, [])).
$palette.canonicalise_entry(Mk(C, N)) :=
    con(type:PaletteEntry, [], 'Mk', [app(ref($colour.canonicalise), C), N]).

def $palette.new :: arrow(array(adt(type:PaletteEntry, [])), [],
                          adt(eid.Result, [adt(type:Palette, []), str])).
$palette.new(Es) :=
    N is prim(arrLen(adt(type:PaletteEntry, [])), [Es]),
    ( prim(intEq, [N, lit(int(0))])
      -> con(eid.Result, [adt(type:Palette, []), str], 'Err', [lit(str("palette.min_size"))])
      ;  prim(intLt, [lit(int(256)), N])
      -> con(eid.Result, [adt(type:Palette, []), str], 'Err', [lit(str("palette.size_limit"))])
      ;  con(eid.Result, [adt(type:Palette, []), str], 'Ok',
             [con(type:Palette, [], 'Mk',
                  [prim(arrMap(adt(type:PaletteEntry, []), adt(type:PaletteEntry, [])),
                        [Es, ref($palette.canonicalise_entry)])])]) ).

def $palette.grey :: arrow(u8, [], adt(type:PaletteEntry, [])).
$palette.grey(I) :=
    V is prim(iBin(mul, u8), [lit(u8(17)), I]),
    con(type:PaletteEntry, [], 'Mk',
        [con(type:Rgba8, [], 'Mk', [V, V, V, lit(u8(255))]),
         con(eid.Option, [adt(type:PaletteName, [])], 'None', [])]).

def $palette.ramp :: arrow(u8, [], arrow(array(adt(type:PaletteEntry, [])), [], array(adt(type:PaletteEntry, [])))).
$palette.ramp(I, Acc) :=
    ( prim(iCmp(lt, u8), [I, lit(u8(16))])
      -> app(app(ref($palette.ramp), prim(iBin(add, u8), [I, lit(u8(1))])),
             prim(arrPush(adt(type:PaletteEntry, [])), [Acc, app(ref($palette.grey), I)]))
      ;  Acc ).

def $palette.default :: arrow(adt(type:ColorMode, []), [], adt(type:Palette, [])).
$palette.default(Rgba()) :=
    con(type:Palette, [], 'Mk', [app(app(ref($palette.ramp), lit(u8(0))), prim(arrEmpty(adt(type:PaletteEntry, [])), []))]).
$palette.default(Grayscale()) :=
    con(type:Palette, [], 'Mk', [app(app(ref($palette.ramp), lit(u8(0))), prim(arrEmpty(adt(type:PaletteEntry, [])), []))]).
$palette.default(Indexed(Mk(T))) :=
    Ramp is app(app(ref($palette.ramp), lit(u8(0))), prim(arrEmpty(adt(type:PaletteEntry, [])), [])),
    con(type:Palette, [], 'Mk',
        [( prim(iCmp(lt, u8), [T, lit(u8(16))])
           -> prim(arrSet(adt(type:PaletteEntry, [])),
                   [Ramp, prim(iToInt(u8), [T]),
                    con(type:PaletteEntry, [], 'Mk',
                        [con(type:Rgba8, [], 'Mk', [lit(u8(0)), lit(u8(0)), lit(u8(0)), lit(u8(0))]),
                         con(eid.Option, [adt(type:PaletteName, [])], 'None', [])])])
           ;  Ramp )]).


property AC-RAS-020.3 ::
    all(R, u8, all(G, u8, all(B, u8,
        obsEq(app(ref($colour.canonicalise), con(type:Rgba8, [], 'Mk', [R, G, B, lit(u8(0))])),
              con(type:Rgba8, [], 'Mk', [lit(u8(0)), lit(u8(0)), lit(u8(0)), lit(u8(0))]))))).

property AC-RAS-020.4 ::
    all(T, u8, holds(prim(intEq,
        [prim(arrLen(adt(type:PaletteEntry, [])),
              [case(app(ref($palette.default), con(type:ColorMode, [], 'Indexed', [con(type:PaletteIndex, [], 'Mk', [T])])),
                    [[E] => E])]),
         lit(int(16))]))).

evidence(TEST-RAS-028, AC-RAS-020.4, bounded([[u8(0)], [u8(15)], [u8(16)], [u8(255)]], 100000)).
evidence(TEST-RAS-020, AC-RAS-020.3, bounded([[u8(0), u8(0), u8(0)], [u8(255), u8(1), u8(2)], [u8(7), u8(7), u8(7)]], 100000)).

property AC-RAS-020.1 :: holds(hole(bool, "length-rule-needs-array-builder")).
property AC-RAS-020.2 :: holds(hole(bool, "palette-name-whitespace-set-undefined")).
note AC-RAS-020.2 :: refused(spec_unclear, "palette.md type:PaletteName: leading or trailing whitespace names no character set").
property INV-RAS-020 :: holds(hole(bool, "invariant-not-stated")).

note TEST-RAS-020 :: verifies([AC-RAS-020.1, AC-RAS-020.2, AC-RAS-020.3, INV-RAS-020]).
note TEST-RAS-028 :: verifies([AC-RAS-020.4]).
note $palette.new :: satisfies([REQ-RAS-020, INV-RAS-020]).
