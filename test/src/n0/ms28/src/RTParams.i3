(* RTParams.i3 - ms27 stand-in: there is no command line, so no parameter
   is ever present.  (The module body of RTExFrame asks for two; module
   bodies of units other than Hello are not run by this rig anyway.) *)

INTERFACE RTParams;

PROCEDURE IsPresent (n: TEXT): BOOLEAN;

END RTParams.
