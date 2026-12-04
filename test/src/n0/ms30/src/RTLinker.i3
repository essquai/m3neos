(* RTLinker.i3 - ms27f stand-in for neocore's RTLinker, with the one
   procedure of the real interface that this rig needs, AddUnit.

   Two things have to happen to a unit before its code can run:

   - Its import links must be filled in.  A module reaches the global data of
     any other unit (an exception descriptor in an interface, say) through an
     import link, one per imported unit, whose "import" field is the other
     unit's module descriptor.  The compiler initialises only the "binder" and
     "next" fields; the runtime linker fills "import" in at startup.  Until
     it is, the address computed is NIL plus the offset, which is low memory.

   - Its module body must run, after the bodies of the units it imports.  The
     body is what initialises the unit's variables that are not constants. *)

UNSAFE INTERFACE RTLinker;

IMPORT RT0;

PROCEDURE AddUnit (b: RT0.Binder);
(* Link the unit whose binder is "b" and every unit it reaches, then run the
   module bodies of those not yet run, each after the bodies of its imports.
   Unlike the real AddUnit it does not yet type-check the units. *)

END RTLinker.
