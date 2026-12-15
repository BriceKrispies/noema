import DataFormats.Json
import DataFormats.Toml
import DataFormats.Yaml
import DataFormats.Xml
import DataFormats.Ini
import DataFormats.Sln

namespace DataFormats

/-- Config decoders used both by the command-line oracle and by repository ingestion. -/
def decoder : String → Option (String → Except String Value)
  | "json" => some Json.decode
  | "toml" => some Toml.decode
  | "yaml" => some Yaml.decode
  | "ini" => some Ini.decode
  | "xml" => some Xml.decode
  | "sln" => some Sln.decode
  | _ => none

end DataFormats
