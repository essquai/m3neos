(* Copyright (C) 2026 Sunil Khare. All rights reserved. *)

(* The WASIX process shim of unix/WASI/WasixProc.c (register 93), for neolib's
   Process.Create on wasm32.  See WasixProc.c for what was measured and why it is
   built this way. *)

INTERFACE WasixProc;

FROM Ctypes IMPORT int, const_char_star, char_star_star;

<*EXTERNAL "m3wx_spawn"*>
PROCEDURE Spawn (path        : const_char_star;
                 argv, envp  : char_star_star;
                 wd          : const_char_star;
                 stdin, stdout, stderr: int): int;
(* The pid of the child, or -1 with errno set.  "stdin", "stdout" and "stderr" are
   descriptors that become the child's 0, 1 and 2, or -1 to close that one in the
   child.  "envp" NIL inherits.  "wd" NIL or empty keeps the directory.  Needs the
   spawner thread to be running: see SpawnerClaim. *)

<*EXTERNAL "m3wx_spawner_claim"*>
PROCEDURE SpawnerClaim (): int;
(* Returns 1 exactly once per program: the caller must then fork a thread whose
   body is SpawnerLoop. *)

<*EXTERNAL "m3wx_spawner_loop"*>
PROCEDURE SpawnerLoop ();
(* The spawner thread's body.  Goes deferred for good and never returns.  Every
   spawn is done on this one thread, because a WASIX child lives only as long as
   the thread that spawned it. *)

END WasixProc.
