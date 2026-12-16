import Lean
import NoemaShell.Plugin
import Noema.Layer1.SourceSeq

/-! Stable Lean toolchain selectors. Compare a parsed release with the
compiler linked into this distribution, without invoking elan, fetching a
toolchain or loading any configuration from the target. -/
namespace NoemaDist.Toolchain
open Noema NoemaShell Noema.Layer1

private def typeId := "lean.toolchain.Selection"
private def schema := SemObject.type ⟨0,[⟨"Stable", [.str,.str,.int,.int,.int,.str,.str,.bool]⟩]⟩
private def key (sha : String) := "lean.toolchain.selection:" ++ Lean.versionString ++ ":" ++ sha
private def claims (path : String) := path == "lean-toolchain" || path.endsWith "/lean-toolchain"

private def read (bytes : ByteArray) : Except String (ValueDecl × Bool) := do
  let some text := String.fromUTF8? bytes | throw "expected a UTF-8 toolchain selector"
  let ending := if text.endsWith "\r\n" then "\r\n" else if text.endsWith "\n" then "\n" else ""
  let [repo,tag] := (text.dropEnd ending.length).toString.splitOn ":" | throw "expected a tagged toolchain"
  let [org,project] := repo.splitOn "/" | throw "expected a toolchain repository"
  unless org == "leanprover" && project == "lean4" && tag.startsWith "v" do
    throw "unsupported Lean toolchain origin or tag"
  let release := (tag.drop 1).toString
  let [major,minor,patch] := release.splitOn "." | throw "expected a stable Lean release"
  let some [a,b,c] := [major,minor,patch].mapM String.toNat? | throw "invalid Lean release number"
  unless release == s!"{a}.{b}.{c}" do throw "noncanonical release number"
  let matched := release == Lean.versionString
  let v := DataVal.con typeId 0 [strD org,strD project,natD a,natD b,natD c,strD ending,
    strD Lean.versionString,.lit (.bool matched)]
  return (⟨.adt typeId [],v⟩,matched)

private def writer : SourceWriter := fun snap path sha => do
  guard (claims path)
  let obj ← snap.get? (key sha)
  return do
    let .value v := obj | throw "missing toolchain selection"
    let .con _ 0 [.lit (.str org),.lit (.str project),.lit (.int a),.lit (.int b),.lit (.int c),
      .lit (.str ending),_,_] := v.val | throw "invalid toolchain selection"
    let bytes := s!"{org}/{project}:v{a}.{b}.{c}{ending}".toUTF8
    unless Hash.sha256HexBA bytes == sha && (← read bytes).1 == v do
      throw "toolchain source or linked compiler differs from the recorded selection"
    return bytes

def plugin : Plugin where
  name := "lean-toolchain"
  elaborators := [{
    name := "lean-toolchain"
    claims
    writer
    read := fun _ _ bytes => pure do
      let (v,matched) ← read bytes
      return {
        objects := [(typeId,schema),(key (Hash.sha256HexBA bytes),.value v)]
        level := if matched then .meaning else .semantics
        reason := if matched then s!"Stable release selects the linked Lean compiler {Lean.versionString}"
                  else s!"Pinned Lean release differs from linked compiler {Lean.versionString}"}}]

end NoemaDist.Toolchain
