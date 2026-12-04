(* RTLinker.m3 - the parts of neocore's RTLinker that this rig needs: FixImports
   and the walk of FindModules (linking), and RunMainBody (initialisation).

   link_state of a module descriptor records progress.  The real linker has
   its own set of values; these are private to this stand-in:
     0 not seen    1 linked    2 body being run (or a unit it imports is)
     3 body has run

   RunMainBody of the real linker orders the units of an import cycle with the
   SEARHC strongly-connected-component algorithm.  Here a unit in progress
   is just skipped when it is met again; the order of units within a cycle
   (an interface and its implementation, typically) is then the order in
   which the walk finishes them, deepest first, which is what SEARHC gives
   for the cycles that occur here. *)

UNSAFE MODULE RTLinker;

IMPORT RT0;

CONST
  Seen    = 0;      (* "not seen" is any state below Linked *)
  Linked  = 1;
  Running = 2;
  Done    = 3;

PROCEDURE Link (m: RT0.ModulePtr) =
  VAR imp: RT0.ImportPtr;
  BEGIN
    IF (m = NIL) OR (m.link_state # Seen) THEN RETURN END;
    m.link_state := Linked;
    imp := m.imports;
    WHILE (imp # NIL) DO
      IF (imp.import = NIL) THEN imp.import := imp.binder (0) END;
      Link (imp.import);
      imp := imp.next;
    END;
  END Link;

PROCEDURE Run (m: RT0.ModulePtr) =
  VAR imp: RT0.ImportPtr;
  BEGIN
    IF (m = NIL) OR (m.link_state # Linked) THEN RETURN END;
    m.link_state := Running;
    imp := m.imports;
    WHILE (imp # NIL) DO
      Run (imp.import);
      imp := imp.next;
    END;
    m.link_state := Done;
    IF (m.binder # NIL) THEN EVAL m.binder (1) END;
  END Run;

PROCEDURE AddUnit (b: RT0.Binder) =
  VAR m: RT0.ModulePtr;
  BEGIN
    IF (b = NIL) THEN RETURN END;
    m := b (0);
    Link (m);
    Run (m);
  END AddUnit;

BEGIN
END RTLinker.
