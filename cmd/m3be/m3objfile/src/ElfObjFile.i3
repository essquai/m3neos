(* Copyright (C) 1994, Digital Equipment Corporation         *)
(* All rights reserved.                                      *)
(* See the file COPYRIGHT for a full description.            *)

(* An "ElfObjFile.T" is an object file that is written as a binary
   ELF32 relocatable (ET_REL, EM_386) that "ld" accepts directly. *)

INTERFACE ElfObjFile;

IMPORT M3ObjFile, Wr, Thread;

TYPE
  T <: M3ObjFile.T;

PROCEDURE New (): T;

PROCEDURE Dump (t: T; wr: Wr.T) RAISES {Wr.Failure, Thread.Alerted};
(* Writes the object file to "wr" and resets "t" for another unit.
   "wr" must be a binary-clean writer. *)

END ElfObjFile.
