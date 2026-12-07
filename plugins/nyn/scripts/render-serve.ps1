# Supervisor of the nemora_render server (--serve) with the server genuinely inside the Noema sandbox.
# Called by `render.poses` (mode "serve"); see plugins/nyn/NynPlugin/Render.lean and docs/SECURITY.md.
#
# What it does, in the order it does it (the protocol is the one of tools/nemora_render/serve/serve.ps1 + submit.ps1,
# README "Render server"; golden-1 was captured exactly so):
#   1. takes the machine-wide GPU lock (the mutexes of C:\dev\gpu-lock\gpu-run.ps1, heavy job) unless -NoLock;
#   2. chooses a sandbox profile unique to this run (`noema.run.<pid>.<ticks>`), asks the launcher for the AppContainer
#      SID that profile will run under (`noema-sandbox-demo.exe --profile-sid`, before anything runs), and creates the
#      events pipe \\.\pipe\noema-rserve-<pid> with a DACL that grants read access to exactly that SID besides the owner
#      and SYSTEM (the default pipe DACL excludes AppContainers). No fixed shared SID is used (WG-6268);
#   3. starts noema-sandbox-demo.exe `--profile <run profile>`, which runs `nemora_render <world> <spv> --serve <inst>
#      --size WxH --scene-file <scene> --events <pipe>` inside AppContainer + Job Object (grants: read world, spv, inputs;
#      write instance directory and output directory);
#   4. pumps `--` step groups into the pipe until server.ready, writes req-1.txt (the request golden-1 used),
#      pumps until req-1.done, writes the quit request, pumps until the server exits;
#   5. prints the answer (req-1.result) and the sandbox driver's `EXIT <code> timedOut= mem= cpu=` line.
# With -PipeProbe the sandboxed program is `probe pipe <pipe>` (tools/probe/probe.c, a stand-in that only opens the pipe):
# no GPU, no renderer. It proves the events pipe opens inside the sandbox; the supervisor then ends the run.
# Prints `SHUTDOWN clean|pipe-closed|killed-after-quit|kill-failed|not-requested|probe-connected` (how the server ended
# after the quit request).
# Job accounting (WG-6461): the sandbox driver names its Job Object `Local\noema-job.<profile>`, and this supervisor opens
# it read-only (JOB_OBJECT_QUERY) to read the job's total user and kernel CPU time (ms) and peak job memory (bytes):
#   `READY userMs=.. kernelMs=.. peakMemBytes=.. wallMs=..`  printed when the server is ready (startup is done; what
#        follows is the pose phase). wallMs is this supervisor's clock from the driver's start.
#   `KILLED userMs=.. kernelMs=.. peakMemBytes=.. wallMs=..`  printed only when the supervisor ended the driver itself
#        (a server that did not exit after quit); the driver then prints no EXIT line.
#   The driver's own `EXIT <code> ... userMs= kernelMs= peakMemBytes= wallMs=` line (launch to exit, from the job) is
#        the final figure; it is copied into supervisor.log. A `?` means the job could not be queried.
# With -Telemetry the server is started with `--telemetry <run>/serve/telemetry.ntel --telemetry-hz <TelemetryHz>` (WG-6472): the
# program records spans, counters and samples of its main thread off the main thread; the file lies under the instance
# directory, which is granted for writing. `render.poses` turns it into telemetry-report.txt and telemetry.chrome.json.
# Exit status: 0 request answered `status ok` (or probe connected); 3 refused; 1 server failed; 124 timed out.
param(
    [Parameter(Mandatory = $true)][string]$Run,
    [Parameter(Mandatory = $true)][string]$Launcher,
    [Parameter(Mandatory = $true)][string]$Exe,
    [Parameter(Mandatory = $true)][string]$World,
    [Parameter(Mandatory = $true)][string]$Spv,
    [Parameter(Mandatory = $true)][string]$Ncam,
    [Parameter(Mandatory = $true)][string]$Scene,
    [string]$Size = '1600x900',
    [int]$Warmup = 60,
    [string]$Stage = '',
    [UInt64]$MemBytes = 17179869184,
    [UInt64]$CpuMs = 600000,
    [int]$TimeoutMin = 30,
    [switch]$NoLock,
    [switch]$Telemetry,
    [int]$TelemetryHz = 1000,
    [string]$LightRt = '',         # the baked light transfer file (WG-6538): --light-rt, with read authority for that file only
    [switch]$PipeProbe,
    [switch]$NoAuthoritySwitches   # a program built before default-deny (WG-6426): no --allow-* switches; the sandbox grants are unchanged
)
$ErrorActionPreference = 'Stop'
$Run = (Resolve-Path $Run).Path
$inDir = Join-Path $Run 'in'
$outDir = Join-Path $Run 'out'
$inst = Join-Path $Run 'serve'
New-Item -ItemType Directory -Force $inDir, $inst, $outDir | Out-Null
$log = Join-Path $Run 'supervisor.log'
function Say([string]$m) { Add-Content -Path $log -Value "$((Get-Date).ToString('s')) $m"; Write-Host $m }

# Reads the accounting of the sandbox job of profile $Profile while it exists (the driver holds it open).
if (-not ('NoemaJobAccounting' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class NoemaJobAccounting {
    [StructLayout(LayoutKind.Sequential)] public struct BasicAccounting {
        public long TotalUserTime; public long TotalKernelTime; public long ThisPeriodTotalUserTime;
        public long ThisPeriodTotalKernelTime; public uint TotalPageFaultCount; public uint TotalProcesses;
        public uint ActiveProcesses; public uint TotalTerminatedProcesses; }
    [StructLayout(LayoutKind.Sequential)] public struct BasicLimit {
        public long PerProcessUserTimeLimit; public long PerJobUserTimeLimit; public uint LimitFlags;
        public UIntPtr MinimumWorkingSetSize; public UIntPtr MaximumWorkingSetSize; public uint ActiveProcessLimit;
        public UIntPtr Affinity; public uint PriorityClass; public uint SchedulingClass; }
    [StructLayout(LayoutKind.Sequential)] public struct IoCounters {
        public ulong ReadOperationCount; public ulong WriteOperationCount; public ulong OtherOperationCount;
        public ulong ReadTransferCount; public ulong WriteTransferCount; public ulong OtherTransferCount; }
    [StructLayout(LayoutKind.Sequential)] public struct ExtendedLimit {
        public BasicLimit Basic; public IoCounters Io; public UIntPtr ProcessMemoryLimit; public UIntPtr JobMemoryLimit;
        public UIntPtr PeakProcessMemoryUsed; public UIntPtr PeakJobMemoryUsed; }
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern IntPtr OpenJobObject(uint access, bool inherit, string name);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool QueryInformationJobObject(IntPtr job, int cls, ref BasicAccounting info, uint len, IntPtr ret);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool QueryInformationJobObject(IntPtr job, int cls, ref ExtendedLimit info, uint len, IntPtr ret);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool CloseHandle(IntPtr h);
    const uint JOB_OBJECT_QUERY = 0x0004;
    const int BasicAccountingClass = 1;
    const int ExtendedLimitClass = 9;
    // "userMs=.. kernelMs=.. peakMemBytes=.." for the job named `name`, or "userMs=? kernelMs=? peakMemBytes=?".
    public static string Snapshot(string name) {
        IntPtr h = OpenJobObject(JOB_OBJECT_QUERY, false, name);
        if (h == IntPtr.Zero) return "userMs=? kernelMs=? peakMemBytes=?";
        try {
            BasicAccounting acct = new BasicAccounting();
            ExtendedLimit lim = new ExtendedLimit();
            if (!QueryInformationJobObject(h, BasicAccountingClass, ref acct, (uint)Marshal.SizeOf(typeof(BasicAccounting)), IntPtr.Zero)
                || !QueryInformationJobObject(h, ExtendedLimitClass, ref lim, (uint)Marshal.SizeOf(typeof(ExtendedLimit)), IntPtr.Zero))
                return "userMs=? kernelMs=? peakMemBytes=?";
            return string.Format("userMs={0} kernelMs={1} peakMemBytes={2}",
                acct.TotalUserTime / 10000, acct.TotalKernelTime / 10000, lim.PeakJobMemoryUsed.ToUInt64());
        } finally { CloseHandle(h); }
    }
}
'@
}
function Get-JobLine([string]$Profile, $Since) {
    $snap = try { [NoemaJobAccounting]::Snapshot("Local\noema-job.$Profile") } catch { 'userMs=? kernelMs=? peakMemBytes=?' }
    "$snap wallMs=$([int64]((Get-Date) - $Since).TotalMilliseconds)"
}

# --- GPU lock (same names and order as gpu-run.ps1) ---
$held = @(); $turn = $null; $slots = @(); $entry = $null
if (-not $NoLock) {
    $prefix = if ($env:NYN_GPU_LOCK_PREFIX) { $env:NYN_GPU_LOCK_PREFIX } else { 'nyn-gpu' }
    $qdir = if ($env:NYN_GPU_LOCK_QUEUE) { $env:NYN_GPU_LOCK_QUEUE } else { 'C:\dev\gpu-lock\queue' }
    New-Item -ItemType Directory -Force $qdir | Out-Null
    $entry = Join-Path $qdir ("{0}.txt" -f $PID)
    function Set-Entry([string]$state) {
        "pid=$PID`nstate=$state`nmode=heavy`nsince=$((Get-Date).ToString('s'))`ntimeout_min=$TimeoutMin`ncwd=$Run`nlog=$log`nrun=noema render.poses (serve) $Exe" |
            Out-File -FilePath $entry -Encoding utf8
    }
    $turn = New-Object System.Threading.Mutex($false, "Global\$prefix-heavy")
    $slots = @((New-Object System.Threading.Mutex($false, "Global\$prefix-slot-0")), (New-Object System.Threading.Mutex($false, "Global\$prefix-slot-1")))
    function Get-Mutex([System.Threading.Mutex]$mx) { try { [void]$mx.WaitOne() } catch [System.Threading.AbandonedMutexException] { } }
    Set-Entry 'waiting'
    Get-Mutex $turn
    foreach ($s in $slots) { Get-Mutex $s; $held += $s }
    Set-Entry 'running'
    Say 'gpu lock taken'
}
function Unlock-Gpu {
    foreach ($s in $held) { try { $s.ReleaseMutex() } catch { } }
    if ($turn) { try { $turn.ReleaseMutex() } catch { } }
    if ($entry) { Remove-Item $entry -ErrorAction SilentlyContinue }
}

$proc = $null; $pipe = $null; $code = 1; $shutdown = 'not-requested'; $profile = $null
$script:readyLine = $null; $script:killedLine = $null; $driverStart = $null
try {
    # --- this run's sandbox profile and the SID it will run under (known before the child runs) ---
    $profile = "noema.run.$PID.$((Get-Date).Ticks)"
    $sidLine = @(& $Launcher --profile-sid $profile 2>&1 | ForEach-Object { "$_" } | Where-Object { $_ -like 'SID *' })
    if ($LASTEXITCODE -ne 0 -or $sidLine.Count -ne 1) { throw "the sandbox launcher did not report the SID of profile $profile" }
    $sidStr = ($sidLine[0] -replace '^SID\s+', '').Trim()
    $acSid = New-Object System.Security.Principal.SecurityIdentifier($sidStr)
    Say "sandbox profile $profile, SID $sidStr"

    # --- events pipe readable by this run's AppContainer SID only ---
    $sec = New-Object System.IO.Pipes.PipeSecurity
    $me = [System.Security.Principal.WindowsIdentity]::GetCurrent().User
    $sec.AddAccessRule((New-Object System.IO.Pipes.PipeAccessRule($me, [System.IO.Pipes.PipeAccessRights]::FullControl, 'Allow')))
    $sys = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-18')
    $sec.AddAccessRule((New-Object System.IO.Pipes.PipeAccessRule($sys, [System.IO.Pipes.PipeAccessRights]::FullControl, 'Allow')))
    $rights = [System.IO.Pipes.PipeAccessRights]::ReadData -bor [System.IO.Pipes.PipeAccessRights]::ReadAttributes -bor
        [System.IO.Pipes.PipeAccessRights]::ReadExtendedAttributes -bor [System.IO.Pipes.PipeAccessRights]::ReadPermissions -bor
        [System.IO.Pipes.PipeAccessRights]::Synchronize
    $sec.AddAccessRule((New-Object System.IO.Pipes.PipeAccessRule($acSid, $rights, 'Allow')))
    $pipeName = "noema-rserve-$PID"
    $pipe = [System.IO.Pipes.NamedPipeServerStreamAcl]::Create($pipeName, [System.IO.Pipes.PipeDirection]::Out, 1,
        [System.IO.Pipes.PipeTransmissionMode]::Byte, [System.IO.Pipes.PipeOptions]::Asynchronous, 0, 4096, $sec)
    $chunk = [System.Text.Encoding]::ASCII.GetBytes(("--`n" * 1024))

    # --- the server, inside the sandbox (or the pipe stand-in with -PipeProbe) ---
    $a = @($Exe, '--grant-r', $World, '--grant-r', $Spv, '--grant-r', $inDir, '--grant-w', $inst, '--grant-w', $outDir)
    foreach ($d in ($Stage -split ';' | Where-Object { $_ })) { $a += @('--stage', $d) }
    # the baked light transfer (WG-6538): read by the program once; its sandbox grant is that one file
    if ($LightRt) { $a += @('--grant-r', (Split-Path -Parent $LightRt)) }   # the sandbox grants directories; render.poses checks the directory holds only this file
    $wallMs = [UInt64]($TimeoutMin * 60000 - 30000)
    $a += @('--mem', "$MemBytes", '--cpu', "$CpuMs", '--wall', "$wallMs", '--profile', $profile, '--')
    if ($PipeProbe) { $a += @('pipe', "\\.\pipe\$pipeName") }
    else {
        # the program holds no file authority until given roots (WG-6426); the same roots the sandbox grants
        if (-not $NoAuthoritySwitches) { $a += @('--allow-read', $World, '--allow-read', $Spv, '--allow-read', $inDir, '--allow-read', $inst, '--allow-write', $inst, '--allow-write', $outDir) }
        if ($LightRt -and -not $NoAuthoritySwitches) { $a += @('--allow-read', $LightRt) }
        $a += @($World, $Spv, '--serve', $inst, '--size', $Size, '--scene-file', (Join-Path $inDir (Split-Path $Scene -Leaf)),
            '--events', "\\.\pipe\$pipeName")
        if ($LightRt) { $a += @('--light-rt', $LightRt) }
        if ($Telemetry) { $a += @('--telemetry', (Join-Path $inst 'telemetry.ntel'), '--telemetry-hz', "$TelemetryHz") }
    }
    $proc = Start-Process -FilePath $Launcher -ArgumentList $a -NoNewWindow -PassThru `
        -RedirectStandardOutput (Join-Path $Run 'sandbox.out') -RedirectStandardError (Join-Path $Run 'sandbox.err')
    $driverStart = Get-Date
    Say "sandbox driver pid $($proc.Id)"

    function Invoke-Pump([scriptblock]$cond, [int]$timeoutSec) {
        $t0 = Get-Date
        while (-not (& $cond)) {
            if ($proc.HasExited) { return 'died' }
            if (((Get-Date) - $t0).TotalSeconds -gt $timeoutSec) { return 'timeout' }
            try {
                $task = $pipe.WriteAsync($chunk, 0, $chunk.Length)
                while (-not $task.Wait(1000)) {
                    if ($proc.HasExited) { return 'died' }
                    if (((Get-Date) - $t0).TotalSeconds -gt $timeoutSec) { return 'timeout' }
                }
            } catch { return 'died' }
        }
        return 'ok'
    }
    function Send-Request([int]$n, [string[]]$lines) {
        $tmp = Join-Path $inst "req-$n.tmp"
        Set-Content -Path $tmp -Value $lines
        Move-Item $tmp (Join-Path $inst "req-$n.txt")
    }

    # Shutdown: ask the server to quit and keep pumping (a server in its quit step may still need events); if it has not
    # exited after 60 s close the pipe (EOF, in case it blocks reading it) and wait 60 s more; then end the sandbox
    # driver itself. Killing the driver closes its Job Object (KILL_ON_JOB_CLOSE), which ends the sandboxed server:
    # taskkill /T on the sandboxed child is refused ("operation not supported"), so the driver owns termination.
    # Result: clean | pipe-closed | killed-after-quit | kill-failed.
    function Stop-Server {
        Send-Request 2 @('quit = 1')
        [void](Invoke-Pump { $proc.HasExited } 60)
        $ack = Join-Path $inst 'req-2.result'
        Say ("quit answer: " + $(if (Test-Path $ack) { (Get-Content $ack -Raw).Trim() -replace '\s+', ' ' } else { 'none' }))
        if ($proc.HasExited) { return 'clean' }
        Say 'server still alive 60 s after quit; closing the events pipe'
        try { $pipe.Dispose() } catch { }
        if ($proc.WaitForExit(60000)) { return 'pipe-closed' }
        $kids = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($proc.Id)" -ErrorAction SilentlyContinue | ForEach-Object { "$($_.ProcessId):$($_.Name)" })
        Say "still alive 120 s after quit; ending the sandbox driver (pid $($proc.Id), children: $($kids -join ' ')) to close its job"
        $script:killedLine = "KILLED $(Get-JobLine $profile $driverStart)"; Say $script:killedLine
        try { $proc.Kill() } catch { Say "driver kill failed: $_" }
        if ($proc.WaitForExit(30000)) { return 'killed-after-quit' }
        return 'kill-failed'
    }

    $wait = $pipe.BeginWaitForConnection($null, $null)
    $t0 = Get-Date
    while (-not $wait.AsyncWaitHandle.WaitOne(500)) {
        if ($proc.HasExited) { throw 'the sandboxed server exited before connecting to the events pipe (see sandbox.out, sandbox.err)' }
        if (((Get-Date) - $t0).TotalMinutes -gt 2) { throw 'the sandboxed server did not connect to the events pipe within 2 minutes' }
    }
    $pipe.EndWaitForConnection($wait)
    Say 'server connected to the events pipe'
    if ($PipeProbe) {
        Say "pipe probe: the sandboxed process (profile $profile) opened \\.\pipe\$pipeName"
        $shutdown = 'probe-connected'; $code = 0
    } else {
    $limit = $TimeoutMin * 60
    $ready = Join-Path $inst 'server.ready'
    $r = Invoke-Pump { Test-Path $ready } $limit
    if ($r -ne 'ok') { Say "server did not become ready: $r"; $code = if ($r -eq 'timeout') { 124 } else { 1 } }
    else {
        Say 'server ready'
        $script:readyLine = "READY $(Get-JobLine $profile $driverStart)"; Say $script:readyLine; Write-Output $script:readyLine
        # The request golden-1 used (golden1\serve\g1\s2176-1\req-1.txt), with this run's paths.
        Send-Request 1 @("# submitted $((Get-Date).ToString('s')) by noema render.poses", "ncam = $(Join-Path $inDir (Split-Path $Ncam -Leaf))",
            "out = $outDir", "warmup = $Warmup", "scene = $(Join-Path $inDir (Split-Path $Scene -Leaf))", 'timing = 1',
            "spv = $Spv", "world = $World", "size = $Size")
        $done = Join-Path $inst 'req-1.done'
        $r = Invoke-Pump { Test-Path $done } $limit
        if ($r -eq 'ok') {
            $res = @(Get-Content (Join-Path $inst 'req-1.result'))
            $res | ForEach-Object { Write-Output $_ }
            $status = ($res[0] -split ' ')[1]
            $code = if ($status -eq 'ok') { 0 } elseif ($status -eq 'refused') { 3 } else { 1 }
            $shutdown = Stop-Server
        } else {
            Say "request failed: $r"; $code = if ($r -eq 'timeout') { 124 } else { 1 }
        }
    }
    }
} catch {
    Say "error: $_"; $code = 1
} finally {
    if ($proc -and -not $proc.HasExited -and $profile -and -not $script:killedLine) {
        $script:killedLine = "KILLED $(Get-JobLine $profile $driverStart)"; Say $script:killedLine; Write-Output $script:killedLine
    }
    if ($proc -and -not $proc.HasExited) { try { $proc.Kill() } catch { Say "driver kill failed: $_" } }
    if ($proc) { [void]$proc.WaitForExit(60000) }
    if ($proc -and $proc.HasExited) { Say "sandbox driver exited with code $($proc.ExitCode)" }
    if ($pipe) { try { $pipe.Dispose() } catch { } }
    Unlock-Gpu
    Say 'gpu lock released'
}
Write-Output "SHUTDOWN $shutdown"
$so = Join-Path $Run 'sandbox.out'
if (Test-Path $so) { Get-Content $so | Where-Object { $_ -like 'EXIT *' } | ForEach-Object { Say $_; Write-Output $_ } }
exit $code
