(* Copyright (C) 1994, Digital Equipment Corporation         *)
(* All rights reserved.                                      *)
(* See the file COPYRIGHT for a full description.            *)
(*                                                           *)
(* Last modified on Mon Jan 30 08:32:52 PST 1995 by kalsow   *)

MODULE ElfObjFile;

IMPORT Wr, Word, Text, Thread, IntIntTbl;
IMPORT M3ObjFile, M3ID, Target;
FROM M3IR IMPORT Name, BitOffset, BitSize, ByteOffset, ByteSize, TypeUID;

TYPE
  Seg = M3ObjFile.Seg;

TYPE
  Byte = BITS 8 FOR [0..255];
  Bytes = REF ARRAY OF Byte;

TYPE
  SKind = { Text, Data, Bss, Extern };

CONST
  SegToKind = ARRAY Seg OF SKind { SKind.Text, SKind.Data };

TYPE
  SymbolList = REF ARRAY OF Symbol;
  Symbol = RECORD
    id     : M3ID.T;
    kind   : SKind;
    offset : INTEGER; (* align for SKind = Bss *)
    size   : INTEGER;
    export : BOOLEAN;
    used   : BOOLEAN;
  END;

TYPE
  Alignment = [0..3];
CONST
  AlignBytes = ARRAY Alignment OF [0..8] { 1, 2, 4, 8 };

TYPE
  RelocList = REF ARRAY OF Reloc;
  Reloc = RECORD
    src_sym, src_offset : INTEGER;
    target_sym          : INTEGER;
  END;

TYPE
  LineNumList = REF ARRAY OF LineNum;
  LineNum = RECORD pc, line: INTEGER; END;

REVEAL
  T = M3ObjFile.T BRANDED "ElfObjFile.T" OBJECT
    size     := ARRAY Seg OF INTEGER { 0, .. };
    bytes    := ARRAY Seg OF Bytes { NIL, .. };
    sym_map  : IntIntTbl.T := NIL;
    symbols  : SymbolList := NIL;
    n_syms   := 0;
    relocs   : RelocList := NIL;
    n_relocs := 0;
    n_bss    := 0;
    n_lines  := 0;
    last_pc  := 0;
    lines    : LineNumList := NIL;
    file     : TEXT := NIL;
  OVERRIDES
    cursor              := Cursor;
    backup              := Backup;
    append              := Append;
    appendBytes         := AppendBytes;
    patch               := Patch;
    relocate            := Relocate;
    import_symbol       := ImportSymbol;
    define_symbol       := DefineSymbol;
    define_bss_symbol   := DefineBssSymbol;
    move_symbol         := MoveSymbol;
    export_symbol       := ExportSymbol;
    set_source_file     := SetSourceFile;
    set_source_line     := SetSourceLine;

    declare_typename    := DeclareTypename;
    declare_array       := DeclareArray;
    declare_open_array  := DeclareOpenArray;
    declare_enum        := DeclareEnum;
    declare_enum_elt    := DeclareEnumElt;
    declare_packed      := DeclarePacked ;
    declare_record      := DeclareRecord;
    declare_field       := DeclareField;
    declare_set         := DeclareSet;
    declare_subrange    := DeclareSubrange;
    declare_pointer     := DeclarePointer;
    declare_indirect    := DeclareIndirect;
    declare_proctype    := DeclareProctype;
    declare_formal      := DeclareFormal;
    declare_raises      := DeclareRaises;
    declare_object      := DeclareObject;
    declare_method      := DeclareMethod;
    declare_opaque      := DeclareOpaque;
    reveal_opaque       := RevealOpaque;

    declare_exception   := DeclareException;
    declare_global      := DeclareGlobal;
    declare_constant    := DeclareConstant;

    declare_local       := DeclareLocal;
    declare_param       := DeclareParam;

    declare_procedure   := DeclareProcedure;
    begin_procedure     := BeginProcedure;
    end_procedure       := EndProcedure;

    begin_block         := BeginBlock;
    end_block           := EndBlock;

    note_procedure_origin := NoteProcedureOrigin;
  END;

PROCEDURE New (): T =
  BEGIN
    RETURN NEW (T);
  END New;

PROCEDURE Cursor (t: T;  s: Seg): INTEGER =
  BEGIN
    RETURN t.size [s];
  END Cursor;

PROCEDURE Backup (t: T;  s: Seg;  length: CARDINAL) =
  BEGIN
    <*ASSERT length <= t.size [s] *>
    DEC (t.size [s], length);
  END Backup;

PROCEDURE Append (t: T;  s: Seg;  value, length: INTEGER) =
  VAR
    offs := t.size [s];
    seg  := EnsureLength (t.bytes[s], offs + length);
  BEGIN
    WHILE (length > 0) DO
      seg[offs] := Word.And (value, 16_FF);
      value := Word.RightShift (value, 8);
      INC (offs);
      DEC (length);
    END;
    t.size[s] := offs;
  END Append;

PROCEDURE AppendBytes (t: T;  s: Seg;  READONLY bytes: ARRAY OF M3ObjFile.UINT8) =
  VAR
    offs := t.size [s];
    seg  := EnsureLength (t.bytes[s], offs + NUMBER (bytes));
  BEGIN
    FOR i := 0 TO LAST (bytes) DO
      seg[offs + i] := bytes[i];
    END;
    t.size[s] := offs + NUMBER (bytes);
  END AppendBytes;

PROCEDURE EnsureLength (VAR b: Bytes;  length: INTEGER): Bytes =
  VAR n, m: INTEGER;
  BEGIN
    IF (b = NIL) THEN  b := NEW (Bytes, 1024);  END;
    n := NUMBER (b^);
    IF (n < length) THEN
      m := n;
      WHILE (m < length) DO INC (m, m); END;
      VAR new := NEW (Bytes, m); BEGIN
        SUBARRAY (new^, 0, n) := b^;
        b := new;
      END;
    END;
    RETURN b;
  END EnsureLength;

PROCEDURE Patch (t: T;  s: Seg;  offset, value, length: INTEGER) =
  VAR seg := t.bytes[s];
  BEGIN
    <*ASSERT t.size [s] > offset *>
    WHILE (length > 0) DO
      seg[offset] := Word.And (value, 16_FF);
      value := Word.RightShift (value, 8);
      INC (offset);
      DEC (length);
    END;
  END Patch;

PROCEDURE Relocate (t: T;  src_sym, src_offs, tar_sym: INTEGER) =
  BEGIN
    IF (t.relocs = NIL) OR (t.n_relocs >= NUMBER (t.relocs^)) THEN
      ExpandRelocs (t);
    END;
    WITH r = t.relocs [t.n_relocs] DO
      r.src_sym       := src_sym;
      r.src_offset    := src_offs;
      r.target_sym    := tar_sym;
    END;
    t.symbols [src_sym].used := TRUE;
    t.symbols [tar_sym].used := TRUE;
    INC (t.n_relocs);
  END Relocate;

PROCEDURE ExpandRelocs (t: T) =
  VAR n: INTEGER;  new: RelocList;
  BEGIN
    IF (t.relocs = NIL) THEN
      t.relocs := NEW (RelocList, 100);
    ELSE
      n := NUMBER (t.relocs^);
      new := NEW (RelocList, n + n);
      SUBARRAY (new^, 0, n) := t.relocs^;
      t.relocs := new;
    END;
  END ExpandRelocs;

PROCEDURE ImportSymbol (t: T;  id: M3ID.T): INTEGER =
  VAR z := NewSym (t, id);
  BEGIN
    WITH sym = t.symbols[z] DO
      sym.kind   := SKind.Extern;
      sym.export := FALSE;
      sym.offset := z;
      sym.size   := 0;
    END;
    RETURN z;
  END ImportSymbol;

PROCEDURE DefineSymbol (t: T;  id: M3ID.T;  s: Seg;  offset: INTEGER): INTEGER=
  VAR z := NewSym (t, id);
  BEGIN
    WITH sym = t.symbols[z] DO
      sym.kind   := SegToKind [s];
      sym.offset := offset;
      sym.size   := 0;
    END;
    RETURN z;
  END DefineSymbol;

PROCEDURE DefineBssSymbol (t: T;  id: M3ID.T;  size, align: INTEGER): INTEGER=
  VAR z := NewSym (t, id);  a := FindAlign (align);
  BEGIN
    WITH sym = t.symbols[z] DO
      sym.kind   := SKind.Bss;
      sym.offset := a;
      sym.size   := (size + AlignBytes[a] - 1) DIV AlignBytes[a];
    END;
    INC (t.n_bss);
    RETURN z;
  END DefineBssSymbol;

PROCEDURE MoveSymbol (t: T;  sym: INTEGER;  new_offset: INTEGER) =
  BEGIN
    t.symbols[sym].offset := new_offset;
  END MoveSymbol;

PROCEDURE ExportSymbol (t: T;  sym: INTEGER) =
  BEGIN
    WITH s = t.symbols[sym] DO
      s.export := TRUE;
      s.used   := TRUE;
    END;
  END ExportSymbol;

PROCEDURE FindAlign (align: INTEGER): Alignment =
  BEGIN
    FOR i := FIRST (AlignBytes) TO LAST (AlignBytes) DO
      IF (AlignBytes[i] = align) THEN RETURN i; END;
    END;
    <*ASSERT FALSE*>
  END FindAlign;

PROCEDURE NewSym (t: T;  id: M3ID.T): INTEGER =
  VAR x: INTEGER;
  BEGIN
    IF (t.sym_map = NIL) THEN t.sym_map := NEW (IntIntTbl.Default).init(); END;
    IF t.sym_map.get (id, x) THEN <*ASSERT FALSE*> (* duplicate symbol *) END;
    x := t.n_syms;  INC (t.n_syms);
    EVAL t.sym_map.put (id, x);
    IF (t.symbols = NIL) OR (x >= NUMBER (t.symbols^)) THEN ExpandSyms(t); END;
    WITH sym = t.symbols[x] DO
      sym.id     := id;
      sym.kind   := SKind.Extern;
      sym.offset := 0;
      sym.size   := 0;
      sym.export := FALSE;
      sym.used   := FALSE;
    END;
    RETURN x;
  END NewSym;

PROCEDURE ExpandSyms (t: T) =
  VAR n: INTEGER;  new: SymbolList;
  BEGIN
    IF (t.symbols = NIL) THEN
      t.symbols := NEW (SymbolList, 100);
    ELSE
      n := NUMBER (t.symbols^);
      new := NEW (SymbolList, n + n);
      SUBARRAY (new^, 0, n) := t.symbols^;
      t.symbols := new;
    END;
  END ExpandSyms;

PROCEDURE SetSourceFile (t: T;  filename: TEXT) =
  BEGIN
    t.file := filename;
  END SetSourceFile;

PROCEDURE SetSourceLine (t: T;  source_line: INTEGER) =
  BEGIN
    IF (t.lines = NIL) OR (t.n_lines >= NUMBER (t.lines^)) THEN
      ExpandLines(t);
    END;
    IF (t.n_lines > 0) AND (t.last_pc = t.size [Seg.Text]) THEN
      (* forget the last line number *)
      DEC (t.n_lines);
    END;
    WITH ln = t.lines [t.n_lines] DO
      ln.pc   := t.size [Seg.Text];
      ln.line := source_line;
    END;
    INC (t.n_lines);
  END SetSourceLine;

PROCEDURE ExpandLines (t: T) =
  VAR n: INTEGER;  new: LineNumList;
  BEGIN
    IF (t.lines = NIL) THEN
      t.lines := NEW (LineNumList, 100);
    ELSE
      n := NUMBER (t.lines^);
      new := NEW (LineNumList, n + n);
      SUBARRAY (new^, 0, n) := t.lines^;
      t.lines := new;
    END;
  END ExpandLines;

(*----------------------------------------------------- debugging support ---*)

PROCEDURE DeclareTypename (t: T;  type: TypeUID;  n: Name) =
  BEGIN
    EVAL t; EVAL type; EVAL n;
  END DeclareTypename;

PROCEDURE DeclareArray (t: T;  type, index, elt: TypeUID;  s: BitSize) =
  BEGIN
    EVAL t; EVAL type; EVAL index; EVAL elt; EVAL s;
  END DeclareArray;

PROCEDURE DeclareOpenArray (t: T;  type, elt: TypeUID;  s: BitSize) =
  BEGIN
    EVAL t; EVAL type; EVAL elt; EVAL s;
  END DeclareOpenArray;

PROCEDURE DeclareEnum (t: T;  type: TypeUID; n_elts: INTEGER;  s: BitSize) =
  BEGIN
    EVAL t; EVAL type; EVAL n_elts; EVAL s;
  END DeclareEnum;

PROCEDURE DeclareEnumElt (t: T;  n: Name) =
  BEGIN
    EVAL t; EVAL n;
  END DeclareEnumElt;

PROCEDURE DeclarePacked (t: T;  type: TypeUID;  s: BitSize;  base: TypeUID) =
  BEGIN
    EVAL t;  EVAL type; EVAL s; EVAL base;
  END DeclarePacked;

PROCEDURE DeclareRecord (t: T;  type: TypeUID;  s: BitSize;  n_fields: INTEGER) =
  BEGIN
    EVAL t; EVAL type; EVAL s; EVAL n_fields;
  END DeclareRecord;

PROCEDURE DeclareField (t: T;  n: Name;  o: BitOffset;  s: BitSize;  type: TypeUID) =
  BEGIN
    EVAL t; EVAL n; EVAL o; EVAL s; EVAL type;
  END DeclareField;

PROCEDURE DeclareSet (t: T;  type, domain: TypeUID;  s: BitSize) =
  BEGIN
    EVAL t; EVAL type; EVAL domain; EVAL s;
  END DeclareSet;

PROCEDURE DeclareSubrange (t: T;  type, domain: TypeUID; READONLY min,max: Target.Int;
                           s: BitSize) =
  BEGIN
    EVAL t; EVAL type; EVAL domain; EVAL min; EVAL max; EVAL s;
  END DeclareSubrange;

PROCEDURE DeclarePointer (t: T;  type, target: TypeUID;  brand: TEXT;  traced: BOOLEAN) =
  BEGIN
    EVAL t; EVAL type; EVAL target; EVAL brand; EVAL traced;
  END DeclarePointer;

PROCEDURE DeclareIndirect (t: T;  type, target: TypeUID) =
  BEGIN
    EVAL t; EVAL type; EVAL target;
  END DeclareIndirect;

PROCEDURE DeclareProctype (t: T;  type: TypeUID;  n_formals: INTEGER;
                           result: TypeUID;  n_raises: INTEGER) =
  BEGIN
    EVAL t; EVAL type; EVAL n_formals; EVAL result; EVAL n_raises;
  END DeclareProctype;

PROCEDURE DeclareFormal (t: T;  n: Name;  type: TypeUID) =
  BEGIN
    EVAL t; EVAL n; EVAL type;
  END DeclareFormal;

PROCEDURE DeclareRaises (t: T;  n: Name) =
  BEGIN
    EVAL t;  EVAL n;
  END DeclareRaises;

PROCEDURE DeclareObject (t: T;  type, super: TypeUID;  brand: TEXT;
                         traced: BOOLEAN;  n_fields, n_methods: INTEGER;
                         field_size: BitSize) =
  BEGIN
    EVAL t; EVAL type; EVAL super; EVAL brand;
    EVAL traced; EVAL n_fields; EVAL n_methods;
    EVAL field_size;
  END DeclareObject;

PROCEDURE DeclareMethod (t: T;  n: Name;  signature: TypeUID) =
  BEGIN
    EVAL t;  EVAL n; EVAL signature;
  END DeclareMethod;

PROCEDURE DeclareOpaque (t: T;  type, super: TypeUID) =
  BEGIN
    EVAL t; EVAL type; EVAL super;
  END DeclareOpaque;

PROCEDURE RevealOpaque (t: T;  lhs, rhs: TypeUID) =
  BEGIN
    EVAL t; EVAL lhs; EVAL rhs;
  END RevealOpaque;

PROCEDURE DeclareException (t: T;  sym: INTEGER;  arg_type: TypeUID;
                            raise_proc: BOOLEAN) =
  BEGIN
    EVAL t;  EVAL sym; EVAL arg_type; EVAL raise_proc;
  END DeclareException;

PROCEDURE DeclareGlobal (t: T;  sym: INTEGER;  s: ByteSize;  m3t: TypeUID) =
  BEGIN
    EVAL t;  EVAL sym; EVAL s; EVAL m3t;
  END DeclareGlobal;

PROCEDURE DeclareConstant  (t: T;  sym: INTEGER;  s: ByteSize;  m3t: TypeUID) =
  BEGIN
    EVAL t; EVAL sym; EVAL s; EVAL m3t;
  END DeclareConstant;

PROCEDURE DeclareLocal (t: T;  n: Name;  s: ByteSize;  frame: ByteOffset;
                        m3t: TypeUID) =
  BEGIN
    EVAL t;  EVAL n; EVAL s; EVAL frame; EVAL m3t;
  END DeclareLocal;

PROCEDURE DeclareParam (t: T;  n: Name;  s: ByteSize;  frame: ByteOffset;
                        m3t: TypeUID) =
  BEGIN
    EVAL t;  EVAL n; EVAL s; EVAL frame; EVAL m3t;
  END DeclareParam;

PROCEDURE DeclareProcedure (t: T;  sym: INTEGER;  n_params: INTEGER;
                            nested, exported: BOOLEAN) =
  BEGIN
    EVAL t;  EVAL sym; EVAL n_params; EVAL nested;  EVAL exported;
  END DeclareProcedure;

PROCEDURE BeginProcedure (t: T;  sym: INTEGER) =
  BEGIN
    EVAL t;  EVAL sym;
  END BeginProcedure;

PROCEDURE EndProcedure (t: T;  sym: INTEGER) =
  BEGIN
    EVAL t; EVAL sym;
  END EndProcedure;

PROCEDURE BeginBlock (t: T) =
  BEGIN
    EVAL t;
  END BeginBlock;

PROCEDURE EndBlock (t: T) =
  BEGIN
    EVAL t;
  END EndBlock;

PROCEDURE NoteProcedureOrigin (t: T;  sym: INTEGER) =
  BEGIN
    EVAL t; EVAL sym;
  END NoteProcedureOrigin;

(*---------------------------------------------------------------- output ---*)

(* ELF32, little-endian, EM_386, ET_REL.  Section numbers:

     1 .text   2 .data   3 .bss   4 .rel.text   5 .rel.data
     6 .symtab 7 .strtab 8 .shstrtab 9 .note.GNU-stack

   Every relocation the code generator asks for is an absolute 32-bit
   address with the addend already in the section bytes, which is exactly
   R_386_32 in a SHT_REL section.  Line numbers are recorded by the model
   but not written yet; DWARF is a later stage. *)

CONST
  SHT_PROGBITS = 1;
  SHT_SYMTAB   = 2;
  SHT_STRTAB   = 3;
  SHT_NOBITS   = 8;
  SHT_REL      = 9;

  SHF_WRITE     = 16_1;
  SHF_ALLOC     = 16_2;
  SHF_EXECINSTR = 16_4;
  SHF_INFO_LINK = 16_40;

  SHN_ABS    = 16_FFF1;
  SHN_COMMON = 16_FFF2;

  (* st_info = (binding * 16) + type *)
  InfoLocal     = 16_00;   (* LOCAL,  NOTYPE *)
  InfoLocalObj  = 16_01;   (* LOCAL,  OBJECT *)
  InfoFile      = 16_04;   (* LOCAL,  FILE   *)
  InfoGlobal    = 16_10;   (* GLOBAL, NOTYPE *)
  InfoGlobalObj = 16_11;   (* GLOBAL, OBJECT *)

  R_386_32 = 1;

  NSections = 10;
  iText = 1;  iData = 2;  iBss = 3;  iRelText = 4;  iRelData = 5;
  iSymtab = 6;  iStrtab = 7;  iShstrtab = 8;  iNote = 9;

  EhdrSize = 52;
  ShdrSize = 40;

TYPE
  Chars = REF ARRAY OF CHAR;
  OBuf  = RECORD  a: Chars := NIL;  n: INTEGER := 0;  END;

PROCEDURE Put8 (VAR b: OBuf;  v: INTEGER) =
  VAR len: INTEGER;  new: Chars;
  BEGIN
    IF (b.a = NIL) THEN b.a := NEW (Chars, 256); END;
    len := NUMBER (b.a^);
    IF (b.n >= len) THEN
      new := NEW (Chars, len + len);
      SUBARRAY (new^, 0, len) := b.a^;
      b.a := new;
    END;
    b.a[b.n] := VAL (Word.And (v, 16_FF), CHAR);
    INC (b.n);
  END Put8;

PROCEDURE Put16 (VAR b: OBuf;  v: INTEGER) =
  BEGIN
    Put8 (b, v);
    Put8 (b, Word.RightShift (v, 8));
  END Put16;

PROCEDURE Put32 (VAR b: OBuf;  v: INTEGER) =
  BEGIN
    Put16 (b, v);
    Put16 (b, Word.RightShift (v, 16));
  END Put32;

PROCEDURE PutZeros (VAR b: OBuf;  n: INTEGER) =
  BEGIN
    FOR i := 1 TO n DO Put8 (b, 0); END;
  END PutZeros;

PROCEDURE PadTo (VAR b: OBuf;  n: INTEGER) =
  BEGIN
    <*ASSERT n >= b.n *>
    PutZeros (b, n - b.n);
  END PadTo;

PROCEDURE PutBuf (VAR b: OBuf;  READONLY src: OBuf) =
  BEGIN
    FOR i := 0 TO src.n - 1 DO Put8 (b, ORD (src.a[i])); END;
  END PutBuf;

PROCEDURE PutBytes (VAR b: OBuf;  src: Bytes;  n: INTEGER) =
  BEGIN
    FOR i := 0 TO n - 1 DO Put8 (b, src[i]); END;
  END PutBytes;

PROCEDURE PutName (VAR b: OBuf;  txt: TEXT): INTEGER =
  (* appends "txt" and a NUL; returns the offset of its first byte *)
  VAR start := b.n;
  BEGIN
    FOR i := 0 TO Text.Length (txt) - 1 DO
      Put8 (b, ORD (Text.GetChar (txt, i)));
    END;
    Put8 (b, 0);
    RETURN start;
  END PutName;

PROCEDURE PutSym (VAR b: OBuf;  name, value, size, info, shndx: INTEGER) =
  BEGIN
    Put32 (b, name);
    Put32 (b, value);
    Put32 (b, size);
    Put8  (b, info);
    Put8  (b, 0);          (* st_other *)
    Put16 (b, shndx);
  END PutSym;

PROCEDURE PutSHdr (VAR b: OBuf;
                   name, type, flags, offset, size, link, info,
                   align, entsize: INTEGER) =
  BEGIN
    Put32 (b, name);
    Put32 (b, type);
    Put32 (b, flags);
    Put32 (b, 0);          (* sh_addr *)
    Put32 (b, offset);
    Put32 (b, size);
    Put32 (b, link);
    Put32 (b, info);
    Put32 (b, align);
    Put32 (b, entsize);
  END PutSHdr;

PROCEDURE AlignUp (x, a: INTEGER): INTEGER =
  BEGIN
    RETURN (x + a - 1) DIV a * a;
  END AlignUp;

PROCEDURE Dump (t: T;  wr: Wr.T) RAISES {Wr.Failure, Thread.Alerted} =
  VAR
    n      := t.n_syms;
    bssoff := NEW (REF ARRAY OF INTEGER, MAX (n, 1));
    elfidx := NEW (REF ARRAY OF INTEGER, MAX (n, 1));
    bss_size, bss_align, a, first_global, nm: INTEGER;
    o_text, o_data, o_rel_text, o_rel_data: INTEGER;
    o_symtab, o_strtab, o_shstr, o_shdr: INTEGER;
    n_text, n_data, n_bss, n_rel_text, n_rel_data: INTEGER;
    n_symtab, n_strtab, n_shstrtab, n_note: INTEGER;
    symtab, strtab, shstrtab, rel_text, rel_data, f: OBuf;
  BEGIN
    (* lay out the local bss symbols *)
    bss_size := 0;  bss_align := 4;
    FOR i := 0 TO n - 1 DO
      bssoff[i] := 0;
      WITH sym = t.symbols[i] DO
        IF (sym.kind = SKind.Bss) AND NOT sym.export AND sym.used THEN
          a := AlignBytes [sym.offset];
          bss_size := AlignUp (bss_size, a);
          bssoff[i] := bss_size;
          INC (bss_size, sym.size * a);
          bss_align := MAX (bss_align, a);
        END;
      END;
    END;

    (* the symbol table: null symbol, file, locals, then globals *)
    EVAL PutName (strtab, "");
    PutZeros (symtab, 16);
    IF (t.file # NIL) THEN
      PutSym (symtab, PutName (strtab, t.file), 0, 0, InfoFile, SHN_ABS);
    END;

    FOR i := 0 TO n - 1 DO
      elfidx[i] := -1;
      WITH sym = t.symbols[i] DO
        IF (sym.kind # SKind.Extern) AND NOT sym.export THEN
          IF (sym.kind = SKind.Text) THEN
            nm := PutName (strtab, M3ID.ToText (sym.id));
            elfidx[i] := symtab.n DIV 16;
            PutSym (symtab, nm, sym.offset, 0, InfoLocal, iText);
          ELSIF (sym.kind = SKind.Data) THEN
            nm := PutName (strtab, M3ID.ToText (sym.id));
            elfidx[i] := symtab.n DIV 16;
            PutSym (symtab, nm, sym.offset, 0, InfoLocalObj, iData);
          ELSIF sym.used THEN  (* a local bss symbol *)
            nm := PutName (strtab, M3ID.ToText (sym.id));
            elfidx[i] := symtab.n DIV 16;
            PutSym (symtab, nm, bssoff[i], sym.size * AlignBytes [sym.offset],
                    InfoLocalObj, iBss);
          END;
        END;
      END;
    END;

    first_global := symtab.n DIV 16;
    FOR i := 0 TO n - 1 DO
      WITH sym = t.symbols[i] DO
        IF (sym.kind = SKind.Extern) THEN
          IF sym.used THEN
            elfidx[i] := symtab.n DIV 16;
            PutSym (symtab, PutName (strtab, M3ID.ToText (sym.id)),
                    0, 0, InfoGlobal, 0);
          END;
        ELSIF sym.export THEN
          nm := PutName (strtab, M3ID.ToText (sym.id));
          elfidx[i] := symtab.n DIV 16;
          IF (sym.kind = SKind.Text) THEN
            PutSym (symtab, nm, sym.offset, 0, InfoGlobal, iText);
          ELSIF (sym.kind = SKind.Data) THEN
            PutSym (symtab, nm, sym.offset, 0, InfoGlobalObj, iData);
          ELSE  (* exported bss: a common symbol; its value is its alignment *)
            a := AlignBytes [sym.offset];
            PutSym (symtab, nm, a, sym.size * a, InfoGlobalObj, SHN_COMMON);
          END;
        END;
      END;
    END;

    (* the relocations *)
    FOR i := 0 TO t.n_relocs - 1 DO
      WITH r = t.relocs[i] DO
        WITH src = t.symbols [r.src_sym] DO
          <*ASSERT elfidx [r.target_sym] >= 0 *>
          nm := Word.Or (Word.LeftShift (elfidx [r.target_sym], 8), R_386_32);
          IF (src.kind = SKind.Text) THEN
            Put32 (rel_text, src.offset + r.src_offset);
            Put32 (rel_text, nm);
          ELSE
            <*ASSERT src.kind = SKind.Data *>
            Put32 (rel_data, src.offset + r.src_offset);
            Put32 (rel_data, nm);
          END;
        END;
      END;
    END;

    (* the section name table *)
    EVAL PutName (shstrtab, "");
    n_text     := PutName (shstrtab, ".text");
    n_data     := PutName (shstrtab, ".data");
    n_bss      := PutName (shstrtab, ".bss");
    n_rel_text := PutName (shstrtab, ".rel.text");
    n_rel_data := PutName (shstrtab, ".rel.data");
    n_symtab   := PutName (shstrtab, ".symtab");
    n_strtab   := PutName (shstrtab, ".strtab");
    n_shstrtab := PutName (shstrtab, ".shstrtab");
    n_note     := PutName (shstrtab, ".note.GNU-stack");

    (* file layout *)
    o_text     := AlignUp (EhdrSize, 16);
    o_data     := AlignUp (o_text + t.size [Seg.Text], 8);
    o_rel_text := AlignUp (o_data + t.size [Seg.Data], 4);
    o_rel_data := AlignUp (o_rel_text + rel_text.n, 4);
    o_symtab   := AlignUp (o_rel_data + rel_data.n, 4);
    o_strtab   := o_symtab + symtab.n;
    o_shstr    := o_strtab + strtab.n;
    o_shdr     := AlignUp (o_shstr + shstrtab.n, 4);

    (* the ELF header *)
    Put8 (f, 16_7F);  Put8 (f, ORD ('E'));  Put8 (f, ORD ('L'));  Put8 (f, ORD ('F'));
    Put8 (f, 1);      (* ELFCLASS32  *)
    Put8 (f, 1);      (* ELFDATA2LSB *)
    Put8 (f, 1);      (* EV_CURRENT  *)
    Put8 (f, 0);      (* System V ABI *)
    PutZeros (f, 8);
    Put16 (f, 1);         (* e_type: ET_REL  *)
    Put16 (f, 3);         (* e_machine: EM_386 *)
    Put32 (f, 1);         (* e_version *)
    Put32 (f, 0);         (* e_entry *)
    Put32 (f, 0);         (* e_phoff *)
    Put32 (f, o_shdr);    (* e_shoff *)
    Put32 (f, 0);         (* e_flags *)
    Put16 (f, EhdrSize);  (* e_ehsize *)
    Put16 (f, 0);         (* e_phentsize *)
    Put16 (f, 0);         (* e_phnum *)
    Put16 (f, ShdrSize);  (* e_shentsize *)
    Put16 (f, NSections); (* e_shnum *)
    Put16 (f, iShstrtab); (* e_shstrndx *)

    (* the section contents *)
    PadTo (f, o_text);      PutBytes (f, t.bytes [Seg.Text], t.size [Seg.Text]);
    PadTo (f, o_data);      PutBytes (f, t.bytes [Seg.Data], t.size [Seg.Data]);
    PadTo (f, o_rel_text);  PutBuf (f, rel_text);
    PadTo (f, o_rel_data);  PutBuf (f, rel_data);
    PadTo (f, o_symtab);    PutBuf (f, symtab);
    PadTo (f, o_strtab);    PutBuf (f, strtab);
    PadTo (f, o_shstr);     PutBuf (f, shstrtab);
    PadTo (f, o_shdr);

    (* the section header table *)
    PutSHdr (f, 0, 0, 0, 0, 0, 0, 0, 0, 0);
    PutSHdr (f, n_text, SHT_PROGBITS, Word.Or (SHF_ALLOC, SHF_EXECINSTR),
             o_text, t.size [Seg.Text], 0, 0, 16, 0);
    PutSHdr (f, n_data, SHT_PROGBITS, Word.Or (SHF_ALLOC, SHF_WRITE),
             o_data, t.size [Seg.Data], 0, 0, 8, 0);
    PutSHdr (f, n_bss, SHT_NOBITS, Word.Or (SHF_ALLOC, SHF_WRITE),
             o_rel_text, bss_size, 0, 0, bss_align, 0);
    PutSHdr (f, n_rel_text, SHT_REL, SHF_INFO_LINK,
             o_rel_text, rel_text.n, iSymtab, iText, 4, 8);
    PutSHdr (f, n_rel_data, SHT_REL, SHF_INFO_LINK,
             o_rel_data, rel_data.n, iSymtab, iData, 4, 8);
    PutSHdr (f, n_symtab, SHT_SYMTAB, 0,
             o_symtab, symtab.n, iStrtab, first_global, 4, 16);
    PutSHdr (f, n_strtab, SHT_STRTAB, 0,
             o_strtab, strtab.n, 0, 0, 1, 0);
    PutSHdr (f, n_shstrtab, SHT_STRTAB, 0,
             o_shstr, shstrtab.n, 0, 0, 1, 0);
    PutSHdr (f, n_note, SHT_PROGBITS, 0,
             o_shdr, 0, 0, 0, 1, 0);

    Wr.PutString (wr, SUBARRAY (f.a^, 0, f.n));
    Wr.Flush (wr);

    (* reset the object file for another run *)
    FOR i := FIRST (t.size) TO LAST (t.size) DO t.size[i] := 0; END;
    t.sym_map  := NIL;
    t.n_syms   := 0;
    t.n_bss    := 0;
    t.n_relocs := 0;
    t.n_lines  := 0;
    t.file     := NIL;
  END Dump;

BEGIN
END ElfObjFile.
