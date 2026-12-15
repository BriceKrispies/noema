import Noema.Layer1.SourceSeq
import Noema.Api.Json

/-! The declaration and identifier-call projection published by the checked TypeScript frontend.
Positions are one-based TypeScript (UTF-16) coordinates of the written callee token. -/
namespace Noema.Query.CallSites
open Noema Noema.Layer1

def rowTy := "q.IdentifierCallRow.v1"
def key (repo : String) := "q.identifier-calls:" ++ repo
def schema : ObjId × SemObject := (rowTy,.type ⟨0,[
  ⟨"Binding",[.str,.str,.str,.str]⟩,
  ⟨"Resolved",[.str,.int,.int,.str,.str,.str]⟩,
  ⟨"Unknown",[.str,.int,.int,.str,.str,.str]⟩]⟩)

def binding (file name declaration target : String) : DataVal :=
  .con rowTy 0 [strD file,strD name,strD declaration,strD target]

def occurrence (file : String) (line column : Nat) (written name evidence : String) (known : Bool) : DataVal :=
  .con rowTy (if known then 1 else 2) [strD file,natD line,natD column,strD written,strD name,strD evidence]

def object (repo : String) (rows : Array DataVal) : ObjId × SemObject :=
  (key repo,.value ⟨SourceSeq.ty (.adt rowTy []),SourceSeq.pack rows⟩)

def answer (obj : SemObject) (repo file name : String) (alsoPrefix : Option String) : Except String Json.J := do
  let .value v := obj | throw "invalid identifier call-site table"
  unless v.ty == SourceSeq.ty (.adt rowTy []) do throw "unsupported identifier call-site table version"
  let some rows := SourceSeq.unpack v.val | throw "invalid identifier call-site sequence"
  let mut selected := #[]
  for r in rows do
    if let .con _ 0 [.lit (.str f),.lit (.str s),.lit (.str decl),.lit (.str target)] := r then
      if f == file && s == name then selected := selected.push (decl,target)
  let [(decl,target)] := selected.toList | throw (if selected.isEmpty then s!"no declaration named {name} in {file}"
    else s!"ambiguous declaration {name} in {file} ({selected.size} bindings)")
  if target.isEmpty then throw s!"declaration {name} in {file} resolves outside this project"
  let mut calls := #[]
  for r in rows do
    match r with
    | .con _ 0 _ => continue
    | .con _ tag [.lit (.str f),ln,col,.lit (.str spelling),.lit (.str ident),.lit (.str why)] =>
      unless tag == 1 || tag == 2 do throw "invalid identifier call-site row"
      let some line := natOf? ln | throw "invalid identifier call-site line"
      let some column := natOf? col | throw "invalid identifier call-site column"
      let extra := alsoPrefix.any (ident.startsWith ·)
      let direct := tag == 1 && target == why
      unless direct || extra || (tag == 2 && ident == name) do continue
      let kind := if direct then "target" else if tag == 1 then "other" else "unknown"
      let metadata : List (String × Json.J) := if tag == 1 then [("binding",.str why)] else [("reason",.str why)]
      calls := calls.push (Json.J.obj ([("file",.str f),("line",.num line),("column",.num column),
        ("callee",.str spelling),("kind",.str kind)] ++ metadata))
    | _ => throw "invalid identifier call-site row"
  return .obj [("repo",.str repo),("file",.str file),("symbol",.str name),("declaration",.str decl),
    ("binding",.str target),("calls",.arr calls.toList)]

end Noema.Query.CallSites
