import NoemaShell.Telemetry

/-! The Lake executable boundary. The original generated entry point still
owns its ABI, arguments, exit code and exceptions. No dependency from the
pure language or any individual plugin is required. -/
namespace NoemaShell.AutoTelemetry

@[extern "noema_invoke_main"] private opaque invoke (args : @& List String) : IO UInt32

@[export noema_record_main]
def record (args : List String) : IO UInt32 :=
  Telemetry.withSwitch args fun rest => do
    -- Keep the envelope separate from attributed work when computing coverage.
    Telemetry.span "process.main" do
      if Telemetry.enabledRaw () then
        if let some parent ← IO.getEnv "NOEMA_ANCESTOR_PID" then
          Telemetry.attr "ancestor" (fun _ => parent)
        try Journal.setEnvRaw "NOEMA_ANCESTOR_PID" (toString (Journal.pidRaw ())) catch _ => pure ()
      if let some group ← IO.getEnv "NOEMA_TEST_GROUP" then
        Telemetry.attr "test" (fun _ => group)
      if let some rev ← IO.getEnv "NOEMA_BUILD_REVISION" then
        Telemetry.attr "revision" (fun _ => rev)
      let rc ← invoke rest
      Telemetry.attrNat "exit" (fun _ => rc.toNat)
      return rc

end NoemaShell.AutoTelemetry
