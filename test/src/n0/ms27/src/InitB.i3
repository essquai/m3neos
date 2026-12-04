(* InitB.i3 - ms27f: a module that imports InitA and reads its variable in
   its own body, so the log shows whether InitA's body had run by then. *)

INTERFACE InitB;

VAR w: INTEGER;

END InitB.
