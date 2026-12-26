unit Pixie.Utf8;

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

interface

function ReadUtf8Char(const Str: string; var Index: Integer): UInt32;
procedure PrevUtf8Char(const Str: string; var Index: Integer);
procedure AppendUtf8Char(var Str: string; Ch: UInt32);

// Emoji presentation, as the emoji segmenter of Qt 6.9 tells it (the
// emoji properties of Unicode): a character with the default emoji
// presentation, or a character of emoji followed by U+FE0F, an emoji
// modifier sequence (skin tone), a keycap, a flag (two regional
// indicators), a tag sequence or a ZWJ sequence of emoji. Text of emoji
// presentation is drawn with a colour emoji font.
function IsEmojiChar(Ch: UInt32): Boolean;
function IsEmojiPresentationChar(Ch: UInt32): Boolean;
// The end (the index after it) of the cluster of Str at Index: an emoji
// sequence or one character; Emoji: of emoji presentation
function EmojiClusterEnd(const Str: string; Index: Integer;
  out Emoji: Boolean): Integer;
// Str has text of emoji presentation
function HasEmojiPresentation(const Str: string): Boolean;

implementation

{$IFDEF FPC}

// ---------------------------------------------------------------------------
// FPC implementation — string is UTF-8 (AnsiString)
// ---------------------------------------------------------------------------

function ReadUtf8Char(const Str: string; var Index: Integer): UInt32;
var
  B1, B2, B3, B4: Byte;
  Len: Integer;
begin
  Len := Length(Str);
  if Index > Len then
    Exit(0);

  B1 := Ord(Str[Index]);
  Inc(Index);

  // 1-byte sequence: 0xxxxxxx
  if (B1 and $80) = 0 then
    Exit(B1);

  // 2-byte sequence: 110yyyyy 10xxxxxx
  if (B1 and $E0) = $C0 then
  begin
    Result := (B1 and $1F) shl 6;
    if Index <= Len then
    begin
      Result := Result or (Ord(Str[Index]) and $3F);
      Inc(Index);
    end;
    Exit;
  end;

  // 3-byte sequence: 1110zzzz 10yyyyyy 10xxxxxx
  if (B1 and $F0) = $E0 then
  begin
    Result := (B1 and $0F) shl 12;
    if Index <= Len then
    begin
      B2 := Ord(Str[Index]);
      Inc(Index);
      Result := Result or ((B2 and $3F) shl 6);
    end;
    if Index <= Len then
    begin
      Result := Result or (Ord(Str[Index]) and $3F);
      Inc(Index);
    end;
    Exit;
  end;

  // 4-byte sequence: 11110uuu 10zzzzzz 10yyyyyy 10xxxxxx
  if (B1 and $F8) = $F0 then
  begin
    B2 := 0;
    B3 := 0;
    B4 := 0;
    if Index <= Len then
    begin
      B2 := Ord(Str[Index]) and $3F;
      Inc(Index);
    end;
    if Index <= Len then
    begin
      B3 := Ord(Str[Index]) and $3F;
      Inc(Index);
    end;
    if Index <= Len then
    begin
      B4 := Ord(Str[Index]) and $3F;
      Inc(Index);
    end;
    Result := ((B1 and $07) shl 18) or (B2 shl 12) or (B3 shl 6) or B4;
    Exit;
  end;

  // Invalid byte
  Result := $FFFD;
end;

procedure PrevUtf8Char(const Str: string; var Index: Integer);
begin
  // Skip continuation bytes (10xxxxxx)
  while (Index > 1) do
  begin
    Dec(Index);
    if (Ord(Str[Index]) shr 6) <> 2 then
      Break;
  end;
end;

procedure AppendUtf8Char(var Str: string; Ch: UInt32);
var
  Len: Integer;
begin
  Len := Length(Str);
  if Ch <= $7F then
  begin
    SetLength(Str, Len + 1);
    Str[Len + 1] := Char(Ch);
  end
  else if Ch <= $7FF then
  begin
    SetLength(Str, Len + 2);
    Str[Len + 1] := Char((Ch shr 6) + 192);
    Str[Len + 2] := Char((Ch and 63) + 128);
  end
  else if (Ch >= $D800) and (Ch <= $DFFF) then
  begin
    // Surrogate: skip (error)
  end
  else if Ch <= $FFFF then
  begin
    SetLength(Str, Len + 3);
    Str[Len + 1] := Char((Ch shr 12) + 224);
    Str[Len + 2] := Char(((Ch shr 6) and 63) + 128);
    Str[Len + 3] := Char((Ch and 63) + 128);
  end
  else if Ch <= $10FFFF then
  begin
    SetLength(Str, Len + 4);
    Str[Len + 1] := Char((Ch shr 18) + 240);
    Str[Len + 2] := Char(((Ch shr 12) and 63) + 128);
    Str[Len + 3] := Char(((Ch shr 6) and 63) + 128);
    Str[Len + 4] := Char((Ch and 63) + 128);
  end;
end;

{$ELSE}

// ---------------------------------------------------------------------------
// Delphi implementation — string is UTF-16 (UnicodeString)
// ---------------------------------------------------------------------------

function ReadUtf8Char(const Str: string; var Index: Integer): UInt32;
var
  W: Word;
  Len: Integer;
begin
  Len := Length(Str);
  if Index > Len then
    Exit(0);

  W := Ord(Str[Index]);
  Inc(Index);

  // BMP character (not a surrogate)
  if (W < $D800) or (W > $DFFF) then
    Exit(W);

  // High surrogate — read low surrogate to form full codepoint
  if (W >= $D800) and (W <= $DBFF) then
  begin
    Result := (W - $D800) shl 10;
    if Index <= Len then
    begin
      W := Ord(Str[Index]);
      if (W >= $DC00) and (W <= $DFFF) then
      begin
        Result := (Result or UInt32(W - $DC00)) + $10000;
        Inc(Index);
      end
      else
        Result := $FFFD;
    end
    else
      Result := $FFFD;
    Exit;
  end;

  // Lone low surrogate
  Result := $FFFD;
end;

procedure PrevUtf8Char(const Str: string; var Index: Integer);
var
  W: Word;
begin
  if Index > 1 then
  begin
    Dec(Index);
    W := Ord(Str[Index]);
    // If we landed on a low surrogate, skip back past the high surrogate
    if (W >= $DC00) and (W <= $DFFF) and (Index > 1) then
      Dec(Index);
  end;
end;

procedure AppendUtf8Char(var Str: string; Ch: UInt32);
var
  Len: Integer;
begin
  if (Ch >= $D800) and (Ch <= $DFFF) then
    Exit; // Surrogate: skip (error)

  Len := Length(Str);
  if Ch <= $FFFF then
  begin
    SetLength(Str, Len + 1);
    Str[Len + 1] := Char(Ch);
  end
  else if Ch <= $10FFFF then
  begin
    Ch := Ch - $10000;
    SetLength(Str, Len + 2);
    Str[Len + 1] := Char($D800 + (Ch shr 10));
    Str[Len + 2] := Char($DC00 + (Ch and $3FF));
  end;
end;

{$ENDIF}

// ---------------------------------------------------------------------------
// Emoji presentation
// ---------------------------------------------------------------------------

const
  // Unicode emoji properties (Unicode 17): pairs of the first and last
  // character of each range
  EmojiRanges: array[0..301] of UInt32 = (
    $23, $23, $2A, $2A, $30, $39, $A9, $A9, $AE, $AE, $203C, $203C,
    $2049, $2049, $2122, $2122, $2139, $2139, $2194, $2199, $21A9, $21AA,
    $231A, $231B, $2328, $2328, $23CF, $23CF, $23E9, $23F3, $23F8, $23FA,
    $24C2, $24C2, $25AA, $25AB, $25B6, $25B6, $25C0, $25C0, $25FB, $25FE,
    $2600, $2604, $260E, $260E, $2611, $2611, $2614, $2615, $2618, $2618,
    $261D, $261D, $2620, $2620, $2622, $2623, $2626, $2626, $262A, $262A,
    $262E, $262F, $2638, $263A, $2640, $2640, $2642, $2642, $2648, $2653,
    $265F, $2660, $2663, $2663, $2665, $2666, $2668, $2668, $267B, $267B,
    $267E, $267F, $2692, $2697, $2699, $2699, $269B, $269C, $26A0, $26A1,
    $26A7, $26A7, $26AA, $26AB, $26B0, $26B1, $26BD, $26BE, $26C4, $26C5,
    $26C8, $26C8, $26CE, $26CF, $26D1, $26D1, $26D3, $26D4, $26E9, $26EA,
    $26F0, $26F5, $26F7, $26FA, $26FD, $26FD, $2702, $2702, $2705, $2705,
    $2708, $270D, $270F, $270F, $2712, $2712, $2714, $2714, $2716, $2716,
    $271D, $271D, $2721, $2721, $2728, $2728, $2733, $2734, $2744, $2744,
    $2747, $2747, $274C, $274C, $274E, $274E, $2753, $2755, $2757, $2757,
    $2763, $2764, $2795, $2797, $27A1, $27A1, $27B0, $27B0, $27BF, $27BF,
    $2934, $2935, $2B05, $2B07, $2B1B, $2B1C, $2B50, $2B50, $2B55, $2B55,
    $3030, $3030, $303D, $303D, $3297, $3297, $3299, $3299, $1F004, $1F004,
    $1F0CF, $1F0CF, $1F170, $1F171, $1F17E, $1F17F, $1F18E, $1F18E,
    $1F191, $1F19A, $1F1E6, $1F1FF, $1F201, $1F202, $1F21A, $1F21A,
    $1F22F, $1F22F, $1F232, $1F23A, $1F250, $1F251, $1F300, $1F321,
    $1F324, $1F393, $1F396, $1F397, $1F399, $1F39B, $1F39E, $1F3F0,
    $1F3F3, $1F3F5, $1F3F7, $1F4FD, $1F4FF, $1F53D, $1F549, $1F54E,
    $1F550, $1F567, $1F56F, $1F570, $1F573, $1F57A, $1F587, $1F587,
    $1F58A, $1F58D, $1F590, $1F590, $1F595, $1F596, $1F5A4, $1F5A5,
    $1F5A8, $1F5A8, $1F5B1, $1F5B2, $1F5BC, $1F5BC, $1F5C2, $1F5C4,
    $1F5D1, $1F5D3, $1F5DC, $1F5DE, $1F5E1, $1F5E1, $1F5E3, $1F5E3,
    $1F5E8, $1F5E8, $1F5EF, $1F5EF, $1F5F3, $1F5F3, $1F5FA, $1F64F,
    $1F680, $1F6C5, $1F6CB, $1F6D2, $1F6D5, $1F6D8, $1F6DC, $1F6E5,
    $1F6E9, $1F6E9, $1F6EB, $1F6EC, $1F6F0, $1F6F0, $1F6F3, $1F6FC,
    $1F7E0, $1F7EB, $1F7F0, $1F7F0, $1F90C, $1F93A, $1F93C, $1F945,
    $1F947, $1F9FF, $1FA70, $1FA7C, $1FA80, $1FA8A, $1FA8E, $1FAC6,
    $1FAC8, $1FAC8, $1FACD, $1FADC, $1FADF, $1FAEA, $1FAEF, $1FAF8);
  EmojiPresentationRanges: array[0..161] of UInt32 = (
    $231A, $231B, $23E9, $23EC, $23F0, $23F0, $23F3, $23F3, $25FD, $25FE,
    $2614, $2615, $2648, $2653, $267F, $267F, $2693, $2693, $26A1, $26A1,
    $26AA, $26AB, $26BD, $26BE, $26C4, $26C5, $26CE, $26CE, $26D4, $26D4,
    $26EA, $26EA, $26F2, $26F3, $26F5, $26F5, $26FA, $26FA, $26FD, $26FD,
    $2705, $2705, $270A, $270B, $2728, $2728, $274C, $274C, $274E, $274E,
    $2753, $2755, $2757, $2757, $2795, $2797, $27B0, $27B0, $27BF, $27BF,
    $2B1B, $2B1C, $2B50, $2B50, $2B55, $2B55, $1F004, $1F004,
    $1F0CF, $1F0CF, $1F18E, $1F18E, $1F191, $1F19A, $1F1E6, $1F1FF,
    $1F201, $1F201, $1F21A, $1F21A, $1F22F, $1F22F, $1F232, $1F236,
    $1F238, $1F23A, $1F250, $1F251, $1F300, $1F320, $1F32D, $1F335,
    $1F337, $1F37C, $1F37E, $1F393, $1F3A0, $1F3CA, $1F3CF, $1F3D3,
    $1F3E0, $1F3F0, $1F3F4, $1F3F4, $1F3F8, $1F43E, $1F440, $1F440,
    $1F442, $1F4FC, $1F4FF, $1F53D, $1F54B, $1F54E, $1F550, $1F567,
    $1F57A, $1F57A, $1F595, $1F596, $1F5A4, $1F5A4, $1F5FB, $1F64F,
    $1F680, $1F6C5, $1F6CC, $1F6CC, $1F6D0, $1F6D2, $1F6D5, $1F6D8,
    $1F6DC, $1F6DF, $1F6EB, $1F6EC, $1F6F4, $1F6FC, $1F7E0, $1F7EB,
    $1F7F0, $1F7F0, $1F90C, $1F93A, $1F93C, $1F945, $1F947, $1F9FF,
    $1FA70, $1FA7C, $1FA80, $1FA8A, $1FA8E, $1FAC6, $1FAC8, $1FAC8,
    $1FACD, $1FADC, $1FADF, $1FAEA, $1FAEF, $1FAF8);
  EmojiModifierBaseRanges: array[0..79] of UInt32 = (
    $261D, $261D, $26F9, $26F9, $270A, $270D, $1F385, $1F385,
    $1F3C2, $1F3C4, $1F3C7, $1F3C7, $1F3CA, $1F3CC, $1F442, $1F443,
    $1F446, $1F450, $1F466, $1F478, $1F47C, $1F47C, $1F481, $1F483,
    $1F485, $1F487, $1F48F, $1F48F, $1F491, $1F491, $1F4AA, $1F4AA,
    $1F574, $1F575, $1F57A, $1F57A, $1F590, $1F590, $1F595, $1F596,
    $1F645, $1F647, $1F64B, $1F64F, $1F6A3, $1F6A3, $1F6B4, $1F6B6,
    $1F6C0, $1F6C0, $1F6CC, $1F6CC, $1F90C, $1F90C, $1F90F, $1F90F,
    $1F918, $1F91F, $1F926, $1F926, $1F930, $1F939, $1F93C, $1F93E,
    $1F977, $1F977, $1F9B5, $1F9B6, $1F9B8, $1F9B9, $1F9BB, $1F9BB,
    $1F9CD, $1F9CF, $1F9D1, $1F9DD, $1FAC3, $1FAC5, $1FAF0, $1FAF8);

function InRanges(Ch: UInt32; const R: array of UInt32): Boolean;
var
  Lo, Hi, Mid: Integer;
begin
  Lo := 0;
  Hi := Length(R) div 2 - 1;
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if Ch < R[Mid * 2] then
      Hi := Mid - 1
    else if Ch > R[Mid * 2 + 1] then
      Lo := Mid + 1
    else
      Exit(True);
  end;
  Result := False;
end;

function IsEmojiChar(Ch: UInt32): Boolean;
begin
  Result := InRanges(Ch, EmojiRanges);
end;

function IsEmojiPresentationChar(Ch: UInt32): Boolean;
begin
  Result := InRanges(Ch, EmojiPresentationRanges);
end;

// The character at Index (0 at the end); Next: the index after it
function PeekChar(const Str: string; Index: Integer;
  out Next: Integer): UInt32;
begin
  Next := Index;
  if Index > Length(Str) then
    Result := 0
  else
    Result := ReadUtf8Char(Str, Next);
end;

// An element of an emoji sequence: the character Ch and what follows it
// at Index (variation selector, emoji modifier, keycap, tags); Index is
// moved after them
function EmojiElement(const Str: string; var Index: Integer;
  Ch: UInt32): Boolean;
var
  N: UInt32;
  J: Integer;
begin
  Result := IsEmojiPresentationChar(Ch);
  N := PeekChar(Str, Index, J);
  if N = $FE0E then
  begin
    // Text presentation
    Index := J;
    Exit(False);
  end;
  if N = $FE0F then
  begin
    if IsEmojiChar(Ch) then
      Result := True;
    Index := J;
    N := PeekChar(Str, Index, J);
  end;
  if (N >= $1F3FB) and (N <= $1F3FF) and
     InRanges(Ch, EmojiModifierBaseRanges) then
  begin
    Result := True;
    Index := J;
    N := PeekChar(Str, Index, J);
  end;
  if (N = $20E3) and (((Ch >= Ord('0')) and (Ch <= Ord('9'))) or
     (Ch = Ord('#')) or (Ch = Ord('*'))) then
  begin
    Result := True;
    Index := J;
    N := PeekChar(Str, Index, J);
  end;
  if (Ch = $1F3F4) and (N >= $E0020) and (N <= $E007F) then
  begin
    Result := True;
    while (N >= $E0020) and (N <= $E007E) do
    begin
      Index := J;
      N := PeekChar(Str, Index, J);
    end;
    if N = $E007F then
      Index := J;
  end;
end;

function EmojiClusterEnd(const Str: string; Index: Integer;
  out Emoji: Boolean): Integer;
var
  I, J, K: Integer;
  C, N, N2: UInt32;
begin
  Emoji := False;
  I := Index;
  C := PeekChar(Str, I, I);
  Result := I;
  if C = 0 then Exit;
  // A flag, or a regional indicator alone (emoji presentation)
  if (C >= $1F1E6) and (C <= $1F1FF) then
  begin
    Emoji := True;
    N := PeekChar(Str, I, J);
    if (N >= $1F1E6) and (N <= $1F1FF) then
      Result := J;
    Exit;
  end;
  Emoji := EmojiElement(Str, I, C);
  // Elements of emoji joined by U+200D
  if IsEmojiChar(C) then
    while True do
    begin
      N := PeekChar(Str, I, J);
      if N <> $200D then Break;
      N2 := PeekChar(Str, J, K);
      if (N2 = 0) or not IsEmojiChar(N2) then Break;
      I := K;
      EmojiElement(Str, I, N2);
      Emoji := True;
    end;
  Result := I;
end;

function HasEmojiPresentation(const Str: string): Boolean;
var
  I, J: Integer;
  C: UInt32;
  Emoji: Boolean;
begin
  Result := False;
  I := 1;
  while I <= Length(Str) do
  begin
    // Every sequence of emoji presentation has a character from U+203C
    // on (an emoji or U+FE0F)
    C := PeekChar(Str, I, J);
    if C >= $203C then
      Break;
    I := J;
  end;
  if I > Length(Str) then Exit;
  I := 1;
  while I <= Length(Str) do
  begin
    I := EmojiClusterEnd(Str, I, Emoji);
    if Emoji then
      Exit(True);
  end;
end;

end.
