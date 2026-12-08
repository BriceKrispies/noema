import DataFormats.Value
/-!
# Visual Studio solution files (WG-6552)

The `.sln` subset the corpus uses, decoded to the model that Microsoft's own solution parser gives (the reference is
`Microsoft.Build.Construction.SolutionFile` of the pinned SDK, `plugins/data/oracle/reference/sln`):

* an optional UTF-8 byte-order mark, then the header line `Microsoft Visual Studio Solution File, Format Version 12.00`;
* `#` comment lines and blank lines anywhere at top level;
* `VisualStudioVersion` and `MinimumVisualStudioVersion` (accepted, not part of the model);
* `Project("{type}") = "name", "path", "{guid}"` followed by `EndProject`; a type GUID must be one the decoder names
  (`{9A19103F-16F7-4668-BE54-9A1E7A4F7556}` is `KnownToBeMSBuildFormat`);
* a `Global` block with the sections `SolutionConfigurationPlatforms` (its left sides are the configurations),
  `ProjectConfigurationPlatforms` and `SolutionProperties` (line shape checked, not part of the model).

The model: `projects` (name, path, guid, type, parent: null) in file order, and `configurations` (full name, configuration,
platform, split at the first `|`) in file order. Refused by name: a `ProjectSection`, a nested project, any other section,
a project type GUID the decoder does not name, a malformed line, a missing header, an unterminated block.

Line breaks: CRLF or LF; indentation is not significant to the model.
-/
namespace DataFormats.Sln

structure Proj where
  name : String
  path : String
  guid : String
  typeName : String

structure Out where
  projs : List Proj := []
  cfgs : List (String × String × String) := []

inductive Mode where
  | top
  | afterProject (p : Proj)
  | global
  | section (name : String)

def headerLine : String := "Microsoft Visual Studio Solution File, Format Version 12.00"

def stripLead (s : String) : String := String.ofList (s.toList.dropWhile fun c => c == ' ' || c == '\t')

def stripPrefix (p s : String) : Option String :=
  if s.startsWith p then some (String.ofList (s.toList.drop p.length)) else none

def typeName : String → Option String
  | "{9A19103F-16F7-4668-BE54-9A1E7A4F7556}" => some "KnownToBeMSBuildFormat"
  | _ => none

def parseProject (t : String) : Except String Proj :=
  match t.splitOn "\"" with
  | [a, ty, b, n, c, p, d, g, e] =>
    if a != "Project(" || b != ") = " || c != ", " || d != ", " || e != "" then .error "a malformed Project line"
    else match typeName ty with
      | some tn => .ok { name := n, path := p, guid := g, typeName := tn }
      | none => .error "a project type GUID the decoder does not name"
  | _ => .error "a malformed Project line"

def sectionKind (name : String) : Bool :=
  name == "SolutionConfigurationPlatforms" || name == "ProjectConfigurationPlatforms" || name == "SolutionProperties"

def run (mode : Mode) (acc : Out) (hdr : Bool) : List String → Except String (Out × Bool)
  | [] =>
    match mode with
    | Mode.top => if hdr then .ok (acc, hdr) else .error "the header line is missing"
    | _ => .error "an unterminated block"
  | l :: ls =>
    let t := stripLead l
    match mode with
    | Mode.top =>
      if t == "" then run Mode.top acc hdr ls
      else if t.startsWith "#" then run Mode.top acc hdr ls
      else if t == headerLine then
        if hdr then .error "a second header line" else run Mode.top acc true ls
      else if !hdr then .error "the header line is missing or not first"
      else if t.startsWith "Project(" then
        match parseProject t with
        | .ok p => run (Mode.afterProject p) acc hdr ls
        | .error e => .error e
      else if t == "Global" then run Mode.global acc hdr ls
      else match t.splitOn " = " with
        | [k, _] =>
          if k == "VisualStudioVersion" || k == "MinimumVisualStudioVersion" then run Mode.top acc hdr ls
          else .error "a top-level line the decoder does not name"
        | _ => .error "a top-level line the decoder does not name"
    | Mode.afterProject p =>
      if t == "EndProject" then run Mode.top { acc with projs := acc.projs ++ [p] } hdr ls
      else .error "a project block other than EndProject (a ProjectSection is refused)"
    | Mode.global =>
      if t == "EndGlobal" then run Mode.top acc hdr ls
      else match stripPrefix "GlobalSection(" t with
        | some rest =>
          match rest.splitOn ") = " with
          | [name, kind] =>
            if sectionKind name && (kind == "preSolution" || kind == "postSolution") then
              run (Mode.section name) acc hdr ls
            else .error "a global section the decoder does not name"
          | _ => .error "a malformed GlobalSection line"
        | none => .error "a global line the decoder does not name"
    | Mode.section name =>
      if t == "EndGlobalSection" then run Mode.global acc hdr ls
      else match t.splitOn " = " with
        | [a, _] =>
          if name == "SolutionConfigurationPlatforms" then
            match a.splitOn "|" with
            | [c, pl] => run (Mode.section name) { acc with cfgs := acc.cfgs ++ [(a, c, pl)] } hdr ls
            | _ => .error "a configuration without a platform"
          else run (Mode.section name) acc hdr ls
        | _ => .error "a section line that is not Key = Value"

def projValue (p : Proj) : Value :=
  Value.obj [
    (Key.str "name", Value.str p.name),
    (Key.str "path", Value.str p.path),
    (Key.str "guid", Value.str p.guid),
    (Key.str "type", Value.str p.typeName),
    (Key.str "parent", Value.null)]

def cfgValue (c : String × String × String) : Value :=
  Value.obj [
    (Key.str "full", Value.str c.1),
    (Key.str "config", Value.str c.2.1),
    (Key.str "platform", Value.str c.2.2)]

/-- Decodes a solution file to its model, or refuses it with the reason. -/
def decode (text : String) : Except String Value :=
  let body := match text.toList with
    | '﻿' :: rest => String.ofList rest
    | _ => text
  let lines := (body.splitOn "\n").map fun l => if l.endsWith "\r" then String.ofList (l.toList.dropLast) else l
  match run Mode.top {} false lines with
  | .error e => .error e
  | .ok (acc, _) =>
    .ok (Value.obj [
      (Key.str "projects", Value.arr (acc.projs.map projValue)),
      (Key.str "configurations", Value.arr (acc.cfgs.map cfgValue))])

end DataFormats.Sln
