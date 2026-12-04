(* M3toC.i3 - ms27 stand-in: RTException.Crash converts an exception name
   with StoT.  Crash is reached only for an uncaught exception, and the
   RTError stand-in does not print its arguments. *)

UNSAFE INTERFACE M3toC;

IMPORT Ctypes;

PROCEDURE StoT (s: Ctypes.const_char_star): TEXT;

END M3toC.
