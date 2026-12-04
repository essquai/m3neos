(* Probe.i3 - ms27d: two exceptions declared in an interface, one ordinary
   and one implicit like RuntimeError.E, to tell "imported from an interface"
   apart from "implicit" when a handler names them. *)

INTERFACE Probe;

EXCEPTION P1 (INTEGER);

<*IMPLICIT*>
EXCEPTION P2 (INTEGER);

END Probe.
