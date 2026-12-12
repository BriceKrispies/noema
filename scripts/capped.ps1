# Runs a program in a Windows Job Object with a memory cap (8 GB total) and a wall-time limit (WG-6596).
# Used only for a toolchain build that the AppContainer sandbox cannot be granted (cargo and rustc read the user's
# toolchain and registry trees, whose ACLs cannot be changed). Not a sandbox: it limits memory and time, nothing else.
#   powershell -File scripts/capped.ps1 -WallSec 900 -Exe C:\path\cargo.exe -ArgLine "check --offline" [-Dir DIR]
param([string]$Exe, [string]$ArgLine = "", [int]$WallSec = 900, [string]$Dir = (Get-Location).Path, [long]$MemBytes = 8000000000)
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public static class JobCap {
  [StructLayout(LayoutKind.Sequential)] struct BASIC { public long a; public long b; public uint LimitFlags; public UIntPtr min; public UIntPtr max; public uint ap; public UIntPtr aff; public uint pc; public uint sc; }
  [StructLayout(LayoutKind.Sequential)] struct IO { public ulong a,b,c,d,e,f; }
  [StructLayout(LayoutKind.Sequential)] struct EXT { public BASIC Basic; public IO Io; public UIntPtr ProcessMemoryLimit; public UIntPtr JobMemoryLimit; public UIntPtr PeakProcess; public UIntPtr PeakJob; }
  [DllImport("kernel32.dll")] static extern IntPtr CreateJobObject(IntPtr a, string n);
  [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr j, int c, ref EXT i, int l);
  [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr j, IntPtr p);
  public static IntPtr Make(long mem) {
    IntPtr j = CreateJobObject(IntPtr.Zero, null);
    EXT e = new EXT(); e.Basic.LimitFlags = 0x2000 | 0x200; e.JobMemoryLimit = (UIntPtr)(ulong)mem;
    SetInformationJobObject(j, 9, ref e, Marshal.SizeOf(typeof(EXT)));
    return j;
  }
  public static void Add(IntPtr j, IntPtr p) { AssignProcessToJobObject(j, p); }
}
"@
$job = [JobCap]::Make($MemBytes)
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Exe; $psi.Arguments = $ArgLine; $psi.WorkingDirectory = $Dir; $psi.UseShellExecute = $false
$p = [System.Diagnostics.Process]::Start($psi)
[JobCap]::Add($job, $p.Handle)
# at the wall limit: kill the program; closing the job (kill on close, when this script exits) ends every process
# left in it, so the whole tree stops even on Windows PowerShell 5, whose Process.Kill takes no argument
if (-not $p.WaitForExit($WallSec * 1000)) { try { $p.Kill() } catch {}; Write-Output "WALL-LIMIT"; exit 124 }
exit $p.ExitCode
