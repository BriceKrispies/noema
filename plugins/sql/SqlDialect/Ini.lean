/-!
# INI values as configparser reads them (WG-6552)

`corpus/config/quarry.ini` is read by `tools/seed.py` through Python's `configparser` with default options: a
`[section]` header, `key = value` or `key: value`, keys lower-cased, values stripped, full-line comments starting
with `;` or `#`, blank lines ignored, no inline comments and no interpolation. `get` gives the value of one key of one
section as the first such line says it (a duplicate key is an error in configparser; the corpus has none).
-/
namespace SqlDialect.Ini

/-- The value of `key` in `sect`, when the text sets it. -/
def get (text sect key : String) : Option String :=
  let lines := (text.splitOn "\n").map fun l => l.trimAscii.toString
  let step : Option String × Option String → String → Option String × Option String := fun (cur, found) l =>
    if found.isSome then (cur, found)
    else if l.isEmpty || l.startsWith ";" || l.startsWith "#" then (cur, none)
    else if l.startsWith "[" && l.endsWith "]" then
      (some ((l.drop 1).dropEnd 1).toString, none)
    else
      match l.splitOn "=" with
      | k :: vs@(_ :: _) =>
        let k := k.trimAscii.toString.toLower
        let v := "=".intercalate vs |>.trimAscii.toString
        if cur == some sect && k == key then (cur, some v) else (cur, none)
      | _ =>
        match l.splitOn ":" with
        | k :: vs@(_ :: _) =>
          let k := k.trimAscii.toString.toLower
          let v := ":".intercalate vs |>.trimAscii.toString
          if cur == some sect && k == key then (cur, some v) else (cur, none)
        | _ => (cur, none)
  (lines.foldl step (none, none)).2

end SqlDialect.Ini
