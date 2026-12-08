# NSEM: the C# semantic export (WG-6542)

The exporter (`plugins/csharp/exporter/NoemaCsExport`, Roslyn 4.11.0) writes one text file per run: `nsem 1`, then one
record per line, tab-separated fields. `plugins/csharp/CsharpExport/Model.lean` decodes it (every field checked against
its class) and encodes it back; a file is exact when its records encode to its bytes (`noema-csharp check`). The record
shapes are the `schema` list in `Model.lean`.

## Census

The exporter counts per project (keys `type.*`, `member.*`, `op.*`, `class.*`, `effect.*`, `refusal.*`) and writes the
counts after the records of that project. `censusProblems` therefore recounts each project's own segment (a `project`
record starts a segment) and compares it with that segment's census records.

## Build settings and the two tool runs

The export runs as two tool runs of one staged .NET SDK tree (`scripts/export-quarry.sh`, `scripts/run-export.py`):

1. `msbuild -restore -t:Build` of the exporter, with `-m:1` and `-p:UseAppHost=false`. `-m:1` is required: MSBuild's
   out-of-process worker nodes cannot start inside the AppContainer (`Cannot acquire required number of nodes`), so one
   worker is used (the cap is two). `UseAppHost=false` because the apphost pack is not staged. The build's post-build
   step copies the files the export loads into the output holes (`NoemaPublish` in the csproj).
2. The staged `dotnet.exe` itself, with the built `NoemaCsExport.dll` as its first argument, on the corpus. The host is
   the sandboxed process, not a child of MSBuild. The inputs are the build's output blobs and the corpus sources.

The shared ASP.NET Core runtime is staged because the program's runtime configuration requires it (the Quarry service
is a web project). `execWork` is true: the tool loads what it builds.
