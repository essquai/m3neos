(* Order.i3 - ms27f: a log the bodies of InitA and InitB write to, so that
   Hello can see in what order, and how often, module bodies ran. *)

INTERFACE Order;

VAR
  n: INTEGER := 0;
  log: ARRAY [0 .. 7] OF INTEGER;

END Order.
