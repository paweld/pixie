unit Pixie.FontDescription;

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

interface

uses
  SysUtils, Pixie.Types, Pixie.CssLength, Pixie.WebColor;

type
  { TPixieFontDescription }
  TPixieFontDescription = record
    Family: string;
    Size: TPixiePixel;
    Style: TPixieFontStyle;
    Variant: TPixieFontVariant;
    Weight: Integer;
    DecorationLine: Integer;
    DecorationThickness: TPixieCssLength;
    DecorationStyle: TPixieTextDecorationStyle;
    DecorationColor: TPixieWebColor;
    EmphasisStyle: string;
    EmphasisColor: TPixieWebColor;
    EmphasisPosition: Integer;
    procedure Init;
    function Hash: string;
  end;

// Splits a CSS font-family list (e.g. "Consolas, monospace") into
// individual names, maps generic families to platform fonts, and
// calls CheckFont for each until one succeeds. Returns the resolved
// name, or the platform default if nothing matched.
// The list may end with PixieDefaultFamilySeparator and the families of
// the default font of the document: they are taken only if the platform
// has no family before it, as browsers take their standard font.
type
  TPixieFontCheckFunc = function(const Name: string): Boolean;

const
  // Not a character of a CSS font-family value (it ends the declaration)
  PixieDefaultFamilySeparator = ';';

function PixieResolveFontFamily(const CssFamily: string;
  CheckFont: TPixieFontCheckFunc): string;

type
  TPixieStringArray = array of string;
  TPixieUInt32Array = array of UInt32;

// All the families of a CSS font-family list the platform has, in the
// order of the list, each once (generic and legacy names mapped as by
// PixieResolveFontFamily); the platform default if none of them.
function PixieResolveFontFamilies(const CssFamily: string;
  CheckFont: TPixieFontCheckFunc): TPixieStringArray;

// Emoji presentation (UTS #51). A browser draws an emoji presentation
// sequence (a character of emoji presentation, one followed by U+FE0F, a
// keycap, a flag, a character with a skin tone, a ZWJ sequence) in a
// colour font, and a character of text presentation (default text
// presentation, or followed by U+FE0E) in a font of text, whatever font
// the text system would take for it. The canvases whose text system does
// not do this itself (DirectWrite) set the family of such runs.
type
  TPixiePresentationRun = record
    Start, Len: Integer;  // UTF-16 code units, Start counted from 0
    Base: UInt32;         // first character of the run
    Emoji: Boolean;       // emoji presentation, else text presentation
  end;
  TPixiePresentationRuns = array of TPixiePresentationRun;

  // Whether family Index of the list of a font (0: the family of the font)
  // has the character, and whether its font has colour glyphs
  TPixieFamilyProbe = function(Index: Integer; Codepoint: UInt32;
    out Color: Boolean): Boolean of object;

// The runs of emoji and text presentation of a text, in order
function PixiePresentationRuns(
  const Text: UnicodeString): TPixiePresentationRuns;

// The family of the list a run starting with Codepoint is drawn in: -1 the
// family of the font (it has the character, in colour for an emoji run),
// else the first other family that has it in colour (emoji) or not in
// colour (text); -1 if there is none. The list of a font: its family, the
// other families of its CSS list, then the emoji and symbol fonts of the
// system.
function PixiePresentationFamily(Emoji: Boolean; Codepoint: UInt32;
  Count: Integer; Probe: TPixieFamilyProbe): Integer;

// Font fallback through the CSS font-family list, as browsers do it: a
// character the first family of the list has not is drawn in the first
// later family that has it (a font of @font-face too), and only then in a
// fallback font of the system. The text systems of Pango and Qt fall back
// to the fonts of the system after the first family, and Pango draws text
// of emoji presentation in the emoji font of the system whatever the
// family, so the canvases set the family of these runs themselves.
type
  TPixieFamilyRun = record
    Start, Len: Integer;  // bytes of the UTF-8 text, Start counted from 0
    Family: Integer;      // index in the list
    Emoji: Boolean;       // a run of emoji presentation
    // A character of emoji or text presentation: the text system may take
    // another font for it (Pango takes the emoji font for emoji and no
    // colour font for text), so the canvas sets the font of the family
    SetFont: Boolean;
  end;
  TPixieFamilyRuns = array of TPixieFamilyRun;

  // Whether the font of family Index has the variation sequence of
  // Codepoint and Selector (a cmap subtable of format 14)
  TPixieVariationProbe = function(Index: Integer;
    Codepoint, Selector: UInt32): Boolean of object;
  // The family of the font fallback of the system for a character no
  // family of the list draws (Color: of emoji presentation, else of text
  // presentation or none), -1 that of the text system
  TPixieFallbackProbe = function(Codepoint: UInt32;
    Color: Boolean): Integer of object;

// The runs of a UTF-8 text that a family of the list draws, other than
// the font of the first family would (Count: the number of families of the
// list, Probe: as for PixiePresentationFamily, index 0 is the first
// family). As browsers choose: a character of emoji or text presentation
// is drawn in the first family that has it; with U+FE0F the font must have
// colour glyphs, with U+FE0E it must have none, unless it has the
// variation sequence (Variation). With U+FE0F and no such family it is
// drawn in family EmojiFamily (the emoji fonts of the system, -1 none).
// Another character the first family has not is drawn in the first later
// family that has it. A character no family has is drawn in the family of
// Fallback. Characters the first family draws as the text system would,
// or no family has, are in no run; combining marks, joiners and selectors
// stay with the character before them.
function PixieFamilyRuns(const Text: string; Count: Integer;
  Probe: TPixieFamilyProbe; Variation: TPixieVariationProbe = nil;
  EmojiFamily: Integer = -1;
  Fallback: TPixieFallbackProbe = nil): TPixieFamilyRuns;
// The same for a UTF-16 text: Start and Len of the runs in UTF-16 code
// units, counted from 0 (the canvases of DirectWrite)
function PixieFamilyRunsW(const Text: UnicodeString; Count: Integer;
  Probe: TPixieFamilyProbe; Variation: TPixieVariationProbe = nil;
  EmojiFamily: Integer = -1;
  Fallback: TPixieFallbackProbe = nil): TPixieFamilyRuns;

// A character of emoji presentation or of text presentation that has an
// emoji presentation too (UTS #51), drawn by PixiePresentationRuns
function PixieIsEmojiChar(C: UInt32): Boolean;

type
  TPixieCharTest = function(Codepoint: UInt32): Boolean of object;

// How many of the characters of PixieIsEmojiChar a font has (Has): of the
// fonts that have a character, the one of emoji or symbols has the most
function PixieEmojiCoverage(Has: TPixieCharTest): Integer;

type
  // What the probes of PixieFamilyRuns need to know of a font, from its
  // tables, where the text system gives the tables but not the answers
  // (DirectWrite): whether it has colour glyphs the canvas draws in
  // colour, which glyphs are only colour layers it does not draw (a
  // character of such a glyph is not in the font: the canvas would draw
  // nothing) and its variation sequences (cmap format 14)
  TPixieFontTables = record
    Colr, Head, Loca: TBytes;
    Variations: TPixieUInt32Array;  // selector, first, last
    Bitmaps: Boolean;
    ColorLevel: Integer;
    // Colr, Head, Loca: the tables (empty if none; Head and Loca needed
    // with Colr only); ABitmaps: the font has colour glyphs the canvas
    // draws (bitmaps: CBDT, sbix, SVG); AColorLevel: the layers (COLR) the
    // canvas draws in colour: -1 none, 0 version 0, 1 versions 0 and 1
    procedure Init(const AColr, AHead, ALoca: TBytes; ABitmaps: Boolean;
      AColorLevel: Integer);
    // The variation sequences of the cmap table, for HasVariation
    procedure ReadVariations(const Cmap: TBytes);
    function Color: Boolean;
    // The glyph is a base glyph of colour layers the canvas does not draw,
    // with no outline of its own (glyf)
    function Blank(Glyph: Cardinal): Boolean;
    function HasVariation(Codepoint, Selector: UInt32): Boolean;
  end;

{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
type
  // The families of a CSS list as fontconfig has them (Linux: the fonts of
  // the system and the fonts of @font-face, which the canvases add to the
  // configuration as application fonts): for each family the font
  // fontconfig matches for it, with its characters and whether it has
  // colour glyphs. A later family of the list is there only when that font
  // is of the family itself or of a family fontconfig puts in its place
  // with a strong binding (an alias such as Arial for Liberation Sans), as
  // a browser takes only the families the system has; a family of
  // @font-face is its font. A font has colour glyphs when it has a table
  // of colour glyphs the canvas draws in colour: bitmaps (CBDT, sbix)
  // always, layers (COLR) by ColorLevel. A character whose glyph is only
  // layers the canvas does not draw (no outline of its own) is not in the
  // font. After the families of the list come the emoji fonts of the
  // system (EmojiFamily), for the characters with U+FE0F no family of the
  // list draws in colour, then, when there are fonts of @font-face, the
  // families of the font fallback of the system without them, as a
  // browser falls back (else the text system could take them).
  TPixieFcFamilies = class
  private
    FConfig: Pointer;
    FNames: TPixieStringArray;
    FWeight: Integer;
    FItalic: Boolean;
    FColorLevel: Integer;
    FState: array of Integer;   // 0: not looked up, 1: there, -1: not
    FCharSets: array of Pointer;
    FColor: array of Boolean;
    FFontFamilies: TPixieStringArray;
    FFiles: TPixieStringArray;
    FFaces: array of Integer;
    FBlank: array of TPixieUInt32Array;  // sorted, see above
    FVarState: array of Boolean;
    FVars: array of TPixieUInt32Array;   // selector, first, last
    FEmoji: Integer;
    FAppFiles: TPixieStringArray;
    FFallbacks: Pointer;  // the fonts of the system, sorted (FcFontSort)
    FFallbackDone: Boolean;
    procedure Lookup(Index: Integer);
    function AddFamily(Pattern: Pointer): Integer;
  public
    // Config: the fontconfig configuration (nil: the current one);
    // ColorLevel: the layers of colour glyphs (COLR) the canvas draws in
    // colour: -1 none, 0 version 0, 1 versions 0 and 1
    constructor Create(Config: Pointer; const Names: TPixieStringArray;
      Weight: Integer; Italic: Boolean; ColorLevel: Integer);
    destructor Destroy; override;
    function Probe(Index: Integer; Codepoint: UInt32;
      out Color: Boolean): Boolean;
    function Variation(Index: Integer; Codepoint, Selector: UInt32): Boolean;
    function Fallback(Codepoint: UInt32; Color: Boolean): Integer;
    function Runs(const Text: string): TPixieFamilyRuns;
    property EmojiFamily: Integer read FEmoji;
    function Count: Integer;
    // The first family name of the font of family Index, as fontconfig has
    // it: the name Qt's font database knows the font by (a font of several
    // family names is there by the first one); Names[Index] if not known
    function FontFamily(Index: Integer): string;
    property Names: TPixieStringArray read FNames;
  end;

// False where fontconfig cannot be loaded
function PixieFontconfigAvailable: Boolean;
// True if the system has a font of family Name, as a browser counts it:
// fontconfig gives for it a font of that family or of a family it puts in
// its place with a strong binding (a metric compatible alias); a font of
// some other family it falls back to does not count. A generic family is
// always there. Config: the fontconfig configuration (nil: the current one)
function PixieFcHasFamily(Config: Pointer; const Name: string): Boolean;
// The lines of normal line height of the font fontconfig gives for a family
// the system has (PixieFcHasFamily), of a weight and style, at Size pixels,
// as Firefox has them on Linux: the ascent and the descent of the font
// (hhea, or OS/2 with USE_TYPO_METRICS) rounded up, the height the greater
// of their sum and the rounded height with the line gap. False if the
// system has not the family or the font has no such tables.
function PixieFcLineMetrics(Config: Pointer; const Family: string;
  Weight: Integer; Italic: Boolean; Size: Double;
  out Ascent, Descent, Height: Double): Boolean;
{$ENDIF}

{$IFDEF DARWIN}
const
  // The colour glyphs of layers (COLR) Core Text draws in colour: version 0
  PixieCTColorLevel = 0;

type
  // The families of a CSS list as Core Text draws them (macOS), each a Core
  // Text font (CTFontRef) of the size, weight and style of the text, nil
  // where the system has not the family; after them the emoji font of the
  // system (EmojiFamily), for the characters with U+FE0F no family of the
  // list draws in colour. A font has colour glyphs when it has a table of
  // colour glyphs Core Text draws (sbix, SVG, COLR up to
  // PixieCTColorLevel). In a font with other colour glyphs (CBDT, later
  // versions of COLR) a character whose glyph has no outline is not in the
  // font. The font fallback of Core Text does not take the fonts of
  // @font-face (they are not registered with it).
  TPixieCTFamilies = class
  private
    FNames: TPixieStringArray;
    FFonts: array of Pointer;
    FColor: array of Integer;  // 0: not looked at, 1: colour, 2: none,
                               // 3: colour glyphs Core Text does not draw
    FVarState: array of Boolean;
    FVars: array of TPixieUInt32Array;  // selector, first, last
    FEmoji: Integer;
    procedure Inspect(Index: Integer);
  public
    // Fonts: the CTFontRef of each of Names (nil: not there); the list
    // keeps a reference of its own to each
    constructor Create(const Names: TPixieStringArray;
      const Fonts: array of Pointer);
    destructor Destroy; override;
    function Probe(Index: Integer; Codepoint: UInt32;
      out Color: Boolean): Boolean;
    function Variation(Index: Integer; Codepoint, Selector: UInt32): Boolean;
    function Runs(const Text: string): TPixieFamilyRuns;
    function Count: Integer;
    // The CTFontRef of family Index, nil if the system has not the family
    function Font(Index: Integer): Pointer;
    property EmojiFamily: Integer read FEmoji;
    property Names: TPixieStringArray read FNames;
  end;

// Whether the system has the font family Name, by the family, full or
// PostScript name of the font Core Text gives for it (Core Text gives a
// font for any name). A name starting with a dot is a font of the system
// Core Text alone knows (.AppleSystemUIFont): there.
function PixieCTSystemHasFamily(const Name: string): Boolean;

// The attributed string (CFAttributedStringRef) of the UTF-8 text with the
// font of each run of the list (TPixieCTFamilies.Runs) set on it: Str
// itself if no run is there, else a copy (Str is released)
function PixieCTApplyFamilies(Str: Pointer; const Text: string;
  List: TPixieCTFamilies): Pointer;
{$ENDIF}

// A font whose glyphs are only colour bitmaps (CBDT, sbix), with no glyf
// or CFF outlines, given empty outlines (glyf, loca) and a cmap subtable
// of format 4: DirectWrite and GDI take such a font only with all three
// (as the "Windows compatible" build of Noto Color Emoji has them).
// False: the font needs no change (Patched is nil).
function PixieAddEmptyOutlines(Data: Pointer; Size: Integer;
  out Patched: TBytes): Boolean;

// Returns True if a CSS font-family list is the generic "monospace" keyword
// alone. Used by the CSS cascade to replicate Chrome's quirk where keyword
// font sizes resolve against a 13px base in a monospace context.
function PixieFontFamilyIsMonospace(const CssFamily: string): Boolean;

const
  PixieSmallCapsScale = 0.8;

implementation

{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
uses
  Classes, dynlibs, Math;
{$ENDIF}
{$IFDEF DARWIN}
uses
  MacOSAll;
{$ENDIF}

{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
function PixieFcGenericFamily(const Name: string): string; forward;
{$ENDIF}

function MapGenericFamily(const Name: string): string;
var
  Lower: string;
begin
  Lower := LowerCase(Name);
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
  // As Firefox takes them: the family fontconfig gives for the generic
  // name, by the settings of the system
  if (Lower = 'serif') or (Lower = 'sans-serif') or
     (Lower = 'monospace') or (Lower = 'cursive') or
     (Lower = 'fantasy') or (Lower = 'system-ui') then
  begin
    Result := PixieFcGenericFamily(Lower);
    if Result <> '' then Exit;
  end;
  {$ENDIF}
  {$IFDEF MSWINDOWS}
  if Lower = 'monospace' then Exit('Consolas');
  if Lower = 'sans-serif' then Exit('Segoe UI');
  if Lower = 'serif' then Exit('Times New Roman');
  if Lower = 'cursive' then Exit('Comic Sans MS');
  if Lower = 'fantasy' then Exit('Impact');
  if Lower = 'system-ui' then Exit('Segoe UI');
  {$ENDIF}
  {$IFDEF DARWIN}
  if Lower = 'monospace' then Exit('Menlo');
  if Lower = 'sans-serif' then Exit('Helvetica');
  if Lower = 'serif' then Exit('Times');
  if Lower = 'cursive' then Exit('Apple Chancery');
  if Lower = 'fantasy' then Exit('Papyrus');
  if Lower = 'system-ui' then Exit('.AppleSystemUIFont');
  {$ENDIF}
  {$IF DEFINED(LINUX)}
  // Without fontconfig
  if Lower = 'monospace' then Exit('DejaVu Sans Mono');
  if Lower = 'sans-serif' then Exit('DejaVu Sans');
  if Lower = 'serif' then Exit('DejaVu Serif');
  if Lower = 'cursive' then Exit('DejaVu Sans');
  if Lower = 'fantasy' then Exit('DejaVu Sans');
  if Lower = 'system-ui' then Exit('DejaVu Sans');
  {$ENDIF}
  Result := Name;
end;

// Maps legacy bitmap font names to their TrueType equivalents on
// Windows. DirectWrite does not support bitmap .fon fonts, so names
// like "Courier" and "MS Sans Serif" are invisible to it. Both
// Chromium (AlternateFamilyName) and Firefox (sDirectWriteSubs)
// carry the same mappings. macOS and Linux need no aliases: CoreText
// finds the real fonts, and fontconfig handles substitution via
// 30-metric-aliases.conf.
function MapLegacyAlias(const Name: string): string;
{$IFDEF MSWINDOWS}
var
  Lower: string;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  Lower := LowerCase(Name);
  if Lower = 'courier' then Exit('Courier New');
  if Lower = 'helvetica' then Exit('Arial');
  if Lower = 'times' then Exit('Times New Roman');
  if Lower = 'ms sans serif' then Exit('Microsoft Sans Serif');
  if Lower = 'ms serif' then Exit('Times New Roman');
  {$ENDIF}
  Result := '';
end;

// The first family of a list the platform has, '' if none
function FindListFamily(const CssFamily: string;
  CheckFont: TPixieFontCheckFunc): string;
var
  I, Start, Len, Count: Integer;
  Part, Mapped: string;
  Parts: array of string;
begin
  // Split on commas
  Len := Length(CssFamily);
  Count := 1;
  for I := 1 to Len do
    if CssFamily[I] = ',' then Inc(Count);
  SetLength(Parts, Count);
  Count := 0;
  Start := 1;
  for I := 1 to Len + 1 do
    if (I > Len) or (CssFamily[I] = ',') then
    begin
      Part := Trim(Copy(CssFamily, Start, I - Start));
      // Strip quotes
      if (Length(Part) >= 2) and
         ((Part[1] = '''') or (Part[1] = '"')) then
        Part := Copy(Part, 2, Length(Part) - 2);
      Parts[Count] := Part;
      Inc(Count);
      Start := I + 1;
    end;

  // Try each family
  for I := 0 to Count - 1 do
  begin
    Mapped := MapGenericFamily(Parts[I]);
    if (Mapped <> '') and CheckFont(Mapped) then
      Exit(Mapped);
    // Try legacy alias (e.g. Courier -> Courier New)
    if Mapped <> '' then
    begin
      Part := MapLegacyAlias(Mapped);
      if (Part <> '') and CheckFont(Part) then
        Exit(Part);
    end;
  end;
  Result := '';
end;

function PixieResolveFontFamily(const CssFamily: string;
  CheckFont: TPixieFontCheckFunc): string;
var
  Sep: Integer;
begin
  Sep := Pos(PixieDefaultFamilySeparator, CssFamily);
  if Sep > 0 then
  begin
    Result := FindListFamily(Copy(CssFamily, 1, Sep - 1), CheckFont);
    if Result = '' then
      Result := PixieResolveFontFamily(
        Copy(CssFamily, Sep + 1, MaxInt), CheckFont);
    Exit;
  end;
  Result := FindListFamily(CssFamily, CheckFont);
  if Result <> '' then Exit;

  // Platform default fallback
  {$IFDEF MSWINDOWS}
  Result := 'Segoe UI';
  if not CheckFont(Result) then Result := 'Arial';
  {$ENDIF}
  {$IFDEF DARWIN}
  Result := 'Helvetica';
  {$ENDIF}
  {$IF DEFINED(LINUX)}
  Result := 'DejaVu Sans';
  {$ENDIF}
end;

// All the families of a list the platform has, none if none
function ListFamilies(const CssFamily: string;
  CheckFont: TPixieFontCheckFunc): TPixieStringArray;
var
  I, J, Start, Len, Count: Integer;
  Part, Name: string;
  Dup: Boolean;
begin
  Result := nil;
  Count := 0;
  Len := Length(CssFamily);
  Start := 1;
  for I := 1 to Len + 1 do
    if (I > Len) or (CssFamily[I] = ',') then
    begin
      Part := Trim(Copy(CssFamily, Start, I - Start));
      Start := I + 1;
      if (Length(Part) >= 2) and
         ((Part[1] = '''') or (Part[1] = '"')) then
        Part := Copy(Part, 2, Length(Part) - 2);
      if Part = '' then Continue;
      Name := MapGenericFamily(Part);
      if not CheckFont(Name) then
      begin
        Name := MapLegacyAlias(Name);
        if (Name <> '') and not CheckFont(Name) then
          Name := '';
      end;
      if Name = '' then Continue;
      Dup := False;
      for J := 0 to Count - 1 do
        if SameText(Result[J], Name) then
          Dup := True;
      if Dup then Continue;
      SetLength(Result, Count + 1);
      Result[Count] := Name;
      Inc(Count);
    end;
end;

function PixieResolveFontFamilies(const CssFamily: string;
  CheckFont: TPixieFontCheckFunc): TPixieStringArray;
var
  Sep: Integer;
begin
  Sep := Pos(PixieDefaultFamilySeparator, CssFamily);
  if Sep > 0 then
  begin
    Result := ListFamilies(Copy(CssFamily, 1, Sep - 1), CheckFont);
    if Length(Result) = 0 then
      Result := PixieResolveFontFamilies(
        Copy(CssFamily, Sep + 1, MaxInt), CheckFont);
    Exit;
  end;
  Result := ListFamilies(CssFamily, CheckFont);
  if Length(Result) = 0 then
  begin
    SetLength(Result, 1);
    Result[0] := PixieResolveFontFamily('', CheckFont);
  end;
end;

type
  TPixieCodeRange = record
    L, H: UInt32;
  end;

const
  // Unicode 16.0 emoji-data.txt: Emoji_Presentation, and Emoji without
  // Emoji_Presentation above U+007F (default text presentation)
  EmojiPresentationRanges: array[0..79] of TPixieCodeRange = (
    (L: $231A; H: $231B), (L: $23E9; H: $23EC), (L: $23F0; H: $23F0),
    (L: $23F3; H: $23F3), (L: $25FD; H: $25FE), (L: $2614; H: $2615),
    (L: $2648; H: $2653), (L: $267F; H: $267F), (L: $2693; H: $2693),
    (L: $26A1; H: $26A1), (L: $26AA; H: $26AB), (L: $26BD; H: $26BE),
    (L: $26C4; H: $26C5), (L: $26CE; H: $26CE), (L: $26D4; H: $26D4),
    (L: $26EA; H: $26EA), (L: $26F2; H: $26F3), (L: $26F5; H: $26F5),
    (L: $26FA; H: $26FA), (L: $26FD; H: $26FD), (L: $2705; H: $2705),
    (L: $270A; H: $270B), (L: $2728; H: $2728), (L: $274C; H: $274C),
    (L: $274E; H: $274E), (L: $2753; H: $2755), (L: $2757; H: $2757),
    (L: $2795; H: $2797), (L: $27B0; H: $27B0), (L: $27BF; H: $27BF),
    (L: $2B1B; H: $2B1C), (L: $2B50; H: $2B50), (L: $2B55; H: $2B55),
    (L: $1F004; H: $1F004), (L: $1F0CF; H: $1F0CF), (L: $1F18E; H: $1F18E),
    (L: $1F191; H: $1F19A), (L: $1F1E6; H: $1F1FF), (L: $1F201; H: $1F201),
    (L: $1F21A; H: $1F21A), (L: $1F22F; H: $1F22F), (L: $1F232; H: $1F236),
    (L: $1F238; H: $1F23A), (L: $1F250; H: $1F251), (L: $1F300; H: $1F320),
    (L: $1F32D; H: $1F335), (L: $1F337; H: $1F37C), (L: $1F37E; H: $1F393),
    (L: $1F3A0; H: $1F3CA), (L: $1F3CF; H: $1F3D3), (L: $1F3E0; H: $1F3F0),
    (L: $1F3F4; H: $1F3F4), (L: $1F3F8; H: $1F43E), (L: $1F440; H: $1F440),
    (L: $1F442; H: $1F4FC), (L: $1F4FF; H: $1F53D), (L: $1F54B; H: $1F54E),
    (L: $1F550; H: $1F567), (L: $1F57A; H: $1F57A), (L: $1F595; H: $1F596),
    (L: $1F5A4; H: $1F5A4), (L: $1F5FB; H: $1F64F), (L: $1F680; H: $1F6C5),
    (L: $1F6CC; H: $1F6CC), (L: $1F6D0; H: $1F6D2), (L: $1F6D5; H: $1F6D7),
    (L: $1F6DC; H: $1F6DF), (L: $1F6EB; H: $1F6EC), (L: $1F6F4; H: $1F6FC),
    (L: $1F7E0; H: $1F7EB), (L: $1F7F0; H: $1F7F0), (L: $1F90C; H: $1F93A),
    (L: $1F93C; H: $1F945), (L: $1F947; H: $1F9FF), (L: $1FA70; H: $1FA7C),
    (L: $1FA80; H: $1FA89), (L: $1FA8F; H: $1FAC6), (L: $1FACE; H: $1FADC),
    (L: $1FADF; H: $1FAE9), (L: $1FAF0; H: $1FAF8));

  EmojiTextRanges: array[0..115] of TPixieCodeRange = (
    (L: $A9; H: $A9), (L: $AE; H: $AE), (L: $203C; H: $203C),
    (L: $2049; H: $2049), (L: $2122; H: $2122), (L: $2139; H: $2139),
    (L: $2194; H: $2199), (L: $21A9; H: $21AA), (L: $2328; H: $2328),
    (L: $23CF; H: $23CF), (L: $23ED; H: $23EF), (L: $23F1; H: $23F2),
    (L: $23F8; H: $23FA), (L: $24C2; H: $24C2), (L: $25AA; H: $25AB),
    (L: $25B6; H: $25B6), (L: $25C0; H: $25C0), (L: $25FB; H: $25FC),
    (L: $2600; H: $2604), (L: $260E; H: $260E), (L: $2611; H: $2611),
    (L: $2618; H: $2618), (L: $261D; H: $261D), (L: $2620; H: $2620),
    (L: $2622; H: $2623), (L: $2626; H: $2626), (L: $262A; H: $262A),
    (L: $262E; H: $262F), (L: $2638; H: $263A), (L: $2640; H: $2640),
    (L: $2642; H: $2642), (L: $265F; H: $2660), (L: $2663; H: $2663),
    (L: $2665; H: $2666), (L: $2668; H: $2668), (L: $267B; H: $267B),
    (L: $267E; H: $267E), (L: $2692; H: $2692), (L: $2694; H: $2697),
    (L: $2699; H: $2699), (L: $269B; H: $269C), (L: $26A0; H: $26A0),
    (L: $26A7; H: $26A7), (L: $26B0; H: $26B1), (L: $26C8; H: $26C8),
    (L: $26CF; H: $26CF), (L: $26D1; H: $26D1), (L: $26D3; H: $26D3),
    (L: $26E9; H: $26E9), (L: $26F0; H: $26F1), (L: $26F4; H: $26F4),
    (L: $26F7; H: $26F9), (L: $2702; H: $2702), (L: $2708; H: $2709),
    (L: $270C; H: $270D), (L: $270F; H: $270F), (L: $2712; H: $2712),
    (L: $2714; H: $2714), (L: $2716; H: $2716), (L: $271D; H: $271D),
    (L: $2721; H: $2721), (L: $2733; H: $2734), (L: $2744; H: $2744),
    (L: $2747; H: $2747), (L: $2763; H: $2764), (L: $27A1; H: $27A1),
    (L: $2934; H: $2935), (L: $2B05; H: $2B07), (L: $3030; H: $3030),
    (L: $303D; H: $303D), (L: $3297; H: $3297), (L: $3299; H: $3299),
    (L: $1F170; H: $1F171), (L: $1F17E; H: $1F17F), (L: $1F202; H: $1F202),
    (L: $1F237; H: $1F237), (L: $1F321; H: $1F321), (L: $1F324; H: $1F32C),
    (L: $1F336; H: $1F336), (L: $1F37D; H: $1F37D), (L: $1F396; H: $1F397),
    (L: $1F399; H: $1F39B), (L: $1F39E; H: $1F39F), (L: $1F3CB; H: $1F3CE),
    (L: $1F3D4; H: $1F3DF), (L: $1F3F3; H: $1F3F3), (L: $1F3F5; H: $1F3F5),
    (L: $1F3F7; H: $1F3F7), (L: $1F43F; H: $1F43F), (L: $1F441; H: $1F441),
    (L: $1F4FD; H: $1F4FD), (L: $1F549; H: $1F54A), (L: $1F56F; H: $1F570),
    (L: $1F573; H: $1F579), (L: $1F587; H: $1F587), (L: $1F58A; H: $1F58D),
    (L: $1F590; H: $1F590), (L: $1F5A5; H: $1F5A5), (L: $1F5A8; H: $1F5A8),
    (L: $1F5B1; H: $1F5B2), (L: $1F5BC; H: $1F5BC), (L: $1F5C2; H: $1F5C4),
    (L: $1F5D1; H: $1F5D3), (L: $1F5DC; H: $1F5DE), (L: $1F5E1; H: $1F5E1),
    (L: $1F5E3; H: $1F5E3), (L: $1F5E8; H: $1F5E8), (L: $1F5EF; H: $1F5EF),
    (L: $1F5F3; H: $1F5F3), (L: $1F5FA; H: $1F5FA), (L: $1F6CB; H: $1F6CB),
    (L: $1F6CD; H: $1F6CF), (L: $1F6E0; H: $1F6E5), (L: $1F6E9; H: $1F6E9),
    (L: $1F6F0; H: $1F6F0), (L: $1F6F3; H: $1F6F3));

function InCodeRanges(C: UInt32; const R: array of TPixieCodeRange): Boolean;
var
  Lo, Hi, Mid: Integer;
begin
  Lo := 0;
  Hi := High(R);
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if C < R[Mid].L then
      Hi := Mid - 1
    else if C > R[Mid].H then
      Lo := Mid + 1
    else
      Exit(True);
  end;
  Result := False;
end;

// The character at I (from 1) of S and its length N in code units (0 past
// the end)
function PresentationCharAt(const S: UnicodeString; I: Integer;
  out N: Integer): UInt32;
var
  W, W2: Cardinal;
begin
  N := 0;
  Result := 0;
  if (I < 1) or (I > Length(S)) then Exit;
  W := Ord(S[I]);
  N := 1;
  Result := W;
  if (W >= $D800) and (W <= $DBFF) and (I < Length(S)) then
  begin
    W2 := Ord(S[I + 1]);
    if (W2 >= $DC00) and (W2 <= $DFFF) then
    begin
      Result := ((W - $D800) shl 10) + (W2 - $DC00) + $10000;
      N := 2;
    end;
  end;
end;

// The end (the unit after it) of an emoji sequence whose first character
// ends before J: variation selectors, skin tones, keycap, tags, and
// characters joined by U+200D
function PresentationSequenceEnd(const S: UnicodeString;
  J: Integer): Integer;
var
  C: UInt32;
  N, M: Integer;
begin
  while J <= Length(S) do
  begin
    C := PresentationCharAt(S, J, N);
    if (C = $FE0F) or (C = $20E3) or ((C >= $1F3FB) and (C <= $1F3FF)) or
       ((C >= $E0020) and (C <= $E007F)) then
      Inc(J, N)
    else if (C = $200D) and (J + N <= Length(S)) then
    begin
      PresentationCharAt(S, J + N, M);
      Inc(J, N + M);
    end
    else
      Break;
  end;
  Result := J;
end;

function PixiePresentationRuns(
  const Text: UnicodeString): TPixiePresentationRuns;
var
  I, J, K, N, M, M2, Count: Integer;
  C, D, D2: UInt32;
  IsRun, Emoji: Boolean;
begin
  Result := nil;
  Count := 0;
  I := 1;
  while I <= Length(Text) do
  begin
    C := PresentationCharAt(Text, I, N);
    J := I + N;
    D := PresentationCharAt(Text, J, M);
    IsRun := False;
    Emoji := False;
    if (C >= $1F1E6) and (C <= $1F1FF) then
    begin
      // Flag: a pair of regional indicators (or one alone)
      IsRun := True;
      Emoji := True;
      if (D >= $1F1E6) and (D <= $1F1FF) then
        Inc(J, M);
    end
    else if C < $80 then
    begin
      // Keycap: a digit, # or * with U+20E3 (U+FE0F between)
      if ((C >= Ord('0')) and (C <= Ord('9'))) or (C = Ord('#')) or
         (C = Ord('*')) then
      begin
        K := J;
        D2 := D;
        if D = $FE0F then
        begin
          Inc(K, M);
          D2 := PresentationCharAt(Text, K, M2);
        end;
        if D2 = $20E3 then
        begin
          J := K + 1;
          IsRun := True;
          Emoji := True;
        end;
      end;
    end
    else if InCodeRanges(C, EmojiPresentationRanges) or
       InCodeRanges(C, EmojiTextRanges) then
    begin
      IsRun := True;
      if D = $FE0E then
        Inc(J, M)
      else
      begin
        Emoji := (D = $FE0F) or ((D >= $1F3FB) and (D <= $1F3FF)) or
          InCodeRanges(C, EmojiPresentationRanges);
        if Emoji then
          J := PresentationSequenceEnd(Text, J);
      end;
    end;
    if IsRun then
    begin
      SetLength(Result, Count + 1);
      Result[Count].Start := I - 1;
      Result[Count].Len := J - I;
      Result[Count].Base := C;
      Result[Count].Emoji := Emoji;
      Inc(Count);
    end;
    I := J;
  end;
end;

function PixieIsEmojiChar(C: UInt32): Boolean;
begin
  Result := InCodeRanges(C, EmojiPresentationRanges) or
    InCodeRanges(C, EmojiTextRanges);
end;

function PixieEmojiCoverage(Has: TPixieCharTest): Integer;

  procedure Count(const R: array of TPixieCodeRange);
  var
    I: Integer;
    C: UInt32;
  begin
    for I := 0 to High(R) do
      for C := R[I].L to R[I].H do
        if Has(C) then
          Inc(Result);
  end;

begin
  Result := 0;
  if not Assigned(Has) then Exit;
  Count(EmojiPresentationRanges);
  Count(EmojiTextRanges);
end;

function PixiePresentationFamily(Emoji: Boolean; Codepoint: UInt32;
  Count: Integer; Probe: TPixieFamilyProbe): Integer;
var
  I: Integer;
  Color: Boolean;
begin
  Result := -1;
  if (Count <= 0) or not Assigned(Probe) then Exit;
  if Probe(0, Codepoint, Color) and (Color or not Emoji) then Exit;
  for I := 1 to Count - 1 do
    if Probe(I, Codepoint, Color) and (Color = Emoji) then
      Exit(I);
end;

// A character that belongs to the character before it: combining marks,
// joiners, variation selectors, tags
function FamilyRunAttached(C: UInt32): Boolean;
begin
  Result := ((C >= $0300) and (C <= $036F)) or
    ((C >= $1AB0) and (C <= $1AFF)) or ((C >= $1DC0) and (C <= $1DFF)) or
    ((C >= $20D0) and (C <= $20FF)) or ((C >= $FE20) and (C <= $FE2F)) or
    ((C >= $FE00) and (C <= $FE0F)) or (C = $200C) or (C = $200D) or
    ((C >= $E0020) and (C <= $E007F)) or ((C >= $E0100) and (C <= $E01EF));
end;

// PixieFamilyRuns of a UTF-16 text, Start and Len in UTF-16 code units
function FamilyRunsOfW(const W: UnicodeString; Count: Integer;
  Probe: TPixieFamilyProbe; Variation: TPixieVariationProbe;
  EmojiFamily: Integer; Fallback: TPixieFallbackProbe): TPixieFamilyRuns;
var
  Pres: TPixiePresentationRuns;
  N, I, L, P, Prev, F, CLen: Integer;
  C, Sel: UInt32;
  Color: Boolean;

  procedure Add(S16, E16, Family: Integer; Emoji, SetFont: Boolean);
  var
    S, E: Integer;
  begin
    if Family < 0 then Exit;
    S := S16;
    E := E16;
    if E <= S then Exit;
    if (N > 0) and (Result[N - 1].Family = Family) and
       (Result[N - 1].Emoji = Emoji) and
       (Result[N - 1].SetFont = SetFont) and
       (Result[N - 1].Start + Result[N - 1].Len = S) then
      Inc(Result[N - 1].Len, E - S)
    else
    begin
      if N >= Length(Result) then
        SetLength(Result, N * 2 + 4);
      Result[N].Start := S;
      Result[N].Len := E - S;
      Result[N].Family := Family;
      Result[N].Emoji := Emoji;
      Result[N].SetFont := SetFont;
      Inc(N);
    end;
  end;

  // The family of a character of emoji or text presentation (see above)
  function PresentationFamily(const R: TPixiePresentationRun): Integer;
  var
    K, M: Integer;
    D: UInt32;
    Color0: Boolean;
  begin
    // The selector after the character (after the digit of a keycap)
    K := R.Start + 1;
    PresentationCharAt(W, K, M);
    D := PresentationCharAt(W, K + M, M);
    if (D = $FE0E) or (D = $FE0F) then
      Sel := D
    else
      Sel := 0;
    Result := -1;
    for K := 0 to Count - 1 do
      if Probe(K, R.Base, Color) and ((Sel = 0) or
         ((Sel = $FE0F) = Color) or
         (Assigned(Variation) and Variation(K, R.Base, Sel))) then
      begin
        Result := K;
        Break;
      end;
    if (Result < 0) and (Sel = $FE0F) and (EmojiFamily >= 0) and
       Probe(EmojiFamily, R.Base, Color) then
      Result := EmojiFamily;
    if (Result < 0) and Assigned(Fallback) then
      Result := Fallback(R.Base, R.Emoji);
    // The first family as the text system draws it: no run
    if (Result = 0) and not R.Emoji and (Sel = 0) and
       not (Probe(0, R.Base, Color0) and Color0) then
      Result := -1;
  end;

begin
  Result := nil;
  N := 0;
  if (Count < 1) or not Assigned(Probe) or (W = '') then Exit;
  Pres := PixiePresentationRuns(W);
  P := 0;
  Prev := -1;
  I := 0;
  while I < Length(W) do
  begin
    if (P <= High(Pres)) and (Pres[P].Start = I) then
    begin
      F := PresentationFamily(Pres[P]);
      Add(I, I + Pres[P].Len, F, Pres[P].Emoji, True);
      Inc(I, Pres[P].Len);
      Inc(P);
      Prev := -1;
      Continue;
    end;
    C := PresentationCharAt(W, I + 1, CLen);
    if CLen < 1 then
      CLen := 1;
    if FamilyRunAttached(C) then
      F := Prev
    else
    begin
      F := -1;
      if not Probe(0, C, Color) then
      begin
        for L := 1 to Count - 1 do
          if Probe(L, C, Color) then
          begin
            F := L;
            Break;
          end;
        if (F < 0) and Assigned(Fallback) and (C > $20) then
          F := Fallback(C, False);
      end;
    end;
    if F > 0 then
      Add(I, I + CLen, F, False, False);
    Prev := F;
    Inc(I, CLen);
  end;
  SetLength(Result, N);
end;

function PixieFamilyRuns(const Text: string; Count: Integer;
  Probe: TPixieFamilyProbe; Variation: TPixieVariationProbe;
  EmojiFamily: Integer; Fallback: TPixieFallbackProbe): TPixieFamilyRuns;
var
  W: UnicodeString;
  Map: array of Integer;  // UTF-16 index (from 0) -> byte offset
  I, B, L, P, S: Integer;
  C: UInt32;
begin
  Result := nil;
  if (Count < 1) or not Assigned(Probe) or (Text = '') then Exit;
  // UTF-16 text with the byte offset of each unit (a byte that is no
  // UTF-8 sequence is one U+FFFD)
  SetLength(W, Length(Text));
  SetLength(Map, Length(Text) + 1);
  I := 0;
  B := 1;
  while B <= Length(Text) do
  begin
    C := Ord(Text[B]);
    L := 1;
    if (C >= $C2) and (C <= $DF) then L := 2
    else if (C >= $E0) and (C <= $EF) then L := 3
    else if (C >= $F0) and (C <= $F4) then L := 4
    else if C >= $80 then C := $FFFD;
    if L > 1 then
    begin
      if B + L - 1 > Length(Text) then
      begin
        L := 1;
        C := $FFFD;
      end
      else
      begin
        case L of
          2: C := C and $1F;
          3: C := C and $0F;
        else
          C := C and $07;
        end;
        for P := 1 to L - 1 do
          if Ord(Text[B + P]) and $C0 = $80 then
            C := (C shl 6) or (Ord(Text[B + P]) and $3F)
          else
          begin
            L := 1;
            C := $FFFD;
            Break;
          end;
      end;
    end;
    Map[I] := B - 1;
    if C >= $10000 then
    begin
      W[I + 1] := System.WideChar($D800 + ((C - $10000) shr 10));
      W[I + 2] := System.WideChar($DC00 + ((C - $10000) and $3FF));
      Map[I + 1] := B - 1;
      Inc(I, 2);
    end
    else
    begin
      W[I + 1] := System.WideChar(C);
      Inc(I);
    end;
    Inc(B, L);
  end;
  SetLength(W, I);
  Map[I] := Length(Text);

  Result := FamilyRunsOfW(W, Count, Probe, Variation, EmojiFamily,
    Fallback);
  // UTF-16 code units to bytes
  for I := 0 to High(Result) do
  begin
    S := Result[I].Start;
    Result[I].Start := Map[S];
    Result[I].Len := Map[S + Result[I].Len] - Map[S];
  end;
end;

function PixieFamilyRunsW(const Text: UnicodeString; Count: Integer;
  Probe: TPixieFamilyProbe; Variation: TPixieVariationProbe;
  EmojiFamily: Integer; Fallback: TPixieFallbackProbe): TPixieFamilyRuns;
begin
  Result := FamilyRunsOfW(Text, Count, Probe, Variation, EmojiFamily,
    Fallback);
end;

// Big-endian values of font tables
function TableU16(const B: TBytes; Off: Int64): Cardinal;
begin
  if (Off < 0) or (Off + 2 > Length(B)) then Exit(0);
  Result := (Cardinal(B[Off]) shl 8) or B[Off + 1];
end;

function TableU24(const B: TBytes; Off: Int64): Cardinal;
begin
  if (Off < 0) or (Off + 3 > Length(B)) then Exit(0);
  Result := (Cardinal(B[Off]) shl 16) or (Cardinal(B[Off + 1]) shl 8) or
    B[Off + 2];
end;

function TableU32(const B: TBytes; Off: Int64): Cardinal;
begin
  if (Off < 0) or (Off + 4 > Length(B)) then Exit(0);
  Result := (Cardinal(B[Off]) shl 24) or (Cardinal(B[Off + 1]) shl 16) or
    (Cardinal(B[Off + 2]) shl 8) or B[Off + 3];
end;

// The variation sequences of a cmap table (subtable of format 14): triples
// of selector, first and last character
function CmapVariations(const B: TBytes): TPixieUInt32Array;
var
  N, Sub, Sel, DefOff, NonOff, Cnt, First, Count: Cardinal;
  I, J: Integer;

  procedure Put(S, Lo, Hi: Cardinal);
  begin
    if Count + 3 > Cardinal(Length(Result)) then
      SetLength(Result, Count * 2 + 48);
    Result[Count] := S;
    Result[Count + 1] := Lo;
    Result[Count + 2] := Hi;
    Inc(Count, 3);
  end;

begin
  Result := nil;
  Count := 0;
  N := TableU16(B, 2);
  Sub := 0;
  for I := 0 to Integer(N) - 1 do
    if (TableU16(B, 4 + 8 * I) = 0) and (TableU16(B, 6 + 8 * I) = 5) then
      Sub := TableU32(B, 8 + 8 * I);
  if (Sub = 0) or (TableU16(B, Sub) <> 14) then Exit;
  N := TableU32(B, Sub + 6);
  for I := 0 to Integer(N) - 1 do
  begin
    Sel := TableU24(B, Sub + 10 + 11 * I);
    DefOff := TableU32(B, Sub + 13 + 11 * I);
    NonOff := TableU32(B, Sub + 17 + 11 * I);
    if DefOff <> 0 then
    begin
      Cnt := TableU32(B, Sub + DefOff);
      for J := 0 to Integer(Cnt) - 1 do
      begin
        First := TableU24(B, Sub + DefOff + 4 + 4 * J);
        Put(Sel, First, First + B[Sub + DefOff + 7 + 4 * J]);
      end;
    end;
    if NonOff <> 0 then
    begin
      Cnt := TableU32(B, Sub + NonOff);
      for J := 0 to Integer(Cnt) - 1 do
      begin
        First := TableU24(B, Sub + NonOff + 4 + 5 * J);
        Put(Sel, First, First);
      end;
    end;
  end;
  SetLength(Result, Count);
end;

{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
// fontconfig, loaded at run time
type
  TPixieFcValue = record
    Kind: LongInt;
    U: record
      case Integer of
        0: (S: PAnsiChar);
        1: (D: Double);
    end;
  end;

var
  GFcTried: Boolean;
  GFcLib: TLibHandle;
  FcPatternCreate: function: Pointer; cdecl;
  FcPatternDestroy: procedure(P: Pointer); cdecl;
  FcPatternAddString: function(P: Pointer; Obj, S: PAnsiChar): LongInt;
    cdecl;
  FcPatternAddInteger: function(P: Pointer; Obj: PAnsiChar;
    I: LongInt): LongInt; cdecl;
  FcPatternGetString: function(P: Pointer; Obj: PAnsiChar; N: LongInt;
    out S: PAnsiChar): LongInt; cdecl;
  FcPatternGetBool: function(P: Pointer; Obj: PAnsiChar; N: LongInt;
    out B: LongInt): LongInt; cdecl;
  FcPatternGetInteger: function(P: Pointer; Obj: PAnsiChar; N: LongInt;
    out I: LongInt): LongInt; cdecl;
  FcPatternGetCharSet: function(P: Pointer; Obj: PAnsiChar; N: LongInt;
    out CS: Pointer): LongInt; cdecl;
  FcPatternGetWithBinding: function(P: Pointer; Obj: PAnsiChar; N: LongInt;
    out V: TPixieFcValue; out Binding: LongInt): LongInt; cdecl;
  FcConfigSubstitute: function(Config, P: Pointer; Kind: LongInt): LongInt;
    cdecl;
  FcDefaultSubstitute: procedure(P: Pointer); cdecl;
  FcFontMatch: function(Config, P: Pointer; out Res: LongInt): Pointer;
    cdecl;
  FcCharSetHasChar: function(CS: Pointer; C: UInt32): LongInt; cdecl;
  FcCharSetCopy: function(CS: Pointer): Pointer; cdecl;
  FcCharSetDestroy: procedure(CS: Pointer); cdecl;
  FcWeightFromOpenType: function(W: LongInt): LongInt; cdecl;
  FcConfigGetFonts: function(Config: Pointer; Kind: LongInt): Pointer;
    cdecl;
  FcFontSort: function(Config, P: Pointer; Trim: LongInt; Csp: Pointer;
    out Res: LongInt): Pointer; cdecl;
  FcFontSetDestroy: procedure(S: Pointer); cdecl;
  FcPatternDuplicate: function(P: Pointer): Pointer; cdecl;

type
  TPixieFcFontSet = record
    NFont, SFont: LongInt;
    Fonts: PPointer;
  end;
  PPixieFcFontSet = ^TPixieFcFontSet;

function PixieFontconfigAvailable: Boolean;

  function Get(const Name: string): Pointer;
  begin
    Result := GetProcedureAddress(GFcLib, Name);
  end;

begin
  if not GFcTried then
  begin
    GFcTried := True;
    GFcLib := LoadLibrary('libfontconfig.so.1');
    if GFcLib <> NilHandle then
    begin
      @FcPatternCreate := Get('FcPatternCreate');
      @FcPatternDestroy := Get('FcPatternDestroy');
      @FcPatternAddString := Get('FcPatternAddString');
      @FcPatternAddInteger := Get('FcPatternAddInteger');
      @FcPatternGetString := Get('FcPatternGetString');
      @FcPatternGetBool := Get('FcPatternGetBool');
      @FcPatternGetInteger := Get('FcPatternGetInteger');
      @FcPatternGetCharSet := Get('FcPatternGetCharSet');
      @FcPatternGetWithBinding := Get('FcPatternGetWithBinding');
      @FcConfigSubstitute := Get('FcConfigSubstitute');
      @FcDefaultSubstitute := Get('FcDefaultSubstitute');
      @FcFontMatch := Get('FcFontMatch');
      @FcCharSetHasChar := Get('FcCharSetHasChar');
      @FcCharSetCopy := Get('FcCharSetCopy');
      @FcCharSetDestroy := Get('FcCharSetDestroy');
      @FcWeightFromOpenType := Get('FcWeightFromOpenType');
      @FcConfigGetFonts := Get('FcConfigGetFonts');
      @FcFontSort := Get('FcFontSort');
      @FcFontSetDestroy := Get('FcFontSetDestroy');
      @FcPatternDuplicate := Get('FcPatternDuplicate');
    end;
  end;
  Result := Assigned(FcPatternCreate) and Assigned(FcPatternDestroy) and
    Assigned(FcPatternAddString) and Assigned(FcPatternAddInteger) and
    Assigned(FcPatternGetString) and Assigned(FcPatternGetBool) and
    Assigned(FcPatternGetCharSet) and Assigned(FcConfigSubstitute) and
    Assigned(FcDefaultSubstitute) and Assigned(FcFontMatch) and
    Assigned(FcCharSetHasChar) and Assigned(FcCharSetCopy) and
    Assigned(FcCharSetDestroy);
end;

constructor TPixieFcFamilies.Create(Config: Pointer;
  const Names: TPixieStringArray; Weight: Integer; Italic: Boolean;
  ColorLevel: Integer);
begin
  inherited Create;
  FConfig := Config;
  FColorLevel := ColorLevel;
  FNames := Copy(Names);
  SetLength(FNames, Length(FNames) + 1);
  FNames[High(FNames)] := 'emoji';
  FEmoji := High(FNames);
  FWeight := Weight;
  FItalic := Italic;
  SetLength(FState, Length(FNames));
  SetLength(FCharSets, Length(FNames));
  SetLength(FColor, Length(FNames));
  SetLength(FFontFamilies, Length(FNames));
  SetLength(FFiles, Length(FNames));
  SetLength(FFaces, Length(FNames));
  SetLength(FBlank, Length(FNames));
  SetLength(FVarState, Length(FNames));
  SetLength(FVars, Length(FNames));
end;

destructor TPixieFcFamilies.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FCharSets) do
    if FCharSets[I] <> nil then
      FcCharSetDestroy(FCharSets[I]);
  if FFallbacks <> nil then
    FcFontSetDestroy(FFallbacks);
  inherited;
end;

// Whether the face Index of a font file has colour glyphs drawn in colour
// (ColorLevel as TPixieFcFamilies.Create)
function FontFileHasColor(const FileName: string; Index: Integer;
  ColorLevel: Integer): Boolean;
var
  F: TFileStream;
  B: array[0..15] of Byte;
  Base, N: Cardinal;
  I: Integer;
  Tag: AnsiString;

  function U32(P: Integer): Cardinal;
  begin
    Result := (Cardinal(B[P]) shl 24) or (Cardinal(B[P + 1]) shl 16) or
      (Cardinal(B[P + 2]) shl 8) or B[P + 3];
  end;

  procedure ReadAt(Pos: Int64; Count: Integer);
  begin
    F.Position := Pos;
    F.ReadBuffer(B, Count);
  end;

begin
  Result := False;
  try
    F := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
  except
    Exit;
  end;
  try
    try
      Base := 0;
      ReadAt(0, 12);
      if U32(0) = $74746366 then // 'ttcf'
      begin
        if Cardinal(Index) >= U32(8) then Exit;
        ReadAt(12 + 4 * Index, 4);
        Base := U32(0);
        ReadAt(Base, 12);
      end;
      N := (Cardinal(B[4]) shl 8) or B[5];
      for I := 0 to Integer(N) - 1 do
      begin
        ReadAt(Base + 12 + 16 * I, 16);
        SetString(Tag, PAnsiChar(@B[0]), 4);
        if (Tag = 'CBDT') or (Tag = 'sbix') then
          Exit(True);
        if (Tag = 'COLR') and (ColorLevel >= 0) then
        begin
          ReadAt(U32(8), 2);
          if ((Cardinal(B[0]) shl 8) or B[1]) <= Cardinal(ColorLevel) then
            Exit(True);
        end;
      end;
    except
      Result := False;
    end;
  finally
    F.Free;
  end;
end;

// A table of the face Index of a font file; empty if it has none
function ReadFontTable(const FileName: string; Index: Integer;
  const Tag: AnsiString): TBytes;
var
  F: TFileStream;
  B: array[0..15] of Byte;
  Base, N, Off, Len: Cardinal;
  I: Integer;
  T: AnsiString;

  function U32(P: Integer): Cardinal;
  begin
    Result := (Cardinal(B[P]) shl 24) or (Cardinal(B[P + 1]) shl 16) or
      (Cardinal(B[P + 2]) shl 8) or B[P + 3];
  end;

  procedure ReadAt(Pos: Int64; Count: Integer);
  begin
    F.Position := Pos;
    F.ReadBuffer(B, Count);
  end;

begin
  Result := nil;
  try
    F := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
  except
    Exit;
  end;
  try
    try
      Base := 0;
      ReadAt(0, 12);
      if U32(0) = $74746366 then // 'ttcf'
      begin
        if Cardinal(Index) >= U32(8) then Exit;
        ReadAt(12 + 4 * Index, 4);
        Base := U32(0);
        ReadAt(Base, 12);
      end;
      N := (Cardinal(B[4]) shl 8) or B[5];
      for I := 0 to Integer(N) - 1 do
      begin
        ReadAt(Base + 12 + 16 * I, 16);
        SetString(T, PAnsiChar(@B[0]), 4);
        if T = Tag then
        begin
          Off := U32(8);
          Len := U32(12);
          if Int64(Off) + Len > F.Size then Exit;
          SetLength(Result, Len);
          if Len > 0 then
          begin
            F.Position := Off;
            F.ReadBuffer(Result[0], Len);
          end;
          Exit;
        end;
      end;
    except
      Result := nil;
    end;
  finally
    F.Free;
  end;
end;

// The variation sequences of a font (cmap subtable of format 14): triples
// of selector, first and last character
function FontVariations(const FileName: string;
  Index: Integer): TPixieUInt32Array;
begin
  Result := CmapVariations(ReadFontTable(FileName, Index, 'cmap'));
end;

// The characters of a font whose glyphs are layers of colour glyphs
// (COLR) with no outline of their own (glyf), sorted
function FontColorOnlyChars(const FileName: string;
  Index: Integer): TPixieUInt32Array;
var
  Colr, Cmap, Head, Loca: TBytes;
  IsColor: array of Boolean;
  Short: Boolean;
  N, Sub, Fmt, Glyphs, G, Off, Count: Cardinal;
  I: Integer;
  SegX2, Start, Stop, Delta, RangeOff, C: Cardinal;

  procedure Mark(Glyph: Cardinal);
  var
    A, Z: Cardinal;
  begin
    if Glyph >= Glyphs then Exit;
    if Short then
    begin
      A := TableU16(Loca, 2 * Glyph);
      Z := TableU16(Loca, 2 * Glyph + 2);
    end
    else
    begin
      A := TableU32(Loca, 4 * Glyph);
      Z := TableU32(Loca, 4 * Glyph + 4);
    end;
    IsColor[Glyph] := Z <= A;
  end;

  procedure Add(Ch, Glyph: Cardinal);
  begin
    if (Glyph >= Glyphs) or not IsColor[Glyph] then Exit;
    if Count >= Cardinal(Length(Result)) then
      SetLength(Result, Count * 2 + 64);
    Result[Count] := Ch;
    Inc(Count);
  end;

  procedure Sort(L, R: Integer);
  var
    I, J: Integer;
    P, T: UInt32;
  begin
    repeat
      I := L;
      J := R;
      P := Result[(L + R) shr 1];
      repeat
        while Result[I] < P do Inc(I);
        while Result[J] > P do Dec(J);
        if I <= J then
        begin
          T := Result[I];
          Result[I] := Result[J];
          Result[J] := T;
          Inc(I);
          Dec(J);
        end;
      until I > J;
      if L < J then Sort(L, J);
      L := I;
    until I >= R;
  end;

begin
  Result := nil;
  Count := 0;
  Colr := ReadFontTable(FileName, Index, 'COLR');
  Loca := ReadFontTable(FileName, Index, 'loca');
  Head := ReadFontTable(FileName, Index, 'head');
  if (Length(Colr) < 14) or (Length(Loca) = 0) or (Length(Head) < 54) then
    Exit;
  Short := TableU16(Head, 50) = 0;
  if Short then
    Glyphs := Length(Loca) div 2
  else
    Glyphs := Length(Loca) div 4;
  if Glyphs > 0 then
    Dec(Glyphs);
  SetLength(IsColor, Glyphs);
  // The base glyphs of version 0 and of version 1
  N := TableU16(Colr, 2);
  Off := TableU32(Colr, 4);
  for I := 0 to Integer(N) - 1 do
    Mark(TableU16(Colr, Off + 6 * I));
  if (TableU16(Colr, 0) >= 1) and (Length(Colr) >= 18) then
  begin
    Off := TableU32(Colr, 14);
    if Off <> 0 then
    begin
      N := TableU32(Colr, Off);
      for I := 0 to Integer(N) - 1 do
        Mark(TableU16(Colr, Off + 4 + 6 * I));
    end;
  end;
  // The characters of these glyphs (cmap: format 12, else format 4)
  Cmap := ReadFontTable(FileName, Index, 'cmap');
  N := TableU16(Cmap, 2);
  Sub := 0;
  for I := 0 to Integer(N) - 1 do
  begin
    Off := TableU32(Cmap, 8 + 8 * I);
    Fmt := TableU16(Cmap, Off);
    if (Fmt = 12) or ((Fmt = 4) and ((Sub = 0) or
       (TableU16(Cmap, Sub) <> 12))) then
      Sub := Off;
  end;
  if Sub = 0 then Exit;
  if TableU16(Cmap, Sub) = 12 then
  begin
    N := TableU32(Cmap, Sub + 12);
    for I := 0 to Integer(N) - 1 do
    begin
      Start := TableU32(Cmap, Sub + 16 + 12 * I);
      Stop := TableU32(Cmap, Sub + 20 + 12 * I);
      G := TableU32(Cmap, Sub + 24 + 12 * I);
      if (Stop < Start) or (Stop - Start > $10FFFF) then Continue;
      for C := Start to Stop do
        Add(C, G + C - Start);
    end;
  end
  else
  begin
    SegX2 := TableU16(Cmap, Sub + 6);
    for I := 0 to Integer(SegX2 div 2) - 1 do
    begin
      Stop := TableU16(Cmap, Sub + 14 + 2 * I);
      Start := TableU16(Cmap, Sub + 16 + SegX2 + 2 * I);
      Delta := TableU16(Cmap, Sub + 16 + 2 * SegX2 + 2 * I);
      Off := Sub + 16 + 3 * SegX2 + 2 * I;
      RangeOff := TableU16(Cmap, Off);
      if (Stop < Start) or (Start = $FFFF) then Continue;
      for C := Start to Stop do
      begin
        if RangeOff = 0 then
          G := (C + Delta) and $FFFF
        else
        begin
          G := TableU16(Cmap, Off + RangeOff + 2 * (C - Start));
          if G <> 0 then
            G := (G + Delta) and $FFFF;
        end;
        if G <> 0 then
          Add(C, G);
      end;
    end;
  end;
  SetLength(Result, Count);
  if Count > 1 then
    Sort(0, Count - 1);
end;

function TPixieFcFamilies.Count: Integer;
begin
  Result := Length(FNames);
end;

// A CSS generic family: the system always has a font for it
function IsGenericFamily(const Name: string): Boolean;
const
  Generic: array[0..12] of string = ('serif', 'sans-serif', 'monospace',
    'cursive', 'fantasy', 'system-ui', 'ui-serif', 'ui-sans-serif',
    'ui-monospace', 'ui-rounded', 'emoji', 'math', 'fangsong');
var
  I: Integer;
begin
  for I := 0 to High(Generic) do
    if SameText(Name, Generic[I]) then
      Exit(True);
  Result := False;
end;

function PixieFcHasFamily(Config: Pointer; const Name: string): Boolean;
const
  FcMatchPattern = 0;
  FcResultMatch = 0;
  FcTypeString = 3;
  FcValueBindingWeak = 0;
var
  P, R: Pointer;
  Res, Binding: LongInt;
  V: TPixieFcValue;
  S: PAnsiChar;
  Strong: TPixieStringArray;
  I, J: Integer;
begin
  Result := True;
  if (Name = '') or IsGenericFamily(Name) or not PixieFontconfigAvailable then
    Exit;
  P := FcPatternCreate();
  if P = nil then Exit;
  try
    FcPatternAddString(P, 'family', PAnsiChar(UTF8Encode(Name)));
    FcConfigSubstitute(Config, P, FcMatchPattern);
    FcDefaultSubstitute(P);
    // The family and the families fontconfig puts in its place with a
    // strong binding
    Strong := nil;
    if Assigned(FcPatternGetWithBinding) then
    begin
      I := 0;
      while FcPatternGetWithBinding(P, 'family', I, V, Binding) =
        FcResultMatch do
      begin
        if (V.Kind = FcTypeString) and (Binding <> FcValueBindingWeak) and
           (V.U.S <> nil) then
        begin
          SetLength(Strong, Length(Strong) + 1);
          Strong[High(Strong)] := LowerCase(string(UTF8String(V.U.S)));
        end;
        Inc(I);
      end;
    end
    else
    begin
      SetLength(Strong, 1);
      Strong[0] := LowerCase(Name);
    end;
    R := FcFontMatch(Config, P, Res);
  finally
    FcPatternDestroy(P);
  end;
  Result := False;
  if R = nil then Exit;
  I := 0;
  while not Result and
    (FcPatternGetString(R, 'family', I, S) = FcResultMatch) do
  begin
    for J := 0 to High(Strong) do
      if Strong[J] = LowerCase(string(UTF8String(S))) then
        Result := True;
    Inc(I);
  end;
  FcPatternDestroy(R);
end;

var
  GFcGenericNames, GFcGenericFamilies: array of string;

type
  TPixieFcLineEntry = record
    Key: string;
    Found: Boolean;
    Upm, Asc, Desc, Gap: Integer;  // design units, Desc positive
  end;

var
  GFcLineEntries: array of TPixieFcLineEntry;

function PixieFcLineMetrics(Config: Pointer; const Family: string;
  Weight: Integer; Italic: Boolean; Size: Double;
  out Ascent, Descent, Height: Double): Boolean;
const
  FcMatchPattern = 0;
  FcResultMatch = 0;
  FC_SLANT_ROMAN = 0;
  FC_SLANT_ITALIC = 100;
  UseTypoMetrics = $80;
var
  Key: string;
  E: TPixieFcLineEntry;
  I: Integer;
  P, R: Pointer;
  Res, Index: LongInt;
  S: PAnsiChar;
  FileName: string;
  Head, Hhea, Os2: TBytes;
  K: Double;

  function U16(const T: TBytes; Off: Integer): Integer;
  begin
    Result := (T[Off] shl 8) or T[Off + 1];
  end;

  function S16(const T: TBytes; Off: Integer): Integer;
  begin
    Result := SmallInt(Word(U16(T, Off)));
  end;

begin
  Result := False;
  Ascent := 0;
  Descent := 0;
  Height := 0;
  if (Family = '') or (Size <= 0) or not PixieFontconfigAvailable then Exit;
  Key := IntToStr(PtrUInt(Config)) + #1 + LowerCase(Family) + #1 +
    IntToStr(Weight) + #1 + IntToStr(Ord(Italic));
  I := 0;
  while (I < Length(GFcLineEntries)) and (GFcLineEntries[I].Key <> Key) do
    Inc(I);
  if I < Length(GFcLineEntries) then
    E := GFcLineEntries[I]
  else
  begin
    E.Key := Key;
    E.Found := False;
    E.Upm := 0;
    E.Asc := 0;
    E.Desc := 0;
    E.Gap := 0;
    FileName := '';
    Index := 0;
    if PixieFcHasFamily(Config, Family) then
    begin
      P := FcPatternCreate();
      if P <> nil then
      try
        FcPatternAddString(P, 'family', PAnsiChar(UTF8Encode(Family)));
        if Assigned(FcWeightFromOpenType) then
          FcPatternAddInteger(P, 'weight', FcWeightFromOpenType(Weight));
        if Italic then
          FcPatternAddInteger(P, 'slant', FC_SLANT_ITALIC)
        else
          FcPatternAddInteger(P, 'slant', FC_SLANT_ROMAN);
        FcConfigSubstitute(Config, P, FcMatchPattern);
        FcDefaultSubstitute(P);
        R := FcFontMatch(Config, P, Res);
        if R <> nil then
        begin
          if FcPatternGetString(R, 'file', 0, S) = FcResultMatch then
            FileName := string(UTF8String(S));
          if FcPatternGetInteger(R, 'index', 0, Index) <> FcResultMatch then
            Index := 0;
          FcPatternDestroy(R);
        end;
      finally
        FcPatternDestroy(P);
      end;
    end;
    if FileName <> '' then
    begin
      Head := ReadFontTable(FileName, Index and $FFFF, 'head');
      Hhea := ReadFontTable(FileName, Index and $FFFF, 'hhea');
      Os2 := ReadFontTable(FileName, Index and $FFFF, 'OS/2');
      if (Length(Head) >= 20) and (Length(Hhea) >= 10) then
      begin
        E.Upm := U16(Head, 18);
        E.Asc := S16(Hhea, 4);
        E.Desc := -S16(Hhea, 6);
        E.Gap := S16(Hhea, 8);
        if (Length(Os2) >= 74) and (((U16(Os2, 62) and UseTypoMetrics) <> 0)
          or ((E.Asc = 0) and (E.Desc = 0))) then
        begin
          E.Asc := S16(Os2, 68);
          E.Desc := -S16(Os2, 70);
          E.Gap := S16(Os2, 72);
        end;
        if (E.Asc = 0) and (E.Desc = 0) and (Length(Os2) >= 78) then
        begin
          E.Asc := U16(Os2, 74);
          E.Desc := U16(Os2, 76);
          E.Gap := 0;
        end;
        E.Found := (E.Upm > 0) and (E.Asc + E.Desc > 0);
      end;
    end;
    // Not kept when not found: a font of the family can be added later
    if E.Found then
    begin
      SetLength(GFcLineEntries, Length(GFcLineEntries) + 1);
      GFcLineEntries[High(GFcLineEntries)] := E;
    end;
  end;
  if not E.Found then Exit;
  K := Size / E.Upm;
  // Ceil with a margin for the error of the scale (a whole number of
  // pixels stays)
  Ascent := Ceil(E.Asc * K - 1E-6);
  Descent := Ceil(E.Desc * K - 1E-6);
  Height := Max(Ascent + Descent,
    Floor((E.Asc + E.Desc + Max(E.Gap, 0)) * K + 0.5));
  Result := True;
end;

// The family of the font fontconfig gives for a generic family (Name in
// lower case), '' without fontconfig
function PixieFcGenericFamily(const Name: string): string;
const
  FcMatchPattern = 0;
  FcResultMatch = 0;
var
  P, R: Pointer;
  Res: LongInt;
  S: PAnsiChar;
  I: Integer;
begin
  for I := 0 to High(GFcGenericNames) do
    if GFcGenericNames[I] = Name then
      Exit(GFcGenericFamilies[I]);
  Result := '';
  if PixieFontconfigAvailable then
  begin
    P := FcPatternCreate();
    if P <> nil then
    try
      FcPatternAddString(P, 'family', PAnsiChar(UTF8Encode(Name)));
      FcConfigSubstitute(nil, P, FcMatchPattern);
      FcDefaultSubstitute(P);
      R := FcFontMatch(nil, P, Res);
      if R <> nil then
      begin
        if FcPatternGetString(R, 'family', 0, S) = FcResultMatch then
          Result := string(UTF8String(S));
        FcPatternDestroy(R);
      end;
    finally
      FcPatternDestroy(P);
    end;
  end;
  I := Length(GFcGenericNames);
  SetLength(GFcGenericNames, I + 1);
  SetLength(GFcGenericFamilies, I + 1);
  GFcGenericNames[I] := Name;
  GFcGenericFamilies[I] := Result;
end;

procedure TPixieFcFamilies.Lookup(Index: Integer);
const
  FcMatchPattern = 0;
  FcResultMatch = 0;
  FcTypeString = 3;
  FcValueBindingWeak = 0;
  FcSetApplication = 1;
  FC_SLANT_ROMAN = 0;
  FC_SLANT_ITALIC = 100;
var
  P, R, CS, F: Pointer;
  Res, Binding, B, Want: LongInt;
  V: TPixieFcValue;
  S: PAnsiChar;
  Strong: array of string;
  AppFiles: array of string;
  I, J, K, Score, Best: Integer;
  There: Boolean;
  Apps, Sorted: PPixieFcFontSet;

  function FontOf(Pat: Pointer; out Name: string): Boolean;
  begin
    Result := FcPatternGetString(Pat, 'file', 0, S) = FcResultMatch;
    if Result then
      Name := string(UTF8String(S));
  end;

  function HasFamily(Pat: Pointer; const Name: string): Boolean;
  var
    N: Integer;
  begin
    N := 0;
    while FcPatternGetString(Pat, 'family', N, S) = FcResultMatch do
    begin
      if SameText(string(UTF8String(S)), Name) then
        Exit(True);
      Inc(N);
    end;
    Result := False;
  end;

  function IsAppFont(Pat: Pointer): Boolean;
  var
    N: Integer;
    Name: string;
  begin
    Result := False;
    if not FontOf(Pat, Name) then Exit;
    for N := 0 to High(AppFiles) do
      if AppFiles[N] = Name then
        Exit(True);
  end;

begin
  FState[Index] := -1;
  if not PixieFontconfigAvailable then Exit;
  P := FcPatternCreate();
  if P = nil then Exit;
  FcPatternAddString(P, 'family', PAnsiChar(UTF8Encode(FNames[Index])));
  if Assigned(FcWeightFromOpenType) then
    FcPatternAddInteger(P, 'weight', FcWeightFromOpenType(FWeight));
  if FItalic then
    FcPatternAddInteger(P, 'slant', FC_SLANT_ITALIC)
  else
    FcPatternAddInteger(P, 'slant', FC_SLANT_ROMAN);
  FcConfigSubstitute(FConfig, P, FcMatchPattern);
  FcDefaultSubstitute(P);
  // The families of the pattern bound strongly: the family and the
  // families fontconfig puts in its place
  Strong := nil;
  if Assigned(FcPatternGetWithBinding) then
  begin
    I := 0;
    while FcPatternGetWithBinding(P, 'family', I, V, Binding) =
      FcResultMatch do
    begin
      if (V.Kind = FcTypeString) and (Binding <> FcValueBindingWeak) and
         (V.U.S <> nil) then
      begin
        SetLength(Strong, Length(Strong) + 1);
        Strong[High(Strong)] := LowerCase(string(UTF8String(V.U.S)));
      end;
      Inc(I);
    end;
  end
  else
  begin
    SetLength(Strong, 1);
    Strong[0] := LowerCase(FNames[Index]);
  end;
  // The fonts of @font-face: the application fonts of the configuration
  AppFiles := nil;
  Apps := nil;
  if Assigned(FcConfigGetFonts) then
    Apps := PPixieFcFontSet(FcConfigGetFonts(FConfig, FcSetApplication));
  if Apps <> nil then
  begin
    SetLength(AppFiles, Apps^.NFont);
    for I := 0 to Apps^.NFont - 1 do
      FontOf(Apps^.Fonts[I], AppFiles[I]);
  end;
  FAppFiles := Copy(AppFiles);
  R := nil;
  There := False;
  if (Index < FEmoji) and (Apps <> nil) and
     Assigned(FcPatternDuplicate) then
  begin
    // A family of @font-face is its font, as a browser takes it, not the
    // font fontconfig would choose by its name (fontconfig gives a family
    // it counts as emoji its colour emoji font)
    if Assigned(FcWeightFromOpenType) then
      Want := FcWeightFromOpenType(FWeight)
    else
      Want := 80;
    Best := -1;
    K := -1;
    for I := 0 to Apps^.NFont - 1 do
    begin
      F := Apps^.Fonts[I];
      if not HasFamily(F, FNames[Index]) then Continue;
      Score := 0;
      if Assigned(FcPatternGetInteger) and
         (FcPatternGetInteger(F, 'weight', 0, B) = FcResultMatch) then
        Score := Abs(B - Want);
      if Assigned(FcPatternGetInteger) and
         (FcPatternGetInteger(F, 'slant', 0, B) = FcResultMatch) and
         ((B <> FC_SLANT_ROMAN) <> FItalic) then
        Inc(Score, 10000);
      if (Best < 0) or (Score < Best) then
      begin
        Best := Score;
        K := I;
      end;
    end;
    if K >= 0 then
    begin
      R := FcPatternDuplicate(Apps^.Fonts[K]);
      There := R <> nil;
    end;
  end
  else if (Index = FEmoji) and Assigned(FcFontSort) and
     Assigned(FcFontSetDestroy) then
  begin
    // The emoji fonts of the system: the first colour font, not one of
    // @font-face, as a browser falls back to the fonts of the system
    Sorted := PPixieFcFontSet(FcFontSort(FConfig, P, 0, nil, Res));
    if Sorted <> nil then
    begin
      for I := 0 to Sorted^.NFont - 1 do
      begin
        F := Sorted^.Fonts[I];
        if (FcPatternGetBool(F, 'color', 0, B) = FcResultMatch) and
           (B <> 0) and not IsAppFont(F) then
        begin
          R := FcPatternDuplicate(F);
          Break;
        end;
      end;
      FcFontSetDestroy(Sorted);
    end;
    There := R <> nil;
    if There and (FcPatternGetString(R, 'family', 0, S) = FcResultMatch) then
      FNames[Index] := string(UTF8String(S));
  end;
  if R = nil then
    R := FcFontMatch(FConfig, P, Res);
  FcPatternDestroy(P);
  if R = nil then Exit;
  try
    // The first family of the list is the family of the font: its font is
    // the one the text system takes for it, whatever its family; the
    // system has a font for a generic family
    There := There or (Index = 0) or IsGenericFamily(FNames[Index]);
    I := 0;
    while not There and
      (FcPatternGetString(R, 'family', I, S) = FcResultMatch) do
    begin
      for J := 0 to High(Strong) do
        if Strong[J] = LowerCase(string(UTF8String(S))) then
          There := True;
      Inc(I);
    end;
    if not There then Exit;
    if FcPatternGetString(R, 'family', 0, S) = FcResultMatch then
      FFontFamilies[Index] := string(UTF8String(S));
    if FcPatternGetCharSet(R, 'charset', 0, CS) <> FcResultMatch then Exit;
    FCharSets[Index] := FcCharSetCopy(CS);
    FColor[Index] := (FcPatternGetBool(R, 'color', 0, B) = FcResultMatch) and
      (B <> 0);
    if FcPatternGetString(R, 'file', 0, S) = FcResultMatch then
    begin
      FFiles[Index] := string(UTF8String(S));
      if not Assigned(FcPatternGetInteger) or
         (FcPatternGetInteger(R, 'index', 0, B) <> FcResultMatch) then
        B := 0;
      FFaces[Index] := B and $FFFF;
    end;
    // Colour glyphs the canvas draws in colour, by the tables of the font;
    // the characters of colour layers it does not draw are not there
    if FColor[Index] and (FFiles[Index] <> '') then
    begin
      FColor[Index] := FontFileHasColor(FFiles[Index], FFaces[Index],
        FColorLevel);
      if not FColor[Index] then
        FBlank[Index] := FontColorOnlyChars(FFiles[Index], FFaces[Index]);
    end;
    FState[Index] := 1;
  finally
    FcPatternDestroy(R);
  end;
end;

function TPixieFcFamilies.Probe(Index: Integer; Codepoint: UInt32;
  out Color: Boolean): Boolean;
var
  Lo, Hi, Mid: Integer;
begin
  Result := False;
  Color := False;
  if (Index < 0) or (Index >= Length(FNames)) then Exit;
  if FState[Index] = 0 then
    Lookup(Index);
  if FState[Index] < 0 then Exit;
  Color := FColor[Index];
  Result := FcCharSetHasChar(FCharSets[Index], Codepoint) <> 0;
  if Result and (FBlank[Index] <> nil) then
  begin
    Lo := 0;
    Hi := High(FBlank[Index]);
    while Lo <= Hi do
    begin
      Mid := (Lo + Hi) div 2;
      if FBlank[Index][Mid] = Codepoint then
        Exit(False);
      if FBlank[Index][Mid] < Codepoint then
        Lo := Mid + 1
      else
        Hi := Mid - 1;
    end;
  end;
end;

function TPixieFcFamilies.Variation(Index: Integer;
  Codepoint, Selector: UInt32): Boolean;
var
  I: Integer;
begin
  Result := False;
  if (Index < 0) or (Index >= Length(FNames)) then Exit;
  if FState[Index] = 0 then
    Lookup(Index);
  if FState[Index] < 0 then Exit;
  if not FVarState[Index] then
  begin
    FVarState[Index] := True;
    if FFiles[Index] <> '' then
      FVars[Index] := FontVariations(FFiles[Index], FFaces[Index]);
  end;
  I := 0;
  while I + 2 <= High(FVars[Index]) do
  begin
    if (FVars[Index][I] = Selector) and (Codepoint >= FVars[Index][I + 1]) and
       (Codepoint <= FVars[Index][I + 2]) then
      Exit(True);
    Inc(I, 3);
  end;
end;

// A family of the font fallback of the system: the family of the font
// Pattern, with its characters and colour as Lookup has them
function TPixieFcFamilies.AddFamily(Pattern: Pointer): Integer;
const
  FcResultMatch = 0;
var
  S: PAnsiChar;
  CS: Pointer;
  B: LongInt;
  Name: string;
  I: Integer;
begin
  Result := -1;
  if FcPatternGetString(Pattern, 'family', 0, S) <> FcResultMatch then Exit;
  Name := string(UTF8String(S));
  for I := FEmoji + 1 to High(FNames) do
    if FNames[I] = Name then
      Exit(I);
  if FcPatternGetCharSet(Pattern, 'charset', 0, CS) <> FcResultMatch then
    Exit;
  Result := Length(FNames);
  SetLength(FNames, Result + 1);
  SetLength(FState, Result + 1);
  SetLength(FCharSets, Result + 1);
  SetLength(FColor, Result + 1);
  SetLength(FFontFamilies, Result + 1);
  SetLength(FFiles, Result + 1);
  SetLength(FFaces, Result + 1);
  SetLength(FBlank, Result + 1);
  SetLength(FVarState, Result + 1);
  SetLength(FVars, Result + 1);
  FNames[Result] := Name;
  FFontFamilies[Result] := Name;
  FCharSets[Result] := FcCharSetCopy(CS);
  FState[Result] := 1;
  if FcPatternGetString(Pattern, 'file', 0, S) = FcResultMatch then
    FFiles[Result] := string(UTF8String(S));
  if not Assigned(FcPatternGetInteger) or
     (FcPatternGetInteger(Pattern, 'index', 0, B) <> FcResultMatch) then
    B := 0;
  FFaces[Result] := B and $FFFF;
  FColor[Result] := (FcPatternGetBool(Pattern, 'color', 0, B) =
    FcResultMatch) and (B <> 0) and (FFiles[Result] <> '') and
    FontFileHasColor(FFiles[Result], FFaces[Result], FColorLevel);
end;

function TPixieFcFamilies.Fallback(Codepoint: UInt32; Color: Boolean): Integer;
const
  FcMatchPattern = 0;
  FcResultMatch = 0;
var
  P, F, CS: Pointer;
  Res, B: LongInt;
  S: PAnsiChar;
  I, J, Any: Integer;
  App, C: Boolean;
  Fonts: PPixieFcFontSet;
begin
  Result := -1;
  // Only with fonts of @font-face; else the fallback of the text system
  if FState[0] = 0 then
    Lookup(0);
  if (FAppFiles = nil) or not Assigned(FcFontSort) or
     not Assigned(FcFontSetDestroy) then
    Exit;
  if not FFallbackDone then
  begin
    FFallbackDone := True;
    P := FcPatternCreate();
    if P = nil then Exit;
    FcPatternAddString(P, 'family', PAnsiChar(UTF8Encode(FNames[0])));
    FcConfigSubstitute(FConfig, P, FcMatchPattern);
    FcDefaultSubstitute(P);
    FFallbacks := FcFontSort(FConfig, P, 0, nil, Res);
    FcPatternDestroy(P);
  end;
  if FFallbacks = nil then Exit;
  // A colour font for emoji (the emoji fonts first), else the first font
  // with no colour glyphs, else the first font
  if Color and Probe(FEmoji, Codepoint, C) then
    Exit(FEmoji);
  Fonts := PPixieFcFontSet(FFallbacks);
  Any := -1;
  for I := 0 to Fonts^.NFont - 1 do
  begin
    F := Fonts^.Fonts[I];
    if (FcPatternGetCharSet(F, 'charset', 0, CS) <> FcResultMatch) or
       (FcCharSetHasChar(CS, Codepoint) = 0) then
      Continue;
    App := False;
    if FcPatternGetString(F, 'file', 0, S) = FcResultMatch then
      for J := 0 to High(FAppFiles) do
        if FAppFiles[J] = string(UTF8String(S)) then
          App := True;
    if App then Continue;
    C := (FcPatternGetBool(F, 'color', 0, B) = FcResultMatch) and (B <> 0);
    if C = Color then
      Exit(AddFamily(F));
    if Any < 0 then
      Any := I;
  end;
  if Any >= 0 then
    Result := AddFamily(Fonts^.Fonts[Any]);
end;

function TPixieFcFamilies.FontFamily(Index: Integer): string;
begin
  Result := '';
  if (Index < 0) or (Index >= Length(FNames)) then Exit;
  if FState[Index] = 0 then
    Lookup(Index);
  Result := FFontFamilies[Index];
  if Result = '' then
    Result := FNames[Index];
end;

function TPixieFcFamilies.Runs(const Text: string): TPixieFamilyRuns;
begin
  Result := PixieFamilyRuns(Text, FEmoji, Probe, Variation, FEmoji,
    Fallback);
end;
{$ENDIF}

{$IFDEF DARWIN}
function CTString(const S: string): CFStringRef;
begin
  Result := CFStringCreateWithCString(nil, PAnsiChar(UTF8String(S)),
    kCFStringEncodingUTF8);
end;

function CTToString(S: CFStringRef): string;
var
  Buf: array[0..1023] of AnsiChar;
begin
  Result := '';
  if S = nil then Exit;
  if CFStringGetCString(S, @Buf[0], Length(Buf), kCFStringEncodingUTF8) then
    Result := string(UTF8String(PAnsiChar(@Buf[0])));
  CFRelease(S);
end;

// Whether the Core Text font is of the family Name
function CTFontIsFamily(Font: CTFontRef; const Name: string): Boolean;
begin
  Result := (Font <> nil) and
    (SameText(CTToString(CTFontCopyFamilyName(Font)), Name) or
     SameText(CTToString(CTFontCopyFullName(Font)), Name) or
     SameText(CTToString(CTFontCopyPostScriptName(Font)), Name));
end;

function PixieCTSystemHasFamily(const Name: string): Boolean;
var
  CFName: CFStringRef;
  Font: CTFontRef;
begin
  if Name = '' then Exit(False);
  if Name[1] = '.' then Exit(True);
  CFName := CTString(Name);
  if CFName = nil then Exit(False);
  Font := CTFontCreateWithName(CFName, 12, nil);
  CFRelease(CFName);
  Result := CTFontIsFamily(Font, Name);
  if Font <> nil then
    CFRelease(Font);
end;

// A table of a Core Text font, empty if it has none
function CTFontTable(Font: CTFontRef; const Tag: AnsiString): TBytes;
var
  Data: CFDataRef;
  T: CTFontTableTag;
begin
  Result := nil;
  T := (CTFontTableTag(Ord(Tag[1])) shl 24) or
    (CTFontTableTag(Ord(Tag[2])) shl 16) or
    (CTFontTableTag(Ord(Tag[3])) shl 8) or CTFontTableTag(Ord(Tag[4]));
  Data := CTFontCopyTable(Font, T, kCTFontTableOptionNoOptions);
  if Data = nil then Exit;
  SetLength(Result, CFDataGetLength(Data));
  if Length(Result) > 0 then
    Move(CFDataGetBytePtr(Data)^, Result[0], Length(Result));
  CFRelease(Data);
end;

// The UTF-16 units of a character
function CTUnits(Codepoint: UInt32; out U: array of UniChar): Integer;
begin
  if Codepoint >= $10000 then
  begin
    U[0] := UniChar($D800 + ((Codepoint - $10000) shr 10));
    U[1] := UniChar($DC00 + ((Codepoint - $10000) and $3FF));
    Result := 2;
  end
  else
  begin
    U[0] := UniChar(Codepoint);
    Result := 1;
  end;
end;

constructor TPixieCTFamilies.Create(const Names: TPixieStringArray;
  const Fonts: array of Pointer);
var
  I, N: Integer;
  Emoji: CTFontRef;
  U: array[0..1] of UniChar;
  Str: CFStringRef;
begin
  inherited Create;
  N := Length(Names);
  FEmoji := N;
  SetLength(FNames, N + 1);
  SetLength(FFonts, N + 1);
  for I := 0 to N - 1 do
  begin
    FNames[I] := Names[I];
    if I <= High(Fonts) then
      FFonts[I] := Fonts[I];
    if FFonts[I] <> nil then
      CFRetain(FFonts[I]);
  end;
  // The emoji font of the system: the font Core Text takes for an emoji
  // with U+FE0F in text of the first family
  Emoji := nil;
  if (N > 0) and (FFonts[0] <> nil) then
  begin
    CTUnits($1F600, U);
    Str := CFStringCreateWithCharacters(nil, @U[0], 2);
    if Str <> nil then
    begin
      Emoji := CTFontCreateForString(CTFontRef(FFonts[0]), Str,
        CFRangeMake(0, 2));
      CFRelease(Str);
    end;
  end;
  FFonts[N] := Emoji;
  if Emoji <> nil then
    FNames[N] := CTToString(CTFontCopyFamilyName(Emoji));
  SetLength(FColor, N + 1);
  SetLength(FVarState, N + 1);
  SetLength(FVars, N + 1);
end;

destructor TPixieCTFamilies.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FFonts) do
    if FFonts[I] <> nil then
      CFRelease(FFonts[I]);
  inherited;
end;

function TPixieCTFamilies.Count: Integer;
begin
  Result := Length(FNames);
end;

function TPixieCTFamilies.Font(Index: Integer): Pointer;
begin
  if (Index < 0) or (Index > High(FFonts)) then
    Exit(nil);
  Result := FFonts[Index];
end;

// The colour glyphs of the font of family Index
procedure TPixieCTFamilies.Inspect(Index: Integer);
var
  Tags: CFArrayRef;
  I: Integer;
  Tag: PtrUInt;
  B: TBytes;
begin
  FColor[Index] := 2;
  Tags := CTFontCopyAvailableTables(CTFontRef(FFonts[Index]),
    kCTFontTableOptionNoOptions);
  if Tags = nil then Exit;
  try
    // The tags are the values of the array, not objects
    for I := 0 to CFArrayGetCount(Tags) - 1 do
    begin
      Tag := PtrUInt(CFArrayGetValueAtIndex(Tags, I));
      if (Tag = $73626978) or (Tag = $53564720) then // 'sbix', 'SVG '
      begin
        FColor[Index] := 1;
        Exit;
      end;
      if Tag = $434F4C52 then // 'COLR'
      begin
        B := CTFontTable(CTFontRef(FFonts[Index]), 'COLR');
        if Length(B) >= 2 then
        begin
          if TableU16(B, 0) <= PixieCTColorLevel then
          begin
            FColor[Index] := 1;
            Exit;
          end;
          FColor[Index] := 3;
        end;
      end;
      if (Tag = $43424454) and (FColor[Index] = 2) then // 'CBDT'
        FColor[Index] := 3;
    end;
  finally
    CFRelease(Tags);
  end;
end;

function TPixieCTFamilies.Probe(Index: Integer; Codepoint: UInt32;
  out Color: Boolean): Boolean;
var
  U: array[0..1] of UniChar;
  G: array[0..1] of CGGlyph;
  N: Integer;
  Path: CGPathRef;
begin
  Result := False;
  Color := False;
  if (Index < 0) or (Index > High(FFonts)) or (FFonts[Index] = nil) then
    Exit;
  if FColor[Index] = 0 then
    Inspect(Index);
  Color := FColor[Index] = 1;
  N := CTUnits(Codepoint, U);
  G[0] := 0;
  G[1] := 0;
  if (CTFontGetGlyphsForCharacters(CTFontRef(FFonts[Index]), @U[0],
    @G[0], N) = 0) or (G[0] = 0) then
    Exit;
  Result := True;
  // Colour glyphs Core Text does not draw: a glyph with no outline is
  // empty (a space has none anyway)
  if (FColor[Index] = 3) and (Codepoint <> $20) and (Codepoint <> $A0) and
     not ((Codepoint >= $2000) and (Codepoint <= $200A)) and
     (Codepoint <> $3000) then
  begin
    Path := CTFontCreatePathForGlyph(CTFontRef(FFonts[Index]), G[0], nil);
    if Path = nil then
      Exit(False);
    CGPathRelease(Path);
  end;
end;

function TPixieCTFamilies.Variation(Index: Integer;
  Codepoint, Selector: UInt32): Boolean;
var
  I: Integer;
begin
  Result := False;
  if (Index < 0) or (Index > High(FFonts)) or (FFonts[Index] = nil) then
    Exit;
  if not FVarState[Index] then
  begin
    FVarState[Index] := True;
    FVars[Index] := CmapVariations(CTFontTable(CTFontRef(FFonts[Index]),
      'cmap'));
  end;
  I := 0;
  while I + 2 <= High(FVars[Index]) do
  begin
    if (FVars[Index][I] = Selector) and (Codepoint >= FVars[Index][I + 1]) and
       (Codepoint <= FVars[Index][I + 2]) then
      Exit(True);
    Inc(I, 3);
  end;
end;

function TPixieCTFamilies.Runs(const Text: string): TPixieFamilyRuns;
begin
  Result := PixieFamilyRuns(Text, FEmoji, Probe, Variation, FEmoji, nil);
end;

function PixieCTApplyFamilies(Str: Pointer; const Text: string;
  List: TPixieCTFamilies): Pointer;
var
  R: TPixieFamilyRuns;
  Map: array of Integer;  // byte offset (from 0) -> UTF-16 index
  Mut: CFMutableAttributedStringRef;
  I, B, U, L, S, E: Integer;
  F: Pointer;
begin
  Result := Str;
  if (Str = nil) or (List = nil) or (Text = '') then Exit;
  R := List.Runs(Text);
  if R = nil then Exit;
  SetLength(Map, Length(Text) + 1);
  B := 0;
  U := 0;
  while B < Length(Text) do
  begin
    I := Ord(Text[B + 1]);
    if I < $80 then L := 1
    else if I < $E0 then L := 2
    else if I < $F0 then L := 3
    else L := 4;
    if B + L > Length(Text) then
      L := Length(Text) - B;
    for I := 0 to L - 1 do
      Map[B + I] := U;
    Inc(B, L);
    if L = 4 then Inc(U, 2) else Inc(U);
  end;
  Map[Length(Text)] := U;
  if U <> CFAttributedStringGetLength(CFAttributedStringRef(Str)) then Exit;
  Mut := CFAttributedStringCreateMutableCopy(nil, 0,
    CFAttributedStringRef(Str));
  if Mut = nil then Exit;
  CFAttributedStringBeginEditing(Mut);
  for I := 0 to High(R) do
  begin
    F := List.Font(R[I].Family);
    if F = nil then Continue;
    S := Map[R[I].Start];
    E := Map[R[I].Start + R[I].Len];
    if E > S then
      CFAttributedStringSetAttribute(Mut, CFRangeMake(S, E - S),
        kCTFontAttributeName, F);
  end;
  CFAttributedStringEndEditing(Mut);
  CFRelease(Str);
  Result := Mut;
end;
{$ENDIF}

// Big-endian values of font data
function FontU16(const B: TBytes; Off: Integer): Cardinal;
begin
  Result := (Cardinal(B[Off]) shl 8) or B[Off + 1];
end;

function FontU32(const B: TBytes; Off: Integer): Cardinal;
begin
  Result := (Cardinal(B[Off]) shl 24) or (Cardinal(B[Off + 1]) shl 16) or
    (Cardinal(B[Off + 2]) shl 8) or B[Off + 3];
end;

procedure FontPut16(var B: TBytes; Off: Integer; V: Cardinal);
begin
  B[Off] := Byte(V shr 8);
  B[Off + 1] := Byte(V and $FF);
end;

procedure FontPut32(var B: TBytes; Off: Integer; V: Cardinal);
begin
  B[Off] := Byte(V shr 24);
  B[Off + 1] := Byte((V shr 16) and $FF);
  B[Off + 2] := Byte((V shr 8) and $FF);
  B[Off + 3] := Byte(V and $FF);
end;

function FontTableChecksum(const B: TBytes; Off, Len: Integer): Cardinal;
var
  Sum: UInt64;
  I, K: Integer;
  W: Cardinal;
begin
  Sum := 0;
  I := 0;
  while I < Len do
  begin
    W := 0;
    for K := 0 to 3 do
    begin
      W := W shl 8;
      if I + K < Len then
        W := W or B[Off + I + K];
    end;
    Sum := (Sum + W) and $FFFFFFFF;
    Inc(I, 4);
  end;
  Result := Cardinal(Sum);
end;

// The cmap with a subtable of format 4 (Windows, BMP) made from its
// subtable of format 12; nil if it has one already or has no format 12
function CmapWithFormat4(const Cmap: TBytes): TBytes;
type
  TSeg = record
    S, E, Delta: Cardinal;
  end;
  TRec = record
    Plat, Enc, Off: Cardinal;
  end;
var
  NumTables, I, J, Sub, Len, NewLen, Pos, SegCount, P2, Exp: Integer;
  Groups, G, GS, GE, GG: Cardinal;
  Segs: array of TSeg;
  Recs: array of TRec;
  R: TRec;
begin
  Result := nil;
  Len := Length(Cmap);
  if Len < 4 then Exit;
  NumTables := FontU16(Cmap, 2);
  if 4 + NumTables * 8 > Len then Exit;
  Sub := -1;
  SetLength(Recs, NumTables + 1);
  for I := 0 to NumTables - 1 do
  begin
    Recs[I].Plat := FontU16(Cmap, 4 + I * 8);
    Recs[I].Enc := FontU16(Cmap, 6 + I * 8);
    Recs[I].Off := FontU32(Cmap, 8 + I * 8);
    if (Recs[I].Plat = 3) and (Recs[I].Enc = 1) then Exit;
    if (Sub < 0) and (Int64(Recs[I].Off) + 16 <= Len) and
       (FontU16(Cmap, Recs[I].Off) = 12) and
       (((Recs[I].Plat = 3) and (Recs[I].Enc = 10)) or
        ((Recs[I].Plat = 0) and ((Recs[I].Enc = 4) or
         (Recs[I].Enc = 6)))) then
      Sub := Recs[I].Off;
  end;
  if Sub < 0 then Exit;
  Groups := FontU32(Cmap, Sub + 12);
  if Int64(Sub) + 16 + Int64(Groups) * 12 > Len then Exit;
  SegCount := 0;
  Segs := nil;
  G := 0;
  while G < Groups do
  begin
    GS := FontU32(Cmap, Sub + 16 + Integer(G) * 12);
    GE := FontU32(Cmap, Sub + 20 + Integer(G) * 12);
    GG := FontU32(Cmap, Sub + 24 + Integer(G) * 12);
    Inc(G);
    if GS > $FFFE then Break;
    if GE > $FFFE then GE := $FFFE;
    if GE < GS then Continue;
    SetLength(Segs, SegCount + 1);
    Segs[SegCount].S := GS;
    Segs[SegCount].E := GE;
    Segs[SegCount].Delta := (GG + $10000 - GS) and $FFFF;
    Inc(SegCount);
  end;
  SetLength(Segs, SegCount + 1);
  Segs[SegCount].S := $FFFF;
  Segs[SegCount].E := $FFFF;
  Segs[SegCount].Delta := 1;
  Inc(SegCount);
  NewLen := 16 + SegCount * 8;
  if NewLen > $FFFF then Exit;
  // The old table with one more encoding record (its subtables 8 bytes
  // further), then the new subtable
  SetLength(Result, Len + 8 + NewLen);
  FillChar(Result[0], Length(Result), 0);
  Move(Cmap[0], Result[0], 4);
  if Len > 4 + NumTables * 8 then
    Move(Cmap[4 + NumTables * 8], Result[4 + (NumTables + 1) * 8],
      Len - 4 - NumTables * 8);
  FontPut16(Result, 2, NumTables + 1);
  for I := 0 to NumTables - 1 do
    Inc(Recs[I].Off, 8);
  Recs[NumTables].Plat := 3;
  Recs[NumTables].Enc := 1;
  Recs[NumTables].Off := Len + 8;
  for I := 1 to NumTables do
  begin
    R := Recs[I];
    J := I - 1;
    while (J >= 0) and ((Recs[J].Plat > R.Plat) or
      ((Recs[J].Plat = R.Plat) and (Recs[J].Enc > R.Enc))) do
    begin
      Recs[J + 1] := Recs[J];
      Dec(J);
    end;
    Recs[J + 1] := R;
  end;
  for I := 0 to NumTables do
  begin
    FontPut16(Result, 4 + I * 8, Recs[I].Plat);
    FontPut16(Result, 6 + I * 8, Recs[I].Enc);
    FontPut32(Result, 8 + I * 8, Recs[I].Off);
  end;
  Pos := Len + 8;
  P2 := 1;
  Exp := 0;
  while P2 * 2 <= SegCount do
  begin
    P2 := P2 * 2;
    Inc(Exp);
  end;
  FontPut16(Result, Pos, 4);
  FontPut16(Result, Pos + 2, NewLen);
  FontPut16(Result, Pos + 4, 0);
  FontPut16(Result, Pos + 6, SegCount * 2);
  FontPut16(Result, Pos + 8, P2 * 2);
  FontPut16(Result, Pos + 10, Exp);
  FontPut16(Result, Pos + 12, SegCount * 2 - P2 * 2);
  // endCode, reservedPad, startCode, idDelta; idRangeOffset stays 0
  for I := 0 to SegCount - 1 do
  begin
    FontPut16(Result, Pos + 14 + I * 2, Segs[I].E);
    FontPut16(Result, Pos + 16 + (SegCount + I) * 2, Segs[I].S);
    FontPut16(Result, Pos + 16 + (2 * SegCount + I) * 2, Segs[I].Delta);
  end;
end;

function PixieAddEmptyOutlines(Data: Pointer; Size: Integer;
  out Patched: TBytes): Boolean;
type
  TTable = record
    Tag: Cardinal;
    Data: TBytes;
  end;
const
  TagGlyf = $676C7966; TagLoca = $6C6F6361; TagCff = $43464620;
  TagCff2 = $43464632; TagCbdt = $43424454; TagSbix = $73626978;
  TagHead = $68656164; TagMaxp = $6D617870; TagCmap = $636D6170;
var
  Src, NewCmap: TBytes;
  Tables: array of TTable;
  T: TTable;
  NumTables, I, J, Len, Pos, P2, Exp, NumGlyphs, HeadI, MaxpI,
    CmapI: Integer;
  Off, TLen: Int64;
  Version, Tag: Cardinal;
  Bitmaps: Boolean;
begin
  Result := False;
  Patched := nil;
  if (Data = nil) or (Size < 12) then Exit;
  SetLength(Src, Size);
  Move(Data^, Src[0], Size);
  Version := FontU32(Src, 0);
  if (Version <> $00010000) and (Version <> $74727565) then Exit;
  NumTables := FontU16(Src, 4);
  if 12 + NumTables * 16 > Size then Exit;
  Bitmaps := False;
  HeadI := -1;
  MaxpI := -1;
  CmapI := -1;
  SetLength(Tables, NumTables);
  for I := 0 to NumTables - 1 do
  begin
    Tag := FontU32(Src, 12 + I * 16);
    Off := FontU32(Src, 20 + I * 16);
    TLen := FontU32(Src, 24 + I * 16);
    if Off + TLen > Size then Exit;
    if (Tag = TagGlyf) or (Tag = TagLoca) or (Tag = TagCff) or
       (Tag = TagCff2) then Exit;
    if (Tag = TagCbdt) or (Tag = TagSbix) then Bitmaps := True;
    if Tag = TagHead then HeadI := I;
    if Tag = TagMaxp then MaxpI := I;
    if Tag = TagCmap then CmapI := I;
    Tables[I].Tag := Tag;
    SetLength(Tables[I].Data, TLen);
    if TLen > 0 then
      Move(Src[Off], Tables[I].Data[0], TLen);
  end;
  if not Bitmaps or (HeadI < 0) or (MaxpI < 0) or
     (Length(Tables[HeadI].Data) < 54) or
     (Length(Tables[MaxpI].Data) < 6) then Exit;
  NumGlyphs := FontU16(Tables[MaxpI].Data, 4);
  // maxp version 0.5 becomes version 1.0 (TrueType outlines)
  if Length(Tables[MaxpI].Data) < 32 then
  begin
    J := Length(Tables[MaxpI].Data);
    SetLength(Tables[MaxpI].Data, 32);
    FillChar(Tables[MaxpI].Data[J], 32 - J, 0);
    FontPut32(Tables[MaxpI].Data, 0, $00010000);
  end;
  if CmapI >= 0 then
  begin
    NewCmap := CmapWithFormat4(Tables[CmapI].Data);
    if NewCmap <> nil then
      Tables[CmapI].Data := NewCmap;
  end;
  SetLength(Tables, NumTables + 2);
  Tables[NumTables].Tag := TagGlyf;
  SetLength(Tables[NumTables].Data, 1);
  Tables[NumTables].Data[0] := 0;
  Tables[NumTables + 1].Tag := TagLoca;
  if FontU16(Tables[HeadI].Data, 50) = 0 then
    SetLength(Tables[NumTables + 1].Data, (NumGlyphs + 1) * 2)
  else
    SetLength(Tables[NumTables + 1].Data, (NumGlyphs + 1) * 4);
  FillChar(Tables[NumTables + 1].Data[0],
    Length(Tables[NumTables + 1].Data), 0);
  Inc(NumTables, 2);
  // Table records in the order of their tags
  for I := 1 to NumTables - 1 do
  begin
    T := Tables[I];
    J := I - 1;
    while (J >= 0) and (Tables[J].Tag > T.Tag) do
    begin
      Tables[J + 1] := Tables[J];
      Dec(J);
    end;
    Tables[J + 1] := T;
  end;
  Len := 12 + NumTables * 16;
  for I := 0 to NumTables - 1 do
    Inc(Len, (Length(Tables[I].Data) + 3) and not 3);
  SetLength(Patched, Len);
  FillChar(Patched[0], Len, 0);
  P2 := 1;
  Exp := 0;
  while P2 * 2 <= NumTables do
  begin
    P2 := P2 * 2;
    Inc(Exp);
  end;
  FontPut32(Patched, 0, Version);
  FontPut16(Patched, 4, NumTables);
  FontPut16(Patched, 6, P2 * 16);
  FontPut16(Patched, 8, Exp);
  FontPut16(Patched, 10, NumTables * 16 - P2 * 16);
  Pos := 12 + NumTables * 16;
  for I := 0 to NumTables - 1 do
  begin
    Len := Length(Tables[I].Data);
    if Len > 0 then
      Move(Tables[I].Data[0], Patched[Pos], Len);
    FontPut32(Patched, 12 + I * 16, Tables[I].Tag);
    FontPut32(Patched, 16 + I * 16, FontTableChecksum(Patched, Pos, Len));
    FontPut32(Patched, 20 + I * 16, Pos);
    FontPut32(Patched, 24 + I * 16, Len);
    Inc(Pos, (Len + 3) and not 3);
  end;
  Result := True;
end;

{ TPixieFontTables }

procedure TPixieFontTables.Init(const AColr, AHead, ALoca: TBytes;
  ABitmaps: Boolean; AColorLevel: Integer);
begin
  Colr := AColr;
  Head := AHead;
  Loca := ALoca;
  Bitmaps := ABitmaps;
  ColorLevel := AColorLevel;
  Variations := nil;
end;

procedure TPixieFontTables.ReadVariations(const Cmap: TBytes);
begin
  Variations := CmapVariations(Cmap);
end;

// The record of Glyph in a sorted array of records of Size bytes with the
// glyph id first (COLR: base glyph records, base glyph paint records)
function ColrHasGlyph(const B: TBytes; Off, Count, Size: Int64;
  Glyph: Cardinal): Boolean;
var
  Lo, Hi, Mid: Int64;
  G: Cardinal;
begin
  Result := False;
  if (Off <= 0) or (Off + Count * Size > Length(B)) then Exit;
  Lo := 0;
  Hi := Count - 1;
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) div 2;
    G := TableU16(B, Off + Mid * Size);
    if G = Glyph then Exit(True);
    if G < Glyph then
      Lo := Mid + 1
    else
      Hi := Mid - 1;
  end;
end;

function TPixieFontTables.Color: Boolean;
var
  ListOff: Cardinal;
begin
  Result := Bitmaps;
  if Result or (Length(Colr) < 14) or (ColorLevel < 0) then Exit;
  // Layers of version 0 (base glyph records), of version 1 (base glyph
  // list) if the canvas draws them
  if TableU16(Colr, 2) > 0 then
    Exit(True);
  if (ColorLevel >= 1) and (TableU16(Colr, 0) >= 1) and
     (Length(Colr) >= 18) then
  begin
    ListOff := TableU32(Colr, 14);
    Result := (ListOff <> 0) and (TableU32(Colr, ListOff) > 0);
  end;
end;

function TPixieFontTables.Blank(Glyph: Cardinal): Boolean;
var
  Layers, Drawn: Boolean;
  ListOff, A, Z, Glyphs: Cardinal;
  Short: Boolean;
begin
  Result := False;
  if (Length(Colr) < 14) or (Length(Head) < 54) or (Length(Loca) = 0) then
    Exit;
  // A base glyph of colour layers, and whether the canvas draws them
  Layers := ColrHasGlyph(Colr, TableU32(Colr, 4), TableU16(Colr, 2), 6,
    Glyph);
  Drawn := Layers and (ColorLevel >= 0);
  if not Drawn and (TableU16(Colr, 0) >= 1) and (Length(Colr) >= 18) then
  begin
    ListOff := TableU32(Colr, 14);
    if (ListOff <> 0) and ColrHasGlyph(Colr, ListOff + 4,
      TableU32(Colr, ListOff), 6, Glyph) then
    begin
      Layers := True;
      Drawn := ColorLevel >= 1;
    end;
  end;
  if not Layers or Drawn then Exit;
  // No outline: an empty entry of loca
  Short := TableU16(Head, 50) = 0;
  if Short then
    Glyphs := Length(Loca) div 2
  else
    Glyphs := Length(Loca) div 4;
  if Glyph + 1 >= Glyphs then Exit;
  if Short then
  begin
    A := TableU16(Loca, 2 * Glyph);
    Z := TableU16(Loca, 2 * Glyph + 2);
  end
  else
  begin
    A := TableU32(Loca, 4 * Glyph);
    Z := TableU32(Loca, 4 * Glyph + 4);
  end;
  Result := Z <= A;
end;

function TPixieFontTables.HasVariation(Codepoint, Selector: UInt32): Boolean;
var
  I: Integer;
begin
  Result := False;
  I := 0;
  while I + 2 <= High(Variations) do
  begin
    if (Variations[I] = Selector) and (Codepoint >= Variations[I + 1]) and
       (Codepoint <= Variations[I + 2]) then
      Exit(True);
    Inc(I, 3);
  end;
end;

function PixieFontFamilyIsMonospace(const CssFamily: string): Boolean;
begin
  // Only the generic family alone, as Chrome counts it: not a list
  // ("monospace, monospace" keeps the size), not a quoted name
  Result := SameText(Trim(StringReplace(CssFamily, #9, ' ', [rfReplaceAll])),
    'monospace');
end;

{ TPixieFontDescription }

procedure TPixieFontDescription.Init;
begin
  Family := '';
  Size := 0;
  Style := fstNormal;
  Variant := fvNormal;
  Weight := 400;
  DecorationLine := TextDecorationLineNone;
  DecorationStyle := tdsSOlid;
  DecorationColor := TPixieWebColor.CurrentColor;
  EmphasisStyle := '';
  EmphasisColor := TPixieWebColor.CurrentColor;
  EmphasisPosition := TextEmphasisPositionOver;
end;

function TPixieFontDescription.Hash: string;
begin
  // Decoration is not part of font identity — drawn at element level
  Result := Family +
    ':sz=' + FloatToStr(Size) +
    ':st=' + IntToStr(Ord(Style)) +
    ':va=' + IntToStr(Ord(Variant)) +
    ':w=' + IntToStr(Weight) +
    ':ephs=' + EmphasisStyle +
    ':ephc=' + EmphasisColor.ToString +
    ':ephp=' + IntToStr(EmphasisPosition);
end;

end.
