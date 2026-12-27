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
