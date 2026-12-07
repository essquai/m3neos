(* Copyright (C) 2026 Sunil Khare. All rights reserved. *)

(* Process.Create on wasm32 (register 93).  There is no fork there (proc_fork is
   unsupported in a plain module), so one call, WasixProc.Spawn, does what Create_ForkExec
   and ExecChild do on POSIX: it starts the program with the three standard descriptors
   redirected (or closed) and every other descriptor of ours closed in the child, but for
   the pre-opened directories.  Wait, Exit, GetID and the rest are ProcessPosixCommon's;
   the wait goes through SchedulerPosix.WaitProcess (WThread.m3) to waitpid in WasixProc.c.

   What differs from POSIX, all measured on Wasmer 7.5.0 (test/src/n0/ms31 and ms32):
   - "cmd" is looked for as a module file in our own file system; names without a '/' are
     searched on PATH by GetPathToExec, which checks permission bits that WASI does not
     report, so on wasm32 a program should be named with a '/'.
   - A relative name is made absolute against our working directory: the host needs one.
   - There is no shell fall-back for a file that is not a module: ENOEXEC is raised.
   - "wd" sets the host-side directory of the child.  A wasi-libc child still starts with
     "/" as its own idea of the directory and must chdir() itself.
   - An exit status above 79 reaches the parent as 79. *)

UNSAFE MODULE ProcessWasi EXPORTS Process;

IMPORT Cerrno, Ctypes, File, FilePosix, M3toC, OSError, OSErrorPosix, Pathname,
       Process, ProcessPosixCommon, RTLinker, Text, Thread, WasixProc;

CONST NoFileDescriptor: INTEGER = -1;

TYPE Spawner = Thread.Closure OBJECT OVERRIDES apply := SpawnerApply END;

PROCEDURE SpawnerApply (<*UNUSED*> self: Spawner): REFANY =
(* Goes deferred inside SpawnerLoop and never comes back. *)
  BEGIN
    WasixProc.SpawnerLoop ();
    RETURN NIL
  END SpawnerApply;

PROCEDURE Create (cmd: Pathname.T;
                  READONLY params: ARRAY OF TEXT;
                  env: REF ARRAY OF TEXT := NIL;
                  wd: Pathname.T := NIL;
                  stdin, stdout, stderr: File.T := NIL): Process.T
    RAISES {OSError.E} =
  VAR
    argx: ProcessPosixCommon.ArrCStr;
    envx: ProcessPosixCommon.ArrCStr := NIL;
    envp: Ctypes.char_star_star;
    wdstr: Ctypes.char_star := NIL;
    pid, err: INTEGER;
    inFd, outFd, errFd: INTEGER := NoFileDescriptor;
  BEGIN
    VAR path := ProcessPosixCommon.GetPathToExec (cmd); BEGIN
      IF NOT Pathname.Absolute (path) THEN
        path := Pathname.Join (Process.GetWorkingDirectory (), path, ext := NIL);
      END;
      argx := ProcessPosixCommon.AllocArgs (path, Pathname.Base (cmd), params)
    END;
    IF env # NIL THEN
      envx := ProcessPosixCommon.AllocEnv (env^);
      envp := ADR (envx[0])
    ELSE
      envp := LOOPHOLE (RTLinker.envp, Ctypes.char_star_star)
    END;
    IF wd # NIL AND NOT Text.Empty (wd) THEN
      wdstr := M3toC.SharedTtoS (wd)
    END;

    (* take the descriptors out of the traced File.Ts before the call *)
    IF stdin  # NIL THEN inFd  := stdin.fd  END;
    IF stdout # NIL THEN outFd := stdout.fd END;
    IF stderr # NIL THEN errFd := stderr.fd END;

    (* the first Create starts the one thread that does every spawn *)
    IF WasixProc.SpawnerClaim () # 0 THEN EVAL Thread.Fork (NEW (Spawner)) END;

    pid := WasixProc.Spawn (argx[0], ADR (argx[2]), envp, wdstr, inFd, outFd, errFd);
    err := Cerrno.GetErrno ();

    ProcessPosixCommon.FreeArgs (argx);
    IF envx # NIL THEN ProcessPosixCommon.FreeEnv (envx) END;
    IF wdstr # NIL THEN M3toC.FreeSharedS (wd, wdstr) END;

    IF pid < 0 THEN OSErrorPosix.Raise0 (err) END;
    RETURN NEW (Process.T, pid := pid)
  END Create;

BEGIN
END ProcessWasi.
