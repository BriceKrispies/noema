import DataFormats.Json
import DataFormats.Toml
import DataFormats.Yaml
import DataFormats.Ini
import DataFormats.Xml
import DataFormats.Sln
/-!
# `noemadata` (WG-6552)

    noemadata dump FORMAT FILE       the canonical value dump, one line per node; REFUSED and exit 1 on a refusal
    noemadata printback FORMAT FILE  ok when the lexer's raw texts concatenate to the file's bytes, else FAIL

FORMAT is `json`, `toml`, `yaml`, `ini` or `xml` (MSBuild files are XML; the `.sln` format is not).
-/

/-- The text of a file, which must be UTF-8. -/
def readText (path : System.FilePath) : IO (Option String) := do
  let bytes ← IO.FS.readBinFile path
  pure (String.fromUTF8? bytes)

def dumpCmd (format : String) (path : System.FilePath) : IO UInt32 := do
  match ← readText path with
  | none =>
    IO.println "REFUSED not UTF-8"
    return 1
  | some text =>
    match format with
    | "json" =>
      match DataFormats.Json.decode text with
      | .ok v =>
        for line in DataFormats.dump v do
          IO.println line
        return 0
      | .error why =>
        IO.println s!"REFUSED json: {why}"
        return 1
    | "toml" =>
      match DataFormats.Toml.decode text with
      | .ok v =>
        for line in DataFormats.dump v do
          IO.println line
        return 0
      | .error why =>
        IO.println s!"REFUSED toml: {why}"
        return 1
    | "yaml" =>
      match DataFormats.Yaml.decode text with
      | .ok v =>
        for line in DataFormats.dump v do
          IO.println line
        return 0
      | .error why =>
        IO.println s!"REFUSED yaml: {why}"
        return 1
    | "ini" =>
      match DataFormats.Ini.decode text with
      | .ok v =>
        for line in DataFormats.dump v do
          IO.println line
        return 0
      | .error why =>
        IO.println s!"REFUSED ini: {why}"
        return 1
    | "xml" =>
      match DataFormats.Xml.decode text with
      | .ok v =>
        for line in DataFormats.dump v do
          IO.println line
        return 0
      | .error why =>
        IO.println s!"REFUSED xml: {why}"
        return 1
    | "sln" =>
      match DataFormats.Sln.decode text with
      | .ok v =>
        for line in DataFormats.dump v do
          IO.println line
        return 0
      | .error why =>
        IO.println s!"REFUSED sln: {why}"
        return 1
    | other =>
      IO.println s!"REFUSED unknown format {other}"
      return 1

def printbackCmd (format : String) (path : System.FilePath) : IO UInt32 := do
  match ← readText path with
  | none =>
    IO.println "FAIL not UTF-8"
    return 1
  | some text =>
    match format with
    | "json" =>
      match DataFormats.Json.lexAt (text.toList.length + 1) text.toList with
      | none =>
        IO.println "FAIL lexical error"
        return 1
      | some toks =>
        if DataFormats.Json.printBack toks == text then
          IO.println "ok"
          return 0
        else
          IO.println "FAIL print-back differs"
          return 1
    | "toml" =>
      match DataFormats.Toml.lineItems text with
      | none =>
        IO.println "FAIL a line outside the supported subset"
        return 1
      | some items =>
        if String.intercalate "\n" (items.map (·.1)) == text then
          IO.println "ok"
          return 0
        else
          IO.println "FAIL print-back differs"
          return 1
    | "yaml" =>
      match DataFormats.Yaml.lineItems text with
      | none =>
        IO.println "FAIL a line outside the supported subset"
        return 1
      | some items =>
        if String.intercalate "\n" (items.map (·.1)) == text then
          IO.println "ok"
          return 0
        else
          IO.println "FAIL print-back differs"
          return 1
    | "ini" =>
      match DataFormats.Ini.lineItems text with
      | none =>
        IO.println "FAIL a line outside the supported subset"
        return 1
      | some _ =>
        if String.intercalate "\n" ((text.splitOn "\n").map id) == text then
          IO.println "ok"
          return 0
        else
          IO.println "FAIL print-back differs"
          return 1
    | "xml" =>
      match DataFormats.Xml.lexAt (text.toList.length + 1) text.toList with
      | none =>
        IO.println "FAIL a construct outside the subset"
        return 1
      | some toks =>
        if String.join (toks.map DataFormats.Xml.tokRaw) == text then
          IO.println "ok"
          return 0
        else
          IO.println "FAIL print-back differs"
          return 1
    | "sln" =>
      match DataFormats.Sln.decode text with
      | .error why =>
        IO.println s!"FAIL {why}"
        return 1
      | .ok _ =>
        if String.intercalate "\n" (text.splitOn "\n") == text then
          IO.println "ok"
          return 0
        else
          IO.println "FAIL print-back differs"
          return 1
    | other =>
      IO.println s!"FAIL unknown format {other}"
      return 1

def main (args : List String) : IO UInt32 := do
  match args with
  | ["dump", format, file] => dumpCmd format file
  | ["printback", format, file] => printbackCmd format file
  | _ =>
    IO.eprintln "usage: noemadata dump FORMAT FILE | noemadata printback FORMAT FILE"
    return 2

