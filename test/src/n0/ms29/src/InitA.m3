(* InitA.m3 *)

MODULE InitA;

IMPORT Order;

PROCEDURE Seven (): INTEGER =
  BEGIN
    RETURN 7;
  END Seven;

BEGIN
  v := Seven ();
  Order.log[Order.n] := 1;
  INC (Order.n);
END InitA.
