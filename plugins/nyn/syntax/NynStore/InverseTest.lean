import NynStore.Inverse

/-! Pure fixtures shared with the Nyn test executable. -/
namespace NynStore.InverseTest
open Inverse Literal

def check : Except String Unit := do
  unless (← uniqueBody #[7]) == 7 do throw "wrong literal body"
  for ks in [#[], #[7,8], #[1,7,8]] do
    if let .ok _ := uniqueBody ks then throw "non-unique literal body"
  let link : Noema.Layer2.Link := ⟨"nmir","fn","m.literal.7",[.node "m#f" 3 5 2 5 2]⟩
  let other := {link with down := [.node "m#g" 3 5 2 5 2]}
  unless ← ownsClosure "m#f" link (some link) do throw "lost contained closure"
  if ← ownsClosure "m#f" other (some other) then throw "selected unrelated closure"
  for stored in [none, some other, some {link with down := [.node "m#f" 3 6 2 6 2]}] do
    if let .ok _ := ownsClosure "m#f" link stored then throw "accepted stale containment"
  if let .ok _ := ownsClosure "m#f" other (some link) then throw "trusted stale owner"
  for (ty,s,n) in [("f32","0.22",0x3e6147ae), ("f32","0.37",0x3ebd70a4),
      ("f32","1.000000059604644775390625",0x3f800000),
      ("f32","1.000000178813934326171875",0x3f800002),
      ("f64","0.1",0x3fb999999999999a), ("i8","127",127), ("u8","255",255),
      ("bool","true",1), ("bool","false",0)] do
    unless (← Literal.parse ty s).bits == n do throw s!"wrong bits for {ty} {s}"
  for (ty,s) in [("i8","128"), ("u8","256"), ("f32","NaN"), ("bool","0"),
      ("f32","1.0 + 2.0"), ("u32","-1"), ("f16","1.0")] do
    if let .ok _ := Literal.parse ty s then throw s!"accepted {ty} {s}"
  let src := "// 0.22\r\nx = [0.22, 0.22];\n".toUTF8
  let v ← Literal.parse "f32" "0.375"
  let site ← atToken "test.nyn" src 2 12 0x3e6147ae v
  unless (← splice src site.offset site).data == "// 0.22\r\nx = [0.22, 0.375];\n".toUTF8.data do
    throw "wrong token"
  if let .ok _ := atToken "test.nyn" src 2 12 0 v then throw "stale token"
  if let .ok _ := atToken "test.nyn" src 2 13 0x3e6147ae v then throw "interior of token"
  unless (moveSpan site 7 ⟨7,2,16⟩).column == 17 && (moveSpan site 7 ⟨8,2,16⟩).column == 16 do
    throw "span shift"
  let a := Layout.L.array 5 (.prim "i32" 4)
  let (off,_) ← Layout.at? a ["3"]
  unless off == 12 do throw "array offset"
  if let .ok _ := Layout.at? a ["5"] then throw "array bounds"
  let e : Noema.Expr := .letE (.lit (.u64 4)) (.app (.var 0) (.lit (.u64 9)))
  let expected : Noema.Expr := .letE (.lit (.u64 4)) (.app (.var 0) (.lit (.u64 12)))
  unless replaceWord 9 12 e == expected && replaceWord 10 12 e == e do throw "kernel word edit"
  unless (writeBits ⟨#[5,6,7,8]⟩ 1 (← Literal.parse "u16" "258")).data == #[5,2,1,8] do
    throw "field changed adjacent bytes"

end NynStore.InverseTest
