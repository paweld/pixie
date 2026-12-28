unit Pixie.Borders;

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

interface

uses
  SysUtils, Math, Pixie.Types, Pixie.CssLength, Pixie.WebColor, Pixie.Utils;

type
  { TPixieCssBorder }
  TPixieCssBorder = record
    Width: TPixieCssLength;
    Style: TPixieBorderStyle;
    Color: TPixieWebColor;
    procedure Init;
    function ToString: string;
  end;

  { TPixieBorder }
  TPixieBorder = record
    Width: TPixiePixel;
    Style: TPixieBorderStyle;
    Color: TPixieWebColor;
    procedure Init;
    procedure InitFromCss(const CssBorder: TPixieCssBorder);
  end;

  { TPixieBorderRadiuses }
  TPixieBorderRadiuses = record
    TopLeftX: TPixiePixel;
    TopLeftY: TPixiePixel;
    TopRightX: TPixiePixel;
    TopRightY: TPixiePixel;
    BottomRightX: TPixiePixel;
    BottomRightY: TPixiePixel;
    BottomLeftX: TPixiePixel;
    BottomLeftY: TPixiePixel;
    procedure Init;
    procedure FixValues; overload;
    procedure FixValues(AWidth, AHeight: TPixiePixel); overload;
    function HasRadius: Boolean;
    procedure AddMargins(const Mg: TPixieMargins);
    procedure SubMargins(const Mg: TPixieMargins);
  end;

  { TPixieCssBorderRadius }
  TPixieCssBorderRadius = record
    TopLeftX: TPixieCssLength;
    TopLeftY: TPixieCssLength;
    TopRightX: TPixieCssLength;
    TopRightY: TPixieCssLength;
    BottomRightX: TPixieCssLength;
    BottomRightY: TPixieCssLength;
    BottomLeftX: TPixieCssLength;
    BottomLeftY: TPixieCssLength;
    function CalcPercents(AWidth, AHeight: TPixiePixel): TPixieBorderRadiuses;
  end;

  { TPixieCssBorders }
  TPixieCssBorders = record
    Left: TPixieCssBorder;
    Top: TPixieCssBorder;
    Right: TPixieCssBorder;
    Bottom: TPixieCssBorder;
    Radius: TPixieCssBorderRadius;
    function IsVisible: Boolean;
    function ToString: string;
  end;

  { TPixieBorders }
  TPixieBorders = record
    Left: TPixieBorder;
    Top: TPixieBorder;
    Right: TPixieBorder;
    Bottom: TPixieBorder;
    Radius: TPixieBorderRadiuses;
    procedure Init;
    procedure InitUniform(AWidth: TPixiePixel; AStyle: TPixieBorderStyle;
      AColor: TPixieWebColor);
    procedure InitFromCss(const CssBorders: TPixieCssBorders);
    function IsVisible: Boolean;
    // True if a side is inset, outset, groove or ridge
    function Has3DStyle: Boolean;
    // Inset and outset sides become solid sides in the colours of
    // PixieBorder3DColor
    procedure ResolveOutsetInset;
    // Groove and ridge sides are drawn in two halves: Self keeps the outer
    // half (as inset or outset, in the whole width), Inner gets the inner
    // half, to draw in the box made smaller by Outer. A side under 2px is
    // solid. False if no side is groove or ridge
    function SplitGrooveRidge(out Inner: TPixieBorders;
      out Outer: TPixieMargins): Boolean;
  end;

  TPixieBorderPoint = record
    X, Y: Double;
  end;
  TPixieBorderQuad = array[0..3] of TPixieBorderPoint;

  // Sides of one colour, filled together as one area
  TPixieBorderFill = record
    Color: TPixieWebColor;
    Count: Integer;
    Quads: array[0..3] of TPixieBorderQuad;
  end;

  // The filled sides of a border, a group per colour, in painting order
  TPixieBorderFills = record
    Count: Integer;
    Groups: array[0..3] of TPixieBorderFill;
  end;

// True for a side drawn as a filled area: every style but none, hidden,
// dotted, dashed and double (the canvases stroke these)
function PixieBorderIsFilled(const Side: TPixieBorder): Boolean;

// The box of a border to draw: outer edges L, T, R, B and widths of the
// sides (0 for none and hidden). With Snap the edges and widths are on
// whole device pixels (device = user * S + D), so thin borders stay crisp,
// given back in user space
procedure PixieBorderBox(const Borders: TPixieBorders; X, Y, W, H: Double;
  Snap: Boolean; SX, SY, DX, DY: Double;
  out L, T, R, B, WL, WT, WR, WB: Double);

// The filled sides as areas, as browsers draw them: sides of one colour
// form one area (a colour with alpha is not painted twice in a corner),
// sides of other colours meet on the line from the outer to the inner
// corner. A side painted before covers a corner it shares with a side of
// another colour if it is opaque, so the line is not blended with the
// background
procedure PixieBorderFills(const Borders: TPixieBorders;
  L, T, R, B, WL, WT, WR, WB: Double; out Fills: TPixieBorderFills);

// Colour of a side of an inset, outset, groove or ridge border, as Chrome
// gives it: Darken for the shadowed side (top and left of inset, bottom and
// right of outset)
function PixieBorder3DColor(const C: TPixieWebColor;
  Darken: Boolean): TPixieWebColor;

implementation

{ TPixieCssBorder }

procedure TPixieCssBorder.Init;
begin
  Self := Default(TPixieCssBorder);
end;

function TPixieCssBorder.ToString: string;
begin
  Result := Width.ToString + '/' + PixieIndexValue(Ord(Style), BorderStyleStrings) + '/' + Color.ToString;
end;

{ TPixieBorder }

procedure TPixieBorder.Init;
begin
  Self := Default(TPixieBorder);
end;

procedure TPixieBorder.InitFromCss(const CssBorder: TPixieCssBorder);
begin
  Width := CssBorder.Width.Val;
  Style := CssBorder.Style;
  Color := CssBorder.Color;
end;

{ TPixieBorderRadiuses }

procedure TPixieBorderRadiuses.Init;
begin
  Self := Default(TPixieBorderRadiuses);
end;

procedure TPixieBorderRadiuses.FixValues;
begin
  if TopLeftX < 0 then TopLeftX := 0;
  if TopLeftY < 0 then TopLeftY := 0;
  if TopRightX < 0 then TopRightX := 0;
  if TopRightY < 0 then TopRightY := 0;
  if BottomRightX < 0 then BottomRightX := 0;
  if BottomRightY < 0 then BottomRightY := 0;
  if BottomLeftX < 0 then BottomLeftX := 0;
  if BottomLeftY < 0 then BottomLeftY := 0;
end;

procedure TPixieBorderRadiuses.FixValues(AWidth, AHeight: TPixiePixel);
var
  HalfWidth, HalfHeight, Factor: TPixiePixel;
begin
  FixValues;
  HalfWidth := AWidth / 2;
  HalfHeight := AHeight / 2;

  if (TopLeftX > HalfWidth) or (TopLeftY > HalfHeight) then
  begin
    Factor := 1;
    if TopLeftX > 0 then Factor := HalfWidth / TopLeftX;
    if TopLeftY > 0 then Factor := Min(Factor, HalfHeight / TopLeftY);
    TopLeftX := TopLeftX * Factor;
    TopLeftY := TopLeftY * Factor;
  end;
  if (TopRightX > HalfWidth) or (TopRightY > HalfHeight) then
  begin
    Factor := 1;
    if TopRightX > 0 then Factor := HalfWidth / TopRightX;
    if TopRightY > 0 then Factor := Min(Factor, HalfHeight / TopRightY);
    TopRightX := TopRightX * Factor;
    TopRightY := TopRightY * Factor;
  end;
  if (BottomRightX > HalfWidth) or (BottomRightY > HalfHeight) then
  begin
    Factor := 1;
    if BottomRightX > 0 then Factor := HalfWidth / BottomRightX;
    if BottomRightY > 0 then Factor := Min(Factor, HalfHeight / BottomRightY);
    BottomRightX := BottomRightX * Factor;
    BottomRightY := BottomRightY * Factor;
  end;
  if (BottomLeftX > HalfWidth) or (BottomLeftY > HalfHeight) then
  begin
    Factor := 1;
    if BottomLeftX > 0 then Factor := HalfWidth / BottomLeftX;
    if BottomLeftY > 0 then Factor := Min(Factor, HalfHeight / BottomLeftY);
    BottomLeftX := BottomLeftX * Factor;
    BottomLeftY := BottomLeftY * Factor;
  end;
end;

function TPixieBorderRadiuses.HasRadius: Boolean;
begin
  Result := (TopLeftX > 0) or (TopLeftY > 0) or
            (TopRightX > 0) or (TopRightY > 0) or
            (BottomRightX > 0) or (BottomRightY > 0) or
            (BottomLeftX > 0) or (BottomLeftY > 0);
end;

procedure TPixieBorderRadiuses.AddMargins(const Mg: TPixieMargins);
begin
  TopLeftX := TopLeftX + Mg.Left;
  TopLeftY := TopLeftY + Mg.Top;
  TopRightX := TopRightX + Mg.Right;
  TopRightY := TopRightY + Mg.Top;
  BottomRightX := BottomRightX + Mg.Right;
  BottomRightY := BottomRightY + Mg.Bottom;
  BottomLeftX := BottomLeftX + Mg.Left;
  BottomLeftY := BottomLeftY + Mg.Bottom;
  FixValues;
end;

procedure TPixieBorderRadiuses.SubMargins(const Mg: TPixieMargins);
begin
  TopLeftX := TopLeftX - Mg.Left;
  TopLeftY := TopLeftY - Mg.Top;
  TopRightX := TopRightX - Mg.Right;
  TopRightY := TopRightY - Mg.Top;
  BottomRightX := BottomRightX - Mg.Right;
  BottomRightY := BottomRightY - Mg.Bottom;
  BottomLeftX := BottomLeftX - Mg.Left;
  BottomLeftY := BottomLeftY - Mg.Bottom;
  FixValues;
end;

{ TPixieCssBorderRadius }

function TPixieCssBorderRadius.CalcPercents(AWidth, AHeight: TPixiePixel): TPixieBorderRadiuses;
begin
  Result.BottomLeftX := BottomLeftX.CalcPercent(AWidth);
  Result.BottomLeftY := BottomLeftY.CalcPercent(AHeight);
  Result.TopLeftX := TopLeftX.CalcPercent(AWidth);
  Result.TopLeftY := TopLeftY.CalcPercent(AHeight);
  Result.TopRightX := TopRightX.CalcPercent(AWidth);
  Result.TopRightY := TopRightY.CalcPercent(AHeight);
  Result.BottomRightX := BottomRightX.CalcPercent(AWidth);
  Result.BottomRightY := BottomRightY.CalcPercent(AHeight);
  Result.FixValues(AWidth, AHeight);
end;

{ TPixieCssBorders }

function TPixieCssBorders.IsVisible: Boolean;
begin
  Result := (Left.Width.Val <> 0) or (Right.Width.Val <> 0) or
            (Top.Width.Val <> 0) or (Bottom.Width.Val <> 0);
end;

function TPixieCssBorders.ToString: string;
begin
  Result := 'left: ' + Left.ToString +
            ', top: ' + Top.ToString +
            ', right: ' + Right.ToString +
            ', bottom: ' + Bottom.ToString;
end;

{ TPixieBorders }

procedure TPixieBorders.Init;
begin
  Left.Init;
  Top.Init;
  Right.Init;
  Bottom.Init;
  Radius.Init;
end;

procedure TPixieBorders.InitUniform(AWidth: TPixiePixel;
  AStyle: TPixieBorderStyle; AColor: TPixieWebColor);
begin
  Init;
  Left.Width := AWidth;   Left.Style := AStyle;   Left.Color := AColor;
  Right.Width := AWidth;  Right.Style := AStyle;  Right.Color := AColor;
  Top.Width := AWidth;    Top.Style := AStyle;    Top.Color := AColor;
  Bottom.Width := AWidth; Bottom.Style := AStyle; Bottom.Color := AColor;
end;

procedure TPixieBorders.InitFromCss(const CssBorders: TPixieCssBorders);
begin
  Left.InitFromCss(CssBorders.Left);
  Right.InitFromCss(CssBorders.Right);
  Top.InitFromCss(CssBorders.Top);
  Bottom.InitFromCss(CssBorders.Bottom);
end;

function TPixieBorders.IsVisible: Boolean;
begin
  Result := (Left.Width <> 0) or (Right.Width <> 0) or
            (Top.Width <> 0) or (Bottom.Width <> 0);
end;

function TPixieBorders.Has3DStyle: Boolean;
const
  Styles3D = [bsInset, bsOutset, bsGroove, bsRidge];
begin
  Result := (Top.Style in Styles3D) or (Left.Style in Styles3D) or
            (Bottom.Style in Styles3D) or (Right.Style in Styles3D);
end;

procedure TPixieBorders.ResolveOutsetInset;

  procedure ResolveSide(var Side: TPixieBorder; TopLeft: Boolean);
  begin
    if not (Side.Style in [bsInset, bsOutset]) then Exit;
    Side.Color := PixieBorder3DColor(Side.Color,
      TopLeft = (Side.Style = bsInset));
    Side.Style := bsSolid;
  end;

begin
  ResolveSide(Top, True);
  ResolveSide(Left, True);
  ResolveSide(Bottom, False);
  ResolveSide(Right, False);
end;

function TPixieBorders.SplitGrooveRidge(out Inner: TPixieBorders;
  out Outer: TPixieMargins): Boolean;
var
  Found: Boolean;

  // Chrome gives the outer half the larger part of a whole number of pixels
  function InnerHalf(W: TPixiePixel): TPixiePixel;
  begin
    if Frac(W) = 0 then
      Result := Trunc(W) div 2
    else
      Result := W / 2;
  end;

  procedure SplitSide(var Side, InSide: TPixieBorder; out OuterW: TPixiePixel);
  begin
    InSide.Init;
    OuterW := Side.Width - InnerHalf(Side.Width);
    if not (Side.Style in [bsGroove, bsRidge]) then Exit;
    if Side.Width < 2 then
    begin
      Side.Style := bsSolid;
      Exit;
    end;
    Found := True;
    InSide.Width := InnerHalf(Side.Width);
    InSide.Color := Side.Color;
    if Side.Style = bsGroove then
    begin
      Side.Style := bsInset;
      InSide.Style := bsOutset;
    end
    else
    begin
      Side.Style := bsOutset;
      InSide.Style := bsInset;
    end;
  end;

begin
  Found := False;
  Inner.Init;
  Outer.Init;
  SplitSide(Top, Inner.Top, Outer.Top);
  SplitSide(Left, Inner.Left, Outer.Left);
  SplitSide(Bottom, Inner.Bottom, Outer.Bottom);
  SplitSide(Right, Inner.Right, Outer.Right);
  Inner.Radius := Radius;
  Inner.Radius.SubMargins(Outer);
  Result := Found;
end;

function PixieBorderIsFilled(const Side: TPixieBorder): Boolean;
begin
  Result := (Side.Width > 0) and not (Side.Style in [bsNone, bsHidden,
    bsDotted, bsDashed, bsDouble]);
end;

procedure PixieBorderBox(const Borders: TPixieBorders; X, Y, W, H: Double;
  Snap: Boolean; SX, SY, DX, DY: Double;
  out L, T, R, B, WL, WT, WR, WB: Double);

  function SideW(const Side: TPixieBorder; S: Double): Double;
  begin
    if (Side.Width <= 0) or (Side.Style in [bsNone, bsHidden]) then
      Result := 0
    else if Snap then
      Result := Max(1, Round(Side.Width * Abs(S))) / Abs(S)
    else
      Result := Side.Width;
  end;

begin
  if Snap then
  begin
    L := (Floor(X * SX + DX + 0.5) - DX) / SX;
    R := (Floor((X + W) * SX + DX + 0.5) - DX) / SX;
    T := (Floor(Y * SY + DY + 0.5) - DY) / SY;
    B := (Floor((Y + H) * SY + DY + 0.5) - DY) / SY;
  end
  else
  begin
    L := X;
    R := X + W;
    T := Y;
    B := Y + H;
  end;
  WL := SideW(Borders.Left, SX);
  WT := SideW(Borders.Top, SY);
  WR := SideW(Borders.Right, SX);
  WB := SideW(Borders.Bottom, SY);
end;

procedure PixieBorderFills(const Borders: TPixieBorders;
  L, T, R, B, WL, WT, WR, WB: Double; out Fills: TPixieBorderFills);
var
  Sides: array[0..3] of TPixieBorder;
  Group: array[0..3] of Integer;
  I, J: Integer;
  Q: TPixieBorderQuad;

  function P(AX, AY: Double): TPixieBorderPoint;
  begin
    Result.X := AX;
    Result.Y := AY;
  end;

  // True if side I covers the whole corner it shares with side N
  function Covers(I, N: Integer): Boolean;
  begin
    if not PixieBorderIsFilled(Sides[N]) then
      Exit(True);
    Result := (Group[I] < Group[N]) and (Sides[I].Color.Alpha = 255);
  end;

begin
  // Top, right, bottom, left: the order the canvases always used
  Sides[0] := Borders.Top;
  Sides[1] := Borders.Right;
  Sides[2] := Borders.Bottom;
  Sides[3] := Borders.Left;
  Fills.Count := 0;
  for I := 0 to 3 do
  begin
    Group[I] := -1;
    if not PixieBorderIsFilled(Sides[I]) then Continue;
    for J := 0 to Fills.Count - 1 do
      if Fills.Groups[J].Color = Sides[I].Color then
        Group[I] := J;
    if Group[I] < 0 then
    begin
      Group[I] := Fills.Count;
      Fills.Groups[Fills.Count].Color := Sides[I].Color;
      Fills.Groups[Fills.Count].Count := 0;
      Inc(Fills.Count);
    end;
  end;
  // The outer edge, then the inner one, clockwise; at each end the inner
  // corner or, covering the corner, the outer edge of the next side
  for I := 0 to 3 do
  begin
    if Group[I] < 0 then Continue;
    case I of
      0:
      begin
        Q[0] := P(L, T);
        Q[1] := P(R, T);
        if Covers(0, 1) then Q[2] := P(R, T + WT) else Q[2] := P(R - WR, T + WT);
        if Covers(0, 3) then Q[3] := P(L, T + WT) else Q[3] := P(L + WL, T + WT);
      end;
      1:
      begin
        Q[0] := P(R, T);
        Q[1] := P(R, B);
        if Covers(1, 2) then Q[2] := P(R - WR, B) else Q[2] := P(R - WR, B - WB);
        if Covers(1, 0) then Q[3] := P(R - WR, T) else Q[3] := P(R - WR, T + WT);
      end;
      2:
      begin
        Q[0] := P(R, B);
        Q[1] := P(L, B);
        if Covers(2, 3) then Q[2] := P(L, B - WB) else Q[2] := P(L + WL, B - WB);
        if Covers(2, 1) then Q[3] := P(R, B - WB) else Q[3] := P(R - WR, B - WB);
      end;
    else
      Q[0] := P(L, B);
      Q[1] := P(L, T);
      if Covers(3, 0) then Q[2] := P(L + WL, T) else Q[2] := P(L + WL, T + WT);
      if Covers(3, 2) then Q[3] := P(L + WL, B) else Q[3] := P(L + WL, B - WB);
    end;
    with Fills.Groups[Group[I]] do
    begin
      Quads[Count] := Q;
      Inc(Count);
    end;
  end;
end;

// Chrome's Color::Light and Color::Dark: channels scaled so that the largest
// one goes up or down by a third
function LightColor(const C: TPixieWebColor): TPixieWebColor;
var
  V, M: Single;
begin
  V := Max(C.Red, Max(C.Green, C.Blue)) / 255;
  if V = 0 then
    Exit(TPixieWebColor.Create(84, 84, 84, C.Alpha));
  M := Min(1, V + 0.33) / V;
  Result := TPixieWebColor.Create(Trunc(C.Red / 255 * M * 255.99998),
    Trunc(C.Green / 255 * M * 255.99998), Trunc(C.Blue / 255 * M * 255.99998),
    C.Alpha);
end;

function DarkColor(const C: TPixieWebColor): TPixieWebColor;
var
  V, M: Single;
begin
  if (C.Red = 255) and (C.Green = 255) and (C.Blue = 255) and
     (C.Alpha = 255) then
    Exit(TPixieWebColor.Create(171, 171, 171));
  V := Max(C.Red, Max(C.Green, C.Blue)) / 255;
  if V = 0 then
    M := 0
  else
    M := Max(0, (V - 0.33) / V);
  Result := TPixieWebColor.Create(Trunc(C.Red / 255 * M * 255.99998),
    Trunc(C.Green / 255 * M * 255.99998), Trunc(C.Blue / 255 * M * 255.99998),
    C.Alpha);
end;

function PixieBorder3DColor(const C: TPixieWebColor;
  Darken: Boolean): TPixieWebColor;
const
  BaseDarkLuminance = 0.014443844;  // rgb(32, 32, 32)
  BaseLightLuminance = 0.83077;     // rgb(235, 235, 235)
var
  L: Single;
begin
  L := PixieColorLuminance(C);
  // Very dark colours are made lighter on both sides, for contrast
  if L <= BaseDarkLuminance then
  begin
    Result := LightColor(C);
    if not Darken then
      Result := LightColor(Result);
  end
  else if Darken then
    Result := DarkColor(C)
  else if L > BaseLightLuminance then
    Result := C
  else
    Result := LightColor(C);
end;

end.
