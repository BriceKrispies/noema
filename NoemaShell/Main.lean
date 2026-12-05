import NoemaShell.Rpc
open NoemaShell Noema

def usage : String :=
  "noema rpc                      serve JSON-RPC 2.0 on stdin/stdout (one request per line)\n" ++
  "noema call METHOD [PARAMS]     answer one request (PARAMS: JSON object) and print the response\n" ++
  "noema describe                 print the self-description of the API"

def main (args : List String) : IO UInt32 := do
  let st := Api.ApiState.init
  match args with
  | ["rpc"] => discard <| Rpc.serve {} st; return 0
  | ["describe"] => IO.println (Rpc.callOnce st "noema.describe" "{}").2; return 0
  | ["call", m] => IO.println (Rpc.callOnce st m "{}").2; return 0
  | ["call", m, p] => IO.println (Rpc.callOnce st m p).2; return 0
  | _ => IO.eprintln usage; return 2
