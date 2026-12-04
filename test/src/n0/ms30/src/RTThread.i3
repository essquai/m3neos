(* RTThread.i3 - ms27 stand-in for neocore's RTThread.  The real interface
   brings in FloatMode, RTHeapRep and the thread machinery; RTExFrame needs
   only the per-thread exception-handler chain, and there is one thread. *)

UNSAFE INTERFACE RTThread;

PROCEDURE GetCurrentHandlers (): ADDRESS;
PROCEDURE SetCurrentHandlers (h: ADDRESS);

END RTThread.
