(* Hello.m3 - stage-2 program: no heap, no TEXT, no exceptions, no threads. *)

UNSAFE MODULE Hello EXPORTS Main;

IMPORT Boot;

BEGIN
  Boot.Putc (ORD ('M'));
  Boot.Putc (ORD ('3'));
  Boot.Putc (ORD ('!'));
  Boot.Putc (10);
END Hello.
