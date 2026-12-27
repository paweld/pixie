unit Pixie.TrueType;

// TrueType font file parser for PDF export.
// Reads .ttf files, extracts metrics, character-to-glyph mapping, and
// advance widths needed for PDF text measurement and font embedding.
// Also provides platform font file discovery (Windows registry, Linux/macOS paths).

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

interface

uses
  SysUtils, Classes, Generics.Collections;

type
  TPixieGlyphIdSet = TDictionary<UInt16, Boolean>;
  TPixieGlyphMap = TDictionary<UInt16, UInt32>;

  { TPixieTrueTypeFont }

  // A layer of a colour glyph (COLR version 0): a glyph filled with a
  // colour of the palette ($FFFF: the colour of the text)
  TPixieColrLayer = record
    Glyph: UInt16;
    Palette: UInt16;
  end;
  TPixieColrLayers = array of TPixieColrLayer;

  // The paint graph of a colour glyph of COLR version 1, at the default
  // instance of the font: P holds the points of a gradient (linear x0 y0
  // x1 y1 x2 y2, radial x0 y0 r0 x1 y1 r1, sweep cx cy start end in half
  // turns), the matrix of a transform (a b c d e f, as PDF) or the box of
  // a clip (xMin yMin xMax yMax); Children: the layers, the painted child
  // (glyph, transform, clip) or source and backdrop (composite)
  TPixieColrPaintKind = (cpkLayers, cpkSolid, cpkLinear, cpkRadial,
    cpkSweep, cpkGlyph, cpkTransform, cpkComposite, cpkClip);
  TPixieColrStop = record
    Offset: Single;
    Palette: UInt16;  // $FFFF: the colour of the text
    Alpha: Single;
  end;
  TPixieColrPaint = class
    Kind: TPixieColrPaintKind;
    Children: array of TPixieColrPaint;
    Glyph: UInt16;
    Palette: UInt16;
    Alpha: Single;
    Extend: Byte;     // 0 pad, 1 repeat, 2 reflect
    Stops: array of TPixieColrStop;
    P: array[0..5] of Single;
    Mode: Byte;       // composite mode of COLR
    destructor Destroy; override;
  end;

  TPixieTrueTypeFont = class
  private
    FData: TBytes;
    FUnitsPerEm: UInt16;
    FAscent: Int16;
    FDescent: Int16;
    FLineGap: Int16;
    FCapHeight: Int16;
    FXHeight: Int16;
    FWeightClass: UInt16;
    FItalicAngle: Single;
    FBBoxXMin: Int16;
    FBBoxYMin: Int16;
    FBBoxXMax: Int16;
    FBBoxYMax: Int16;
    FNumGlyphs: UInt16;
    FNumberOfHMetrics: UInt16;
    FFamilyName: string;
    FPostScriptName: string;
    FFsSelection: UInt16;

    // Offset to the table directory (0 for plain TTF, font offset for TTC)
    FTableBase: UInt32;

    // Table offsets and lengths
    FCmapOffset: UInt32;
    FCmapLength: UInt32;
    FHmtxOffset: UInt32;
    FHmtxLength: UInt32;
    FLocaOffset: UInt32;
    FLocaLength: UInt32;
    FGlyfOffset: UInt32;
    FGlyfLength: UInt32;
    FCblcOffset: UInt32;
    FCblcLength: UInt32;
    FCbdtOffset: UInt32;
    FCbdtLength: UInt32;
    FSbixOffset: UInt32;
    FSbixLength: UInt32;
    FColrOffset: UInt32;
    FColrLength: UInt32;
    FCpalOffset: UInt32;
    FCpalLength: UInt32;
    FIndexToLocFormat: Int16;

    // cmap subtable offsets (relative to start of file)
    FCmapFmt4Offset: UInt32;
    FCmapFmt12Offset: UInt32;

    // Kerning, read on first use: the pair adjustment subtables of the
    // lookups of the GPOS 'kern' feature (FKernStart: first subtable of
    // each lookup, and the end), else the 'kern' table
    FKernLoaded: Boolean;
    FKernSubs: array of UInt32;
    FKernStart: array of Integer;
    FKernTable: UInt32;
    FKernCache: TDictionary<UInt32, Integer>;
    // Instance of a variable font (SetVariation): its normalized
    // coordinates, for the variation deltas of GPOS
    FVarCoords: array of Double;
    FVarEval: TObject;
    function GetSbixBitmap(GlyphId: UInt16; out Png: TBytes;
      out Ppem, Left, Top, Width, Height: Integer): Boolean;
    function ReadU8(Offset: UInt32): Byte;
    function ReadU24(Offset: UInt32): UInt32;
    function ReadF2Dot14(Offset: UInt32): Single;
    function ColrBasePaint(GlyphId: UInt16; out Offset: UInt32): Boolean;
    function ColrClipPaint(GlyphId: UInt16;
      Child: TPixieColrPaint): TPixieColrPaint;
    function ParseColrPaint(Offset: UInt32; Depth: Integer;
      var Budget: Integer; var Stack: TPixieColrLayers): TPixieColrPaint;
    function VarDelta(Device: UInt32): Double;

    function ReadU16(Offset: UInt32): UInt16;
    function ReadI16(Offset: UInt32): Int16;
    function ReadU32(Offset: UInt32): UInt32;
    function ReadFixed(Offset: UInt32): Single;
    function FindTable(const Tag: AnsiString;
      out TblOffset, TblLength: UInt32): Boolean;
    function ParseHead: Boolean;
    function ParseHhea: Boolean;
    function ParseMaxp: Boolean;
    function ParseOS2: Boolean;
    function ParseName: Boolean;
    function ParsePost: Boolean;
    function ParseCmap: Boolean;
    function ParseTables: Boolean;
    function CharToGlyphFmt4(Codepoint: UInt32): UInt16;
    function CharToGlyphFmt12(Codepoint: UInt32): UInt16;
    function GetGlyphDataRange(GlyphId: UInt16;
      out GlyfOff, GlyfLen: UInt32): Boolean;
    procedure CollectCompositeGlyphs(GlyphId: UInt16;
      GlyphSet: TPixieGlyphIdSet; Depth: Integer);
    procedure AppendGlyphPath(GlyphId: UInt16; const M: array of Double;
      Depth: Integer; var Path: AnsiString);
    procedure WriteU16BE(Stream: TMemoryStream; V: UInt16);
    procedure WriteU32BE(Stream: TMemoryStream; V: UInt32);
    function CalcTableChecksum(const Data: TBytes;
      Offset, Len: UInt32): UInt32;
    function BuildSubsetCmap(UsedGlyphs: TPixieGlyphMap): TBytes;
    function AssembleTtfFile(const Tables: array of AnsiString;
      const TableData: array of TBytes): TBytes;
    function ExtractCollectionFace: Boolean;
    procedure LoadKerning;
    function CoverageIndex(Coverage: UInt32; Glyph: UInt16): Integer;
    function GlyphClass(ClassDef: UInt32; Glyph: UInt16): Integer;
    function PairAdjustment(Sub: UInt32; Left, Right: UInt16;
      out Value: Integer): Boolean;
    function LegacyKerning(Left, Right: UInt16): Integer;
  public
    constructor Create;
    destructor Destroy; override;

    // FaceIndex: the face of a font collection file (.ttc), which is
    // loaded as a font file of its own
    function LoadFromFile(const FileName: string;
      FaceIndex: Integer = 0): Boolean;
    function LoadFromStream(Stream: TStream;
      FaceIndex: Integer = 0): Boolean;
    // Only the tables that give the names, weight, style and metrics of
    // the first face (no glyphs): for a list of the installed fonts
    function LoadInfoFromFile(const FileName: string): Boolean;
    // A variable font made the static instance Spec ('instance=N' and/or
    // 'tag=value' pairs, see TPixieVarInstancer.Run): the glyphs, advances
    // and metrics of the instance; the PostScript name gets the axis values
    function SetVariation(const Spec: string): Boolean;
    // Glyphs of colour bitmaps only (CBDT/CBLC, e.g. Noto Color Emoji): no
    // outlines, the text systems draw the PNG images of the font
    function IsBitmapOnly: Boolean;
    // Colour bitmaps of the glyphs (CBDT/CBLC or sbix), which FreeType and
    // Core Text draw in place of the outlines of a glyph that has one
    function HasColorBitmaps: Boolean;
    // Colour glyphs of layers (COLR and CPAL)
    function HasColr: Boolean;
    function ColrVersion: Integer;
    // The layers of a colour glyph of COLR version 0, bottom first
    function GetColrLayers(GlyphId: UInt16;
      out Layers: TPixieColrLayers): Boolean;
    // A colour of the first palette: red, green, blue, alpha
    function GetPaletteColor(Index: Integer; out R, G, B, A: Byte): Boolean;
    // The paint graph of a colour glyph of COLR version 1 (with its clip
    // box), nil if the glyph has none; the caller frees it
    function GetColrPaint(GlyphId: UInt16): TPixieColrPaint;
    // The PNG image of a glyph of the largest bitmap strike (CBDT image
    // formats 17, 18, 19; sbix 'png ' and 'dupe'), its size in pixels of
    // the strike (Ppem pixels per em) and its position: Left from the
    // glyph origin, Top above the baseline
    function GetColorBitmap(GlyphId: UInt16; out Png: TBytes;
      out Ppem, Left, Top, Width, Height: Integer): Boolean;

    function CharToGlyph(Codepoint: UInt32): UInt16;
    function HasGlyphOutline(GlyphId: UInt16): Boolean;
    // The outline of a glyph of the glyf table as a PDF path (m, l, c and
    // h operators, font units, components resolved), '' for a glyph
    // without contours; False: no glyf table (e.g. CFF outlines)
    function GetGlyphPdfPath(GlyphId: UInt16; out Path: AnsiString): Boolean;
    function GetGlyphWidth(GlyphId: UInt16): UInt16;
    // Change of the advance between two glyphs, in font units: the pair
    // adjustment of the 'kern' feature (GPOS), else of the 'kern' table,
    // as the text systems of the views apply by default
    function GetKerning(Left, Right: UInt16): Integer;
    function GetFullData: TBytes;
    function BuildSubsetFont(UsedGlyphs: TPixieGlyphMap): TBytes;
    // PostScript outlines (a 'CFF ' table, no glyf)
    function HasCffOutlines: Boolean;
    // The CFF font program for a PDF (FontFile3 /CIDFontType0C): a CID-keyed
    // CFF of the glyphs used (AllGlyphs: of all glyphs), the CID of a glyph
    // being its glyph id; nil when the CFF cannot be read
    function BuildCffSubset(UsedGlyphs: TPixieGlyphMap; AllGlyphs: Boolean;
      const FontName: AnsiString): TBytes;

    property UnitsPerEm: UInt16 read FUnitsPerEm;
    property Ascent: Int16 read FAscent;
    property Descent: Int16 read FDescent;
    property LineGap: Int16 read FLineGap;
    property CapHeight: Int16 read FCapHeight;
    property XHeight: Int16 read FXHeight;
    property WeightClass: UInt16 read FWeightClass;
    property ItalicAngle: Single read FItalicAngle;
    property BBoxXMin: Int16 read FBBoxXMin;
    property BBoxYMin: Int16 read FBBoxYMin;
    property BBoxXMax: Int16 read FBBoxXMax;
    property BBoxYMax: Int16 read FBBoxYMax;
    property NumGlyphs: UInt16 read FNumGlyphs;
    property FamilyName: string read FFamilyName;
    property PostScriptName: string read FPostScriptName;
    property FsSelection: UInt16 read FFsSelection;
  end;

  TPixieTrueTypeFontCache = TObjectDictionary<string, TPixieTrueTypeFont>;

  TPixieFontFileEntry = record
    Path: string;
    Family: string; // lower case
    Weight: Integer;
    Italic: Boolean;
  end;

  // Font file lookups of one job, e.g. one PDF export. PixieFindFontFile
  // reads every font file of the font folders on each call (Linux, macOS)
  // or the font list of the registry (Windows); this class does that once,
  // on the first lookup, and keeps every answer, also "not found", so a
  // family is looked up only once. The answers are the same as those of
  // PixieFindFontFile: same files, same order, same scoring. Fonts installed
  // while the object lives are not seen: make a new one for the next job.
  TPixieFontFileIndex = class
  private
    FResults: TDictionary<string, string>;
    {$IF DEFINED(LINUX) OR DEFINED(DARWIN)}
    FEntries: TArray<TPixieFontFileEntry>;
    FScanned: Boolean;
    {$ENDIF}
  public
    constructor Create;
    destructor Destroy; override;
    function Find(const Family: string; Weight: Integer;
      Italic: Boolean): string;
  end;

// Find a font file on the current platform.
// Weight: CSS weight (100..900), Italic: true for italic.
// Returns empty string if not found.
function PixieFindFontFile(const Family: string;
  Weight: Integer; Italic: Boolean): string;

implementation

uses
  Math{$IFDEF MSWINDOWS},
  {$IFDEF FPC}Registry{$ELSE}Winapi.Windows, System.Win.Registry{$ENDIF}{$ENDIF};

// ---------------------------------------------------------------------------
// Instances of variable TrueType fonts
// ---------------------------------------------------------------------------
// A variable font (fvar, gvar) is drawn by the views at the coordinates
// their text system sets (Pango: the weight asked for, or a named
// instance). A PDF font has no variations, so the instance is made a static
// font as fontTools' instancer does: the outlines moved by the gvar deltas
// (with the inferred deltas of untouched points), the advances of HVAR as
// in HarfBuzz and FreeType (else of the phantom points), the bounding boxes
// recalculated. The variation tables are left out; the variation deltas of
// GPOS are not applied. CFF2 outlines are not instanced.

type
  TPixieVarPoint = record
    X, Y: Double;
  end;
  TPixieVarPoints = array of TPixieVarPoint;

  TPixieVarGlyph = record
    Contours: Integer;      // < 0: composite
    HdrXMin: Integer;       // xMin of the original glyph header
    EndPts: array of Integer;
    Flags: array of Byte;   // simple: on-curve and overlap bits
    Pts: TPixieVarPoints;   // simple: outline points; composite: offsets
    Instr: TBytes;
    CompFlags: array of UInt16;
    CompGlyph: array of UInt16;
    CompArgs: array of TBytes;  // original arguments (point numbers)
    CompTrans: array of TBytes; // original scale / 2x2 data
    CompM: array of array[0..3] of Double; // the transform, for the bbox
    XMin, YMin, XMax, YMax: Integer;
    HasBox, BoxDone: Boolean;
  end;

  TPixieVarInstancer = class
  private
    D: TBytes;
    Tags: array of AnsiString;
    Offs, Lens: array of UInt32;
    Coords: array of Double;      // normalized, avar applied
    NumGlyphs, NumHMetrics: Integer;
    LocaLong: Boolean;
    Loca, Glyf, Gvar, Hvar, Hmtx: UInt32;
    Glyphs: array of TPixieVarGlyph;
    function U8(At: UInt32): Byte; inline;
    function U16(At: UInt32): UInt16; inline;
    function I16(At: UInt32): Int16; inline;
    function U32(At: UInt32): UInt32; inline;
    function I32(At: UInt32): Int32; inline;
    function F2Dot14(At: UInt32): Double; inline;
    function Fixed(At: UInt32): Double; inline;
    function Bytes(At, Len: UInt32): TBytes;
    function Table(const Tag: AnsiString; out Off, Len: UInt32): Boolean;
    function SetCoords(const Spec: string; out Suffix: string;
      out Weight: Integer): Boolean;
    procedure ReadGlyph(G: Integer);
    function TupleScalar(Peak, Start, Finish: UInt32;
      Intermediate: Boolean): Double;
    function RegionScalar(Regions: UInt32; Region: Integer): Double;
    function IvsDelta(Store: UInt32; Outer, Inner: Integer): Double;
    function AdvanceDelta(G: Integer; out Delta: Double): Boolean;
    procedure ApplyGvar(G: Integer; var Pts: TPixieVarPoints);
    procedure ResolvedPoints(G, Depth: Integer; var Out_: TPixieVarPoints);
    procedure GlyphBox(G: Integer);
    function EncodeGlyph(G: Integer): TBytes;
  public
    // Src: a font file (Base: the offset of the table directory, a face of
    // a collection); Spec: "instance=N" (a named instance, 1-based as the
    // upper 16 bits of the face index of fontconfig) and/or "tag=value"
    // in user units, separated by commas. False: not variable, the default
    // instance, or not a TrueType outline font
    function Run(const Src: TBytes; Base: UInt32; const Spec: string;
      out OutTags: TArray<AnsiString>; out OutData: TArray<TBytes>;
      out Suffix: string; out Weight: Integer): Boolean;
  end;

function VarRound(V: Double): Integer; inline;
begin
  Result := Floor(V + 0.5);
end;

function TPixieVarInstancer.U8(At: UInt32): Byte;
begin
  if At < UInt32(Length(D)) then Result := D[At] else Result := 0;
end;

function TPixieVarInstancer.U16(At: UInt32): UInt16;
begin
  Result := (UInt16(U8(At)) shl 8) or U8(At + 1);
end;

function TPixieVarInstancer.I16(At: UInt32): Int16;
begin
  Result := Int16(U16(At));
end;

function TPixieVarInstancer.U32(At: UInt32): UInt32;
begin
  Result := (UInt32(U16(At)) shl 16) or U16(At + 2);
end;

function TPixieVarInstancer.I32(At: UInt32): Int32;
begin
  Result := Int32(U32(At));
end;

function TPixieVarInstancer.F2Dot14(At: UInt32): Double;
begin
  Result := I16(At) / 16384;
end;

function TPixieVarInstancer.Fixed(At: UInt32): Double;
begin
  Result := I32(At) / 65536;
end;

function TPixieVarInstancer.Bytes(At, Len: UInt32): TBytes;
begin
  Result := nil;
  if (Len = 0) or (UInt64(At) + Len > UInt64(Length(D))) then Exit;
  SetLength(Result, Len);
  Move(D[At], Result[0], Len);
end;

function TPixieVarInstancer.Table(const Tag: AnsiString;
  out Off, Len: UInt32): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(Tags) do
    if Tags[I] = Tag then
    begin
      Off := Offs[I];
      Len := Lens[I];
      Exit(True);
    end;
  Off := 0;
  Len := 0;
  Result := False;
end;

function TPixieVarInstancer.SetCoords(const Spec: string; out Suffix: string;
  out Weight: Integer): Boolean;
var
  Fvar, FvarLen, Avar, AvarLen, AxesOff, Rec, Seg: UInt32;
  AxisCount, AxisSize, InstCount, InstSize, I, J, K, N, Inst: Integer;
  AxisTags: array of string;
  MinV, DefV, MaxV, User: array of Double;
  Parts: TStringList;
  Name, Value: string;
  V, F0, T0, F1, T1: Double;
  FS: TFormatSettings;
begin
  Result := False;
  Suffix := '';
  Weight := 0;
  if not Table('fvar', Fvar, FvarLen) then Exit;
  AxesOff := U16(Fvar + 4);
  AxisCount := U16(Fvar + 8);
  AxisSize := U16(Fvar + 10);
  InstCount := U16(Fvar + 12);
  InstSize := U16(Fvar + 14);
  if (AxisCount = 0) or (AxisSize < 20) then Exit;
  SetLength(AxisTags, AxisCount);
  SetLength(MinV, AxisCount);
  SetLength(DefV, AxisCount);
  SetLength(MaxV, AxisCount);
  SetLength(User, AxisCount);
  for I := 0 to AxisCount - 1 do
  begin
    Rec := Fvar + AxesOff + UInt32(I * AxisSize);
    AxisTags[I] := '';
    for K := 0 to 3 do
      AxisTags[I] := AxisTags[I] + Char(U8(Rec + UInt32(K)));
    MinV[I] := Fixed(Rec + 4);
    DefV[I] := Fixed(Rec + 8);
    MaxV[I] := Fixed(Rec + 12);
    User[I] := DefV[I];
  end;
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  Parts := TStringList.Create;
  try
    Parts.Delimiter := ',';
    Parts.StrictDelimiter := True;
    Parts.DelimitedText := Spec;
    // The named instance first: the axes given override it
    for N := 0 to Parts.Count - 1 do
      if Trim(Parts.Names[N]) = 'instance' then
      begin
        Inst := StrToIntDef(Trim(Parts.ValueFromIndex[N]), 0) - 1;
        if (Inst >= 0) and (Inst < InstCount) then
        begin
          Rec := Fvar + AxesOff + UInt32(AxisCount * AxisSize) +
            UInt32(Inst * InstSize);
          for I := 0 to AxisCount - 1 do
            User[I] := Fixed(Rec + 4 + UInt32(I * 4));
        end;
      end;
    for N := 0 to Parts.Count - 1 do
    begin
      Name := Trim(Parts.Names[N]);
      Value := Trim(Parts.ValueFromIndex[N]);
      for I := 0 to AxisCount - 1 do
        if AxisTags[I] = Name then
          User[I] := StrToFloatDef(Value, User[I], FS);
    end;
  finally
    Parts.Free;
  end;
  // Normalized coordinates (-1..1), rounded to F2Dot14 as in HarfBuzz and
  // FreeType, then mapped by avar
  SetLength(Coords, AxisCount);
  for I := 0 to AxisCount - 1 do
  begin
    V := User[I];
    if V < MinV[I] then V := MinV[I];
    if V > MaxV[I] then V := MaxV[I];
    User[I] := V;
    if (V < DefV[I]) and (DefV[I] > MinV[I]) then
      V := (V - DefV[I]) / (DefV[I] - MinV[I])
    else if (V > DefV[I]) and (MaxV[I] > DefV[I]) then
      V := (V - DefV[I]) / (MaxV[I] - DefV[I])
    else
      V := 0;
    Coords[I] := VarRound(V * 16384) / 16384;
    if AxisTags[I] = 'wght' then
      Weight := VarRound(User[I]);
  end;
  if Table('avar', Avar, AvarLen) and (U16(Avar) in [1, 2]) and
     (U16(Avar + 6) = AxisCount) then
  begin
    Seg := Avar + 8;
    for I := 0 to AxisCount - 1 do
    begin
      N := U16(Seg);
      V := Coords[I];
      for J := 1 to N - 1 do
      begin
        F0 := F2Dot14(Seg + 2 + UInt32((J - 1) * 4));
        T0 := F2Dot14(Seg + 4 + UInt32((J - 1) * 4));
        F1 := F2Dot14(Seg + 2 + UInt32(J * 4));
        T1 := F2Dot14(Seg + 4 + UInt32(J * 4));
        if (Coords[I] >= F0) and (Coords[I] <= F1) then
        begin
          if F1 = F0 then
            V := T0
          else
            V := T0 + (Coords[I] - F0) * (T1 - T0) / (F1 - F0);
          Break;
        end;
      end;
      Coords[I] := VarRound(V * 16384) / 16384;
      Seg := Seg + 2 + UInt32(N * 4);
    end;
  end;
  for I := 0 to AxisCount - 1 do
    if Coords[I] <> 0 then
      Result := True;
  // A name of its own for the PDF font: the instances of a file differ
  for I := 0 to AxisCount - 1 do
    if User[I] <> DefV[I] then
      Suffix := Suffix + Trim(AxisTags[I]) + IntToStr(VarRound(User[I]));
  if Suffix <> '' then
    Suffix := '-' + Suffix;
end;

procedure TPixieVarInstancer.ReadGlyph(G: Integer);
var
  Start, Finish, P, InstrLen: UInt32;
  N, I, K, NPts, Reps, V, A1, A2: Integer;
  Flag: Byte;
  RawFlags: array of Byte;
  CF: UInt16;
  HasInstr: Boolean;
begin
  with Glyphs[G] do
  begin
    Contours := 0;
    HdrXMin := 0;
    if LocaLong then
    begin
      Start := U32(Loca + UInt32(G) * 4);
      Finish := U32(Loca + UInt32(G + 1) * 4);
    end
    else
    begin
      Start := UInt32(U16(Loca + UInt32(G) * 2)) * 2;
      Finish := UInt32(U16(Loca + UInt32(G + 1) * 2)) * 2;
    end;
    if Finish < Start + 10 then Exit;
    P := Glyf + Start;
    Contours := I16(P);
    HdrXMin := I16(P + 2);
    if Contours >= 0 then
    begin
      SetLength(EndPts, Contours);
      for I := 0 to Contours - 1 do
        EndPts[I] := U16(P + 10 + UInt32(I) * 2);
      if Contours > 0 then NPts := EndPts[Contours - 1] + 1 else NPts := 0;
      P := P + 10 + UInt32(Contours) * 2;
      InstrLen := U16(P);
      Instr := Bytes(P + 2, InstrLen);
      P := P + 2 + InstrLen;
      SetLength(RawFlags, NPts);
      I := 0;
      while I < NPts do
      begin
        Flag := U8(P);
        Inc(P);
        RawFlags[I] := Flag;
        Inc(I);
        if (Flag and 8) <> 0 then
        begin
          Reps := U8(P);
          Inc(P);
          for K := 1 to Reps do
            if I < NPts then
            begin
              RawFlags[I] := Flag;
              Inc(I);
            end;
        end;
      end;
      SetLength(Pts, NPts);
      SetLength(Flags, NPts);
      V := 0;
      for I := 0 to NPts - 1 do
      begin
        Flags[I] := RawFlags[I] and (1 or $40);
        if (RawFlags[I] and 2) <> 0 then
        begin
          if (RawFlags[I] and $10) <> 0 then Inc(V, U8(P)) else Dec(V, U8(P));
          Inc(P);
        end
        else if (RawFlags[I] and $10) = 0 then
        begin
          Inc(V, I16(P));
          Inc(P, 2);
        end;
        Pts[I].X := V;
      end;
      V := 0;
      for I := 0 to NPts - 1 do
      begin
        if (RawFlags[I] and 4) <> 0 then
        begin
          if (RawFlags[I] and $20) <> 0 then Inc(V, U8(P)) else Dec(V, U8(P));
          Inc(P);
        end
        else if (RawFlags[I] and $20) = 0 then
        begin
          Inc(V, I16(P));
          Inc(P, 2);
        end;
        Pts[I].Y := V;
      end;
    end
    else
    begin
      // Composite: one point per component (its offset)
      P := P + 10;
      N := 0;
      HasInstr := False;
      repeat
        CF := U16(P);
        SetLength(CompFlags, N + 1);
        SetLength(CompGlyph, N + 1);
        SetLength(CompArgs, N + 1);
        SetLength(CompTrans, N + 1);
        SetLength(CompM, N + 1);
        SetLength(Pts, N + 1);
        CompFlags[N] := CF;
        CompGlyph[N] := U16(P + 2);
        P := P + 4;
        if (CF and 1) <> 0 then
        begin
          CompArgs[N] := Bytes(P, 4);
          if (CF and 2) <> 0 then
          begin
            A1 := I16(P);
            A2 := I16(P + 2);
          end
          else
          begin
            A1 := U16(P);
            A2 := U16(P + 2);
          end;
          P := P + 4;
        end
        else
        begin
          CompArgs[N] := Bytes(P, 2);
          if (CF and 2) <> 0 then
          begin
            A1 := ShortInt(U8(P));
            A2 := ShortInt(U8(P + 1));
          end
          else
          begin
            A1 := U8(P);
            A2 := U8(P + 1);
          end;
          P := P + 2;
        end;
        if (CF and 2) <> 0 then
        begin
          Pts[N].X := A1;
          Pts[N].Y := A2;
        end
        else
        begin
          // point numbers: kept, no offset
          Pts[N].X := 0;
          Pts[N].Y := 0;
        end;
        CompM[N][0] := 1;
        CompM[N][1] := 0;
        CompM[N][2] := 0;
        CompM[N][3] := 1;
        CompTrans[N] := nil;
        if (CF and 8) <> 0 then
        begin
          CompTrans[N] := Bytes(P, 2);
          CompM[N][0] := F2Dot14(P);
          CompM[N][3] := CompM[N][0];
          P := P + 2;
        end
        else if (CF and $40) <> 0 then
        begin
          CompTrans[N] := Bytes(P, 4);
          CompM[N][0] := F2Dot14(P);
          CompM[N][3] := F2Dot14(P + 2);
          P := P + 4;
        end
        else if (CF and $80) <> 0 then
        begin
          CompTrans[N] := Bytes(P, 8);
          CompM[N][0] := F2Dot14(P);
          CompM[N][1] := F2Dot14(P + 2);
          CompM[N][2] := F2Dot14(P + 4);
          CompM[N][3] := F2Dot14(P + 6);
          P := P + 8;
        end;
        if (CF and $100) <> 0 then
          HasInstr := True;
        Inc(N);
      until ((CF and $20) = 0) or (N > 1000);
      Instr := nil;
      if HasInstr then
        Instr := Bytes(P + 2, U16(P));
    end;
  end;
end;

function TPixieVarInstancer.TupleScalar(Peak, Start, Finish: UInt32;
  Intermediate: Boolean): Double;
var
  I: Integer;
  C, Pk, S, E: Double;
begin
  Result := 1;
  for I := 0 to High(Coords) do
  begin
    Pk := F2Dot14(Peak + UInt32(I) * 2);
    if Pk = 0 then Continue;
    C := Coords[I];
    if C = Pk then Continue;
    if Intermediate then
    begin
      S := F2Dot14(Start + UInt32(I) * 2);
      E := F2Dot14(Finish + UInt32(I) * 2);
      if (S > Pk) or (Pk > E) or ((S < 0) and (E > 0)) then Continue;
      if (C <= S) or (C >= E) then Exit(0);
      if C < Pk then
        Result := Result * (C - S) / (Pk - S)
      else
        Result := Result * (E - C) / (E - Pk);
    end
    else
    begin
      if (C = 0) or (C < Min(0, Pk)) or (C > Max(0, Pk)) then Exit(0);
      Result := Result * C / Pk;
    end;
  end;
end;

function TPixieVarInstancer.RegionScalar(Regions: UInt32;
  Region: Integer): Double;
var
  AxisCount, I: Integer;
  Rec: UInt32;
  C, S, Pk, E: Double;
begin
  Result := 1;
  AxisCount := U16(Regions);
  if Region >= U16(Regions + 2) then Exit(0);
  Rec := Regions + 4 + UInt32(Region * AxisCount * 6);
  for I := 0 to AxisCount - 1 do
  begin
    S := F2Dot14(Rec + UInt32(I * 6));
    Pk := F2Dot14(Rec + UInt32(I * 6) + 2);
    E := F2Dot14(Rec + UInt32(I * 6) + 4);
    if I <= High(Coords) then C := Coords[I] else C := 0;
    if (S > Pk) or (Pk > E) or ((S < 0) and (E > 0) and (Pk <> 0)) then
      Continue;
    if (Pk = 0) or (C = Pk) then Continue;
    if (C <= S) or (C >= E) then Exit(0);
    if C < Pk then
      Result := Result * (C - S) / (Pk - S)
    else
      Result := Result * (E - C) / (E - Pk);
  end;
end;

// The delta of an item of an item variation store
function TPixieVarInstancer.IvsDelta(Store: UInt32; Outer,
  Inner: Integer): Double;
var
  Regions, Data, Row: UInt32;
  ItemCount, WordCount, RegionCount, I, Delta: Integer;
  LongWords: Boolean;
begin
  Result := 0;
  if Outer >= U16(Store + 6) then Exit;
  Regions := Store + U32(Store + 2);
  Data := Store + U32(Store + 8 + UInt32(Outer) * 4);
  ItemCount := U16(Data);
  if Inner >= ItemCount then Exit;
  WordCount := U16(Data + 2);
  LongWords := (WordCount and $8000) <> 0;
  WordCount := WordCount and $7FFF;
  RegionCount := U16(Data + 4);
  if LongWords then
    Row := Data + 6 + UInt32(RegionCount) * 2 + UInt32(Inner) *
      UInt32(WordCount * 4 + (RegionCount - WordCount) * 2)
  else
    Row := Data + 6 + UInt32(RegionCount) * 2 + UInt32(Inner) *
      UInt32(WordCount * 2 + (RegionCount - WordCount));
  for I := 0 to RegionCount - 1 do
  begin
    if I < WordCount then
    begin
      if LongWords then
      begin
        Delta := I32(Row);
        Inc(Row, 4);
      end
      else
      begin
        Delta := I16(Row);
        Inc(Row, 2);
      end;
    end
    else if LongWords then
    begin
      Delta := I16(Row);
      Inc(Row, 2);
    end
    else
    begin
      Delta := ShortInt(U8(Row));
      Inc(Row);
    end;
    if Delta <> 0 then
      Result := Result + Delta *
        RegionScalar(Regions, U16(Data + 6 + UInt32(I) * 2));
  end;
end;

// The advance delta of HVAR (False: no HVAR)
function TPixieVarInstancer.AdvanceDelta(G: Integer;
  out Delta: Double): Boolean;
var
  Map, Store: UInt32;
  Count, EntrySize, InnerBits, I: Integer;
  Entry: UInt32;
begin
  Delta := 0;
  Result := Hvar <> 0;
  if not Result then Exit;
  Store := Hvar + U32(Hvar + 4);
  Map := U32(Hvar + 8);
  if Map = 0 then
  begin
    Delta := IvsDelta(Store, 0, G);
    Exit;
  end;
  Map := Hvar + Map;
  EntrySize := ((U8(Map + 1) shr 4) and 3) + 1;
  InnerBits := (U8(Map + 1) and $0F) + 1;
  if U8(Map) = 0 then
  begin
    Count := U16(Map + 2);
    Map := Map + 4;
  end
  else
  begin
    Count := Integer(U32(Map + 2));
    Map := Map + 6;
  end;
  if Count = 0 then Exit;
  if G >= Count then G := Count - 1;
  Entry := 0;
  for I := 0 to EntrySize - 1 do
    Entry := (Entry shl 8) or U8(Map + UInt32(G * EntrySize + I));
  Delta := IvsDelta(Store, Integer(Entry shr InnerBits),
    Integer(Entry and ((UInt32(1) shl InnerBits) - 1)));
end;

// Adds the deltas of the glyph to Pts (outline points or component
// offsets, then the four phantom points)
procedure TPixieVarInstancer.ApplyGvar(G: Integer; var Pts: TPixieVarPoints);
var
  AxisCount, SharedCount, TupleCount, T, I, K, NPts, Count, First, Last,
    Ctr: Integer;
  SharedTuples, DataStart, Hdr, Ser, P, Peak, IStart, IEnd: UInt32;
  GlyphStart, GlyphEnd, DataSize: UInt32;
  TupleIndex: UInt16;
  Scalar: Double;
  SharedPts, PrivPts, UsePts: TArray<Integer>;
  AllShared, AllPriv, UseAll: Boolean;
  Orig: TPixieVarPoints;
  DX, DY, XD, YD: array of Double;
  Touched: array of Boolean;

  function PackedPoints(var P: UInt32; out All: Boolean): TArray<Integer>;
  var
    Total, Got, RunCount, K2, V: Integer;
    Ctrl: Byte;
  begin
    Result := nil;
    All := False;
    Total := U8(P);
    Inc(P);
    if Total = 0 then
    begin
      All := True;
      Exit;
    end;
    if (Total and $80) <> 0 then
    begin
      Total := ((Total and $7F) shl 8) or U8(P);
      Inc(P);
    end;
    SetLength(Result, Total);
    Got := 0;
    V := 0;
    while Got < Total do
    begin
      Ctrl := U8(P);
      Inc(P);
      RunCount := (Ctrl and $7F) + 1;
      for K2 := 1 to RunCount do
      begin
        if Got >= Total then Break;
        if (Ctrl and $80) <> 0 then
        begin
          Inc(V, U16(P));
          Inc(P, 2);
        end
        else
        begin
          Inc(V, U8(P));
          Inc(P);
        end;
        Result[Got] := V;
        Inc(Got);
      end;
    end;
  end;

  procedure PackedDeltas(var P: UInt32; N: Integer; var Out_: array of Double);
  var
    Got, RunCount, K2: Integer;
    Ctrl: Byte;
  begin
    Got := 0;
    while Got < N do
    begin
      Ctrl := U8(P);
      Inc(P);
      RunCount := (Ctrl and $3F) + 1;
      for K2 := 1 to RunCount do
      begin
        if Got >= N then Break;
        if (Ctrl and $C0) = $C0 then
        begin
          Out_[Got] := I32(P);
          Inc(P, 4);
        end
        else if (Ctrl and $80) <> 0 then
          Out_[Got] := 0
        else if (Ctrl and $40) <> 0 then
        begin
          Out_[Got] := I16(P);
          Inc(P, 2);
        end
        else
        begin
          Out_[Got] := ShortInt(U8(P));
          Inc(P);
        end;
        Inc(Got);
      end;
    end;
  end;

  // The deltas of the untouched points between two touched points of a
  // contour, inferred from the original coordinates (IUP)
  procedure InferSegment(First, Last, P1, P2: Integer; IsX: Boolean);
  var
    C1, C2, D1, D2, Cv, Dv: Double;
    Ix, Span: Integer;
  begin
    Span := Last - First + 1;
    if IsX then
    begin
      C1 := Orig[P1].X; C2 := Orig[P2].X; D1 := DX[P1]; D2 := DX[P2];
    end
    else
    begin
      C1 := Orig[P1].Y; C2 := Orig[P2].Y; D1 := DY[P1]; D2 := DY[P2];
    end;
    if C1 > C2 then
    begin
      Cv := C1; C1 := C2; C2 := Cv;
      Dv := D1; D1 := D2; D2 := Dv;
    end;
    Ix := First + (P1 - First + 1) mod Span;
    while Ix <> P2 do
    begin
      if IsX then Cv := Orig[Ix].X else Cv := Orig[Ix].Y;
      if C1 = C2 then
      begin
        if D1 = D2 then Dv := D1 else Dv := 0;
      end
      else if Cv <= C1 then
        Dv := D1
      else if Cv >= C2 then
        Dv := D2
      else
        Dv := D1 + (Cv - C1) * (D2 - D1) / (C2 - C1);
      if IsX then DX[Ix] := Dv else DY[Ix] := Dv;
      Ix := First + (Ix - First + 1) mod Span;
    end;
  end;

  procedure InferContour(First, Last: Integer);
  var
    I2, Start2, P1, P2, Span: Integer;
  begin
    Span := Last - First + 1;
    Start2 := -1;
    for I2 := First to Last do
      if Touched[I2] then
      begin
        Start2 := I2;
        Break;
      end;
    if Start2 < 0 then Exit; // no touched point: no deltas
    P1 := Start2;
    repeat
      P2 := First + (P1 - First + 1) mod Span;
      while not Touched[P2] do
        P2 := First + (P2 - First + 1) mod Span;
      if P2 <> First + (P1 - First + 1) mod Span then
      begin
        InferSegment(First, Last, P1, P2, True);
        InferSegment(First, Last, P1, P2, False);
      end;
      P1 := P2;
    until P1 = Start2;
  end;

begin
  NPts := Length(Pts);
  if (Gvar = 0) or (G >= U16(Gvar + 12)) then Exit;
  AxisCount := U16(Gvar + 4);
  if AxisCount <> Length(Coords) then Exit;
  SharedCount := U16(Gvar + 6);
  SharedTuples := Gvar + U32(Gvar + 8);
  if (U16(Gvar + 14) and 1) <> 0 then
  begin
    GlyphStart := U32(Gvar + 20 + UInt32(G) * 4);
    GlyphEnd := U32(Gvar + 20 + UInt32(G + 1) * 4);
  end
  else
  begin
    GlyphStart := UInt32(U16(Gvar + 20 + UInt32(G) * 2)) * 2;
    GlyphEnd := UInt32(U16(Gvar + 20 + UInt32(G + 1) * 2)) * 2;
  end;
  if GlyphEnd <= GlyphStart then Exit;
  Orig := Copy(Pts);
  DataStart := Gvar + U32(Gvar + 16) + GlyphStart;
  TupleCount := U16(DataStart);
  Ser := DataStart + U16(DataStart + 2);
  SharedPts := nil;
  AllShared := True;
  if (TupleCount and $8000) <> 0 then
    SharedPts := PackedPoints(Ser, AllShared);
  TupleCount := TupleCount and $0FFF;
  Hdr := DataStart + 4;
  SetLength(DX, NPts);
  SetLength(DY, NPts);
  SetLength(Touched, NPts);
  for T := 0 to TupleCount - 1 do
  begin
    DataSize := U16(Hdr);
    TupleIndex := U16(Hdr + 2);
    Hdr := Hdr + 4;
    if (TupleIndex and $8000) <> 0 then
    begin
      Peak := Hdr;
      Hdr := Hdr + UInt32(AxisCount) * 2;
    end
    else
    begin
      if (TupleIndex and $0FFF) >= SharedCount then Exit;
      Peak := SharedTuples +
        UInt32(TupleIndex and $0FFF) * UInt32(AxisCount) * 2;
    end;
    IStart := 0;
    IEnd := 0;
    if (TupleIndex and $4000) <> 0 then
    begin
      IStart := Hdr;
      IEnd := Hdr + UInt32(AxisCount) * 2;
      Hdr := Hdr + UInt32(AxisCount) * 4;
    end;
    Scalar := TupleScalar(Peak, IStart, IEnd, (TupleIndex and $4000) <> 0);
    if Scalar <> 0 then
    begin
      P := Ser;
      if (TupleIndex and $2000) <> 0 then
      begin
        PrivPts := PackedPoints(P, AllPriv);
        UseAll := AllPriv;
        UsePts := PrivPts;
      end
      else
      begin
        UseAll := AllShared;
        UsePts := SharedPts;
      end;
      if UseAll then Count := NPts else Count := Length(UsePts);
      for I := 0 to NPts - 1 do
      begin
        DX[I] := 0;
        DY[I] := 0;
        Touched[I] := UseAll;
      end;
      SetLength(XD, Count);
      SetLength(YD, Count);
      PackedDeltas(P, Count, XD);
      PackedDeltas(P, Count, YD);
      for I := 0 to Count - 1 do
      begin
        if UseAll then K := I else K := UsePts[I];
        if (K >= 0) and (K < NPts) then
        begin
          DX[K] := XD[I];
          DY[K] := YD[I];
          Touched[K] := True;
        end;
      end;
      // Inferred deltas of the outline points of a simple glyph
      if not UseAll and (Glyphs[G].Contours > 0) then
      begin
        First := 0;
        for Ctr := 0 to Glyphs[G].Contours - 1 do
        begin
          Last := Glyphs[G].EndPts[Ctr];
          if (Last >= First) and (Last < NPts - 4) then
            InferContour(First, Last);
          First := Last + 1;
        end;
      end;
      for I := 0 to NPts - 1 do
      begin
        Pts[I].X := Pts[I].X + DX[I] * Scalar;
        Pts[I].Y := Pts[I].Y + DY[I] * Scalar;
      end;
    end;
    Ser := Ser + DataSize;
  end;
end;

// The outline points of a glyph of the instance, components resolved
procedure TPixieVarInstancer.ResolvedPoints(G, Depth: Integer;
  var Out_: TPixieVarPoints);
var
  I, J, N0: Integer;
  Sub: TPixieVarPoints;
  X, Y: Double;
begin
  if (G < 0) or (G >= NumGlyphs) or (Depth > 8) then Exit;
  with Glyphs[G] do
    if Contours >= 0 then
    begin
      N0 := Length(Out_);
      SetLength(Out_, N0 + Length(Pts));
      for I := 0 to High(Pts) do
        Out_[N0 + I] := Pts[I];
    end
    else
      for I := 0 to High(CompGlyph) do
      begin
        Sub := nil;
        ResolvedPoints(CompGlyph[I], Depth + 1, Sub);
        N0 := Length(Out_);
        SetLength(Out_, N0 + Length(Sub));
        for J := 0 to High(Sub) do
        begin
          X := Sub[J].X;
          Y := Sub[J].Y;
          Out_[N0 + J].X := CompM[I][0] * X + CompM[I][2] * Y + Pts[I].X;
          Out_[N0 + J].Y := CompM[I][1] * X + CompM[I][3] * Y + Pts[I].Y;
        end;
      end;
end;

procedure TPixieVarInstancer.GlyphBox(G: Integer);
var
  All: TPixieVarPoints;
  I: Integer;
begin
  with Glyphs[G] do
  begin
    if BoxDone then Exit;
    BoxDone := True;
    All := nil;
    ResolvedPoints(G, 0, All);
    HasBox := Length(All) > 0;
    if not HasBox then Exit;
    XMin := MaxInt; YMin := MaxInt; XMax := -MaxInt; YMax := -MaxInt;
    for I := 0 to High(All) do
    begin
      XMin := Min(XMin, Floor(All[I].X));
      YMin := Min(YMin, Floor(All[I].Y));
      XMax := Max(XMax, Ceil(All[I].X));
      YMax := Max(YMax, Ceil(All[I].Y));
    end;
  end;
end;

function TPixieVarInstancer.EncodeGlyph(G: Integer): TBytes;
var
  S, XB, YB: TBytesStream;
  I, PX, PY, DXv, DYv, X, Y: Integer;
  F: Byte;
  CF: UInt16;

  procedure W8(St: TStream; V: Integer);
  var
    B: Byte;
  begin
    B := Byte(V and $FF);
    St.WriteBuffer(B, 1);
  end;

  procedure W16(St: TStream; V: Integer);
  begin
    W8(St, V shr 8);
    W8(St, V);
  end;

  procedure WB(St: TStream; const B: TBytes);
  begin
    if Length(B) > 0 then
      St.WriteBuffer(B[0], Length(B));
  end;

  procedure WS(St: TStream; Src: TBytesStream);
  begin
    if Src.Size > 0 then
      St.WriteBuffer(Src.Bytes[0], Src.Size);
  end;

begin
  Result := nil;
  with Glyphs[G] do
  begin
    if (Contours = 0) or ((Contours > 0) and (Length(Pts) = 0)) or
       ((Contours < 0) and (Length(CompGlyph) = 0)) then
      Exit;
    GlyphBox(G);
    S := TBytesStream.Create;
    try
      W16(S, Contours);
      if HasBox then
      begin
        W16(S, XMin); W16(S, YMin); W16(S, XMax); W16(S, YMax);
      end
      else
      begin
        W16(S, 0); W16(S, 0); W16(S, 0); W16(S, 0);
      end;
      if Contours > 0 then
      begin
        for I := 0 to Contours - 1 do
          W16(S, EndPts[I]);
        W16(S, Length(Instr));
        WB(S, Instr);
        XB := TBytesStream.Create;
        YB := TBytesStream.Create;
        try
          PX := 0;
          PY := 0;
          for I := 0 to High(Pts) do
          begin
            X := VarRound(Pts[I].X);
            Y := VarRound(Pts[I].Y);
            DXv := X - PX;
            DYv := Y - PY;
            PX := X;
            PY := Y;
            F := Flags[I];
            if DXv = 0 then
              F := F or $10
            else if Abs(DXv) <= 255 then
            begin
              F := F or 2;
              if DXv > 0 then F := F or $10;
              W8(XB, Abs(DXv));
            end
            else
              W16(XB, DXv);
            if DYv = 0 then
              F := F or $20
            else if Abs(DYv) <= 255 then
            begin
              F := F or 4;
              if DYv > 0 then F := F or $20;
              W8(YB, Abs(DYv));
            end
            else
              W16(YB, DYv);
            W8(S, F);
          end;
          WS(S, XB);
          WS(S, YB);
        finally
          XB.Free;
          YB.Free;
        end;
      end
      else
      begin
        for I := 0 to High(CompGlyph) do
        begin
          CF := CompFlags[I];
          if (CF and 2) <> 0 then
          begin
            X := VarRound(Pts[I].X);
            Y := VarRound(Pts[I].Y);
            if (X >= -128) and (X <= 127) and (Y >= -128) and (Y <= 127) then
              CF := CF and not UInt16(1)
            else
              CF := CF or 1;
            W16(S, CF);
            W16(S, CompGlyph[I]);
            if (CF and 1) <> 0 then
            begin
              W16(S, X);
              W16(S, Y);
            end
            else
            begin
              W8(S, X);
              W8(S, Y);
            end;
          end
          else
          begin
            W16(S, CF);
            W16(S, CompGlyph[I]);
            WB(S, CompArgs[I]);
          end;
          WB(S, CompTrans[I]);
        end;
        if Length(Instr) > 0 then
        begin
          W16(S, Length(Instr));
          WB(S, Instr);
        end;
      end;
      while (S.Size and 3) <> 0 do
        W8(S, 0);
      Result := Copy(S.Bytes, 0, S.Size);
    finally
      S.Free;
    end;
  end;
end;

function TPixieVarInstancer.Run(const Src: TBytes; Base: UInt32;
  const Spec: string; out OutTags: TArray<AnsiString>;
  out OutData: TArray<TBytes>; out Suffix: string;
  out Weight: Integer): Boolean;
var
  NumTables, I, K, G, NP, Adv, Lsb, AdvMax: Integer;
  Rec, Len, Head, Hhea, Maxp: UInt32;
  Tag: AnsiString;
  Delta: Double;
  NewGlyf, NewLoca, NewHmtx: TBytesStream;
  GlyphData: TBytes;
  BXMin, BYMin, BXMax, BYMax: Integer;
  Adv0, Lsb0: array of Integer;
  HasAny: Boolean;

  procedure W16(St: TStream; V: Integer);
  var
    B: array[0..1] of Byte;
  begin
    B[0] := Byte((V shr 8) and $FF);
    B[1] := Byte(V and $FF);
    St.WriteBuffer(B, 2);
  end;

  procedure W32(St: TStream; V: UInt32);
  begin
    W16(St, Integer(V shr 16));
    W16(St, Integer(V and $FFFF));
  end;

  procedure Put16(var B: TBytes; At: Integer; V: Integer);
  begin
    if At + 1 < Length(B) then
    begin
      B[At] := Byte((V shr 8) and $FF);
      B[At + 1] := Byte(V and $FF);
    end;
  end;

  procedure Add(const T: AnsiString; const B: TBytes);
  begin
    SetLength(OutTags, Length(OutTags) + 1);
    SetLength(OutData, Length(OutData) + 1);
    OutTags[High(OutTags)] := T;
    OutData[High(OutData)] := B;
  end;

  function StreamBytes(St: TBytesStream): TBytes;
  begin
    Result := Copy(St.Bytes, 0, St.Size);
  end;

begin
  Result := False;
  OutTags := nil;
  OutData := nil;
  Suffix := '';
  Weight := 0;
  D := Src;
  if Length(D) < Integer(Base) + 12 then Exit;
  NumTables := U16(Base + 4);
  SetLength(Tags, NumTables);
  SetLength(Offs, NumTables);
  SetLength(Lens, NumTables);
  for I := 0 to NumTables - 1 do
  begin
    Rec := Base + 12 + UInt32(I) * 16;
    SetLength(Tags[I], 4);
    for K := 0 to 3 do
      Tags[I][K + 1] := AnsiChar(U8(Rec + UInt32(K)));
    Offs[I] := U32(Rec + 8);
    Lens[I] := U32(Rec + 12);
    if UInt64(Offs[I]) + Lens[I] > UInt64(Length(D)) then Exit;
  end;
  if not Table('gvar', Gvar, Len) then Exit;
  if not Table('glyf', Glyf, Len) or not Table('loca', Loca, Len) or
     not Table('hmtx', Hmtx, Len) or not Table('head', Head, Len) or
     not Table('hhea', Hhea, Len) or not Table('maxp', Maxp, Len) then Exit;
  if not Table('HVAR', Hvar, Len) then Hvar := 0;
  if not SetCoords(Spec, Suffix, Weight) then Exit;
  NumGlyphs := U16(Maxp + 4);
  NumHMetrics := U16(Hhea + 34);
  LocaLong := I16(Head + 50) <> 0;
  if (NumGlyphs = 0) or (NumHMetrics = 0) then Exit;

  SetLength(Glyphs, NumGlyphs);
  SetLength(Adv0, NumGlyphs);
  SetLength(Lsb0, NumGlyphs);
  for G := 0 to NumGlyphs - 1 do
  begin
    if G < NumHMetrics then
    begin
      Adv0[G] := U16(Hmtx + UInt32(G) * 4);
      Lsb0[G] := I16(Hmtx + UInt32(G) * 4 + 2);
    end
    else
    begin
      Adv0[G] := U16(Hmtx + UInt32(NumHMetrics - 1) * 4);
      Lsb0[G] := I16(Hmtx + UInt32(NumHMetrics) * 4 +
        UInt32(G - NumHMetrics) * 2);
    end;
    ReadGlyph(G);
  end;

  NewHmtx := TBytesStream.Create;
  NewGlyf := TBytesStream.Create;
  NewLoca := TBytesStream.Create;
  try
    // The deltas, with the phantom points (left, right, top, bottom)
    for G := 0 to NumGlyphs - 1 do
      with Glyphs[G] do
      begin
        NP := Length(Pts);
        SetLength(Pts, NP + 4);
        Pts[NP].X := HdrXMin - Lsb0[G];
        Pts[NP].Y := 0;
        Pts[NP + 1].X := Pts[NP].X + Adv0[G];
        Pts[NP + 1].Y := 0;
        Pts[NP + 2].X := 0;
        Pts[NP + 2].Y := 0;
        Pts[NP + 3].X := 0;
        Pts[NP + 3].Y := 0;
        ApplyGvar(G, Pts);
        // Advance: HVAR as HarfBuzz and FreeType, else the phantom points
        if AdvanceDelta(G, Delta) then
          Adv := Adv0[G] + VarRound(Delta)
        else
          Adv := VarRound(Pts[NP + 1].X) - VarRound(Pts[NP].X);
        if Adv < 0 then Adv := 0;
        Adv0[G] := Adv;
        Lsb0[G] := VarRound(Pts[NP].X); // the left side; lsb = xMin - it
        SetLength(Pts, NP);
        for I := 0 to NP - 1 do
          if (Contours >= 0) or ((CompFlags[I] and 2) <> 0) then
          begin
            Pts[I].X := VarRound(Pts[I].X);
            Pts[I].Y := VarRound(Pts[I].Y);
          end;
      end;

    BXMin := MaxInt; BYMin := MaxInt; BXMax := -MaxInt; BYMax := -MaxInt;
    HasAny := False;
    AdvMax := 0;
    for G := 0 to NumGlyphs - 1 do
    begin
      W32(NewLoca, UInt32(NewGlyf.Size));
      GlyphData := EncodeGlyph(G);
      if Length(GlyphData) > 0 then
        NewGlyf.WriteBuffer(GlyphData[0], Length(GlyphData));
      GlyphBox(G);
      with Glyphs[G] do
        if HasBox then
        begin
          Lsb := XMin - Lsb0[G];
          BXMin := Min(BXMin, XMin); BYMin := Min(BYMin, YMin);
          BXMax := Max(BXMax, XMax); BYMax := Max(BYMax, YMax);
          HasAny := True;
        end
        else
          Lsb := 0;
      W16(NewHmtx, Adv0[G]);
      W16(NewHmtx, Lsb);
      AdvMax := Max(AdvMax, Adv0[G]);
    end;
    W32(NewLoca, UInt32(NewGlyf.Size));

    for I := 0 to NumTables - 1 do
    begin
      Tag := Tags[I];
      if (Tag = 'fvar') or (Tag = 'gvar') or (Tag = 'avar') or
         (Tag = 'HVAR') or (Tag = 'VVAR') or (Tag = 'MVAR') or
         (Tag = 'STAT') or (Tag = 'cvar') or (Tag = 'DSIG') then Continue;
      if Tag = 'glyf' then
        Add(Tag, StreamBytes(NewGlyf))
      else if Tag = 'loca' then
        Add(Tag, StreamBytes(NewLoca))
      else if Tag = 'hmtx' then
        Add(Tag, StreamBytes(NewHmtx))
      else
      begin
        GlyphData := Bytes(Offs[I], Lens[I]);
        if Tag = 'head' then
        begin
          Put16(GlyphData, 8, 0);   // checkSumAdjustment
          Put16(GlyphData, 10, 0);
          if HasAny then
          begin
            Put16(GlyphData, 36, BXMin);
            Put16(GlyphData, 38, BYMin);
            Put16(GlyphData, 40, BXMax);
            Put16(GlyphData, 42, BYMax);
          end;
          Put16(GlyphData, 50, 1);  // long loca
        end
        else if Tag = 'hhea' then
        begin
          Put16(GlyphData, 10, AdvMax);
          Put16(GlyphData, 34, NumGlyphs);
        end
        else if (Tag = 'OS/2') and (Weight > 0) then
          Put16(GlyphData, 4, Weight);
        Add(Tag, GlyphData);
      end;
    end;
    Result := True;
  finally
    NewHmtx.Free;
    NewGlyf.Free;
    NewLoca.Free;
  end;
end;


// ---------------------------------------------------------------------------
// Big-endian readers
// ---------------------------------------------------------------------------

function TPixieTrueTypeFont.ReadU16(Offset: UInt32): UInt16;
begin
  if Offset + 1 >= UInt32(Length(FData)) then
    Exit(0);
  Result := (UInt16(FData[Offset]) shl 8) or UInt16(FData[Offset + 1]);
end;

function TPixieTrueTypeFont.ReadI16(Offset: UInt32): Int16;
begin
  Result := Int16(ReadU16(Offset));
end;

function TPixieTrueTypeFont.ReadU32(Offset: UInt32): UInt32;
begin
  if Offset + 3 >= UInt32(Length(FData)) then
    Exit(0);
  Result := (UInt32(FData[Offset]) shl 24) or
            (UInt32(FData[Offset + 1]) shl 16) or
            (UInt32(FData[Offset + 2]) shl 8) or
            UInt32(FData[Offset + 3]);
end;

function TPixieTrueTypeFont.ReadFixed(Offset: UInt32): Single;
var
  IntPart: Int16;
  FracPart: UInt16;
begin
  IntPart := ReadI16(Offset);
  FracPart := ReadU16(Offset + 2);
  Result := IntPart + FracPart / 65536.0;
end;

// ---------------------------------------------------------------------------
// Table directory
// ---------------------------------------------------------------------------

function TPixieTrueTypeFont.FindTable(const Tag: AnsiString;
  out TblOffset, TblLength: UInt32): Boolean;
var
  NumTables, I: UInt16;
  Offset: UInt32;
  T: AnsiString;
begin
  Result := False;
  TblOffset := 0;
  TblLength := 0;
  if Length(FData) < Integer(FTableBase) + 12 then Exit;

  NumTables := ReadU16(FTableBase + 4);
  SetLength(T, 4);
  for I := 0 to NumTables - 1 do
  begin
    Offset := FTableBase + 12 + UInt32(I) * 16;
    if Offset + 15 >= UInt32(Length(FData)) then Exit;
    T[1] := AnsiChar(FData[Offset]);
    T[2] := AnsiChar(FData[Offset + 1]);
    T[3] := AnsiChar(FData[Offset + 2]);
    T[4] := AnsiChar(FData[Offset + 3]);
    if T = Tag then
    begin
      TblOffset := ReadU32(Offset + 8);
      TblLength := ReadU32(Offset + 12);
      Result := True;
      Exit;
    end;
  end;
end;

// ---------------------------------------------------------------------------
// Table parsers
// ---------------------------------------------------------------------------

function TPixieTrueTypeFont.ParseHead: Boolean;
var
  Offset, Len: UInt32;
begin
  Result := FindTable('head', Offset, Len);
  if not Result then Exit;
  if Len < 54 then Exit(False);

  FUnitsPerEm := ReadU16(Offset + 18);
  FBBoxXMin := ReadI16(Offset + 36);
  FBBoxYMin := ReadI16(Offset + 38);
  FBBoxXMax := ReadI16(Offset + 40);
  FBBoxYMax := ReadI16(Offset + 42);
  FIndexToLocFormat := ReadI16(Offset + 50);
end;

function TPixieTrueTypeFont.ParseHhea: Boolean;
var
  Offset, Len: UInt32;
begin
  Result := FindTable('hhea', Offset, Len);
  if not Result then Exit;
  if Len < 36 then Exit(False);

  FAscent := ReadI16(Offset + 4);
  FDescent := ReadI16(Offset + 6);
  FLineGap := ReadI16(Offset + 8);
  FNumberOfHMetrics := ReadU16(Offset + 34);
end;

function TPixieTrueTypeFont.ParseMaxp: Boolean;
var
  Offset, Len: UInt32;
begin
  Result := FindTable('maxp', Offset, Len);
  if not Result then Exit;
  if Len < 6 then Exit(False);

  FNumGlyphs := ReadU16(Offset + 4);
end;

function TPixieTrueTypeFont.ParseOS2: Boolean;
var
  Offset, Len: UInt32;
  Version: UInt16;
begin
  Result := FindTable('OS/2', Offset, Len);
  if not Result then
  begin
    // OS/2 is optional; fill defaults
    FWeightClass := 400;
    FCapHeight := 0;
    FXHeight := 0;
    FFsSelection := 0;
    Result := True;
    Exit;
  end;

  FWeightClass := ReadU16(Offset + 4);
  FFsSelection := ReadU16(Offset + 62);

  Version := ReadU16(Offset);
  if (Version >= 2) and (Len >= 96) then
  begin
    FXHeight := ReadI16(Offset + 86);
    FCapHeight := ReadI16(Offset + 88);
  end
  else
  begin
    FXHeight := 0;
    FCapHeight := 0;
  end;
end;

function TPixieTrueTypeFont.ParseName: Boolean;
var
  Offset, Len: UInt32;
  Count, StringOffset: UInt16;
  I: Integer;
  PlatformId, EncodingId, NameId, NameLen, NameOff: UInt16;
  RecOffset, StrStart: UInt32;
  S: string;
  J: Integer;
begin
  Result := FindTable('name', Offset, Len);
  if not Result then Exit;
  if Len < 6 then Exit(False);

  Count := ReadU16(Offset + 2);
  StringOffset := ReadU16(Offset + 4);
  StrStart := Offset + StringOffset;

  for I := 0 to Count - 1 do
  begin
    RecOffset := Offset + 6 + UInt32(I) * 12;
    if RecOffset + 11 >= UInt32(Length(FData)) then Break;

    PlatformId := ReadU16(RecOffset);
    EncodingId := ReadU16(RecOffset + 2);
    NameId := ReadU16(RecOffset + 6);
    NameLen := ReadU16(RecOffset + 8);
    NameOff := ReadU16(RecOffset + 10);

    // Platform 3 (Windows), Encoding 1 (UCS-2)
    if (PlatformId = 3) and (EncodingId = 1) then
    begin
      if (NameId = 1) or (NameId = 6) then
      begin
        S := '';
        J := 0;
        while J < NameLen do
        begin
          S := S + Char(
            (UInt16(FData[StrStart + NameOff + UInt32(J)]) shl 8) or
            UInt16(FData[StrStart + NameOff + UInt32(J) + 1]));
          Inc(J, 2);
        end;
        if (NameId = 1) and (FFamilyName = '') then
          FFamilyName := S
        else if (NameId = 6) and (FPostScriptName = '') then
          FPostScriptName := S;
      end;
    end
    // Platform 1 (Macintosh), Encoding 0 (Roman) — fallback
    else if (PlatformId = 1) and (EncodingId = 0) then
    begin
      if (NameId = 1) or (NameId = 6) then
      begin
        S := '';
        for J := 0 to NameLen - 1 do
          S := S + Char(FData[StrStart + NameOff + UInt32(J)]);
        if (NameId = 1) and (FFamilyName = '') then
          FFamilyName := S
        else if (NameId = 6) and (FPostScriptName = '') then
          FPostScriptName := S;
      end;
    end;
  end;
end;

function TPixieTrueTypeFont.ParsePost: Boolean;
var
  Offset, Len: UInt32;
begin
  Result := FindTable('post', Offset, Len);
  if not Result then
  begin
    FItalicAngle := 0;
    Result := True;
    Exit;
  end;
  if Len < 32 then Exit(False);

  FItalicAngle := ReadFixed(Offset + 4);
end;

function TPixieTrueTypeFont.ParseCmap: Boolean;
var
  Offset, Len: UInt32;
  NumSubtables, I: UInt16;
  PlatformId, EncodingId: UInt16;
  SubOffset: UInt32;
  Format: UInt16;
begin
  Result := FindTable('cmap', Offset, Len);
  if not Result then Exit;

  FCmapOffset := Offset;
  FCmapLength := Len;
  FCmapFmt4Offset := 0;
  FCmapFmt12Offset := 0;

  NumSubtables := ReadU16(Offset + 2);
  for I := 0 to NumSubtables - 1 do
  begin
    PlatformId := ReadU16(Offset + 4 + UInt32(I) * 8);
    EncodingId := ReadU16(Offset + 4 + UInt32(I) * 8 + 2);
    SubOffset := ReadU32(Offset + 4 + UInt32(I) * 8 + 4);

    Format := ReadU16(Offset + SubOffset);

    // Platform 3 (Windows): encoding 1 = BMP (format 4), encoding 10 = full Unicode (format 12)
    if PlatformId = 3 then
    begin
      if (EncodingId = 1) and (Format = 4) and (FCmapFmt4Offset = 0) then
        FCmapFmt4Offset := Offset + SubOffset
      else if (EncodingId = 10) and (Format = 12) and (FCmapFmt12Offset = 0) then
        FCmapFmt12Offset := Offset + SubOffset;
    end
    // Platform 0 (Unicode)
    else if PlatformId = 0 then
    begin
      if (Format = 4) and (FCmapFmt4Offset = 0) then
        FCmapFmt4Offset := Offset + SubOffset
      else if (Format = 12) and (FCmapFmt12Offset = 0) then
        FCmapFmt12Offset := Offset + SubOffset;
    end;
  end;

  Result := (FCmapFmt4Offset <> 0) or (FCmapFmt12Offset <> 0);
end;

// ---------------------------------------------------------------------------
// cmap lookup
// ---------------------------------------------------------------------------

function TPixieTrueTypeFont.CharToGlyphFmt4(Codepoint: UInt32): UInt16;
var
  Base: UInt32;
  SegCount, I: UInt16;
  EndCode, StartCode, IdDelta, IdRangeOffset: UInt16;
  EndCodesBase, StartCodesBase, IdDeltaBase, IdRangeBase: UInt32;
  GlyphIndex: UInt16;
  Offset: UInt32;
begin
  Result := 0;
  if (FCmapFmt4Offset = 0) or (Codepoint > $FFFF) then Exit;

  Base := FCmapFmt4Offset;
  SegCount := ReadU16(Base + 6) div 2;

  EndCodesBase := Base + 14;
  StartCodesBase := EndCodesBase + UInt32(SegCount) * 2 + 2; // +2 for reservedPad
  IdDeltaBase := StartCodesBase + UInt32(SegCount) * 2;
  IdRangeBase := IdDeltaBase + UInt32(SegCount) * 2;

  for I := 0 to SegCount - 1 do
  begin
    EndCode := ReadU16(EndCodesBase + UInt32(I) * 2);
    if EndCode < Codepoint then Continue;

    StartCode := ReadU16(StartCodesBase + UInt32(I) * 2);
    if StartCode > Codepoint then Exit;

    IdRangeOffset := ReadU16(IdRangeBase + UInt32(I) * 2);
    IdDelta := ReadU16(IdDeltaBase + UInt32(I) * 2);

    if IdRangeOffset = 0 then
      Result := UInt16((Codepoint + IdDelta) and $FFFF)
    else
    begin
      Offset := IdRangeBase + UInt32(I) * 2 +
        IdRangeOffset + (Codepoint - StartCode) * 2;
      GlyphIndex := ReadU16(Offset);
      if GlyphIndex <> 0 then
        Result := UInt16((GlyphIndex + IdDelta) and $FFFF);
    end;
    Exit;
  end;
end;

function TPixieTrueTypeFont.CharToGlyphFmt12(Codepoint: UInt32): UInt16;
var
  Base: UInt32;
  NumGroups, I: UInt32;
  GroupBase, StartChar, EndChar, StartGlyph: UInt32;
begin
  Result := 0;
  if FCmapFmt12Offset = 0 then Exit;

  Base := FCmapFmt12Offset;
  NumGroups := ReadU32(Base + 12);

  for I := 0 to NumGroups - 1 do
  begin
    GroupBase := Base + 16 + I * 12;
    StartChar := ReadU32(GroupBase);
    EndChar := ReadU32(GroupBase + 4);
    StartGlyph := ReadU32(GroupBase + 8);

    if Codepoint < StartChar then Exit;
    if Codepoint <= EndChar then
    begin
      Result := UInt16(StartGlyph + (Codepoint - StartChar));
      Exit;
    end;
  end;
end;

// ---------------------------------------------------------------------------
// Public methods
// ---------------------------------------------------------------------------

constructor TPixieTrueTypeFont.Create;
begin
  inherited Create;
end;

destructor TPixieTrueTypeFont.Destroy;
begin
  FKernCache.Free;
  FVarEval.Free;
  inherited;
end;

// ---------------------------------------------------------------------------
// Kerning
// ---------------------------------------------------------------------------

// The lookups of the 'kern' feature of the script of the text, as the
// text systems choose them: script 'latn', else 'DFLT', else the first
// one, its default language system. Without them the 'kern' table is used
// where the view does that: HarfBuzz (GTK, Qt) and Core Text do, the
// DirectWrite of the D2D canvas does not (measured: no kerning from the
// 'kern' table, also in a font without GPOS).
procedure TPixieTrueTypeFont.LoadKerning;
var
  Gpos, GposLen, KernLen, ScriptList, FeatList, LookList, Script, LangSys,
    Feat, Lookup, Sub: UInt32;
  I, J, ScriptCount, FeatCount, LookupCount, SubCount, LookupType, Fmt,
    Chosen: Integer;
  Index: UInt16;
  Used: array of Boolean;

  function TagAt(At: UInt32; const Tag: AnsiString): Boolean;
  begin
    Result := (At + 4 <= UInt32(Length(FData))) and
      (FData[At] = Ord(Tag[1])) and (FData[At + 1] = Ord(Tag[2])) and
      (FData[At + 2] = Ord(Tag[3])) and (FData[At + 3] = Ord(Tag[4]));
  end;

  procedure UseFeature(FeatIndex: Integer);
  var
    K: Integer;
  begin
    if (FeatIndex >= FeatCount) or
       not TagAt(FeatList + 2 + UInt32(FeatIndex) * 6, 'kern') then Exit;
    Feat := FeatList + ReadU16(FeatList + 2 + UInt32(FeatIndex) * 6 + 4);
    for K := 0 to ReadU16(Feat + 2) - 1 do
    begin
      Index := ReadU16(Feat + 4 + UInt32(K) * 2);
      if Index < LookupCount then
        Used[Index] := True;
    end;
  end;

begin
  FKernLoaded := True;
  FKernSubs := nil;
  SetLength(FKernStart, 1);
  FKernStart[0] := 0;
  FKernTable := 0;
  if FindTable('GPOS', Gpos, GposLen) and (GposLen >= 10) then
  begin
    ScriptList := Gpos + ReadU16(Gpos + 4);
    FeatList := Gpos + ReadU16(Gpos + 6);
    LookList := Gpos + ReadU16(Gpos + 8);
    LookupCount := ReadU16(LookList);
    FeatCount := ReadU16(FeatList);
    SetLength(Used, LookupCount);
    for I := 0 to LookupCount - 1 do
      Used[I] := False;
    ScriptCount := ReadU16(ScriptList);
    Chosen := -1;
    for I := 0 to ScriptCount - 1 do
      if TagAt(ScriptList + 2 + UInt32(I) * 6, 'latn') then
        Chosen := I;
    if Chosen < 0 then
      for I := 0 to ScriptCount - 1 do
        if TagAt(ScriptList + 2 + UInt32(I) * 6, 'DFLT') then
          Chosen := I;
    if (Chosen < 0) and (ScriptCount > 0) then
      Chosen := 0;
    if Chosen >= 0 then
    begin
      Script := ScriptList +
        ReadU16(ScriptList + 2 + UInt32(Chosen) * 6 + 4);
      if ReadU16(Script) <> 0 then
      begin
        LangSys := Script + ReadU16(Script);
        Index := ReadU16(LangSys + 2); // required feature
        if Index <> $FFFF then
          UseFeature(Index);
        for J := 0 to ReadU16(LangSys + 4) - 1 do
          UseFeature(ReadU16(LangSys + 6 + UInt32(J) * 2));
      end;
    end;
    // In lookup order, as they are applied
    for I := 0 to LookupCount - 1 do
    begin
      if not Used[I] then Continue;
      Lookup := LookList + ReadU16(LookList + 2 + UInt32(I) * 2);
      LookupType := ReadU16(Lookup);
      SubCount := ReadU16(Lookup + 4);
      for J := 0 to SubCount - 1 do
      begin
        Sub := Lookup + ReadU16(Lookup + 6 + UInt32(J) * 2);
        Fmt := LookupType;
        if Fmt = 9 then
        begin
          // Extension: the subtable is further away
          Fmt := ReadU16(Sub + 2);
          Sub := Sub + ReadU32(Sub + 4);
        end;
        if (Fmt = 2) and ((ReadU16(Sub) = 1) or (ReadU16(Sub) = 2)) then
        begin
          SetLength(FKernSubs, Length(FKernSubs) + 1);
          FKernSubs[High(FKernSubs)] := Sub;
        end;
      end;
      if Length(FKernSubs) > FKernStart[High(FKernStart)] then
      begin
        SetLength(FKernStart, Length(FKernStart) + 1);
        FKernStart[High(FKernStart)] := Length(FKernSubs);
      end;
    end;
  end;
  {$IF NOT DEFINED(MSWINDOWS) OR DEFINED(LCLqt) OR DEFINED(LCLqt5) OR DEFINED(LCLqt6)}
  // The 'kern' table (version 0) where GPOS has no kerning for the script
  if (Length(FKernSubs) = 0) and FindTable('kern', FKernTable, KernLen) and
     ((KernLen < 4) or (ReadU16(FKernTable) <> 0)) then
    FKernTable := 0;
  {$ENDIF}
end;

// Index of the glyph in an OpenType coverage table, -1 if not covered
function TPixieTrueTypeFont.CoverageIndex(Coverage: UInt32;
  Glyph: UInt16): Integer;
var
  Lo, Hi, Mid: Integer;
  G, First, Last: UInt16;
  Rec: UInt32;
begin
  Result := -1;
  Lo := 0;
  Hi := ReadU16(Coverage + 2) - 1;
  case ReadU16(Coverage) of
    1:
      while Lo <= Hi do
      begin
        Mid := (Lo + Hi) div 2;
        G := ReadU16(Coverage + 4 + UInt32(Mid) * 2);
        if G = Glyph then
          Exit(Mid);
        if G < Glyph then Lo := Mid + 1 else Hi := Mid - 1;
      end;
    2:
      while Lo <= Hi do
      begin
        Mid := (Lo + Hi) div 2;
        Rec := Coverage + 4 + UInt32(Mid) * 6;
        First := ReadU16(Rec);
        Last := ReadU16(Rec + 2);
        if Glyph < First then
          Hi := Mid - 1
        else if Glyph > Last then
          Lo := Mid + 1
        else
          Exit(ReadU16(Rec + 4) + Glyph - First);
      end;
  end;
end;

// Class of the glyph in an OpenType class definition table (0: none)
function TPixieTrueTypeFont.GlyphClass(ClassDef: UInt32;
  Glyph: UInt16): Integer;
var
  Lo, Hi, Mid: Integer;
  First, Last: UInt16;
  Rec: UInt32;
begin
  Result := 0;
  case ReadU16(ClassDef) of
    1:
      begin
        First := ReadU16(ClassDef + 2);
        if (Glyph >= First) and (Glyph - First < ReadU16(ClassDef + 4)) then
          Result := ReadU16(ClassDef + 6 + UInt32(Glyph - First) * 2);
      end;
    2:
      begin
        Lo := 0;
        Hi := ReadU16(ClassDef + 2) - 1;
        while Lo <= Hi do
        begin
          Mid := (Lo + Hi) div 2;
          Rec := ClassDef + 4 + UInt32(Mid) * 6;
          First := ReadU16(Rec);
          Last := ReadU16(Rec + 2);
          if Glyph < First then
            Hi := Mid - 1
          else if Glyph > Last then
            Lo := Mid + 1
          else
            Exit(ReadU16(Rec + 4));
        end;
      end;
  end;
end;

function ValueRecordSize(Format: UInt16): UInt32;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to 7 do
    if (Format and (1 shl I)) <> 0 then
      Inc(Result, 2);
end;

// The pair adjustment subtable applies to the pair: Value is the change
// of the advance of the first glyph (XAdvance of its value record). As in
// the text systems, a subtable applies when it has the pair (format 1) or
// covers the first glyph (format 2); the next subtables of the lookup are
// then not tried.
function TPixieTrueTypeFont.PairAdjustment(Sub: UInt32; Left, Right: UInt16;
  out Value: Integer): Boolean;
var
  Fmt, Format1, Format2, G: UInt16;
  Cov, Lo, Hi, Mid, Class1, Class2: Integer;
  Size1, Size2, PairSet, Rec: UInt32;

  // XAdvance of the value record, with the variation delta of its device
  // table in an instance of a variable font (offset from the subtable)
  function XAdvance(At: UInt32): Integer;
  var
    Dev: UInt16;
    V: Double;
  begin
    if (Format1 and 4) = 0 then
      V := 0
    else
      V := ReadI16(At + ValueRecordSize(Format1 and 3));
    if ((Format1 and $40) <> 0) and (Length(FVarCoords) > 0) then
    begin
      Dev := ReadU16(At + ValueRecordSize(Format1 and $3F));
      if Dev <> 0 then
        V := V + VarDelta(Sub + Dev);
    end;
    Result := VarRound(V);
  end;

begin
  Result := False;
  Value := 0;
  Fmt := ReadU16(Sub);
  Cov := CoverageIndex(Sub + ReadU16(Sub + 2), Left);
  if Cov < 0 then Exit;
  Format1 := ReadU16(Sub + 4);
  Format2 := ReadU16(Sub + 6);
  Size1 := ValueRecordSize(Format1);
  Size2 := ValueRecordSize(Format2);
  if Fmt = 1 then
  begin
    if Cov >= ReadU16(Sub + 8) then Exit;
    PairSet := Sub + ReadU16(Sub + 10 + UInt32(Cov) * 2);
    Lo := 0;
    Hi := ReadU16(PairSet) - 1;
    while Lo <= Hi do
    begin
      Mid := (Lo + Hi) div 2;
      Rec := PairSet + 2 + UInt32(Mid) * (2 + Size1 + Size2);
      G := ReadU16(Rec);
      if G = Right then
      begin
        Value := XAdvance(Rec + 2);
        Exit(True);
      end;
      if G < Right then Lo := Mid + 1 else Hi := Mid - 1;
    end;
  end
  else if Fmt = 2 then
  begin
    Class1 := GlyphClass(Sub + ReadU16(Sub + 8), Left);
    Class2 := GlyphClass(Sub + ReadU16(Sub + 10), Right);
    if (Class1 >= ReadU16(Sub + 12)) or (Class2 >= ReadU16(Sub + 14)) then
      Exit;
    Rec := Sub + 16 + UInt32(Class1 * ReadU16(Sub + 14) + Class2) *
      (Size1 + Size2);
    Value := XAdvance(Rec);
    Result := True;
  end;
end;

// The 'kern' table: horizontal format 0 subtables
function TPixieTrueTypeFont.LegacyKerning(Left, Right: UInt16): Integer;
var
  I, Lo, Hi, Mid, Count: Integer;
  Sub, Rec, Key, K: UInt32;
  Coverage: UInt16;
begin
  Result := 0;
  Key := (UInt32(Left) shl 16) or Right;
  Sub := FKernTable + 4;
  for I := 0 to ReadU16(FKernTable + 2) - 1 do
  begin
    Coverage := ReadU16(Sub + 4);
    Count := ReadU16(Sub + 6);
    // Format 0, horizontal, not minimum values, not cross-stream
    if ((Coverage shr 8) = 0) and ((Coverage and 7) = 1) then
    begin
      Lo := 0;
      Hi := Count - 1;
      while Lo <= Hi do
      begin
        Mid := (Lo + Hi) div 2;
        Rec := Sub + 14 + UInt32(Mid) * 6;
        K := ReadU32(Rec);
        if K = Key then
        begin
          if (Coverage and 8) <> 0 then
            Result := ReadI16(Rec + 4)
          else
            Inc(Result, ReadI16(Rec + 4));
          Break;
        end;
        if K < Key then Lo := Mid + 1 else Hi := Mid - 1;
      end;
      // The 16-bit length overflows in big tables: computed instead
      Sub := Sub + 14 + UInt32(Count) * 6;
    end
    else
      Sub := Sub + ReadU16(Sub + 2);
  end;
end;

function TPixieTrueTypeFont.GetKerning(Left, Right: UInt16): Integer;
var
  Key: UInt32;
  L, S, V: Integer;
begin
  Result := 0;
  if not FKernLoaded then
    LoadKerning;
  if ((Length(FKernSubs) = 0) and (FKernTable = 0)) or (Left = 0) or
     (Right = 0) then Exit;
  Key := (UInt32(Left) shl 16) or Right;
  if FKernCache = nil then
    FKernCache := TDictionary<UInt32, Integer>.Create
  else if FKernCache.TryGetValue(Key, Result) then
    Exit;
  if Length(FKernSubs) > 0 then
  begin
    // Each lookup adds its adjustment
    for L := 0 to High(FKernStart) - 1 do
      for S := FKernStart[L] to FKernStart[L + 1] - 1 do
        if PairAdjustment(FKernSubs[S], Left, Right, V) then
        begin
          Inc(Result, V);
          Break;
        end;
  end
  else
    Result := LegacyKerning(Left, Right);
  FKernCache.Add(Key, Result);
end;

function TPixieTrueTypeFont.LoadFromFile(const FileName: string;
  FaceIndex: Integer): Boolean;
var
  Stream: TFileStream;
  H: array[0..15] of Byte;
  Dir: TBytes;
  Base, Offset, Len: UInt32;
  NumTables, I: Integer;
  Tags: array of AnsiString;
  Datas: array of TBytes;

  function U32(const B: array of Byte; I: Integer): UInt32;
  begin
    Result := (UInt32(B[I]) shl 24) or (UInt32(B[I + 1]) shl 16) or
      (UInt32(B[I + 2]) shl 8) or B[I + 3];
  end;

begin
  Result := False;
  if not FileExists(FileName) then Exit;
  try
    Stream := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
    try
      if (Stream.Read(H, 16) = 16) and (H[0] = Ord('t')) and
         (H[1] = Ord('t')) and (H[2] = Ord('c')) and (H[3] = Ord('f')) then
      begin
        // A face of a font collection: only its tables are read (the
        // faces of CJK collections share tables of tens of megabytes), the
        // same font file as ExtractCollectionFace makes
        if (FaceIndex < 0) or (UInt32(FaceIndex) >= U32(H, 8)) then Exit;
        Stream.Position := 12 + Int64(FaceIndex) * 4;
        if Stream.Read(H, 4) <> 4 then Exit;
        Base := U32(H, 0);
        Stream.Position := Base;
        if Stream.Read(H, 12) <> 12 then Exit;
        NumTables := (H[4] shl 8) or H[5];
        SetLength(Dir, NumTables * 16);
        if (NumTables > 0) and
           (Stream.Read(Dir[0], Length(Dir)) <> Length(Dir)) then Exit;
        SetLength(Tags, NumTables);
        SetLength(Datas, NumTables);
        for I := 0 to NumTables - 1 do
        begin
          Offset := U32(Dir, I * 16 + 8);
          Len := U32(Dir, I * 16 + 12);
          if UInt64(Offset) + Len > UInt64(Stream.Size) then Exit;
          SetLength(Tags[I], 4);
          Move(Dir[I * 16], Tags[I][1], 4);
          SetLength(Datas[I], Len);
          Stream.Position := Offset;
          if (Len > 0) and
             (Stream.Read(Datas[I][0], Len) <> Integer(Len)) then Exit;
        end;
        FData := AssembleTtfFile(Tags, Datas);
        FTableBase := 0;
        Result := (Length(FData) > 12) and ParseTables;
      end
      else
        Result := LoadFromStream(Stream, FaceIndex);
    finally
      Stream.Free;
    end;
  except
    Result := False;
  end;
end;

// The face at FTableBase of a font collection made a font file of its own:
// the tables of the face are copied, so offsets, the full font data and
// subsets are those of a plain font file
function TPixieTrueTypeFont.ExtractCollectionFace: Boolean;
var
  NumTables, I: Integer;
  Rec, Offset, Len: UInt32;
  Tags: array of AnsiString;
  Datas: array of TBytes;
begin
  Result := False;
  if Length(FData) < Integer(FTableBase) + 12 then Exit;
  NumTables := ReadU16(FTableBase + 4);
  if Length(FData) < Integer(FTableBase) + 12 + NumTables * 16 then Exit;
  SetLength(Tags, NumTables);
  SetLength(Datas, NumTables);
  for I := 0 to NumTables - 1 do
  begin
    Rec := FTableBase + 12 + UInt32(I) * 16;
    Offset := ReadU32(Rec + 8);
    Len := ReadU32(Rec + 12);
    if UInt64(Offset) + Len > UInt64(Length(FData)) then Exit;
    SetLength(Tags[I], 4);
    Move(FData[Rec], Tags[I][1], 4);
    SetLength(Datas[I], Len);
    if Len > 0 then
      Move(FData[Offset], Datas[I][0], Len);
  end;
  FData := AssembleTtfFile(Tags, Datas);
  FTableBase := 0;
  Result := Length(FData) > 12;
end;

function TPixieTrueTypeFont.LoadFromStream(Stream: TStream;
  FaceIndex: Integer): Boolean;
begin
  Result := False;
  try
    SetLength(FData, Stream.Size);
    Stream.Position := 0;
    if Stream.Read(FData[0], Length(FData)) <> Length(FData) then Exit;

    // TTC (TrueType Collection): the face FaceIndex
    FTableBase := 0;
    if (Length(FData) >= 16) and
       (FData[0] = Ord('t')) and (FData[1] = Ord('t')) and
       (FData[2] = Ord('c')) and (FData[3] = Ord('f')) then
    begin
      if (FaceIndex < 0) or (UInt32(FaceIndex) >= ReadU32(8)) or
         (Length(FData) < 16 + (FaceIndex + 1) * 4) then Exit;
      FTableBase := ReadU32(12 + UInt32(FaceIndex) * 4);
      if not ExtractCollectionFace then Exit;
    end
    else if FaceIndex <> 0 then
      Exit;

    Result := ParseTables;
  except
    Result := False;
  end;
end;

function TPixieTrueTypeFont.ParseTables: Boolean;
begin
  Result := False;
  if not ParseHead then Exit;
  if not ParseHhea then Exit;
  if not ParseMaxp then Exit;
  if not ParseOS2 then Exit;
  ParseName;
  ParsePost;
  if not ParseCmap then Exit;

  // Cache table offsets
  FindTable('hmtx', FHmtxOffset, FHmtxLength);
  FindTable('loca', FLocaOffset, FLocaLength);
  FindTable('glyf', FGlyfOffset, FGlyfLength);
  if not FindTable('CBLC', FCblcOffset, FCblcLength) or
     not FindTable('CBDT', FCbdtOffset, FCbdtLength) then
  begin
    FCblcOffset := 0;
    FCbdtOffset := 0;
  end;
  if not FindTable('sbix', FSbixOffset, FSbixLength) or
     (FSbixLength < 8) then
    FSbixOffset := 0;
  if not FindTable('COLR', FColrOffset, FColrLength) or
     (FColrLength < 14) or not FindTable('CPAL', FCpalOffset, FCpalLength) or
     (FCpalLength < 12) then
  begin
    FColrOffset := 0;
    FCpalOffset := 0;
  end;

  Result := (FUnitsPerEm > 0) and (FNumGlyphs > 0);
end;

function TPixieTrueTypeFont.IsBitmapOnly: Boolean;
var
  Off, Len: UInt32;
begin
  Result := (FCblcOffset <> 0) and (FCbdtOffset <> 0) and
    (FGlyfOffset = 0) and not FindTable('CFF ', Off, Len) and
    not FindTable('CFF2', Off, Len);
end;

function TPixieTrueTypeFont.HasColr: Boolean;
begin
  Result := FColrOffset <> 0;
end;

function TPixieTrueTypeFont.ColrVersion: Integer;
begin
  Result := -1;
  if FColrOffset <> 0 then
    Result := ReadU16(FColrOffset);
end;

// COLR version 0: base glyph records (glyph, first layer, number of
// layers), sorted by glyph, and layer records (glyph, palette index)
function TPixieTrueTypeFont.GetColrLayers(GlyphId: UInt16;
  out Layers: TPixieColrLayers): Boolean;
var
  NumBase, NumLayers, Lo, Hi, Mid, First, Count, I: Integer;
  BaseAt, LayerAt, Rec: UInt32;
  G: UInt16;
begin
  Result := False;
  Layers := nil;
  if FColrOffset = 0 then Exit;
  NumBase := ReadU16(FColrOffset + 2);
  BaseAt := FColrOffset + ReadU32(FColrOffset + 4);
  LayerAt := FColrOffset + ReadU32(FColrOffset + 8);
  NumLayers := ReadU16(FColrOffset + 12);
  Lo := 0;
  Hi := NumBase - 1;
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) div 2;
    Rec := BaseAt + UInt32(Mid) * 6;
    G := ReadU16(Rec);
    if G < GlyphId then
      Lo := Mid + 1
    else if G > GlyphId then
      Hi := Mid - 1
    else
    begin
      First := ReadU16(Rec + 2);
      Count := ReadU16(Rec + 4);
      if (Count = 0) or (First + Count > NumLayers) then Exit;
      SetLength(Layers, Count);
      for I := 0 to Count - 1 do
      begin
        Layers[I].Glyph := ReadU16(LayerAt + UInt32(First + I) * 4);
        Layers[I].Palette := ReadU16(LayerAt + UInt32(First + I) * 4 + 2);
      end;
      Exit(True);
    end;
  end;
end;

// CPAL: the colour records (blue, green, red, alpha) of the first palette
function TPixieTrueTypeFont.GetPaletteColor(Index: Integer;
  out R, G, B, A: Byte): Boolean;
var
  NumEntries, First: Integer;
  Rec: UInt32;
begin
  Result := False;
  R := 0; G := 0; B := 0; A := 255;
  if FCpalOffset = 0 then Exit;
  NumEntries := ReadU16(FCpalOffset + 2);
  if (Index < 0) or (Index >= NumEntries) then Exit;
  First := ReadU16(FCpalOffset + 12);
  Rec := FCpalOffset + ReadU32(FCpalOffset + 8) + UInt32(First + Index) * 4;
  if UInt64(Rec) + 4 > UInt64(Length(FData)) then Exit;
  B := FData[Rec];
  G := FData[Rec + 1];
  R := FData[Rec + 2];
  A := FData[Rec + 3];
  Result := True;
end;

destructor TPixieColrPaint.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(Children) do
    Children[I].Free;
  inherited;
end;

function TPixieTrueTypeFont.ReadU8(Offset: UInt32): Byte;
begin
  if Offset >= UInt32(Length(FData)) then
    Exit(0);
  Result := FData[Offset];
end;

function TPixieTrueTypeFont.ReadU24(Offset: UInt32): UInt32;
begin
  Result := (UInt32(ReadU8(Offset)) shl 16) or
    (UInt32(ReadU8(Offset + 1)) shl 8) or ReadU8(Offset + 2);
end;

function TPixieTrueTypeFont.ReadF2Dot14(Offset: UInt32): Single;
begin
  Result := ReadI16(Offset) / 16384;
end;

// COLR version 1: the base glyph list (glyph, offset of its paint from the
// list), sorted by glyph
function TPixieTrueTypeFont.ColrBasePaint(GlyphId: UInt16;
  out Offset: UInt32): Boolean;
var
  List: UInt32;
  Lo, Hi, Mid: Int64;
  G: UInt16;
begin
  Result := False;
  Offset := 0;
  if (FColrOffset = 0) or (ReadU16(FColrOffset) < 1) or
     (FColrLength < 34) then Exit;
  if ReadU32(FColrOffset + 14) = 0 then Exit;
  List := FColrOffset + ReadU32(FColrOffset + 14);
  Lo := 0;
  Hi := Int64(ReadU32(List)) - 1;
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) div 2;
    G := ReadU16(List + 4 + UInt32(Mid) * 6);
    if G < GlyphId then
      Lo := Mid + 1
    else if G > GlyphId then
      Hi := Mid - 1
    else
    begin
      Offset := List + ReadU32(List + 4 + UInt32(Mid) * 6 + 2);
      Exit(True);
    end;
  end;
end;

// The clip box of a glyph (clip list: ranges of glyphs sorted, each with
// the offset of its box), around the paint of the glyph
function TPixieTrueTypeFont.ColrClipPaint(GlyphId: UInt16;
  Child: TPixieColrPaint): TPixieColrPaint;
var
  List, Rec, Box: UInt32;
  Lo, Hi, Mid: Int64;
begin
  Result := Child;
  if (Child = nil) or (ReadU32(FColrOffset + 22) = 0) then Exit;
  List := FColrOffset + ReadU32(FColrOffset + 22);
  if ReadU8(List) <> 1 then Exit;
  Lo := 0;
  Hi := Int64(ReadU32(List + 1)) - 1;
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) div 2;
    Rec := List + 5 + UInt32(Mid) * 7;
    if ReadU16(Rec + 2) < GlyphId then
      Lo := Mid + 1
    else if ReadU16(Rec) > GlyphId then
      Hi := Mid - 1
    else
    begin
      Box := List + ReadU24(Rec + 4);
      if not (ReadU8(Box) in [1, 2]) then Exit;
      Result := TPixieColrPaint.Create;
      Result.Kind := cpkClip;
      Result.P[0] := ReadI16(Box + 1);
      Result.P[1] := ReadI16(Box + 3);
      Result.P[2] := ReadI16(Box + 5);
      Result.P[3] := ReadI16(Box + 7);
      SetLength(Result.Children, 1);
      Result.Children[0] := Child;
      Exit;
    end;
  end;
end;

function TPixieTrueTypeFont.GetColrPaint(GlyphId: UInt16): TPixieColrPaint;
var
  Offset: UInt32;
  Budget: Integer;
  Stack: TPixieColrLayers;
begin
  Result := nil;
  if not ColrBasePaint(GlyphId, Offset) then Exit;
  Budget := 100000;
  SetLength(Stack, 1);
  Stack[0].Glyph := GlyphId;
  Result := ColrClipPaint(GlyphId, ParseColrPaint(Offset, 0, Budget, Stack));
end;

// A paint table (formats 1 to 32 of COLR version 1); the variable formats
// are read as the others (the default instance). Nil for an unknown or
// broken paint, a cycle of colour glyphs or a graph too large.
function TPixieTrueTypeFont.ParseColrPaint(Offset: UInt32; Depth: Integer;
  var Budget: Integer; var Stack: TPixieColrLayers): TPixieColrPaint;
var
  Fmt: Byte;
  I, N: Integer;
  List, Line, Tr: UInt32;
  StopSize: UInt32;
  A, B, C, D, E, F, Cx, Cy, S, Co, Si: Double;
  Child: TPixieColrPaint;
  G: UInt16;
  R: TPixieColrPaint;

  function Sub(At: UInt32): TPixieColrPaint;
  begin
    Result := ParseColrPaint(At, Depth + 1, Budget, Stack);
  end;

  procedure ReadLine(At: UInt32; Variable: Boolean);
  var
    K: Integer;
  begin
    if Variable then StopSize := 10 else StopSize := 6;
    R.Extend := ReadU8(At);
    SetLength(R.Stops, ReadU16(At + 1));
    for K := 0 to High(R.Stops) do
    begin
      R.Stops[K].Offset := ReadF2Dot14(At + 3 + UInt32(K) * StopSize);
      R.Stops[K].Palette := ReadU16(At + 5 + UInt32(K) * StopSize);
      R.Stops[K].Alpha := ReadF2Dot14(At + 7 + UInt32(K) * StopSize);
    end;
  end;

  // A transform of the child at Offset + 1 (matrix a b c d e f), around
  // the centre (Cx, Cy) when given
  procedure Transform(AroundCentre: Boolean);
  begin
    R.Kind := cpkTransform;
    if AroundCentre then
    begin
      E := E + Cx - (A * Cx + C * Cy);
      F := F + Cy - (B * Cx + D * Cy);
    end;
    R.P[0] := A; R.P[1] := B; R.P[2] := C;
    R.P[3] := D; R.P[4] := E; R.P[5] := F;
    Child := Sub(Offset + ReadU24(Offset + 1));
    if Child = nil then
      FreeAndNil(R)
    else
    begin
      SetLength(R.Children, 1);
      R.Children[0] := Child;
    end;
  end;

begin
  Result := nil;
  R := nil;
  Dec(Budget);
  if (Depth > 64) or (Budget < 0) or
     (Offset >= UInt32(Length(FData))) then Exit;
  Fmt := FData[Offset];
  if not (Fmt in [1..32]) then Exit;
  R := TPixieColrPaint.Create;
  A := 1; B := 0; C := 0; D := 1; E := 0; F := 0; Cx := 0; Cy := 0;
  case Fmt of
    1:
      begin
        R.Kind := cpkLayers;
        List := FColrOffset + ReadU32(FColrOffset + 18);
        N := ReadU8(Offset + 1);
        for I := 0 to N - 1 do
        begin
          Child := Sub(List + ReadU32(List + 4 +
            (ReadU32(Offset + 2) + UInt32(I)) * 4));
          if Child <> nil then
          begin
            SetLength(R.Children, Length(R.Children) + 1);
            R.Children[High(R.Children)] := Child;
          end;
        end;
      end;
    2, 3:
      begin
        R.Kind := cpkSolid;
        R.Palette := ReadU16(Offset + 1);
        R.Alpha := ReadF2Dot14(Offset + 3);
      end;
    4, 5:
      begin
        R.Kind := cpkLinear;
        ReadLine(Offset + ReadU24(Offset + 1), Fmt = 5);
        for I := 0 to 5 do
          R.P[I] := ReadI16(Offset + 4 + UInt32(I) * 2);
      end;
    6, 7:
      begin
        R.Kind := cpkRadial;
        ReadLine(Offset + ReadU24(Offset + 1), Fmt = 7);
        R.P[0] := ReadI16(Offset + 4);
        R.P[1] := ReadI16(Offset + 6);
        R.P[2] := ReadU16(Offset + 8);
        R.P[3] := ReadI16(Offset + 10);
        R.P[4] := ReadI16(Offset + 12);
        R.P[5] := ReadU16(Offset + 14);
      end;
    8, 9:
      begin
        R.Kind := cpkSweep;
        ReadLine(Offset + ReadU24(Offset + 1), Fmt = 9);
        R.P[0] := ReadI16(Offset + 4);
        R.P[1] := ReadI16(Offset + 6);
        // The angles of a sweep are stored biased by a half turn (as
        // fontTools writes them and FreeType reads them)
        R.P[2] := ReadF2Dot14(Offset + 8) + 1;
        R.P[3] := ReadF2Dot14(Offset + 10) + 1;
      end;
    10:
      begin
        R.Kind := cpkGlyph;
        R.Glyph := ReadU16(Offset + 4);
        Child := Sub(Offset + ReadU24(Offset + 1));
        if Child = nil then
          FreeAndNil(R)
        else
        begin
          SetLength(R.Children, 1);
          R.Children[0] := Child;
        end;
      end;
    11:
      begin
        // The paint of another colour glyph, with its clip box
        FreeAndNil(R);
        G := ReadU16(Offset + 1);
        for I := 0 to High(Stack) do
          if Stack[I].Glyph = G then Exit;
        if not ColrBasePaint(G, Line) then Exit;
        SetLength(Stack, Length(Stack) + 1);
        Stack[High(Stack)].Glyph := G;
        R := ColrClipPaint(G, Sub(Line));
        SetLength(Stack, Length(Stack) - 1);
      end;
    12, 13:
      begin
        Tr := Offset + ReadU24(Offset + 4);
        A := Int32(ReadU32(Tr)) / 65536;
        B := Int32(ReadU32(Tr + 4)) / 65536;
        C := Int32(ReadU32(Tr + 8)) / 65536;
        D := Int32(ReadU32(Tr + 12)) / 65536;
        E := Int32(ReadU32(Tr + 16)) / 65536;
        F := Int32(ReadU32(Tr + 20)) / 65536;
        Transform(False);
      end;
    14, 15:
      begin
        E := ReadI16(Offset + 4);
        F := ReadI16(Offset + 6);
        Transform(False);
      end;
    16..19:
      begin
        A := ReadF2Dot14(Offset + 4);
        D := ReadF2Dot14(Offset + 6);
        Cx := ReadI16(Offset + 8);
        Cy := ReadI16(Offset + 10);
        Transform(Fmt >= 18);
      end;
    20..23:
      begin
        A := ReadF2Dot14(Offset + 4);
        D := A;
        Cx := ReadI16(Offset + 6);
        Cy := ReadI16(Offset + 8);
        Transform(Fmt >= 22);
      end;
    24..27:
      begin
        // Counter-clockwise, in half turns
        S := ReadF2Dot14(Offset + 4) * Pi;
        Co := Cos(S);
        Si := Sin(S);
        A := Co; B := Si; C := -Si; D := Co;
        Cx := ReadI16(Offset + 6);
        Cy := ReadI16(Offset + 8);
        Transform(Fmt >= 26);
      end;
    28..31:
      begin
        // As cairo and FreeType: x skew -tan, y skew tan, in half turns
        C := -Tan(ReadF2Dot14(Offset + 4) * Pi);
        B := Tan(ReadF2Dot14(Offset + 6) * Pi);
        Cx := ReadI16(Offset + 8);
        Cy := ReadI16(Offset + 10);
        Transform(Fmt >= 30);
      end;
    32:
      begin
        R.Kind := cpkComposite;
        R.Mode := ReadU8(Offset + 4);
        SetLength(R.Children, 2);
        R.Children[0] := Sub(Offset + ReadU24(Offset + 1));
        R.Children[1] := Sub(Offset + ReadU24(Offset + 5));
      end;
  end;
  Result := R;
end;

function TPixieTrueTypeFont.HasColorBitmaps: Boolean;
begin
  Result := ((FCblcOffset <> 0) and (FCbdtOffset <> 0)) or
    (FSbixOffset <> 0);
end;

// sbix: strikes of the ppem and offsets of the glyph data; a glyph is an
// origin offset (left and bottom edge of the image, in pixels of the
// strike, from the glyph origin), a graphic type and the image. The size
// of a PNG is read from its IHDR chunk.
function TPixieTrueTypeFont.GetSbixBitmap(GlyphId: UInt16; out Png: TBytes;
  out Ppem, Left, Top, Width, Height: Integer): Boolean;
var
  NumStrikes, S, Best, Hops: Integer;
  Strike, Start, Stop, P: UInt32;
  Tag: AnsiString;
  OffX, OffY: SmallInt;
begin
  Result := False;
  Png := nil;
  Ppem := 0;
  Left := 0;
  Top := 0;
  Width := 0;
  Height := 0;
  if (FSbixOffset = 0) or (GlyphId >= FNumGlyphs) then Exit;
  NumStrikes := Integer(ReadU32(FSbixOffset + 4));
  if (NumStrikes <= 0) or (UInt64(NumStrikes) * 4 + 8 > FSbixLength) then
    Exit;
  // The largest strike that has an image of the glyph
  Best := -1;
  for S := 0 to NumStrikes - 1 do
  begin
    Strike := FSbixOffset + ReadU32(FSbixOffset + 8 + UInt32(S) * 4);
    Start := ReadU32(Strike + 4 + UInt32(GlyphId) * 4);
    Stop := ReadU32(Strike + 8 + UInt32(GlyphId) * 4);
    if (Stop > Start) and (ReadU16(Strike) > Ppem) then
    begin
      Best := S;
      Ppem := ReadU16(Strike);
    end;
  end;
  if Best < 0 then Exit;
  Strike := FSbixOffset + ReadU32(FSbixOffset + 8 + UInt32(Best) * 4);
  // A 'dupe' is the image of another glyph
  for Hops := 0 to 3 do
  begin
    Start := ReadU32(Strike + 4 + UInt32(GlyphId) * 4);
    Stop := ReadU32(Strike + 8 + UInt32(GlyphId) * 4);
    if (Stop <= Start + 8) or
       (UInt64(Strike) + Stop > UInt64(Length(FData))) then Exit;
    P := Strike + Start;
    SetString(Tag, PAnsiChar(@FData[P + 4]), 4);
    if Tag <> 'dupe' then Break;
    GlyphId := ReadU16(P + 8);
    if GlyphId >= FNumGlyphs then Exit;
  end;
  if Tag <> 'png ' then Exit;
  OffX := SmallInt(ReadU16(P));
  OffY := SmallInt(ReadU16(P + 2));
  SetLength(Png, Stop - Start - 8);
  Move(FData[P + 8], Png[0], Length(Png));
  if (Length(Png) < 24) or (Png[12] <> Ord('I')) or (Png[13] <> Ord('H')) or
     (Png[14] <> Ord('D')) or (Png[15] <> Ord('R')) then
  begin
    Png := nil;
    Exit;
  end;
  Width := (Png[16] shl 24) or (Png[17] shl 16) or (Png[18] shl 8) or
    Png[19];
  Height := (Png[20] shl 24) or (Png[21] shl 16) or (Png[22] shl 8) or
    Png[23];
  Left := OffX;
  Top := OffY + Height;
  Result := (Width > 0) and (Height > 0);
end;

function TPixieTrueTypeFont.GetColorBitmap(GlyphId: UInt16; out Png: TBytes;
  out Ppem, Left, Top, Width, Height: Integer): Boolean;
var
  NumSizes, S, Best, BestPpem, NSub, J, K, N, IndexFmt, ImageFmt: Integer;
  Rec, Arr, Sub, ImgData, Off, Len, Glyph, Metrics, PngAt, DataLen: UInt32;
  First, Last: UInt16;
  Found: Boolean;

  function B(At: UInt32): Byte;
  begin
    if At < UInt32(Length(FData)) then Result := FData[At] else Result := 0;
  end;

begin
  Result := False;
  Png := nil;
  Ppem := 0;
  Left := 0;
  Top := 0;
  Width := 0;
  Height := 0;
  if (FCblcOffset = 0) or (FCbdtOffset = 0) then
    Exit(GetSbixBitmap(GlyphId, Png, Ppem, Left, Top, Width, Height));
  // The largest strike that has the glyph
  NumSizes := Integer(ReadU32(FCblcOffset + 4));
  Best := -1;
  BestPpem := 0;
  for S := 0 to NumSizes - 1 do
  begin
    Rec := FCblcOffset + 8 + UInt32(S) * 48;
    if (GlyphId >= ReadU16(Rec + 40)) and (GlyphId <= ReadU16(Rec + 42)) and
       (B(Rec + 45) > BestPpem) then
    begin
      Best := S;
      BestPpem := B(Rec + 45);
    end;
  end;
  if Best < 0 then Exit;
  Rec := FCblcOffset + 8 + UInt32(Best) * 48;
  Ppem := BestPpem;
  Arr := FCblcOffset + ReadU32(Rec);
  NSub := Integer(ReadU32(Rec + 8));
  for J := 0 to NSub - 1 do
  begin
    First := ReadU16(Arr + UInt32(J) * 8);
    Last := ReadU16(Arr + UInt32(J) * 8 + 2);
    if (GlyphId < First) or (GlyphId > Last) then Continue;
    Sub := Arr + ReadU32(Arr + UInt32(J) * 8 + 4);
    IndexFmt := ReadU16(Sub);
    ImageFmt := ReadU16(Sub + 2);
    ImgData := FCbdtOffset + ReadU32(Sub + 4);
    Metrics := 0;
    K := GlyphId - First;
    case IndexFmt of
      1:
        begin
          Off := ReadU32(Sub + 8 + UInt32(K) * 4);
          Len := ReadU32(Sub + 12 + UInt32(K) * 4) - Off;
        end;
      2:
        begin
          Len := ReadU32(Sub + 8);
          Metrics := Sub + 12;
          Off := UInt32(K) * Len;
        end;
      3:
        begin
          Off := ReadU16(Sub + 8 + UInt32(K) * 2);
          Len := ReadU16(Sub + 10 + UInt32(K) * 2) - Off;
        end;
      4:
        begin
          N := Integer(ReadU32(Sub + 8));
          Found := False;
          Off := 0;
          Len := 0;
          for K := 0 to N - 1 do
            if ReadU16(Sub + 12 + UInt32(K) * 4) = GlyphId then
            begin
              Off := ReadU16(Sub + 14 + UInt32(K) * 4);
              Len := ReadU16(Sub + 18 + UInt32(K) * 4) - Off;
              Found := True;
              Break;
            end;
          if not Found then Exit;
        end;
      5:
        begin
          Len := ReadU32(Sub + 8);
          Metrics := Sub + 12;
          N := Integer(ReadU32(Sub + 20));
          Found := False;
          Off := 0;
          for K := 0 to N - 1 do
            if ReadU16(Sub + 24 + UInt32(K) * 2) = GlyphId then
            begin
              Off := UInt32(K) * Len;
              Found := True;
              Break;
            end;
          if not Found then Exit;
        end;
    else
      Exit;
    end;
    if (Len = 0) or (Len > $7FFFFFFF) then Exit; // no image for the glyph
    Glyph := ImgData + Off;
    case ImageFmt of
      17, 18: // small / big glyph metrics, then the PNG
        begin
          Height := B(Glyph);
          Width := B(Glyph + 1);
          Left := ShortInt(B(Glyph + 2));
          Top := ShortInt(B(Glyph + 3));
          if ImageFmt = 17 then
          begin
            DataLen := ReadU32(Glyph + 5);
            PngAt := Glyph + 9;
          end
          else
          begin
            DataLen := ReadU32(Glyph + 8);
            PngAt := Glyph + 12;
          end;
        end;
      19: // metrics of the index subtable
        begin
          if Metrics = 0 then Exit;
          Height := B(Metrics);
          Width := B(Metrics + 1);
          Left := ShortInt(B(Metrics + 2));
          Top := ShortInt(B(Metrics + 3));
          DataLen := ReadU32(Glyph);
          PngAt := Glyph + 4;
        end;
    else
      Exit;
    end;
    if (DataLen = 0) or (UInt64(PngAt) + DataLen > UInt64(Length(FData))) then
      Exit;
    SetLength(Png, DataLen);
    Move(FData[PngAt], Png[0], DataLen);
    Result := (Width > 0) and (Height > 0);
    Exit;
  end;
end;

// The delta of a VariationIndex table (Device: its offset) of GPOS at the
// coordinates of the instance, from the item variation store of GDEF
// (HarfBuzz applies it to the kerning of the views); 0 for a device table
// or a font that is not an instance
function TPixieTrueTypeFont.VarDelta(Device: UInt32): Double;
var
  Gdef, GdefLen, Store: UInt32;
  Ev: TPixieVarInstancer;
begin
  Result := 0;
  if (Length(FVarCoords) = 0) or (ReadU16(Device + 4) <> $8000) then Exit;
  if not FindTable('GDEF', Gdef, GdefLen) or (GdefLen < 18) or
     (ReadU16(Gdef) <> 1) or (ReadU16(Gdef + 2) < 3) then Exit;
  Store := ReadU32(Gdef + 14);
  if Store = 0 then Exit;
  if FVarEval = nil then
  begin
    Ev := TPixieVarInstancer.Create;
    Ev.D := FData;
    Ev.Coords := Copy(FVarCoords);
    FVarEval := Ev;
  end;
  Ev := TPixieVarInstancer(FVarEval);
  Result := Ev.IvsDelta(Gdef + Store, ReadU16(Device), ReadU16(Device + 2));
end;

function TPixieTrueTypeFont.SetVariation(const Spec: string): Boolean;
var
  Inst: TPixieVarInstancer;
  Tags: TArray<AnsiString>;
  Data: TArray<TBytes>;
  Suffix, PsName: string;
  Weight: Integer;
begin
  Result := False;
  if (Spec = '') or (Length(FData) = 0) then Exit;
  Inst := TPixieVarInstancer.Create;
  try
    if not Inst.Run(FData, FTableBase, Spec, Tags, Data, Suffix,
      Weight) then Exit;
    FVarCoords := Copy(Inst.Coords);
  finally
    Inst.Free;
  end;
  PsName := FPostScriptName;
  FData := AssembleTtfFile(Tags, Data);
  FTableBase := 0;
  FKernLoaded := False;
  FKernSubs := nil;
  FKernStart := nil;
  FKernTable := 0;
  if FKernCache <> nil then
    FKernCache.Clear;
  FreeAndNil(FVarEval);
  Result := ParseTables;
  if PsName <> '' then
    FPostScriptName := PsName + Suffix;
end;

// Reads the table directory and the small tables LoadFromStream parses, so
// that a list of all font files does not read their glyphs (a collection
// such as Noto CJK has 20 MB and more)
function TPixieTrueTypeFont.LoadInfoFromFile(const FileName: string): Boolean;
const
  Needed: array[0..6] of AnsiString =
    ('head', 'hhea', 'maxp', 'OS/2', 'name', 'post', 'cmap');
var
  Stream: TFileStream;
  Hdr: array[0..15] of Byte;
  Dir: TBytes;
  Base, Offset, Len: UInt32;
  NumTables, I, J, Count: Integer;
  Tag: AnsiString;
  Tags: array of AnsiString;
  Datas: array of TBytes;

  function U32(const B: array of Byte; At: Integer): UInt32;
  begin
    Result := (UInt32(B[At]) shl 24) or (UInt32(B[At + 1]) shl 16) or
      (UInt32(B[At + 2]) shl 8) or B[At + 3];
  end;

begin
  Result := False;
  if not FileExists(FileName) then Exit;
  try
    Stream := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
    try
      if Stream.Read(Hdr, 16) <> 16 then Exit;
      Base := 0;
      if (Hdr[0] = Ord('t')) and (Hdr[1] = Ord('t')) and
         (Hdr[2] = Ord('c')) and (Hdr[3] = Ord('f')) then
      begin
        if U32(Hdr, 8) = 0 then Exit;
        Stream.Position := 12;
        if Stream.Read(Hdr, 4) <> 4 then Exit;
        Base := U32(Hdr, 0);
        Stream.Position := Base;
        if Stream.Read(Hdr, 12) <> 12 then Exit;
      end;
      NumTables := (Hdr[4] shl 8) or Hdr[5];
      if (NumTables = 0) or (NumTables > 200) then Exit;
      SetLength(Dir, NumTables * 16);
      Stream.Position := Base + 12;
      if Stream.Read(Dir[0], Length(Dir)) <> Length(Dir) then Exit;
      SetLength(Tags, Length(Needed));
      SetLength(Datas, Length(Needed));
      Count := 0;
      for I := 0 to NumTables - 1 do
      begin
        SetLength(Tag, 4);
        Move(Dir[I * 16], Tag[1], 4);
        for J := 0 to High(Needed) do
          if Tag = Needed[J] then
          begin
            Offset := U32(Dir, I * 16 + 8);
            Len := U32(Dir, I * 16 + 12);
            if UInt64(Offset) + Len > UInt64(Stream.Size) then Exit;
            Tags[Count] := Tag;
            SetLength(Datas[Count], Len);
            if Len > 0 then
            begin
              Stream.Position := Offset;
              if Stream.Read(Datas[Count][0], Len) <> Integer(Len) then Exit;
            end;
            Inc(Count);
            Break;
          end;
      end;
    finally
      Stream.Free;
    end;
    SetLength(Tags, Count);
    SetLength(Datas, Count);
    FData := AssembleTtfFile(Tags, Datas);
    FTableBase := 0;
    Result := ParseTables;
  except
    Result := False;
  end;
end;

function TPixieTrueTypeFont.CharToGlyph(Codepoint: UInt32): UInt16;
begin
  // Try format 12 first (full Unicode), fall back to format 4 (BMP)
  if FCmapFmt12Offset <> 0 then
  begin
    Result := CharToGlyphFmt12(Codepoint);
    if Result <> 0 then Exit;
  end;
  Result := CharToGlyphFmt4(Codepoint);
end;

// Returns true if the glyph has outline data in the 'glyf' table.
// Rejects bitmap-only emoji fonts (CBDT/SBIX with empty glyf entries).
// COLR/CPAL colour fonts that also have base outlines will pass — PDF
// renders the monochrome outline, which is acceptable fallback behaviour.
function TPixieTrueTypeFont.HasGlyphOutline(GlyphId: UInt16): Boolean;
var
  GlyfOff, GlyfLen: UInt32;
begin
  Result := GetGlyphDataRange(GlyphId, GlyfOff, GlyfLen);
end;

// A number of a PDF path: two decimals at most, '.' as the separator
function GlyphPathNum(V: Double): AnsiString;
var
  N: Int64;
  Frac: Integer;
begin
  N := Round(V * 100);
  if N < 0 then
    Result := '-'
  else
    Result := '';
  N := Abs(N);
  Result := Result + AnsiString(IntToStr(N div 100));
  Frac := N mod 100;
  if Frac <> 0 then
    if Frac mod 10 = 0 then
      Result := Result + '.' + AnsiString(IntToStr(Frac div 10))
    else
      Result := Result + '.' + AnsiString(Format('%.2d', [Frac]));
  if Result = '-0' then
    Result := '0';
end;

function TPixieTrueTypeFont.GetGlyphPdfPath(GlyphId: UInt16;
  out Path: AnsiString): Boolean;
begin
  Path := '';
  Result := (FLocaOffset <> 0) and (FGlyfOffset <> 0);
  if Result then
    AppendGlyphPath(GlyphId, [1, 0, 0, 1, 0, 0], 0, Path);
end;

// The contours of a glyph, transformed by M (a, b, c, d, e, f: x' = a*x +
// c*y + e, y' = b*x + d*y + f), appended to Path. Quadratic curves become
// cubic ones (PDF has no others).
procedure TPixieTrueTypeFont.AppendGlyphPath(GlyphId: UInt16;
  const M: array of Double; Depth: Integer; var Path: AnsiString);
const
  ON_CURVE = $01;
  X_SHORT = $02;
  Y_SHORT = $04;
  REPEAT_FLAG = $08;
  X_SAME = $10;
  Y_SAME = $20;
  ARG_1_AND_2_ARE_WORDS = $0001;
  WE_HAVE_A_SCALE = $0008;
  MORE_COMPONENTS = $0020;
  WE_HAVE_AN_X_AND_Y_SCALE = $0040;
  WE_HAVE_A_TWO_BY_TWO = $0080;
var
  Off, Len, P, Last: UInt32;
  Contours, NPts, I, K, R, First, Start, Count: Integer;
  EndPts: array of Integer;
  Flags: array of Byte;
  Xs, Ys: array of Double;
  V: Integer;
  CurX, CurY, CtlX, CtlY, SX, SY, QX, QY, TX, TY: Double;
  HasCtl, OnPt: Boolean;
  CompFlags, CompGlyph: UInt16;
  A, B, C, D, E, F: Double;
  Sub: array[0..5] of Double;

  procedure Pt(X, Y: Double; out PX, PY: Double);
  begin
    PX := M[0] * X + M[2] * Y + M[4];
    PY := M[1] * X + M[3] * Y + M[5];
  end;

  procedure QuadTo(CX, CY, X, Y: Double);
  begin
    // The control points of the cubic curve at 2/3 towards the control
    // point of the quadratic one
    Path := Path + GlyphPathNum(CurX + (CX - CurX) * 2 / 3) + ' ' +
      GlyphPathNum(CurY + (CY - CurY) * 2 / 3) + ' ' +
      GlyphPathNum(X + (CX - X) * 2 / 3) + ' ' +
      GlyphPathNum(Y + (CY - Y) * 2 / 3) + ' ' +
      GlyphPathNum(X) + ' ' + GlyphPathNum(Y) + ' c'#10;
    CurX := X;
    CurY := Y;
  end;

begin
  if Depth > 8 then Exit;
  if not GetGlyphDataRange(GlyphId, Off, Len) or (Len < 10) then Exit;
  Last := Off + Len;
  Contours := ReadI16(Off);
  if Contours > 0 then
  begin
    P := Off + 10;
    SetLength(EndPts, Contours);
    for I := 0 to Contours - 1 do
      EndPts[I] := ReadU16(P + UInt32(I) * 2);
    P := P + UInt32(Contours) * 2;
    NPts := EndPts[Contours - 1] + 1;
    // Every point takes a byte of flags at least
    if (NPts <= 0) or (UInt32(NPts) > Len) then Exit;
    P := P + 2 + ReadU16(P);
    SetLength(Flags, NPts);
    I := 0;
    while (I < NPts) and (P < Last) do
    begin
      Flags[I] := ReadU8(P);
      Inc(P);
      Inc(I);
      if Flags[I - 1] and REPEAT_FLAG <> 0 then
      begin
        R := ReadU8(P);
        Inc(P);
        while (R > 0) and (I < NPts) do
        begin
          Flags[I] := Flags[I - 1];
          Inc(I);
          Dec(R);
        end;
      end;
    end;
    if I < NPts then Exit;
    SetLength(Xs, NPts);
    SetLength(Ys, NPts);
    V := 0;
    for I := 0 to NPts - 1 do
    begin
      if Flags[I] and X_SHORT <> 0 then
      begin
        if Flags[I] and X_SAME <> 0 then
          V := V + ReadU8(P)
        else
          V := V - ReadU8(P);
        Inc(P);
      end
      else if Flags[I] and X_SAME = 0 then
      begin
        V := V + ReadI16(P);
        Inc(P, 2);
      end;
      Xs[I] := V;
    end;
    V := 0;
    for I := 0 to NPts - 1 do
    begin
      if Flags[I] and Y_SHORT <> 0 then
      begin
        if Flags[I] and Y_SAME <> 0 then
          V := V + ReadU8(P)
        else
          V := V - ReadU8(P);
        Inc(P);
      end
      else if Flags[I] and Y_SAME = 0 then
      begin
        V := V + ReadI16(P);
        Inc(P, 2);
      end;
      Ys[I] := V;
    end;
    if P > Last then Exit;
    for I := 0 to NPts - 1 do
      Pt(Xs[I], Ys[I], Xs[I], Ys[I]);

    Start := 0;
    for K := 0 to Contours - 1 do
    begin
      Count := EndPts[K] - Start + 1;
      if (Count < 1) or (EndPts[K] >= NPts) then Break;
      // The first point on the curve starts the contour; without one, the
      // middle of the last and the first point
      First := -1;
      for I := 0 to Count - 1 do
        if Flags[Start + I] and ON_CURVE <> 0 then
        begin
          First := I;
          Break;
        end;
      if First >= 0 then
      begin
        SX := Xs[Start + First];
        SY := Ys[Start + First];
      end
      else
      begin
        SX := (Xs[Start] + Xs[EndPts[K]]) / 2;
        SY := (Ys[Start] + Ys[EndPts[K]]) / 2;
      end;
      Path := Path + GlyphPathNum(SX) + ' ' + GlyphPathNum(SY) + ' m'#10;
      CurX := SX;
      CurY := SY;
      HasCtl := False;
      CtlX := 0;
      CtlY := 0;
      // The points after the start, round to it
      for I := 1 to Count do
      begin
        if First >= 0 then
        begin
          R := Start + (First + I) mod Count;
          QX := Xs[R];
          QY := Ys[R];
          OnPt := Flags[R] and ON_CURVE <> 0;
        end
        else if I < Count then
        begin
          QX := Xs[Start + I - 1];
          QY := Ys[Start + I - 1];
          OnPt := False;
        end
        else
        begin
          // The last off-curve point, then back to the start
          QX := Xs[Start + Count - 1];
          QY := Ys[Start + Count - 1];
          OnPt := False;
        end;
        if OnPt then
        begin
          if HasCtl then
            QuadTo(CtlX, CtlY, QX, QY)
          else
          begin
            Path := Path + GlyphPathNum(QX) + ' ' + GlyphPathNum(QY) +
              ' l'#10;
            CurX := QX;
            CurY := QY;
          end;
          HasCtl := False;
        end
        else
        begin
          if HasCtl then
          begin
            TX := (CtlX + QX) / 2;
            TY := (CtlY + QY) / 2;
            QuadTo(CtlX, CtlY, TX, TY);
          end;
          CtlX := QX;
          CtlY := QY;
          HasCtl := True;
        end;
      end;
      if HasCtl then
        QuadTo(CtlX, CtlY, SX, SY);
      Path := Path + 'h'#10;
      Start := EndPts[K] + 1;
    end;
  end
  else if Contours < 0 then
  begin
    // Composite: each component with its offset and transform
    P := Off + 10;
    repeat
      if P + 4 > Last then Exit;
      CompFlags := ReadU16(P);
      CompGlyph := ReadU16(P + 2);
      Inc(P, 4);
      if CompFlags and ARG_1_AND_2_ARE_WORDS <> 0 then
      begin
        E := ReadI16(P);
        F := ReadI16(P + 2);
        Inc(P, 4);
      end
      else
      begin
        E := ShortInt(ReadU8(P));
        F := ShortInt(ReadU8(P + 1));
        Inc(P, 2);
      end;
      // Point numbers instead of offsets (ARGS_ARE_XY_VALUES clear): not
      // used by the fonts here, the component is put at the origin
      if CompFlags and $0002 = 0 then
      begin
        E := 0;
        F := 0;
      end;
      A := 1;
      B := 0;
      C := 0;
      D := 1;
      if CompFlags and WE_HAVE_A_SCALE <> 0 then
      begin
        A := ReadF2Dot14(P);
        D := A;
        Inc(P, 2);
      end
      else if CompFlags and WE_HAVE_AN_X_AND_Y_SCALE <> 0 then
      begin
        A := ReadF2Dot14(P);
        D := ReadF2Dot14(P + 2);
        Inc(P, 4);
      end
      else if CompFlags and WE_HAVE_A_TWO_BY_TWO <> 0 then
      begin
        A := ReadF2Dot14(P);
        B := ReadF2Dot14(P + 2);
        C := ReadF2Dot14(P + 4);
        D := ReadF2Dot14(P + 6);
        Inc(P, 8);
      end;
      // The component's transform, then M
      Sub[0] := M[0] * A + M[2] * B;
      Sub[1] := M[1] * A + M[3] * B;
      Sub[2] := M[0] * C + M[2] * D;
      Sub[3] := M[1] * C + M[3] * D;
      Sub[4] := M[0] * E + M[2] * F + M[4];
      Sub[5] := M[1] * E + M[3] * F + M[5];
      AppendGlyphPath(CompGlyph, Sub, Depth + 1, Path);
    until CompFlags and MORE_COMPONENTS = 0;
  end;
end;

function TPixieTrueTypeFont.GetGlyphWidth(GlyphId: UInt16): UInt16;
var
  Offset: UInt32;
begin
  Result := 0;
  if FHmtxOffset = 0 then Exit;
  if GlyphId < FNumberOfHMetrics then
    Offset := FHmtxOffset + UInt32(GlyphId) * 4
  else if FNumberOfHMetrics > 0 then
    Offset := FHmtxOffset + UInt32(FNumberOfHMetrics - 1) * 4
  else
    Exit;
  Result := ReadU16(Offset);
end;

function TPixieTrueTypeFont.GetFullData: TBytes;
begin
  Result := FData;
end;

// ---------------------------------------------------------------------------
// Glyph subsetting helpers
// ---------------------------------------------------------------------------

// Range/overflow checks off for low-level byte manipulation
{$IFOPT R+}{$DEFINE RESTORE_R}{$R-}{$ENDIF}
{$IFOPT Q+}{$DEFINE RESTORE_Q}{$Q-}{$ENDIF}
procedure TPixieTrueTypeFont.WriteU16BE(Stream: TMemoryStream; V: UInt16);
var
  Buf: array[0..1] of Byte;
begin
  Buf[0] := Byte(V shr 8);
  Buf[1] := Byte(V);
  Stream.Write(Buf, 2);
end;

procedure TPixieTrueTypeFont.WriteU32BE(Stream: TMemoryStream; V: UInt32);
var
  Buf: array[0..3] of Byte;
begin
  Buf[0] := Byte(V shr 24);
  Buf[1] := Byte(V shr 16);
  Buf[2] := Byte(V shr 8);
  Buf[3] := Byte(V);
  Stream.Write(Buf, 4);
end;

function TPixieTrueTypeFont.CalcTableChecksum(const Data: TBytes;
  Offset, Len: UInt32): UInt32;
var
  Sum, I, Cnt, V: UInt32;
begin
  Sum := 0;
  Cnt := (Len + 3) div 4;
  for I := 0 to Cnt - 1 do
  begin
    V := (UInt32(Data[Offset + I * 4]) shl 24) or
         (UInt32(Data[Offset + I * 4 + 1]) shl 16) or
         (UInt32(Data[Offset + I * 4 + 2]) shl 8) or
         UInt32(Data[Offset + I * 4 + 3]);
    Sum := Sum + V;
  end;
  Result := Sum;
end;
{$IFDEF RESTORE_R}{$R+}{$UNDEF RESTORE_R}{$ENDIF}
{$IFDEF RESTORE_Q}{$Q+}{$UNDEF RESTORE_Q}{$ENDIF}

function TPixieTrueTypeFont.GetGlyphDataRange(GlyphId: UInt16;
  out GlyfOff, GlyfLen: UInt32): Boolean;
var
  Off1, Off2: UInt32;
begin
  Result := False;
  GlyfOff := 0;
  GlyfLen := 0;
  if (FLocaOffset = 0) or (FGlyfOffset = 0) then Exit;
  if GlyphId >= FNumGlyphs then Exit;

  if FIndexToLocFormat = 0 then
  begin
    // Short format: UInt16 values, multiply by 2
    Off1 := UInt32(ReadU16(FLocaOffset + UInt32(GlyphId) * 2)) * 2;
    Off2 := UInt32(ReadU16(FLocaOffset + UInt32(GlyphId + 1) * 2)) * 2;
  end
  else
  begin
    // Long format: UInt32 values
    Off1 := ReadU32(FLocaOffset + UInt32(GlyphId) * 4);
    Off2 := ReadU32(FLocaOffset + UInt32(GlyphId + 1) * 4);
  end;

  if Off2 <= Off1 then Exit; // empty glyph
  GlyfOff := FGlyfOffset + Off1;
  GlyfLen := Off2 - Off1;
  Result := True;
end;

procedure TPixieTrueTypeFont.CollectCompositeGlyphs(GlyphId: UInt16;
  GlyphSet: TPixieGlyphIdSet; Depth: Integer);
var
  GlyfOff, GlyfLen, Offset: UInt32;
  NumContours: Int16;
  Flags, CompGlyphId: UInt16;
begin
  if Depth > 10 then Exit;
  if GlyphSet.ContainsKey(GlyphId) then Exit;
  GlyphSet.AddOrSetValue(GlyphId, True);

  if not GetGlyphDataRange(GlyphId, GlyfOff, GlyfLen) then Exit;
  if GlyfLen < 10 then Exit;

  NumContours := ReadI16(GlyfOff);
  if NumContours >= 0 then Exit; // simple glyph, no components

  // Composite glyph: parse component records starting at offset 10
  Offset := GlyfOff + 10;
  repeat
    if Offset + 3 >= UInt32(Length(FData)) then Break;
    Flags := ReadU16(Offset);
    CompGlyphId := ReadU16(Offset + 2);
    Inc(Offset, 4);

    // Recurse into component
    if CompGlyphId < FNumGlyphs then
      CollectCompositeGlyphs(CompGlyphId, GlyphSet, Depth + 1);

    // Skip arguments based on flags
    if (Flags and $0001) <> 0 then
      Inc(Offset, 4) // ARG_1_AND_2_ARE_WORDS: 2 x Int16
    else
      Inc(Offset, 2); // 2 x Int8

    // Skip transform data
    if (Flags and $0008) <> 0 then
      Inc(Offset, 2)  // WE_HAVE_A_SCALE: F2Dot14
    else if (Flags and $0040) <> 0 then
      Inc(Offset, 4)  // WE_HAVE_AN_X_AND_Y_SCALE: 2 x F2Dot14
    else if (Flags and $0080) <> 0 then
      Inc(Offset, 8); // WE_HAVE_A_TWO_BY_TWO: 4 x F2Dot14
  until (Flags and $0020) = 0; // MORE_COMPONENTS
end;

function TPixieTrueTypeFont.BuildSubsetCmap(
  UsedGlyphs: TPixieGlyphMap): TBytes;
type
  TCpGlyph = record
    Codepoint: UInt32;
    GlyphId: UInt16;
  end;
  TSeg = record
    StartCode: UInt16;
    EndCode: UInt16;
    Delta: Int16;
  end;
  TSeqGroup = record
    StartCharCode: UInt32;
    EndCharCode: UInt32;
    StartGlyphId: UInt32;
  end;
var
  Stream: TMemoryStream;
  Pair: TPair<UInt16, UInt32>;
  Segments: array of TSeg;
  SegCount, BmpCount, I, J: Integer;
  SortedCps: array of TCpGlyph;
  Tmp: TCpGlyph;
  Count: Integer;
  HasSupplementary: Boolean;
  Groups: array of TSeqGroup;
  NumGroups: Integer;
  SearchRange, EntrySelector, RangeShift: UInt16;
  Pow2: UInt16;
  SegTableLen: UInt16;
  Fmt4Offset, Fmt12Offset: UInt32;
  NumTables: UInt16;
begin
  // Collect ALL codepoints from UsedGlyphs in a single pass
  HasSupplementary := False;
  Count := 0;
  SetLength(SortedCps, UsedGlyphs.Count);
  for Pair in UsedGlyphs do
  begin
    if (Pair.Value > 0) and (Pair.Key > 0) then
    begin
      SortedCps[Count].Codepoint := Pair.Value;
      SortedCps[Count].GlyphId := Pair.Key;
      Inc(Count);
      if Pair.Value > $FFFF then
        HasSupplementary := True;
    end;
  end;
  SetLength(SortedCps, Count);

  // Sort by codepoint (simple insertion sort — small N)
  for I := 1 to Count - 1 do
  begin
    if SortedCps[I].Codepoint < SortedCps[I - 1].Codepoint then
    begin
      Tmp := SortedCps[I];
      J := I - 1;
      while (J >= 0) and (SortedCps[J].Codepoint > Tmp.Codepoint) do
      begin
        SortedCps[J + 1] := SortedCps[J];
        Dec(J);
      end;
      SortedCps[J + 1] := Tmp;
    end;
  end;

  // Build Format 4 segments from BMP codepoints only (sorted array,
  // BMP entries come first since they have lower codepoints)
  BmpCount := 0;
  for I := 0 to Count - 1 do
    if SortedCps[I].Codepoint <= $FFFF then
      Inc(BmpCount)
    else
      Break; // sorted, so all remaining are supplementary

  SetLength(Segments, BmpCount + 1); // +1 for sentinel
  for I := 0 to BmpCount - 1 do
  begin
    Segments[I].StartCode := UInt16(SortedCps[I].Codepoint);
    Segments[I].EndCode := UInt16(SortedCps[I].Codepoint);
    Segments[I].Delta := Int16(Integer(SortedCps[I].GlyphId) -
      Integer(SortedCps[I].Codepoint));
  end;
  // Sentinel segment
  Segments[BmpCount].StartCode := $FFFF;
  Segments[BmpCount].EndCode := $FFFF;
  Segments[BmpCount].Delta := 1;
  SegCount := BmpCount + 1;

  // Compute searchRange, entrySelector, rangeShift
  Pow2 := 1;
  EntrySelector := 0;
  while Pow2 * 2 <= UInt16(SegCount) do
  begin
    Pow2 := Pow2 * 2;
    Inc(EntrySelector);
  end;
  SearchRange := Pow2 * 2;
  RangeShift := UInt16(SegCount) * 2 - SearchRange;

  // Format 4 length: 14 (header) + 4 arrays x SegCount x 2 + 2 (reservedPad)
  SegTableLen := 14 + UInt16(SegCount) * 8 + 2;

  // Determine cmap header layout
  if HasSupplementary then
    NumTables := 2
  else
    NumTables := 1;
  Fmt4Offset := 4 + UInt32(NumTables) * 8;
  Fmt12Offset := Fmt4Offset + SegTableLen;

  Stream := TMemoryStream.Create;
  try
    // cmap header
    WriteU16BE(Stream, 0);          // version
    WriteU16BE(Stream, NumTables);  // numTables
    // Encoding record 1: platform=3 (Windows), encoding=1 (BMP), -> Format 4
    WriteU16BE(Stream, 3);
    WriteU16BE(Stream, 1);
    WriteU32BE(Stream, Fmt4Offset);
    // Encoding record 2 (supplementary only): platform=3, encoding=10, -> Format 12
    if HasSupplementary then
    begin
      WriteU16BE(Stream, 3);
      WriteU16BE(Stream, 10);
      WriteU32BE(Stream, Fmt12Offset);
    end;

    // Format 4 subtable
    WriteU16BE(Stream, 4); // format
    WriteU16BE(Stream, SegTableLen); // length
    WriteU16BE(Stream, 0); // language
    WriteU16BE(Stream, UInt16(SegCount) * 2); // segCountX2
    WriteU16BE(Stream, SearchRange);
    WriteU16BE(Stream, EntrySelector);
    WriteU16BE(Stream, RangeShift);

    // endCode array
    for I := 0 to SegCount - 1 do
      WriteU16BE(Stream, Segments[I].EndCode);
    // reservedPad
    WriteU16BE(Stream, 0);
    // startCode array
    for I := 0 to SegCount - 1 do
      WriteU16BE(Stream, Segments[I].StartCode);
    // idDelta array
    for I := 0 to SegCount - 1 do
      WriteU16BE(Stream, UInt16(Segments[I].Delta));
    // idRangeOffset array (all zeros — we use delta only)
    for I := 0 to SegCount - 1 do
      WriteU16BE(Stream, 0);

    // Format 12 subtable (when supplementary-plane codepoints are present)
    if HasSupplementary then
    begin
      // Build sequential map groups from the already-sorted full array
      NumGroups := 0;
      SetLength(Groups, Count);
      if Count > 0 then
      begin
        Groups[0].StartCharCode := SortedCps[0].Codepoint;
        Groups[0].EndCharCode := SortedCps[0].Codepoint;
        Groups[0].StartGlyphId := SortedCps[0].GlyphId;
        NumGroups := 1;
        for I := 1 to Count - 1 do
        begin
          // Extend current group if consecutive codepoint and glyph
          if (SortedCps[I].Codepoint = Groups[NumGroups - 1].EndCharCode + 1) and
             (SortedCps[I].GlyphId = Groups[NumGroups - 1].StartGlyphId +
               (SortedCps[I].Codepoint - Groups[NumGroups - 1].StartCharCode)) then
            Groups[NumGroups - 1].EndCharCode := SortedCps[I].Codepoint
          else begin
            Groups[NumGroups].StartCharCode := SortedCps[I].Codepoint;
            Groups[NumGroups].EndCharCode := SortedCps[I].Codepoint;
            Groups[NumGroups].StartGlyphId := SortedCps[I].GlyphId;
            Inc(NumGroups);
          end;
        end;
      end;

      // Write Format 12 subtable header (16 bytes) + groups (12 bytes each)
      WriteU16BE(Stream, 12);                                // format
      WriteU16BE(Stream, 0);                                 // reserved
      WriteU32BE(Stream, UInt32(16 + NumGroups * 12));       // length
      WriteU32BE(Stream, 0);                                 // language
      WriteU32BE(Stream, UInt32(NumGroups));                 // numGroups
      for I := 0 to NumGroups - 1 do
      begin
        WriteU32BE(Stream, Groups[I].StartCharCode);
        WriteU32BE(Stream, Groups[I].EndCharCode);
        WriteU32BE(Stream, Groups[I].StartGlyphId);
      end;
    end;

    SetLength(Result, Stream.Size);
    Stream.Position := 0;
    Stream.Read(Result[0], Length(Result));
  finally
    Stream.Free;
  end;
end;

function TPixieTrueTypeFont.AssembleTtfFile(
  const Tables: array of AnsiString;
  const TableData: array of TBytes): TBytes;
var
  NumTables, I: Integer;
  SearchRange, EntrySelector, RangeShift: UInt16;
  Pow2: UInt16;
  Total, DataOffset, Len, Rec: UInt32;

  procedure Put16(At: UInt32; V: UInt16);
  begin
    Result[At] := Byte(V shr 8);
    Result[At + 1] := Byte(V);
  end;

  procedure Put32(At: UInt32; V: UInt32);
  begin
    Result[At] := Byte(V shr 24);
    Result[At + 1] := Byte(V shr 16);
    Result[At + 2] := Byte(V shr 8);
    Result[At + 3] := Byte(V);
  end;

begin
  // One buffer, each table copied once: the tables of a face of a CJK
  // collection are tens of megabytes
  NumTables := Length(Tables);
  Total := 12 + UInt32(NumTables) * 16;
  for I := 0 to NumTables - 1 do
    Inc(Total, (UInt32(Length(TableData[I])) + 3) and not UInt32(3));
  SetLength(Result, Total); // zeros: the padding of the tables

  // Offset table header
  Pow2 := 1;
  EntrySelector := 0;
  while Pow2 * 2 <= UInt16(NumTables) do
  begin
    Pow2 := Pow2 * 2;
    Inc(EntrySelector);
  end;
  SearchRange := Pow2 * 16;
  RangeShift := UInt16(NumTables) * 16 - SearchRange;
  Put32(0, $00010000); // sfVersion 1.0
  Put16(4, UInt16(NumTables));
  Put16(6, SearchRange);
  Put16(8, EntrySelector);
  Put16(10, RangeShift);

  // Table records and data (each padded to 4 bytes, for the checksum)
  DataOffset := 12 + UInt32(NumTables) * 16;
  for I := 0 to NumTables - 1 do
  begin
    Rec := 12 + UInt32(I) * 16;
    Move(Tables[I][1], Result[Rec], 4);
    Len := Length(TableData[I]);
    if Len > 0 then
      Move(TableData[I][0], Result[DataOffset], Len);
    Put32(Rec + 4, CalcTableChecksum(Result, DataOffset, Len));
    Put32(Rec + 8, DataOffset);
    Put32(Rec + 12, Len);
    Inc(DataOffset, (Len + 3) and not UInt32(3));
  end;
end;

// ---------------------------------------------------------------------------
// CFF subset (fonts with PostScript outlines, the 'CFF ' table)
// ---------------------------------------------------------------------------
// A PDF embeds such a font as a CFF font program (FontFile3, subtype
// CIDFontType0C) of a CIDFontType0 font. The subset is a CID-keyed CFF:
// its glyphs are the glyphs used, in the order of their glyph ids, and its
// charset gives each the CID of its glyph id in the font, so that the text
// keeps the glyph ids as CIDs (Identity-H), as for TrueType fonts. The font
// DICTs (FDArray, FDSelect) of a CID-keyed font are kept; a name-keyed font
// gets one font DICT with its Private DICT. The global and local subroutines
// keep their numbers; those the glyphs used do not call (found by running
// their Type 2 charstrings) are made empty. A subset has none: they are
// put in the charstrings of its glyphs. The FontMatrix of the glyphs
// is the one FreeType uses (the Top DICT matrix times the font DICT matrix,
// either alone, else the default): written only when it is not the
// default, then in the font DICTs alone, as in the CID fonts of Adobe (an
// identity matrix in the Top DICT makes Poppler fail).

type
  ECffError = class(Exception);

  TCffIndex = record
    Count, OffSize: Integer;
    OffsetsPos: Integer; // the offsets array
    DataBase: Integer;   // offsets count from the byte before the data
    EndPos: Integer;
  end;

  TCffDictEntry = record
    Op: Integer;         // 0..21, escaped operators 1200 + second byte
    Start, Len: Integer; // operands and operator, in the data
    Nums: array of Double;
  end;
  TCffDict = array of TCffDictEntry;

  TCffMatrix = array[0..5] of Double;

const
  CffDefaultMatrix: TCffMatrix = (0.001, 0, 0, 0.001, 0, 0);

procedure CffNeed(Cond: Boolean);
begin
  if not Cond then
    raise ECffError.Create('invalid CFF data');
end;

function CffReadOff(const D: TBytes; Pos, Size: Integer): Integer;
var
  I: Integer;
begin
  CffNeed((Pos >= 0) and (Pos + Size <= Length(D)));
  Result := 0;
  for I := 0 to Size - 1 do
    Result := (Result shl 8) or D[Pos + I];
end;

function CffReadIndex(const D: TBytes; Pos: Integer): TCffIndex;
begin
  Result.Count := CffReadOff(D, Pos, 2);
  if Result.Count = 0 then
  begin
    Result.OffSize := 1;
    Result.OffsetsPos := Pos + 2;
    Result.DataBase := Pos + 2;
    Result.EndPos := Pos + 2;
    Exit;
  end;
  Result.OffSize := CffReadOff(D, Pos + 2, 1);
  CffNeed((Result.OffSize >= 1) and (Result.OffSize <= 4));
  Result.OffsetsPos := Pos + 3;
  Result.DataBase := Result.OffsetsPos +
    (Result.Count + 1) * Result.OffSize - 1;
  Result.EndPos := Result.DataBase +
    CffReadOff(D, Result.OffsetsPos + Result.Count * Result.OffSize,
      Result.OffSize);
  CffNeed(Result.EndPos <= Length(D));
end;

procedure CffItem(const D: TBytes; const Idx: TCffIndex; I: Integer;
  out Start, Len: Integer);
var
  A, B: Integer;
begin
  CffNeed((I >= 0) and (I < Idx.Count));
  A := CffReadOff(D, Idx.OffsetsPos + I * Idx.OffSize, Idx.OffSize);
  B := CffReadOff(D, Idx.OffsetsPos + (I + 1) * Idx.OffSize, Idx.OffSize);
  CffNeed((A >= 1) and (B >= A) and (Idx.DataBase + B <= Idx.EndPos));
  Start := Idx.DataBase + A;
  Len := B - A;
end;

function CffParseDict(const D: TBytes; Pos, Len: Integer): TCffDict;
var
  P, E, B, N, EntryStart: Integer;
  Nums: array of Double;
  S: string;
  Nib, K: Integer;
  FS: TFormatSettings;

  procedure Push(V: Double);
  begin
    SetLength(Nums, Length(Nums) + 1);
    Nums[High(Nums)] := V;
  end;

begin
  Result := nil;
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  P := Pos;
  E := Pos + Len;
  CffNeed((Pos >= 0) and (E <= Length(D)));
  Nums := nil;
  EntryStart := P;
  while P < E do
  begin
    B := D[P];
    if (B >= 32) and (B <= 246) then
    begin
      Push(B - 139);
      Inc(P);
    end
    else if (B >= 247) and (B <= 250) then
    begin
      CffNeed(P + 1 < E);
      Push((B - 247) * 256 + D[P + 1] + 108);
      Inc(P, 2);
    end
    else if (B >= 251) and (B <= 254) then
    begin
      CffNeed(P + 1 < E);
      Push(-(B - 251) * 256 - D[P + 1] - 108);
      Inc(P, 2);
    end
    else if B = 28 then
    begin
      CffNeed(P + 2 < E);
      Push(SmallInt((D[P + 1] shl 8) or D[P + 2]));
      Inc(P, 3);
    end
    else if B = 29 then
    begin
      CffNeed(P + 4 < E);
      Push(LongInt((LongWord(D[P + 1]) shl 24) or (LongWord(D[P + 2]) shl 16) or
        (LongWord(D[P + 3]) shl 8) or D[P + 4]));
      Inc(P, 5);
    end
    else if B = 30 then
    begin
      // Real number: nibbles up to the end nibble $F
      S := '';
      Inc(P);
      K := 0;
      repeat
        CffNeed(P < E);
        if K = 0 then
          Nib := D[P] shr 4
        else
        begin
          Nib := D[P] and $F;
          Inc(P);
        end;
        K := 1 - K;
        case Nib of
          0..9: S := S + Chr(Ord('0') + Nib);
          $A: S := S + '.';
          $B: S := S + 'E';
          $C: S := S + 'E-';
          $E: S := S + '-';
        end;
      until Nib = $F;
      if K = 1 then
        Inc(P);
      Push(StrToFloatDef(S, 0, FS));
    end
    else
    begin
      // Operator
      if B = 12 then
      begin
        CffNeed(P + 1 < E);
        N := 1200 + D[P + 1];
        Inc(P, 2);
      end
      else
      begin
        CffNeed(B <= 21);
        N := B;
        Inc(P);
      end;
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)].Op := N;
      Result[High(Result)].Start := EntryStart;
      Result[High(Result)].Len := P - EntryStart;
      Result[High(Result)].Nums := Nums;
      Nums := nil;
      EntryStart := P;
    end;
  end;
end;

function CffFind(const Dict: TCffDict; Op, MinNums: Integer;
  out Entry: TCffDictEntry): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(Dict) do
    if (Dict[I].Op = Op) and (Length(Dict[I].Nums) >= MinNums) then
    begin
      Entry := Dict[I];
      Exit(True);
    end;
  Result := False;
end;

function CffMatrixOf(const Dict: TCffDict; out M: TCffMatrix): Boolean;
var
  E: TCffDictEntry;
  I: Integer;
begin
  Result := CffFind(Dict, 1207, 6, E);
  if Result then
    for I := 0 to 5 do
      M[I] := E.Nums[I];
end;

function CffMultiply(const A, B: TCffMatrix): TCffMatrix;
begin
  // A then B (row vectors, as PostScript)
  Result[0] := A[0] * B[0] + A[1] * B[2];
  Result[1] := A[0] * B[1] + A[1] * B[3];
  Result[2] := A[2] * B[0] + A[3] * B[2];
  Result[3] := A[2] * B[1] + A[3] * B[3];
  Result[4] := A[4] * B[0] + A[5] * B[2] + B[4];
  Result[5] := A[4] * B[1] + A[5] * B[3] + B[5];
end;

function CffSameMatrix(const A, B: TCffMatrix): Boolean;
var
  I: Integer;
begin
  for I := 0 to 5 do
    if Abs(A[I] - B[I]) > 1E-9 then
      Exit(False);
  Result := True;
end;

function CffSubrBias(Count: Integer): Integer;
begin
  if Count < 1240 then
    Result := 107
  else if Count < 33900 then
    Result := 1131
  else
    Result := 32768;
end;

// Output helpers
procedure CffPut(var Buf: TBytes; var Len: Integer; const Data;
  Size: Integer);
begin
  if Size <= 0 then Exit;
  if Len + Size > Length(Buf) then
    SetLength(Buf, (Len + Size) * 2 + 256);
  Move(Data, Buf[Len], Size);
  Inc(Len, Size);
end;

procedure CffPutByte(var Buf: TBytes; var Len: Integer; B: Byte);
begin
  CffPut(Buf, Len, B, 1);
end;

procedure CffPutBytes(var Buf: TBytes; var Len: Integer; const D: TBytes);
begin
  if Length(D) > 0 then
    CffPut(Buf, Len, D[0], Length(D));
end;

// A DICT integer of fixed size (5 bytes), for offsets
function CffInt5(V: LongInt): TBytes;
begin
  SetLength(Result, 5);
  Result[0] := 29;
  Result[1] := Byte(V shr 24);
  Result[2] := Byte(V shr 16);
  Result[3] := Byte(V shr 8);
  Result[4] := Byte(V);
end;

function CffReal(V: Double): TBytes;
var
  S: string;
  Nibs: array of Byte;
  I: Integer;
  FS: TFormatSettings;
begin
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  S := FloatToStrF(V, ffGeneral, 15, 0, FS);
  Nibs := nil;
  I := 1;
  while I <= Length(S) do
  begin
    SetLength(Nibs, Length(Nibs) + 1);
    case S[I] of
      '0'..'9': Nibs[High(Nibs)] := Ord(S[I]) - Ord('0');
      '.': Nibs[High(Nibs)] := $A;
      '-': Nibs[High(Nibs)] := $E;
      'E', 'e':
        if (I < Length(S)) and (S[I + 1] = '-') then
        begin
          Nibs[High(Nibs)] := $C;
          Inc(I);
        end
        else
        begin
          Nibs[High(Nibs)] := $B;
          if (I < Length(S)) and (S[I + 1] = '+') then
            Inc(I);
        end;
    end;
    Inc(I);
  end;
  SetLength(Nibs, Length(Nibs) + 1);
  Nibs[High(Nibs)] := $F;
  if Odd(Length(Nibs)) then
  begin
    SetLength(Nibs, Length(Nibs) + 1);
    Nibs[High(Nibs)] := $F;
  end;
  SetLength(Result, 1 + Length(Nibs) div 2);
  Result[0] := 30;
  for I := 0 to Length(Nibs) div 2 - 1 do
    Result[1 + I] := (Nibs[2 * I] shl 4) or Nibs[2 * I + 1];
end;

function CffOp(Op: Integer): TBytes;
begin
  if Op >= 1200 then
  begin
    SetLength(Result, 2);
    Result[0] := 12;
    Result[1] := Op - 1200;
  end
  else
  begin
    SetLength(Result, 1);
    Result[0] := Op;
  end;
end;

function CffMatrixBytes(const M: TCffMatrix): TBytes;
var
  Buf: TBytes;
  Len, I: Integer;
begin
  Buf := nil;
  Len := 0;
  for I := 0 to 5 do
    CffPutBytes(Buf, Len, CffReal(M[I]));
  CffPutBytes(Buf, Len, CffOp(1207));
  SetLength(Buf, Len);
  Result := Buf;
end;

// An INDEX of the items
function CffIndexBytes(const Items: array of TBytes): TBytes;
var
  Buf: TBytes;
  Len, I, J, Total, OffSize, Off: Integer;
begin
  Buf := nil;
  Len := 0;
  CffPutByte(Buf, Len, Byte(Length(Items) shr 8));
  CffPutByte(Buf, Len, Byte(Length(Items)));
  if Length(Items) > 0 then
  begin
    Total := 1;
    for I := 0 to High(Items) do
      Inc(Total, Length(Items[I]));
    if Total < $100 then OffSize := 1
    else if Total < $10000 then OffSize := 2
    else if Total < $1000000 then OffSize := 3
    else OffSize := 4;
    CffPutByte(Buf, Len, OffSize);
    Off := 1;
    for I := 0 to Length(Items) do
    begin
      for J := OffSize - 1 downto 0 do
        CffPutByte(Buf, Len, Byte(Off shr (8 * J)));
      if I < Length(Items) then
        Inc(Off, Length(Items[I]));
    end;
    for I := 0 to High(Items) do
      CffPutBytes(Buf, Len, Items[I]);
  end;
  SetLength(Buf, Len);
  Result := Buf;
end;

function CffSlice(const D: TBytes; Start, Len: Integer): TBytes;
begin
  CffNeed((Start >= 0) and (Len >= 0) and (Start + Len <= Length(D)));
  SetLength(Result, Len);
  if Len > 0 then
    Move(D[Start], Result[0], Len);
end;

// The CID-keyed CFF of the glyphs (sorted glyph ids, glyph 0 first)
function PixieBuildCffSubset(const D: TBytes; const Glyphs: array of Integer;
  const FontName: AnsiString; KeepSubrs: Boolean): TBytes;
var
  NameIdx, TopIdx, StrIdx, GSubrIdx, CsIdx, FdIdx: TCffIndex;
  Top: TCffDict;
  E: TCffDictEntry;
  Pos, Len, I, J, NGlyphs, FdCount, Fd: Integer;
  IsCid: Boolean;
  FdSel: array of Byte;    // font DICT of each glyph of the font
  FdDicts: array of TCffDict;
  Privs: array of TCffDict;
  PrivPos: array of Integer;
  LSubrs: array of TCffIndex;
  HasLSubrs: array of Boolean;
  GUsed: array of Boolean;
  LUsed: array of array of Boolean;
  FdMatrix: array of TCffMatrix;
  TopMatrix, M: TCffMatrix;
  HasTopMatrix, WriteMatrix: Boolean;
  FdMap: array of Integer; // font DICT of the font: of the subset, -1
  FdOrder: array of Integer;
  // Charstring interpreter state
  Stack: array[0..95] of Double;
  Sp, NStems: Integer;
  Ended: Boolean;
  CurFd: Integer;
  Desub, DesubFail: Boolean;
  Out: TBytes;
  OutLen, LastNum: Integer;
  DesubCs: array of TBytes;
  Items: array of TBytes;
  Buf: TBytes;
  BufLen: Integer;
  HeaderB, NameB, TopB, StrB, GSubrB, CharsetB, FdSelB, CsB, FdArrB: TBytes;
  PrivB, LSubrB: array of TBytes;
  CharsetPos, FdSelPos, CsPos, FdArrPos, PrivStart: Integer;

  // Runs a charstring for the subroutines it calls (Used) and, with Desub,
  // writes it with the subroutines put in place of their calls (Out)
  procedure Exec(Start, ALen, Depth: Integer);
  var
    P, EndP, B, Idx, S, L, Bias, Tok: Integer;
  begin
    if Depth > 10 then
    begin
      DesubFail := True;
      Exit;
    end;
    P := Start;
    EndP := Start + ALen;
    while (P < EndP) and not Ended do
    begin
      Tok := P;
      B := D[P];
      if (B >= 32) or (B = 28) then
      begin
        if B = 28 then
        begin
          CffNeed(P + 2 < EndP);
          if Sp <= High(Stack) then
            Stack[Sp] := SmallInt((D[P + 1] shl 8) or D[P + 2]);
          Inc(P, 3);
        end
        else if B <= 246 then
        begin
          if Sp <= High(Stack) then Stack[Sp] := B - 139;
          Inc(P);
        end
        else if B <= 250 then
        begin
          CffNeed(P + 1 < EndP);
          if Sp <= High(Stack) then Stack[Sp] := (B - 247) * 256 + D[P + 1] + 108;
          Inc(P, 2);
        end
        else if B <= 254 then
        begin
          CffNeed(P + 1 < EndP);
          if Sp <= High(Stack) then Stack[Sp] := -(B - 251) * 256 - D[P + 1] - 108;
          Inc(P, 2);
        end
        else // 255: 16.16 fixed
        begin
          CffNeed(P + 4 < EndP);
          if Sp <= High(Stack) then
            Stack[Sp] := LongInt((LongWord(D[P + 1]) shl 24) or
              (LongWord(D[P + 2]) shl 16) or (LongWord(D[P + 3]) shl 8) or
              D[P + 4]) / 65536;
          Inc(P, 5);
        end;
        if Sp <= High(Stack) then Inc(Sp);
        if Desub then
        begin
          LastNum := OutLen;
          CffPut(Out, OutLen, D[Tok], P - Tok);
        end;
        Continue;
      end;
      Inc(P);
      case B of
        1, 3, 18, 23: // stems
          begin
            Inc(NStems, Sp div 2);
            Sp := 0;
          end;
        19, 20: // hintmask, cntrmask: an implied vstem before, then the mask
          begin
            Inc(NStems, Sp div 2);
            Sp := 0;
            Inc(P, (NStems + 7) div 8);
            CffNeed(P <= EndP);
          end;
        10, 29: // callsubr, callgsubr
          begin
            Idx := -1;
            if Sp > 0 then
            begin
              Dec(Sp);
              if B = 10 then
              begin
                if HasLSubrs[CurFd] then
                begin
                  Bias := CffSubrBias(LSubrs[CurFd].Count);
                  Idx := Trunc(Stack[Sp]) + Bias;
                  if (Idx >= 0) and (Idx < LSubrs[CurFd].Count) then
                  begin
                    LUsed[CurFd][Idx] := True;
                    CffItem(D, LSubrs[CurFd], Idx, S, L);
                  end
                  else
                    Idx := -1;
                end;
              end
              else
              begin
                Bias := CffSubrBias(GSubrIdx.Count);
                Idx := Trunc(Stack[Sp]) + Bias;
                if (Idx >= 0) and (Idx < GSubrIdx.Count) then
                begin
                  GUsed[Idx] := True;
                  CffItem(D, GSubrIdx, Idx, S, L);
                end
                else
                  Idx := -1;
              end;
            end;
            if Idx < 0 then
            begin
              DesubFail := True;
              Continue;
            end;
            // The number of the subroutine is the number written last
            if Desub then
            begin
              if (LastNum < 0) or (OutLen - LastNum > 5) then
                DesubFail := True
              else
                OutLen := LastNum;
              LastNum := -1;
            end;
            Exec(S, L, Depth + 1);
            Continue;
          end;
        11: Exit; // return
        14: // endchar
          Ended := True;
        12:
          begin
            CffNeed(P < EndP);
            Inc(P);
            Sp := 0;
          end;
      else
        Sp := 0;
      end;
      if Desub then
      begin
        CffPut(Out, OutLen, D[Tok], P - Tok);
        LastNum := -1;
      end;
    end;
  end;

  function PrivateBytes(F: Integer): TBytes;
  var
    PBuf: TBytes;
    PLen, K, Size: Integer;
  begin
    // The entries of the Private DICT but Subrs, then Subrs right after it
    PBuf := nil;
    PLen := 0;
    for K := 0 to High(Privs[F]) do
      if Privs[F][K].Op <> 19 then
        CffPutBytes(PBuf, PLen, CffSlice(D, Privs[F][K].Start,
          Privs[F][K].Len));
    if HasLSubrs[F] then
    begin
      Size := PLen + 5 + 1;
      CffPutBytes(PBuf, PLen, CffInt5(Size));
      CffPutByte(PBuf, PLen, 19);
    end;
    SetLength(PBuf, PLen);
    Result := PBuf;
  end;

  function SubrsBytes(const Idx: TCffIndex; const Used: array of Boolean):
    TBytes;
  var
    K, S, L: Integer;
    It: array of TBytes;
  begin
    SetLength(It, Idx.Count);
    for K := 0 to Idx.Count - 1 do
      if Used[K] then
      begin
        CffItem(D, Idx, K, S, L);
        It[K] := CffSlice(D, S, L);
      end
      else
      begin
        SetLength(It[K], 1);
        It[K][0] := 11; // return
      end;
    Result := CffIndexBytes(It);
  end;

  function TopBytes: TBytes;
  var
    TBuf: TBytes;
    TLen: Integer;
    BB: TCffDictEntry;
    K: Integer;
  begin
    TBuf := nil;
    TLen := 0;
    // ROS Adobe-Identity-0 (strings 391 and 392)
    CffPutBytes(TBuf, TLen, CffInt5(391));
    CffPutBytes(TBuf, TLen, CffInt5(392));
    CffPutByte(TBuf, TLen, 139); // 0
    CffPutBytes(TBuf, TLen, CffOp(1230));
    if CffFind(Top, 5, 4, BB) then
    begin
      for K := 0 to 3 do
        CffPutBytes(TBuf, TLen, CffReal(BB.Nums[K]));
      CffPutByte(TBuf, TLen, 5);
    end;
    CffPutBytes(TBuf, TLen, CffInt5(NGlyphs)); // CIDCount
    CffPutBytes(TBuf, TLen, CffOp(1234));
    CffPutBytes(TBuf, TLen, CffInt5(CharsetPos));
    CffPutByte(TBuf, TLen, 15);
    CffPutBytes(TBuf, TLen, CffInt5(FdSelPos));
    CffPutBytes(TBuf, TLen, CffOp(1237));
    CffPutBytes(TBuf, TLen, CffInt5(CsPos));
    CffPutByte(TBuf, TLen, 17);
    CffPutBytes(TBuf, TLen, CffInt5(FdArrPos));
    CffPutBytes(TBuf, TLen, CffOp(1236));
    SetLength(TBuf, TLen);
    Result := TBuf;
  end;

  function FdArrayBytes: TBytes;
  var
    It: array of TBytes;
    K, F, P: Integer;
    FBuf: TBytes;
    FLen: Integer;
  begin
    SetLength(It, Length(FdOrder));
    P := PrivStart;
    for K := 0 to High(FdOrder) do
    begin
      F := FdOrder[K];
      FBuf := nil;
      FLen := 0;
      if WriteMatrix then
        CffPutBytes(FBuf, FLen, CffMatrixBytes(FdMatrix[F]));
      CffPutBytes(FBuf, FLen, CffInt5(Length(PrivB[K])));
      CffPutBytes(FBuf, FLen, CffInt5(P));
      CffPutByte(FBuf, FLen, 18);
      SetLength(FBuf, FLen);
      It[K] := FBuf;
      Inc(P, Length(PrivB[K]) + Length(LSubrB[K]));
    end;
    Result := CffIndexBytes(It);
  end;

begin
  Result := nil;
  try
    CffNeed((Length(D) >= 4) and (D[0] = 1));
    Pos := D[2]; // header size
    NameIdx := CffReadIndex(D, Pos);
    TopIdx := CffReadIndex(D, NameIdx.EndPos);
    StrIdx := CffReadIndex(D, TopIdx.EndPos);
    GSubrIdx := CffReadIndex(D, StrIdx.EndPos);
    CffNeed(TopIdx.Count >= 1);
    CffItem(D, TopIdx, 0, Pos, Len);
    Top := CffParseDict(D, Pos, Len);
    // Type 2 charstrings only
    if CffFind(Top, 1206, 1, E) and (Round(E.Nums[0]) <> 2) then Exit;
    CffNeed(CffFind(Top, 17, 1, E));
    CsIdx := CffReadIndex(D, Round(E.Nums[0]));
    NGlyphs := CsIdx.Count;
    IsCid := CffFind(Top, 1230, 3, E);
    HasTopMatrix := CffMatrixOf(Top, TopMatrix);

    // Font DICTs with their Private DICTs and local subroutines
    if IsCid then
    begin
      CffNeed(CffFind(Top, 1236, 1, E));
      FdIdx := CffReadIndex(D, Round(E.Nums[0]));
      FdCount := FdIdx.Count;
      CffNeed((FdCount >= 1) and (FdCount <= 256));
      SetLength(FdDicts, FdCount);
      for I := 0 to FdCount - 1 do
      begin
        CffItem(D, FdIdx, I, Pos, Len);
        FdDicts[I] := CffParseDict(D, Pos, Len);
      end;
      SetLength(FdSel, NGlyphs);
      CffNeed(CffFind(Top, 1237, 1, E));
      Pos := Round(E.Nums[0]);
      case CffReadOff(D, Pos, 1) of
        0:
          for I := 0 to NGlyphs - 1 do
            FdSel[I] := CffReadOff(D, Pos + 1 + I, 1);
        3:
          begin
            Len := CffReadOff(D, Pos + 1, 2); // ranges
            for I := 0 to Len - 1 do
            begin
              Fd := CffReadOff(D, Pos + 3 + I * 3 + 2, 1);
              for J := CffReadOff(D, Pos + 3 + I * 3, 2) to
                CffReadOff(D, Pos + 3 + (I + 1) * 3, 2) - 1 do
                if J < NGlyphs then
                  FdSel[J] := Fd;
            end;
          end;
      else
        CffNeed(False);
      end;
      for I := 0 to NGlyphs - 1 do
        CffNeed(FdSel[I] < FdCount);
    end
    else
    begin
      FdCount := 1;
      SetLength(FdDicts, 1);
      FdDicts[0] := Top;
      SetLength(FdSel, NGlyphs); // all 0
      if NGlyphs > 0 then
        FillChar(FdSel[0], NGlyphs, 0);
    end;
    SetLength(Privs, FdCount);
    SetLength(PrivPos, FdCount);
    SetLength(LSubrs, FdCount);
    SetLength(HasLSubrs, FdCount);
    SetLength(LUsed, FdCount);
    SetLength(FdMatrix, FdCount);
    WriteMatrix := False;
    for I := 0 to FdCount - 1 do
    begin
      Privs[I] := nil;
      HasLSubrs[I] := False;
      if CffFind(FdDicts[I], 18, 2, E) then
      begin
        PrivPos[I] := Round(E.Nums[1]);
        Privs[I] := CffParseDict(D, PrivPos[I], Round(E.Nums[0]));
        if CffFind(Privs[I], 19, 1, E) then
        begin
          LSubrs[I] := CffReadIndex(D, PrivPos[I] + Round(E.Nums[0]));
          HasLSubrs[I] := LSubrs[I].Count > 0;
          SetLength(LUsed[I], LSubrs[I].Count);
        end;
      end;
      // The matrix FreeType uses for the glyphs of this font DICT
      if IsCid and CffMatrixOf(FdDicts[I], M) then
      begin
        if HasTopMatrix then
          M := CffMultiply(M, TopMatrix);
      end
      else if HasTopMatrix then
        M := TopMatrix
      else
        M := CffDefaultMatrix;
      FdMatrix[I] := M;
      if not CffSameMatrix(M, CffDefaultMatrix) then
        WriteMatrix := True;
    end;
    SetLength(GUsed, GSubrIdx.Count);

    // The subroutines the glyphs call. A subset has the subroutines put
    // in place of their calls (smaller than the subroutines, which are made
    // for all glyphs), unless a subroutine number is not written just
    // before its call; the whole font keeps them
    Desub := not KeepSubrs;
    DesubFail := False;
    SetLength(DesubCs, Length(Glyphs));
    for I := 0 to High(Glyphs) do
    begin
      CffNeed((Glyphs[I] >= 0) and (Glyphs[I] < NGlyphs));
      CurFd := FdSel[Glyphs[I]];
      Sp := 0;
      NStems := 0;
      Ended := False;
      Out := nil;
      OutLen := 0;
      LastNum := -1;
      CffItem(D, CsIdx, Glyphs[I], Pos, Len);
      Exec(Pos, Len, 0);
      if Desub then
      begin
        SetLength(Out, OutLen);
        DesubCs[I] := Out;
      end;
    end;
    if DesubFail then
      Desub := False;

    // The font DICTs of the subset
    SetLength(FdMap, FdCount);
    for I := 0 to FdCount - 1 do
      FdMap[I] := -1;
    for I := 0 to High(Glyphs) do
      FdMap[FdSel[Glyphs[I]]] := 0;
    FdOrder := nil;
    for I := 0 to FdCount - 1 do
      if FdMap[I] = 0 then
      begin
        FdMap[I] := Length(FdOrder);
        SetLength(FdOrder, Length(FdOrder) + 1);
        FdOrder[High(FdOrder)] := I;
      end;

    // Parts
    HeaderB := TBytes.Create(1, 0, 4, 4);
    NameB := CffIndexBytes([TBytes(TEncoding.ASCII.GetBytes(string(FontName)))]);
    StrB := CffIndexBytes([TBytes(TEncoding.ASCII.GetBytes('Adobe')),
      TBytes(TEncoding.ASCII.GetBytes('Identity'))]);
    if Desub then
    begin
      GSubrB := CffIndexBytes([]);
      for I := 0 to FdCount - 1 do
        HasLSubrs[I] := False;
    end
    else
      GSubrB := SubrsBytes(GSubrIdx, GUsed);
    // charset format 0: the CID of each glyph but glyph 0
    Buf := nil;
    BufLen := 0;
    CffPutByte(Buf, BufLen, 0);
    for I := 1 to High(Glyphs) do
    begin
      CffPutByte(Buf, BufLen, Byte(Glyphs[I] shr 8));
      CffPutByte(Buf, BufLen, Byte(Glyphs[I]));
    end;
    SetLength(Buf, BufLen);
    CharsetB := Buf;
    // FDSelect format 0
    Buf := nil;
    BufLen := 0;
    CffPutByte(Buf, BufLen, 0);
    for I := 0 to High(Glyphs) do
      CffPutByte(Buf, BufLen, FdMap[FdSel[Glyphs[I]]]);
    SetLength(Buf, BufLen);
    FdSelB := Buf;
    SetLength(Items, Length(Glyphs));
    for I := 0 to High(Glyphs) do
      if Desub then
        Items[I] := DesubCs[I]
      else
      begin
        CffItem(D, CsIdx, Glyphs[I], Pos, Len);
        Items[I] := CffSlice(D, Pos, Len);
      end;
    DesubCs := nil;
    CsB := CffIndexBytes(Items);
    Items := nil;
    SetLength(PrivB, Length(FdOrder));
    SetLength(LSubrB, Length(FdOrder));
    for I := 0 to High(FdOrder) do
    begin
      PrivB[I] := PrivateBytes(FdOrder[I]);
      if HasLSubrs[FdOrder[I]] then
        LSubrB[I] := SubrsBytes(LSubrs[FdOrder[I]], LUsed[FdOrder[I]])
      else
        LSubrB[I] := nil;
    end;

    // Layout: the Top DICT and the FDArray have fixed sizes (5-byte
    // offsets), so they are made once with zero offsets for the sizes
    CharsetPos := 0; FdSelPos := 0; CsPos := 0; FdArrPos := 0; PrivStart := 0;
    TopB := CffIndexBytes([TopBytes]);
    CharsetPos := Length(HeaderB) + Length(NameB) + Length(TopB) +
      Length(StrB) + Length(GSubrB);
    FdSelPos := CharsetPos + Length(CharsetB);
    CsPos := FdSelPos + Length(FdSelB);
    FdArrPos := CsPos + Length(CsB);
    FdArrB := FdArrayBytes;
    PrivStart := FdArrPos + Length(FdArrB);
    FdArrB := FdArrayBytes;
    TopB := CffIndexBytes([TopBytes]);

    Buf := nil;
    BufLen := 0;
    CffPutBytes(Buf, BufLen, HeaderB);
    CffPutBytes(Buf, BufLen, NameB);
    CffPutBytes(Buf, BufLen, TopB);
    CffPutBytes(Buf, BufLen, StrB);
    CffPutBytes(Buf, BufLen, GSubrB);
    CffPutBytes(Buf, BufLen, CharsetB);
    CffPutBytes(Buf, BufLen, FdSelB);
    CffPutBytes(Buf, BufLen, CsB);
    CffPutBytes(Buf, BufLen, FdArrB);
    for I := 0 to High(FdOrder) do
    begin
      CffPutBytes(Buf, BufLen, PrivB[I]);
      CffPutBytes(Buf, BufLen, LSubrB[I]);
    end;
    SetLength(Buf, BufLen);
    Result := Buf;
  except
    on ECffError do
      Result := nil;
  end;
end;

function TPixieTrueTypeFont.HasCffOutlines: Boolean;
var
  Off, Len: UInt32;
begin
  Result := (FGlyfOffset = 0) and FindTable('CFF ', Off, Len);
end;

function TPixieTrueTypeFont.BuildCffSubset(UsedGlyphs: TPixieGlyphMap;
  AllGlyphs: Boolean; const FontName: AnsiString): TBytes;
var
  Off, Len: UInt32;
  Cff: TBytes;
  Glyphs: array of Integer;
  Pair: TPair<UInt16, UInt32>;
  L: TList<Integer>;
  I: Integer;
begin
  Result := nil;
  if not HasCffOutlines then Exit;
  FindTable('CFF ', Off, Len);
  if Off + Len > UInt32(Length(FData)) then Exit;
  SetLength(Cff, Len);
  if Len > 0 then
    Move(FData[Off], Cff[0], Len);
  L := TList<Integer>.Create;
  try
    if AllGlyphs then
      for I := 0 to FNumGlyphs - 1 do
        L.Add(I)
    else
    begin
      L.Add(0);
      for Pair in UsedGlyphs do
        if (Pair.Key <> 0) and (Pair.Key < FNumGlyphs) then
          L.Add(Pair.Key);
      L.Sort;
    end;
    SetLength(Glyphs, L.Count);
    for I := 0 to L.Count - 1 do
      Glyphs[I] := L[I];
  finally
    L.Free;
  end;
  Result := PixieBuildCffSubset(Cff, Glyphs, FontName, AllGlyphs);
end;

function TPixieTrueTypeFont.BuildSubsetFont(
  UsedGlyphs: TPixieGlyphMap): TBytes;
var
  GlyphSet: TPixieGlyphIdSet;
  Pair: TPair<UInt16, UInt32>;
  GlyfStream, LocaStream: TMemoryStream;
  GlyfOff, GlyfLen, LocaPos: UInt32;
  I: Integer;
  PadByte: Byte;
  GlyfData, LocaData: TBytes;
  CmapData: TBytes;
  HeadData: TBytes;
  PostData: TBytes;
  TableTags: array of AnsiString;
  TableDatas: array of TBytes;
  TblOff, TblLen: UInt32;
  NumTables: Integer;

  procedure AddTable(const Tag: AnsiString; const Data: TBytes);
  begin
    if NumTables >= Length(TableTags) then
    begin
      SetLength(TableTags, NumTables + 8);
      SetLength(TableDatas, NumTables + 8);
    end;
    TableTags[NumTables] := Tag;
    TableDatas[NumTables] := Data;
    Inc(NumTables);
  end;

  procedure CopyOrigTable(const Tag: AnsiString);
  var
    Buf: TBytes;
  begin
    if FindTable(Tag, TblOff, TblLen) and (TblLen > 0) then
    begin
      SetLength(Buf, TblLen);
      Move(FData[TblOff], Buf[0], TblLen);
      AddTable(Tag, Buf);
    end;
  end;

begin
  // Fallback: if loca/glyf not available (CFF font), return full data
  if (FLocaOffset = 0) or (FGlyfOffset = 0) then
    Exit(GetFullData);

  // 1. Expand used glyph set with composites
  GlyphSet := TPixieGlyphIdSet.Create;
  try
    // Always include .notdef (glyph 0)
    GlyphSet.Add(0, True);
    for Pair in UsedGlyphs do
      CollectCompositeGlyphs(Pair.Key, GlyphSet, 0);

    // Verify all requested glyphs have data in the original font.
    // If any are missing, fall back to full font (don't subset).
    for Pair in UsedGlyphs do
    begin
      if not GlyphSet.ContainsKey(Pair.Key) then
        Exit(GetFullData);
      if not GetGlyphDataRange(Pair.Key, GlyfOff, GlyfLen) then
      begin
        // Glyph has metrics but no outline (e.g. space) — that's OK.
        // But if the glyph should have outline data, something is wrong.
        // We can't distinguish, so just verify it's in the set.
      end;
    end;

    // 2. Build new glyf and loca tables
    GlyfStream := TMemoryStream.Create;
    LocaStream := TMemoryStream.Create;
    try
      for I := 0 to FNumGlyphs - 1 do
      begin
        // Write loca entry (long format, UInt32)
        LocaPos := UInt32(GlyfStream.Size);
        WriteU32BE(LocaStream, LocaPos);

        if GlyphSet.ContainsKey(UInt16(I)) and
           GetGlyphDataRange(UInt16(I), GlyfOff, GlyfLen) and
           (GlyfOff + GlyfLen <= UInt32(Length(FData))) then
        begin
          // Copy glyph data
          GlyfStream.Write(FData[GlyfOff], GlyfLen);
          // Pad to 4-byte boundary for loca long format alignment
          PadByte := 0;
          while (GlyfStream.Size and 3) <> 0 do
            GlyfStream.Write(PadByte, 1);
        end;
        // else: unused glyph — loca[i] == loca[i+1] means zero-length
      end;
      // Final loca entry (points past end of glyf)
      WriteU32BE(LocaStream, UInt32(GlyfStream.Size));

      SetLength(GlyfData, GlyfStream.Size);
      if GlyfStream.Size > 0 then
      begin
        GlyfStream.Position := 0;
        GlyfStream.Read(GlyfData[0], Length(GlyfData));
      end;

      SetLength(LocaData, LocaStream.Size);
      if LocaStream.Size > 0 then
      begin
        LocaStream.Position := 0;
        LocaStream.Read(LocaData[0], Length(LocaData));
      end;
    finally
      LocaStream.Free;
      GlyfStream.Free;
    end;
  finally
    GlyphSet.Free;
  end;

  // 3. Build minimal cmap for used codepoints
  CmapData := BuildSubsetCmap(UsedGlyphs);

  // 4. Copy head table and patch indexToLocFormat to 1 (long)
  if FindTable('head', TblOff, TblLen) and (TblLen >= 54) then
  begin
    SetLength(HeadData, TblLen);
    Move(FData[TblOff], HeadData[0], TblLen);
    // Patch indexToLocFormat at offset 50 to 1 (long format)
    HeadData[50] := 0;
    HeadData[51] := 1;
    // Clear checksumAdjustment at offset 8
    HeadData[8] := 0;
    HeadData[9] := 0;
    HeadData[10] := 0;
    HeadData[11] := 0;
  end
  else
    Exit(GetFullData);

  // 5. Assemble tables
  NumTables := 0;
  SetLength(TableTags, 16);
  SetLength(TableDatas, 16);

  AddTable('cmap', CmapData);
  AddTable('glyf', GlyfData);
  AddTable('head', HeadData);
  CopyOrigTable('hhea');
  CopyOrigTable('hmtx');
  AddTable('loca', LocaData);
  CopyOrigTable('maxp');
  CopyOrigTable('name');
  CopyOrigTable('OS/2');
  // post: its header only, as format 3 (no glyph names). A PDF does not need
  // the names, and those of every glyph of the font (format 2) made most of
  // a subset (Twemoji Mozilla: 287 KB of 371 KB for one glyph)
  if FindTable('post', TblOff, TblLen) and (TblLen >= 32) then
  begin
    SetLength(PostData, 32);
    Move(FData[TblOff], PostData[0], 32);
    PostData[0] := 0;
    PostData[1] := 3;
    PostData[2] := 0;
    PostData[3] := 0;
    AddTable('post', PostData);
  end;

  SetLength(TableTags, NumTables);
  SetLength(TableDatas, NumTables);

  Result := AssembleTtfFile(TableTags, TableDatas);
end;

// ---------------------------------------------------------------------------
// Font file discovery
// ---------------------------------------------------------------------------

{$IFDEF MSWINDOWS}
function NormalizeFamilyName(const Name: string): string;
begin
  Result := LowerCase(Trim(Name));
end;

function MatchFontEntry(const EntryName, Family: string;
  Weight: Integer; Italic: Boolean): Integer;
var
  Lower, FamilyLower: string;
  Score: Integer;
  IsBold, IsItalic: Boolean;
begin
  // Score: higher = better match. 0 = no match.
  Result := 0;
  Lower := LowerCase(EntryName);
  FamilyLower := LowerCase(Family);

  // Entry must start with the family name
  if Pos(FamilyLower, Lower) <> 1 then Exit;

  Score := 1;
  IsBold := (Pos('bold', Lower) > Length(FamilyLower));
  IsItalic := (Pos('italic', Lower) > 0) or (Pos('oblique', Lower) > 0);

  // Match italic
  if Italic = IsItalic then
    Inc(Score, 10)
  else
    Dec(Score, 5);

  // Match weight
  if Weight >= 700 then
  begin
    if IsBold then Inc(Score, 10) else Dec(Score, 5);
  end
  else
  begin
    if not IsBold then Inc(Score, 10) else Dec(Score, 5);
  end;

  // Prefer entries that are exactly the family + style, not substrings
  if Length(Lower) < Length(FamilyLower) + 20 then
    Inc(Score, 2);

  Result := Score;
end;

function PixieFindFontFileWindows(const Family: string;
  Weight: Integer; Italic: Boolean): string;
var
  Reg: TRegistry;
  ValueNames: TStringList;
  I, Score, BestScore: Integer;
  BestFile, FileName, FontDir: string;
begin
  Result := '';
  FontDir := GetEnvironmentVariable('SystemRoot') + '\Fonts\';

  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_LOCAL_MACHINE;
    if not Reg.OpenKeyReadOnly(
      'SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts') then Exit;

    ValueNames := TStringList.Create;
    try
      Reg.GetValueNames(ValueNames);
      BestScore := 0;
      BestFile := '';

      for I := 0 to ValueNames.Count - 1 do
      begin
        Score := MatchFontEntry(ValueNames[I], Family, Weight, Italic);
        if Score > BestScore then
        begin
          BestScore := Score;
          FileName := Reg.ReadString(ValueNames[I]);
          // If not an absolute path, prepend Windows font dir
          if (Length(FileName) < 2) or (FileName[2] <> ':') then
            FileName := FontDir + FileName;
          BestFile := FileName;
        end;
      end;

      if (BestFile <> '') and FileExists(BestFile) then
        Result := BestFile;
    finally
      ValueNames.Free;
    end;
  finally
    Reg.Free;
  end;
end;
{$ENDIF}

{$IF DEFINED(LINUX) OR DEFINED(DARWIN)}
function PixieFontDirs: TArray<string>;
begin
  {$IFDEF LINUX}
  Result := TArray<string>.Create(
    '/usr/share/fonts',
    '/usr/local/share/fonts',
    ExpandFileName('~/.local/share/fonts'));
  {$ENDIF}
  {$IFDEF DARWIN}
  Result := TArray<string>.Create(
    '/System/Library/Fonts',
    '/System/Library/Fonts/Supplemental',
    '/Library/Fonts',
    ExpandFileName('~/Library/Fonts'));
  {$ENDIF}
end;

// Reads the family, weight and italic flag of every font file in Dirs
// (and their subfolders), in folder order
function CollectFontFiles(const Dirs: array of string): TArray<TPixieFontFileEntry>;
var
  I, Count: Integer;
  Entries: TArray<TPixieFontFileEntry>;

  procedure ScanDir(const Dir: string);
  var
    SR: TSearchRec;
    FullPath, Ext: string;
    Font: TPixieTrueTypeFont;
  begin
    if not DirectoryExists(Dir) then Exit;

    if FindFirst(Dir + '/*', faAnyFile, SR) = 0 then
    try
      repeat
        if (SR.Name = '.') or (SR.Name = '..') then Continue;
        FullPath := Dir + '/' + SR.Name;
        if (SR.Attr and faDirectory) <> 0 then
        begin
          ScanDir(FullPath);
          Continue;
        end;

        Ext := LowerCase(ExtractFileExt(SR.Name));
        if (Ext <> '.ttf') and (Ext <> '.otf') and (Ext <> '.ttc') then Continue;

        Font := TPixieTrueTypeFont.Create;
        try
          if Font.LoadInfoFromFile(FullPath) then
          begin
            if Count = Length(Entries) then
              SetLength(Entries, Count * 2 + 64);
            Entries[Count].Path := FullPath;
            Entries[Count].Family := LowerCase(Font.FamilyName);
            Entries[Count].Weight := Font.WeightClass;
            Entries[Count].Italic := (Font.FsSelection and 1) <> 0;
            Inc(Count);
          end;
        finally
          Font.Free;
        end;
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
  end;

begin
  Entries := nil;
  Count := 0;
  for I := Low(Dirs) to High(Dirs) do
    ScanDir(Dirs[I]);
  SetLength(Entries, Count);
  Result := Entries;
end;

// The best file of Family: the first with the highest score
function BestFontFile(const Entries: TArray<TPixieFontFileEntry>;
  const Family: string; Weight: Integer; Italic: Boolean): string;
var
  I, Score, BestScore: Integer;
  LowFamily: string;
begin
  Result := '';
  BestScore := 0;
  LowFamily := LowerCase(Family);
  for I := 0 to High(Entries) do
    if Entries[I].Family = LowFamily then
    begin
      Score := 1;
      // Check weight
      if Abs(Entries[I].Weight - Weight) < 100 then
        Inc(Score, 10);
      // Check italic
      if Italic = Entries[I].Italic then
        Inc(Score, 10);
      if Score > BestScore then
      begin
        BestScore := Score;
        Result := Entries[I].Path;
      end;
    end;
end;
{$ENDIF}

// ---------------------------------------------------------------------------
// TPixieFontFileIndex
// ---------------------------------------------------------------------------

constructor TPixieFontFileIndex.Create;
begin
  inherited Create;
  FResults := TDictionary<string, string>.Create;
end;

destructor TPixieFontFileIndex.Destroy;
begin
  FResults.Free;
  inherited;
end;

function TPixieFontFileIndex.Find(const Family: string; Weight: Integer;
  Italic: Boolean): string;
var
  Key: string;
begin
  Key := LowerCase(Family) + ':' + IntToStr(Weight) + ':' +
    IntToStr(Ord(Italic));
  if FResults.TryGetValue(Key, Result) then
    Exit;
  {$IF DEFINED(LINUX) OR DEFINED(DARWIN)}
  if not FScanned then
  begin
    FEntries := CollectFontFiles(PixieFontDirs);
    FScanned := True;
  end;
  Result := BestFontFile(FEntries, Family, Weight, Italic);
  {$ELSE}
  Result := PixieFindFontFile(Family, Weight, Italic);
  {$ENDIF}
  FResults.Add(Key, Result);
end;

function PixieFindFontFile(const Family: string;
  Weight: Integer; Italic: Boolean): string;
begin
  {$IFDEF MSWINDOWS}
  Result := PixieFindFontFileWindows(Family, Weight, Italic);
  {$ENDIF}
  {$IF DEFINED(LINUX) OR DEFINED(DARWIN)}
  Result := BestFontFile(CollectFontFiles(PixieFontDirs), Family, Weight,
    Italic);
  {$ENDIF}
end;

end.
