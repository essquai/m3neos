(* InitB.m3 *)

MODULE InitB;

IMPORT Order, InitA;

BEGIN
  w := 5;
  Order.log[Order.n] := 2 + 10 * InitA.v;
  INC (Order.n);
END InitB.
