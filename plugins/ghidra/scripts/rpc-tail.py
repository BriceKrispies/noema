"""Print the tail of the stdout and stderr of the last tool.run answer in an rpc output file: rpc-tail.py FILE [N]"""
import json, sys
r = json.loads(open(sys.argv[1]).read().splitlines()[-1])["result"]
n = int(sys.argv[2]) if len(sys.argv) > 2 else 3000
print({k: r.get(k) for k in ("outcome", "exitCode", "limits", "missingOutputs", "code", "message")})
print(r.get("stdout", "")[-n:])
print("STDERR", r.get("stderr", "")[-800:])
