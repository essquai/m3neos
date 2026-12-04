(* Thread.m3 *)

UNSAFE MODULE Thread;

IMPORT Boot;

PROCEDURE Release (<*UNUSED*> m: Mutex) =
  BEGIN
    Boot.Putc (ORD ('T'));  Boot.Putc (ORD ('H'));  Boot.Putc (ORD ('R'));
    Boot.Putc (10);
    Boot.Exit (1);
  END Release;

BEGIN
END Thread.
