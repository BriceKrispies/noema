import NoemaShell.Telemetry
import NoemaShell.Audit
import NoemaShell.AuditRoots

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args NoemaShell.Audit.run
