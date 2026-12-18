import NoemaDist.DataProof

/-! A certificate for the *data* step of structured documents. It checks
the complete typed layout and semantic outputs in the caller's snapshot and
returns the decoded value to the application-specific proof. Independent
syntax steps, package resolution, tool selection and execution are separate. -/

namespace NoemaDist.StructuredProof
open Noema NoemaShell DataFormats DataProof

/-- Compare the ordered trees directly, including key types and numeric
spellings. Equality of serialized values would also require injectivity. -/
private def keyEq? : (x y : Key) → Option (PLift (x = y))
  | .str x, .str y => do return ⟨congrArg Key.str (← prove? (x = y)).down⟩
  | .num x, .num y => do return ⟨congrArg Key.num (← prove? (x = y)).down⟩
  | .bool x, .bool y => do return ⟨congrArg Key.bool (← prove? (x = y)).down⟩
  | .null, .null => some ⟨rfl⟩
  | _, _ => none

mutual
private def valueEq? : (x y : DataFormats.Value) → Option (PLift (x = y))
  | .null, .null => some ⟨rfl⟩
  | .str x, .str y => do return ⟨congrArg DataFormats.Value.str (← prove? (x = y)).down⟩
  | .num x, .num y => do return ⟨congrArg DataFormats.Value.num (← prove? (x = y)).down⟩
  | .bool x, .bool y => do return ⟨congrArg DataFormats.Value.bool (← prove? (x = y)).down⟩
  | .arr xs, .arr ys => do return ⟨congrArg DataFormats.Value.arr (← itemsEq? xs ys).down⟩
  | .obj xs, .obj ys => do return ⟨congrArg DataFormats.Value.obj (← fieldsEq? xs ys).down⟩
  | _, _ => none

private def itemsEq? : (xs ys : List DataFormats.Value) → Option (PLift (xs = ys))
  | [], [] => some ⟨rfl⟩
  | x :: xs, y :: ys => do
    let ⟨hv⟩ ← valueEq? x y
    let ⟨hs⟩ ← itemsEq? xs ys
    return ⟨by rw [hv,hs]⟩
  | _, _ => none

private def fieldsEq? : (xs ys : List (Key × DataFormats.Value)) → Option (PLift (xs = ys))
  | [], [] => some ⟨rfl⟩
  | (k,x) :: xs, (l,y) :: ys => do
    let ⟨hk⟩ ← keyEq? k l
    let ⟨hv⟩ ← valueEq? x y
    let ⟨hs⟩ ← fieldsEq? xs ys
    return ⟨by rw [hk,hv,hs]⟩
  | _, _ => none
end

def outputs (f : Document.Format) (bytes : ByteArray) (layout : ValueDecl) (encoded : DataVal) : Objects :=
  let sha := Hash.sha256HexBA bytes
  Document.types f ++
    [(Document.sourceKey f sha,.value layout),
     (Document.key f sha,.value ⟨.adt Oracle.valueId [],encoded⟩)]

def layoutReader : Document.Format → ByteArray → Option (ValueDecl × DataFormats.Value)
  | .toml, bytes => (TomlSource.readDocument bytes).toOption
  | .json, bytes => (JsonSource.readDocument bytes).toOption
  | _, _ => none

def layoutWriter : Document.Format → ValueDecl → Option ByteArray
  | .toml => TomlSource.write
  | .json => JsonSource.write
  | _ => fun _ => none

def reference : Document.Format → ByteArray → Option DataFormats.Value
  | .toml, bytes => do (Toml.decodeDocument (← String.fromUTF8? bytes)).toOption
  | .json, bytes => (Document.jsonReference bytes).toOption
  | _, _ => none

private theorem reads {path : String} {bytes : ByteArray} {os : Objects} {f : Document.Format}
    (supported : f = .toml ∨ f = .json) (format : Document.Format.ofPath path = some f)
    (read : (Document.objects f bytes).toOption = some os) :
    Reads "elaborator:data" path bytes os := by
  have h : Document.objects f bytes = .ok os := by
    cases e : Document.objects f bytes <;> simp_all [Except.toOption]
  unfold Reads
  simp only [reader?, DataFormats.Repository.plugin, List.head?_cons, Option.some.injEq]
  refine ⟨_,rfl,fun _ => ?_⟩
  rcases supported with rfl | rfl <;>
    simp only [format, h, bind, Except.bind] <;> exact ⟨_,rfl⟩

private theorem writes {snap : Snapshot} {path : String} {bytes : ByteArray}
    {f : Document.Format} {value : DataFormats.Value}
    (supported : f = .toml ∨ f = .json) (format : Document.Format.ofPath path = some f)
    (replay : (Document.replay f snap (Hash.sha256HexBA bytes)).toOption = some (bytes,value)) :
    DataProof.write snap path "elaborator:data" (Hash.sha256HexBA bytes) = some bytes := by
  have h : Document.replay f snap (Hash.sha256HexBA bytes) = .ok (bytes,value) := by
    cases e : Document.replay f snap (Hash.sha256HexBA bytes) <;> simp_all [Except.toOption]
  rcases supported with rfl | rfl <;>
    simp only [DataProof.write, reader?, DataFormats.Repository.plugin, List.head?_cons,
      bind, Option.bind, format, h] <;> rfl

/-- The consumer gets the same ordered tree from the layout reader, the
reference decoder, the live object, and the public query/print replay. -/
structure Meaning (snap : Snapshot) (path : String) (bytes : ByteArray) (ids : List ObjId)
    (value : DataFormats.Value) (f : Document.Format) (layout : ValueDecl) (encoded : DataVal) : Prop where
  supported : f = .toml ∨ f = .json
  format : Document.Format.ofPath path = some f
  source : layoutReader f bytes = some (layout,value)
  render : layoutWriter f layout = some bytes
  independent : reference f bytes = some value
  lower : Oracle.encode 260 value = some encoded
  decoded : Oracle.decode 260 encoded = some value
  replay : (Document.replay f snap (Hash.sha256HexBA bytes)).toOption = some (bytes,value)
  elaborates : Reads "elaborator:data" path bytes (outputs f bytes layout encoded)
  live : Live snap ids (outputs f bytes layout encoded)

def Corresponds (snap : Snapshot) (path plugin : String) (bytes : ByteArray)
    (ids : List ObjId) (value : DataFormats.Value) : Prop :=
  plugin = "elaborator:data" ∧
  DataProof.write snap path plugin (Hash.sha256HexBA bytes) = some bytes ∧
  (∃ raw, String.fromUTF8? bytes = some raw ∧ raw.toUTF8 = bytes) ∧
  ∃ f layout encoded, Meaning snap path bytes ids value f layout encoded

private def supported? : (f : Document.Format) → Option (PLift (f = .toml ∨ f = .json))
  | .toml => some ⟨.inl rfl⟩
  | .json => some ⟨.inr rfl⟩
  | _ => none

private def confirm? (x : Option DataFormats.Value) (v : DataFormats.Value) :
    Option (PLift (x = some v)) := do
  let ⟨a,ha⟩ ← x.attach
  let ⟨eq⟩ ← valueEq? a v
  return ⟨ha.trans (congrArg some eq)⟩

private def certificate? (snap : Snapshot) (path plugin : String) (bytes : ByteArray)
    (ids : List ObjId) : Option {v // Corresponds snap path plugin bytes ids v} := do
  let ⟨name⟩ ← prove? (plugin = "elaborator:data")
  let ⟨f,format⟩ ← (Document.Format.ofPath path).attach
  let ⟨supported⟩ ← supported? f
  let ⟨raw,utf8⟩ ← (String.fromUTF8? bytes).attach
  let ⟨roundTrip⟩ ← prove? (raw.toUTF8 = bytes)
  let ⟨(layout,v),source⟩ ← (layoutReader f bytes).attach
  let ⟨render⟩ ← prove? (layoutWriter f layout = some bytes)
  let ⟨independent⟩ ← confirm? (reference f bytes) v
  let ⟨encoded,lower⟩ ← (Oracle.encode 260 v).attach
  let ⟨decoded⟩ ← confirm? (Oracle.decode 260 encoded) v
  let os := outputs f bytes layout encoded
  let ⟨read⟩ ← prove? ((Document.objects f bytes).toOption = some os)
  let ⟨live⟩ ← live? snap ids os
  let ⟨(printed,val),result⟩ ← (Document.replay f snap (Hash.sha256HexBA bytes)).toOption.attach
  let ⟨exactBytes⟩ ← prove? (printed = bytes)
  let ⟨same⟩ ← valueEq? val v
  have replay : (Document.replay f snap (Hash.sha256HexBA bytes)).toOption = some (bytes,v) := by
    rw [result,exactBytes,same]
  have writer := writes supported format replay
  return ⟨v, name, by rw [name]; exact writer, ⟨raw,utf8,roundTrip⟩, f, layout, encoded,
    supported, format, source, render, independent, lower, decoded, replay, reads supported format read, live⟩

def decode? (snap : Snapshot) (path plugin : String) (bytes : ByteArray)
    (ids : List ObjId) : Option DataFormats.Value :=
  (certificate? snap path plugin bytes ids).map Subtype.val

theorem decode_sound {snap : Snapshot} {path plugin : String} {bytes : ByteArray}
    {ids : List ObjId} {value : DataFormats.Value}
    (h : decode? snap path plugin bytes ids = some value) :
    Corresponds snap path plugin bytes ids value := by
  obtain ⟨v,_,rfl⟩ := Option.map_eq_some_iff.mp h
  exact v.property

def check (snap : Snapshot) (path plugin : String) (bytes : ByteArray)
    (ids : List ObjId) : Bool :=
  (decode? snap path plugin bytes ids).isSome

theorem check_sound {snap : Snapshot} {path plugin : String} {bytes : ByteArray}
    {ids : List ObjId} (h : check snap path plugin bytes ids = true) :
    ∃ value, Corresponds snap path plugin bytes ids value := by
  obtain ⟨v,hv⟩ := Option.isSome_iff_exists.mp h
  exact ⟨v,decode_sound hv⟩

end NoemaDist.StructuredProof
