import NoemaShell.Telemetry
def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun _ => pure 0
