(* RTThread.m3 - the handler chain for the single thread. *)

UNSAFE MODULE RTThread;

VAR handlers: ADDRESS := NIL;

PROCEDURE GetCurrentHandlers (): ADDRESS =
  BEGIN
    RETURN handlers;
  END GetCurrentHandlers;

PROCEDURE SetCurrentHandlers (h: ADDRESS) =
  BEGIN
    handlers := h;
  END SetCurrentHandlers;

BEGIN
END RTThread.
