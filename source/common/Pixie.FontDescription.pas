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
type
  TPixieFontCheckFunc = function(const Name: string): Boolean;

function PixieResolveFontFamily(const CssFamily: string;
  CheckFont: TPixieFontCheckFunc): string;

type
  TPixieStringArray = array of string;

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

// A font whose glyphs are only colour bitmaps (CBDT, sbix), with no glyf
// or CFF outlines, given empty outlines (glyf, loca) and a cmap subtable
// of format 4: DirectWrite and GDI take such a font only with all three
// (as the "Windows compatible" build of Noto Color Emoji has them).
// False: the font needs no change (Patched is nil).
function PixieAddEmptyOutlines(Data: Pointer; Size: Integer;
  out Patched: TBytes): Boolean;

// Returns True if the first name in a CSS font-family list is the generic
// "monospace" keyword. Used by the CSS cascade to replicate Chrome's quirk
// where keyword font sizes resolve against a 13px base in a monospace
// context.
function PixieFontFamilyIsMonospace(const CssFamily: string): Boolean;

const
  PixieSmallCapsScale = 0.8;

implementation

function MapGenericFamily(const Name: string): string;
var
  Lower: string;
begin
  Lower := LowerCase(Name);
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

function PixieResolveFontFamily(const CssFamily: string;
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

function PixieResolveFontFamilies(const CssFamily: string;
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
  if Count = 0 then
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

function PixieFontFamilyIsMonospace(const CssFamily: string): Boolean;
var
  I, J, Len: Integer;
begin
  Len := Length(CssFamily);
  I := 1;
  while (I <= Len) and ((CssFamily[I] = ' ') or (CssFamily[I] = #9) or
                        (CssFamily[I] = '"') or (CssFamily[I] = '''')) do
    Inc(I);
  J := I;
  while (J <= Len) and (CssFamily[J] <> ',') and (CssFamily[J] <> '"') and
        (CssFamily[J] <> '''') do
    Inc(J);
  Result := SameText(Trim(Copy(CssFamily, I, J - I)), 'monospace');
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
