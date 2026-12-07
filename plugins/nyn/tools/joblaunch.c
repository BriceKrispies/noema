/* joblaunch: run a program under a Job Object with a memory cap and a wall limit (no AppContainer).
 *
 * Only for the one case the Noema sandbox cannot host: the nyn compiler's NMIR export.  The compiler spawns
 * clang and gcc with a null standard input, and the sandbox's token cannot open the NUL device (every spelling
 * fails with error 5), so the spawn is refused.  Everything else runs under noema-sandbox-demo.
 *
 *   joblaunch MEM_BYTES WALL_MS PROGRAM [ARGS...]
 *
 * The job has KILL_ON_JOB_CLOSE, a per-process and a per-job memory limit, and no breakaway; the wall limit
 * terminates the whole job.  The program's standard handles are this process's.  Exit code: the program's, or
 * 124 on the wall limit.  Prints one `JOB exit=.. peakBytes=.. wallMs=..` line to stderr.
 */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
  if (argc < 4) { fprintf(stderr, "usage: joblaunch MEM_BYTES WALL_MS PROGRAM [ARGS...]\n"); return 2; }
  unsigned long long mem = _strtoui64(argv[1], 0, 10);
  DWORD wall = (DWORD)strtoul(argv[2], 0, 10);
  if (mem == 0 || wall == 0) { fprintf(stderr, "joblaunch: MEM_BYTES and WALL_MS must be positive\n"); return 2; }
  size_t len = 1;
  for (int i = 3; i < argc; i++) len += strlen(argv[i]) + 3;
  char *cmd = (char *)malloc(len + 1);
  cmd[0] = 0;
  for (int i = 3; i < argc; i++) {
    if (i > 3) strcat(cmd, " ");
    strcat(cmd, "\"");
    strcat(cmd, argv[i]);
    strcat(cmd, "\"");
  }
  HANDLE job = CreateJobObjectA(0, 0);
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION li;
  memset(&li, 0, sizeof li);
  li.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_PROCESS_MEMORY |
                                        JOB_OBJECT_LIMIT_JOB_MEMORY | JOB_OBJECT_LIMIT_DIE_ON_UNHANDLED_EXCEPTION;
  li.ProcessMemoryLimit = (SIZE_T)mem;
  li.JobMemoryLimit = (SIZE_T)mem;
  if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, &li, sizeof li)) {
    fprintf(stderr, "joblaunch: cannot set the job limits (%lu); refusing to run\n", GetLastError());
    return 3;
  }
  STARTUPINFOA si;
  memset(&si, 0, sizeof si);
  si.cb = sizeof si;
  PROCESS_INFORMATION pi;
  if (!CreateProcessA(argv[3], cmd, 0, 0, TRUE, CREATE_SUSPENDED, 0, 0, &si, &pi)) {
    fprintf(stderr, "joblaunch: cannot start %s (%lu)\n", argv[3], GetLastError());
    return 3;
  }
  if (!AssignProcessToJobObject(job, pi.hProcess)) {
    fprintf(stderr, "joblaunch: cannot assign the process to the job (%lu); refusing to run\n", GetLastError());
    TerminateProcess(pi.hProcess, 3);
    return 3;
  }
  DWORD t0 = GetTickCount();
  ResumeThread(pi.hThread);
  DWORD w = WaitForSingleObject(pi.hProcess, wall);
  DWORD code = 124;
  if (w == WAIT_TIMEOUT) {
    TerminateJobObject(job, 124);
  } else {
    GetExitCodeProcess(pi.hProcess, &code);
  }
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION q;
  memset(&q, 0, sizeof q);
  QueryInformationJobObject(job, JobObjectExtendedLimitInformation, &q, sizeof q, 0);
  fprintf(stderr, "JOB exit=%lu timedOut=%s peakBytes=%llu wallMs=%lu\n", code, w == WAIT_TIMEOUT ? "true" : "false",
          (unsigned long long)q.PeakJobMemoryUsed, GetTickCount() - t0);
  CloseHandle(job);
  return (int)code;
}
