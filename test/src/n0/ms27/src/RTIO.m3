(* RTIO.m3 - nothing to print on; see the interface. *)

UNSAFE MODULE RTIO;

PROCEDURE PutText (<*UNUSED*> t: TEXT) =
  BEGIN
  END PutText;

PROCEDURE PutString (<*UNUSED*> s: ADDRESS) =
  BEGIN
  END PutString;

PROCEDURE PutInt (<*UNUSED*> i: INTEGER;  <*UNUSED*> width := 0) =
  BEGIN
  END PutInt;

PROCEDURE PutHex (<*UNUSED*> i: INTEGER;  <*UNUSED*> width := 0) =
  BEGIN
  END PutHex;

PROCEDURE PutAddr (<*UNUSED*> a: ADDRESS;  <*UNUSED*> width := 0) =
  BEGIN
  END PutAddr;

PROCEDURE Flush () =
  BEGIN
  END Flush;

BEGIN
END RTIO.
