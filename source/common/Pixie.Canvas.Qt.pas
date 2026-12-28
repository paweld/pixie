unit Pixie.Canvas.Qt;

// QPainter implementation of TPixieCanvas for Qt5 and Qt6 widgetsets.
// Provides 2D drawing via QPainter and text measurement via QFontMetrics.

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

interface

uses
  SysUtils, Classes, Math,
  {$IFDEF LCLqt} qt4, {$ENDIF}
  {$IFDEF LCLqt5} qt5, {$ENDIF}
  {$IFDEF LCLqt6} qt6, {$ENDIF}
  qtobjects,
  Graphics, IntfGraphics, FPImage,
  Pixie.Types, Pixie.WebColor, Pixie.Borders,
  Pixie.GradientLayer, Pixie.FontDescription,
  Pixie.Canvas;

type
  { TPixieQtFont }

  TPixieQtFont = class
    Handle: QFontH;
    MetricsHandle: QFontMetricsH;
    Metrics: TPixieFontMetrics;
    DecorationLine: Integer;
    // The font of text of emoji presentation (EmojiFont), made when it is
    // first needed, with the pixel size, weight and style of the font
    EmojiHandle: QFontH;
    EmojiMetrics: QFontMetricsH;
    PixelSize, QtWeight: Integer;
    Italic: Boolean;
    {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
    // The families of its CSS font-family list (nil: none): runs of the
    // text the first family has not are drawn in a later family of the
    // list that has them (PixieFamilyRuns), each with its font, made when
    // it is first needed
    Families: TPixieFcFamilies;
    {$ENDIF}
    ListHandles: array of QFontH;
    ListMetrics: array of QFontMetricsH;
    destructor Destroy; override;
  end;

  { TPixieQtImage }

  TPixieQtImage = class
    Handle: QImageH;
    PixelData: Pointer;
    SvgRenderer: TObject;  // TPixieSvgCanvasRenderer (owns)
    ImgWidth: Integer;
    ImgHeight: Integer;
    AspectOnly: Boolean;
    AspectRatio: Single;
    destructor Destroy; override;
  end;

  TPixieQtSavedState = record
    ClipsPushed: Integer;
  end;

  { TPixieQtCanvas }

  TPixieQtCanvas = class(TPixieCanvas)
  private
    FPainter: QPainterH;
    FViewWidth, FViewHeight: Integer;
    FStateStack: array[0..63] of TPixieQtSavedState;
    FStateTop: Integer;
    FOpacityStack: array[0..15] of Single;
    FOpacityTop: Integer;
    FCurrentOpacity: Single;
    FMaskImage: QImageH;
    FMaskPainter: QPainterH;
    FMaskSavedPainter: QPainterH;
    FMaskHandle: TPixieImageHandle;
    FMaskTransform: QTransformH;
    FMaskX, FMaskY, FMaskW, FMaskH: Single;
    FTempRect: QRectFH;
    FCurrentPath: QPainterPathH;
    FTileImage: QImageH;
    FTileSavedPainter: QPainterH;
    FTileSavedStateTop: Integer;
    FTileSavedOpacityTop: Integer;
    FTileSavedOpacity: Single;
    FTileSavedViewW, FTileSavedViewH: Integer;
    FOffscreenImage: QImageH;

    procedure MakeColor(const C: TPixieWebColor; out QC: TQColor);
    procedure ApplyDashPattern(Pen: QPenH; Width: Single);
    procedure RoundedRectPath(Path: QPainterPathH; X, Y, W, H: Single;
      const R: TPixieBorderRadiuses);
    procedure FillBorderAreas(const Fills: TPixieBorderFills);
    procedure DrawBorderSide(const Border: TPixieBorder;
      X1, Y1, X2, Y2: Single);
    function DecodeImageFile(const Path: string): TPixieImageHandle;
    function LoadSvgFile(const Path: string): TPixieImageHandle;
  public
    constructor Create;
    destructor Destroy; override;

    procedure BeginPaint(DC: PtrUInt); override;
    procedure EndPaint; override;

    procedure SaveState; override;
    procedure RestoreState; override;
    procedure PushOpacity(AOpacity: Single); override;
    procedure PopOpacity; override;
    procedure PushMask(MaskHandle: TPixieImageHandle;
      MaskX, MaskY, MaskW, MaskH: Single); override;
    procedure PopMask; override;
    function SetBlendMode(Mode: TPixieBlendMode): Boolean; override;
    procedure ResetBlendMode; override;

    procedure SetClipRect(const R: TPixiePosition;
      const Radius: TPixieBorderRadiuses); override;

    procedure FillRect(X, Y, W, H: Single;
      Color: TPixieWebColor); override;
    procedure FillRoundedRect(X, Y, W, H: Single;
      const Radius: TPixieBorderRadiuses;
      Color: TPixieWebColor); override;
    procedure FillLinearGradient(X, Y, W, H: Single;
      const Radius: TPixieBorderRadiuses;
      const Gradient: TPixieLinearGradientLayer); override;
    procedure FillRadialGradient(X, Y, W, H: Single;
      const Radius: TPixieBorderRadiuses;
      const Gradient: TPixieRadialGradientLayer); override;
    procedure FillConicGradient(X, Y, W, H: Single;
      const Radius: TPixieBorderRadiuses;
      const Gradient: TPixieConicGradientLayer); override;

    procedure DrawBorders(const Borders: TPixieBorders;
      const Pos: TPixiePosition; IsRoot: Boolean); override;

    function CreateFont(const Descr: TPixieFontDescription;
      out Metrics: TPixieFontMetrics): TPixieFontHandle; override;
    procedure DoDeleteFont(Handle: TPixieFontHandle); override;
    {$IF DEFINED(LCLqt5) OR DEFINED(LCLqt6)}
    function InstallFontFromMemory(Data: Pointer; Size: Integer;
      out Handle: PtrUInt): Boolean; override;
    procedure UninstallFont(Handle: PtrUInt); override;
    {$ENDIF}
    function DoMeasureText(const Text: string;
      Handle: TPixieFontHandle): TPixiePixel; override;
    procedure DrawText(const Text: string; Handle: TPixieFontHandle;
      Color: TPixieWebColor; X, Y, W, H: Single); override;
    procedure StrokeTextAtBaseline(const Text: string;
      Handle: TPixieFontHandle; const Metrics: TPixieFontMetrics;
      Color: TPixieWebColor; Width: Single; X, BaselineY: Single); override;
    function PtToPx(Pt: Single): TPixiePixel; override;

    function LoadImage(const Path: string): TPixieImageHandle; override;
    function LoadImageFromPixels(Width, Height: Integer;
      Pixels: Pointer; Pitch: Integer): TPixieImageHandle; override;
    procedure FreeImage(Handle: TPixieImageHandle); override;
    procedure GetImageSize(Handle: TPixieImageHandle;
      out W, H: Single); override;
    function GetImageAspectInfo(Handle: TPixieImageHandle;
      out AspectRatio: Single): Boolean; override;
    procedure DrawImage(Handle: TPixieImageHandle;
      DstX, DstY, DstW, DstH: Single); override;
    procedure FillTiledImage(Handle: TPixieImageHandle;
      TileX, TileY, TileW, TileH: Single;
      FillX, FillY, FillW, FillH: Single); override;

    procedure FillEllipse(X, Y, W, H: Single;
      Color: TPixieWebColor); override;
    procedure DrawEllipse(X, Y, W, H: Single;
      Color: TPixieWebColor; StrokeWidth: Single); override;
    procedure DrawRect(X, Y, W, H: Single;
      Color: TPixieWebColor; StrokeWidth: Single); override;
    procedure DrawLine(X1, Y1, X2, Y2: Single;
      Color: TPixieWebColor; StrokeWidth: Single;
      Style: TPixieTextDecorationStyle = tdsSolid); override;
    procedure StrokePolyline(const Points: array of Single;
      Color: TPixieWebColor; StrokeWidth: Single); override;

    // Path API
    procedure BeginPath; override;
    procedure MoveTo(X, Y: Single); override;
    procedure LineTo(X, Y: Single); override;
    procedure CurveTo(X1, Y1, X2, Y2, X3, Y3: Single); override;
    procedure ClosePath; override;
    procedure FillPath(Color: TPixieWebColor;
      FillRule: TPixieFillRule = frNonZero); override;
    procedure StrokePath(Color: TPixieWebColor; Width: Single); override;
    procedure FillAndStrokePath(FillColor: TPixieWebColor;
      StrokeColor: TPixieWebColor; StrokeWidth: Single;
      FillRule: TPixieFillRule = frNonZero); override;
    procedure DiscardPath; override;
    procedure ClipPath(FillRule: TPixieFillRule = frNonZero); override;
    procedure StrokePathLinearGradient(
      const Gradient: TPixieLinearGradientLayer; Width: Single); override;
    procedure StrokePathRadialGradient(
      const Gradient: TPixieRadialGradientLayer; Width: Single); override;
    procedure ConcatMatrix(A, B, C, D, E, F: Single); override;

    function LoadSvgFromData(Data: Pointer;
      Size: Integer): TPixieImageHandle; override;

    procedure SetViewSize(W, H: Integer; ACanvasScale: Single = 1); override;

    // Off-screen tile rendering (pattern optimisation)
    function BeginTileRender(Width, Height: Integer): Boolean; override;
    function EndTileRender: TPixieImageHandle; override;
    procedure GetTransformScale(out ScaleX, ScaleY: Single); override;

    // Offscreen rendering
    function BeginOffscreenPaint(Width, Height: Integer): QImageH;
    procedure EndOffscreenPaint;
    procedure SaveImageToPng(Image: QImageH; const FileName: string);

    // Public off-screen + image export API
    procedure BeginOffscreen(Width, Height: Integer;
      ClearColor: TPixieWebColor); override;
    procedure EndOffscreen; override;
    procedure SaveAsPng(Stream: TStream); override;
    procedure SaveAsBmp(Stream: TStream); override;
  end;

implementation

uses
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}dynlibs,{$ENDIF}
  Pixie.SvgRenderer.Canvas, Pixie.Utf8;

const
  CapMap: array[TPixieLineCap] of QtPenCapStyle = (
    QtFlatCap, QtRoundCap, QtSquareCap);
  // QtSvgMiterJoin auto-bevels when miter limit is exceeded, matching SVG spec
  // and avoiding spike artifacts on degenerate 180-degree paths.
  JoinMap: array[TPixieLineJoin] of QtPenJoinStyle = (
    QtSvgMiterJoin, QtRoundJoin, QtBevelJoin);

// ---------------------------------------------------------------------------
// Font check callback for PixieResolveFontFamily
// ---------------------------------------------------------------------------

function CheckQtFont(const Name: string): Boolean;
begin
  // A family the system has, as a browser counts it (Qt adds the fonts of
  // @font-face to the configuration of fontconfig); a QFont of any name
  // gets a face, so without fontconfig all families are taken
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
  if PixieFontconfigAvailable then
    Exit(PixieFcHasFamily(nil, Name));
  {$ENDIF}
  Result := True;
end;

{$IF DEFINED(LCLqt) OR DEFINED(LCLqt5)}
// Qt4/Qt5 use a 0..99 weight scale; Qt6/CSS uses 100..900.
// Map standard CSS breakpoints to Qt5 equivalents.
function CssWeightToQt5(W: Integer): Integer;
const
  CssValues: array[0..8] of Integer = (100, 200, 300, 400, 500, 600, 700, 800, 900);
  Qt5Values: array[0..8] of Integer = (0, 12, 25, 50, 57, 63, 75, 81, 87);
var
  I: Integer;
begin
  for I := High(CssValues) downto 0 do
    if W >= CssValues[I] then
      Exit(Qt5Values[I]);
  Result := 0;
end;
{$ENDIF}

// ---------------------------------------------------------------------------
// TPixieQtFont / TPixieQtImage destructors
// ---------------------------------------------------------------------------

destructor TPixieQtFont.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(ListMetrics) do
    if ListMetrics[I] <> nil then
      QFontMetrics_Destroy(ListMetrics[I]);
  for I := 0 to High(ListHandles) do
    if ListHandles[I] <> nil then
      QFont_Destroy(ListHandles[I]);
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
  Families.Free;
  {$ENDIF}
  if EmojiMetrics <> nil then
    QFontMetrics_Destroy(EmojiMetrics);
  if EmojiHandle <> nil then
    QFont_Destroy(EmojiHandle);
  if MetricsHandle <> nil then
    QFontMetrics_Destroy(MetricsHandle);
  if Handle <> nil then
    QFont_Destroy(Handle);
  inherited;
end;

destructor TPixieQtImage.Destroy;
begin
  if Handle <> nil then
    QImage_Destroy(Handle);
  if PixelData <> nil then
    FreeMem(PixelData);
  SvgRenderer.Free;
  inherited;
end;

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

procedure TPixieQtCanvas.MakeColor(
  const C: TPixieWebColor; out QC: TQColor);
begin
  QC.ColorSpec := 1; // QColorRgb
  QC.Alpha := C.Alpha * 257;
  QC.r := C.Red * 257;
  QC.g := C.Green * 257;
  QC.b := C.Blue * 257;
  QC.Pad := 0;
end;

procedure TPixieQtCanvas.ApplyDashPattern(Pen: QPenH; Width: Single);
var
  Dashes: TQRealArray;
  I: Integer;
begin
  if (Length(FPathDashArray) > 0) and (Width > 0) then
  begin
    SetLength(Dashes, Length(FPathDashArray));
    for I := 0 to High(FPathDashArray) do
      Dashes[I] := FPathDashArray[I] / Width;
    QPen_setDashPattern(Pen, @Dashes);
    QPen_setDashOffset(Pen, FPathDashOffset / Width);
  end;
end;

procedure TPixieQtCanvas.RoundedRectPath(Path: QPainterPathH;
  X, Y, W, H: Single; const R: TPixieBorderRadiuses);
begin
  // Trace clockwise on screen using arcTo (negative sweep = CW).
  // arcTo bounding rect is 2*rx by 2*ry for each corner ellipse.
  QPainterPath_moveTo(Path, X, Y + R.TopLeftY);

  // Top-left arc
  if (R.TopLeftX > 0) and (R.TopLeftY > 0) then
    QPainterPath_arcTo(Path, X, Y,
      R.TopLeftX * 2, R.TopLeftY * 2, 180, -90)
  else
    QPainterPath_lineTo(Path, X, Y);

  // Top edge
  QPainterPath_lineTo(Path, X + W - R.TopRightX, Y);

  // Top-right arc
  if (R.TopRightX > 0) and (R.TopRightY > 0) then
    QPainterPath_arcTo(Path, X + W - R.TopRightX * 2, Y,
      R.TopRightX * 2, R.TopRightY * 2, 90, -90)
  else
    QPainterPath_lineTo(Path, X + W, Y);

  // Right edge
  QPainterPath_lineTo(Path, X + W, Y + H - R.BottomRightY);

  // Bottom-right arc
  if (R.BottomRightX > 0) and (R.BottomRightY > 0) then
    QPainterPath_arcTo(Path, X + W - R.BottomRightX * 2,
      Y + H - R.BottomRightY * 2,
      R.BottomRightX * 2, R.BottomRightY * 2, 0, -90)
  else
    QPainterPath_lineTo(Path, X + W, Y + H);

  // Bottom edge
  QPainterPath_lineTo(Path, X + R.BottomLeftX, Y + H);

  // Bottom-left arc
  if (R.BottomLeftX > 0) and (R.BottomLeftY > 0) then
    QPainterPath_arcTo(Path, X, Y + H - R.BottomLeftY * 2,
      R.BottomLeftX * 2, R.BottomLeftY * 2, 270, -90)
  else
    QPainterPath_lineTo(Path, X, Y + H);

  QPainterPath_closeSubpath(Path);
end;

// ---------------------------------------------------------------------------
// Construction
// ---------------------------------------------------------------------------

constructor TPixieQtCanvas.Create;
begin
  inherited Create;
  FPainter := nil;
  FViewWidth := 800;
  FViewHeight := 600;
  FStateTop := 0;
  FOpacityTop := 0;
  FCurrentOpacity := 1.0;
  FTempRect := QRectF_Create;
  FCurrentPath := nil;
end;

destructor TPixieQtCanvas.Destroy;
begin
  if FCurrentPath <> nil then
    QPainterPath_Destroy(FCurrentPath);
  if FTempRect <> nil then
    QRectF_Destroy(FTempRect);
  inherited Destroy;
end;

// ---------------------------------------------------------------------------
// Lifecycle
// ---------------------------------------------------------------------------

procedure TPixieQtCanvas.BeginPaint(DC: PtrUInt);
begin
  FStateTop := 0;
  FOpacityTop := 0;
  FCurrentOpacity := 1.0;

  FPainter := TQtDeviceContext(DC).Widget;
  if FPainter = nil then Exit;

  // Save QPainter state before applying our transform and hints.
  // EndPaint restores this to leave the painter unchanged for the LCL.
  QPainter_save(FPainter);
  QPainter_setRenderHint(FPainter, QPainterAntialiasing, True);
  QPainter_setRenderHint(FPainter, QPainterTextAntialiasing, True);
  QPainter_setRenderHint(FPainter, QPainterSmoothPixmapTransform, True);
  QPainter_setBackgroundMode(FPainter, QtTransparentMode);
  QPainter_scale(FPainter, FScale, FScale);
end;

procedure TPixieQtCanvas.EndPaint;
begin
  if FPainter <> nil then
    QPainter_restore(FPainter);
  FPainter := nil;
end;

// ---------------------------------------------------------------------------
// State save/restore
// ---------------------------------------------------------------------------

procedure TPixieQtCanvas.SaveState;
begin
  if (FPainter = nil) or (FStateTop > High(FStateStack)) then Exit;

  QPainter_save(FPainter);
  FStateStack[FStateTop].ClipsPushed := 0;
  Inc(FStateTop);
end;

procedure TPixieQtCanvas.RestoreState;
var
  I: Integer;
begin
  if (FPainter = nil) or (FStateTop <= 0) then Exit;
  Dec(FStateTop);

  // Each clip pushed its own QPainter_save, undo them
  for I := 0 to FStateStack[FStateTop].ClipsPushed - 1 do
    QPainter_restore(FPainter);

  // Undo the SaveState's QPainter_save
  QPainter_restore(FPainter);
end;

procedure TPixieQtCanvas.PushOpacity(AOpacity: Single);
begin
  if (FPainter = nil) or (FOpacityTop > High(FOpacityStack)) then Exit;
  FOpacityStack[FOpacityTop] := FCurrentOpacity;
  Inc(FOpacityTop);
  FCurrentOpacity := FCurrentOpacity * AOpacity;
  QPainter_setOpacity(FPainter, FCurrentOpacity);
end;

procedure TPixieQtCanvas.PopOpacity;
begin
  if (FPainter = nil) or (FOpacityTop <= 0) then Exit;
  Dec(FOpacityTop);
  FCurrentOpacity := FOpacityStack[FOpacityTop];
  QPainter_setOpacity(FPainter, FCurrentOpacity);
end;

procedure TPixieQtCanvas.PushMask(MaskHandle: TPixieImageHandle;
  MaskX, MaskY, MaskW, MaskH: Single);
var
  QC: TQColor;
begin
  if (FPainter = nil) or (MaskHandle = 0) or (FMaskImage <> nil) then Exit;

  // Create offscreen image and redirect painting to it
  FMaskImage := QImage_Create(FViewWidth, FViewHeight, QImageFormat_ARGB32_Premultiplied);
  {$IFDEF LCLqt}
  QImage_fill(FMaskImage, $00000000);
  {$ELSE}
  QC.ColorSpec := 0; QC.Alpha := 0; QC.r := 0; QC.g := 0; QC.b := 0;
  QImage_fill(FMaskImage, @QC);
  {$ENDIF}
  FMaskPainter := QPainter_Create(QPaintDeviceH(FMaskImage));
  QPainter_setRenderHint(FMaskPainter, QPainterAntialiasing, True);
  QPainter_setRenderHint(FMaskPainter, QPainterSmoothPixmapTransform, True);
  // Save and copy current transform so mask aligns with content
  FMaskTransform := QPainter_transform(FPainter);
  FMaskTransform := QTransform_Create(
    QTransform_m11(FMaskTransform), QTransform_m12(FMaskTransform),
    QTransform_m13(FMaskTransform), QTransform_m21(FMaskTransform),
    QTransform_m22(FMaskTransform), QTransform_m23(FMaskTransform),
    QTransform_m31(FMaskTransform), QTransform_m32(FMaskTransform),
    QTransform_m33(FMaskTransform));
  QPainter_setTransform(FMaskPainter, FMaskTransform);

  FMaskSavedPainter := FPainter;
  FMaskHandle := MaskHandle;
  FMaskX := MaskX;
  FMaskY := MaskY;
  FMaskW := MaskW;
  FMaskH := MaskH;
  FPainter := FMaskPainter;
end;

procedure TPixieQtCanvas.PopMask;
var
  MaskInfo: TPixieQtImage;
  MaskRendered: QImageH;
  MaskPainter: QPainterH;
  ContentBits, MaskBits: PByte;
  W, H, I: Integer;
  MaskA: Byte;
  QC: TQColor;
  R: QRectFH;
  SrcR: QRectFH;
begin
  if (FMaskImage = nil) or (FMaskSavedPainter = nil) then Exit;

  // End offscreen painting
  QPainter_end(FMaskPainter);
  QPainter_Destroy(FMaskPainter);
  FMaskPainter := nil;
  FPainter := FMaskSavedPainter;
  FMaskSavedPainter := nil;

  MaskInfo := TPixieQtImage(FMaskHandle);
  W := QImage_width(FMaskImage);
  H := QImage_height(FMaskImage);

  if (MaskInfo <> nil) and (MaskInfo.Handle <> nil) and
     (MaskInfo.ImgWidth > 0) and (MaskInfo.ImgHeight > 0) then
  begin
    // Render mask image through the same transform as the content,
    // so it aligns with the masked element
    MaskRendered := QImage_Create(W, H, QImageFormat_ARGB32_Premultiplied);
    {$IFDEF LCLqt}
    QImage_fill(MaskRendered, $FF000000);
    {$ELSE}
    QC.ColorSpec := 0; QC.Alpha := $FFFF; QC.r := 0; QC.g := 0; QC.b := 0;
    QImage_fill(MaskRendered, @QC);
    {$ENDIF}
    MaskPainter := QPainter_Create(QPaintDeviceH(MaskRendered));
    QPainter_setTransform(MaskPainter, FMaskTransform);
    R := QRectF_Create(FMaskX, FMaskY, FMaskW, FMaskH);
    SrcR := QRectF_Create(0, 0, MaskInfo.ImgWidth, MaskInfo.ImgHeight);
    QPainter_drawImage(MaskPainter, R, MaskInfo.Handle, SrcR);
    QRectF_Destroy(SrcR);
    QRectF_Destroy(R);
    QPainter_end(MaskPainter);
    QPainter_Destroy(MaskPainter);

    // Per-pixel: multiply content alpha by mask luminance (R channel)
    ContentBits := QImage_bits(FMaskImage);
    MaskBits := QImage_bits(MaskRendered);
    for I := 0 to W * H - 1 do
    begin
      MaskA := MaskBits[I * 4 + 2]; // R channel = luminance
      if MaskA = 0 then
      begin
        ContentBits[I * 4 + 0] := 0;
        ContentBits[I * 4 + 1] := 0;
        ContentBits[I * 4 + 2] := 0;
        ContentBits[I * 4 + 3] := 0;
      end
      else if MaskA < 255 then
      begin
        ContentBits[I * 4 + 0] := (ContentBits[I * 4 + 0] * MaskA) div 255;
        ContentBits[I * 4 + 1] := (ContentBits[I * 4 + 1] * MaskA) div 255;
        ContentBits[I * 4 + 2] := (ContentBits[I * 4 + 2] * MaskA) div 255;
        ContentBits[I * 4 + 3] := (ContentBits[I * 4 + 3] * MaskA) div 255;
      end;
    end;
    QImage_Destroy(MaskRendered);
  end;

  // Draw the masked result onto the main painter.
  // The offscreen already has content at correct pixel positions (transform baked in),
  // so temporarily reset the main painter's transform to identity.
  QPainter_save(FPainter);
  QPainter_resetTransform(FPainter);
  QPainter_drawImage(FPainter, 0, 0, FMaskImage);
  QPainter_restore(FPainter);

  QImage_Destroy(FMaskImage);
  FMaskImage := nil;
  FMaskHandle := 0;
  QTransform_Destroy(FMaskTransform);
  FMaskTransform := nil;
end;

function TPixieQtCanvas.SetBlendMode(Mode: TPixieBlendMode): Boolean;
const
  // Qt supports Multiply..Exclusion but not Hue/Saturation/Color/Luminosity
  QtModes: array[bmNormal..bmExclusion] of QPainterCompositionMode = (
    QPainterCompositionMode_SourceOver,  // bmNormal
    QPainterCompositionMode_Multiply,    // bmMultiply
    QPainterCompositionMode_Screen,      // bmScreen
    QPainterCompositionMode_Overlay,     // bmOverlay
    QPainterCompositionMode_Darken,      // bmDarken
    QPainterCompositionMode_Lighten,     // bmLighten
    QPainterCompositionMode_ColorDodge,  // bmColorDodge
    QPainterCompositionMode_ColorBurn,   // bmColorBurn
    QPainterCompositionMode_HardLight,   // bmHardLight
    QPainterCompositionMode_SoftLight,   // bmSoftLight
    QPainterCompositionMode_Difference,  // bmDifference
    QPainterCompositionMode_Exclusion    // bmExclusion
  );
begin
  if FPainter = nil then Exit(False);
  if Mode > bmExclusion then Exit(False); // Hue/Saturation/Color/Luminosity unsupported
  QPainter_setCompositionMode(FPainter, QtModes[Mode]);
  Result := True;
end;

procedure TPixieQtCanvas.ResetBlendMode;
begin
  if FPainter <> nil then
    QPainter_setCompositionMode(FPainter, QPainterCompositionMode_SourceOver);
end;

// ---------------------------------------------------------------------------
// Clipping
// ---------------------------------------------------------------------------

procedure TPixieQtCanvas.SetClipRect(const R: TPixiePosition;
  const Radius: TPixieBorderRadiuses);
var
  Path: QPainterPathH;
begin
  if FPainter = nil then Exit;

  // Each clip gets its own QPainter_save so it can be independently undone
  QPainter_save(FPainter);

  if Radius.HasRadius then
  begin
    Path := QPainterPath_Create;
    try
      RoundedRectPath(Path, R.X, R.Y, R.Width, R.Height, Radius);
      QPainter_setClipPath(FPainter, Path, QtIntersectClip);
    finally
      QPainterPath_Destroy(Path);
    end;
  end
  else
  begin
    QRectF_setRect(FTempRect, R.X, R.Y, R.Width, R.Height);
    QPainter_setClipRect(FPainter, FTempRect, QtIntersectClip);
  end;

  if FStateTop > 0 then
    Inc(FStateStack[FStateTop - 1].ClipsPushed);
end;

// ---------------------------------------------------------------------------
// Solid fills
// ---------------------------------------------------------------------------

procedure TPixieQtCanvas.FillRect(X, Y, W, H: Single;
  Color: TPixieWebColor);
var
  QC: TQColor;
begin
  if (FPainter = nil) or (Color.Alpha = 0) then Exit;
  MakeColor(Color, QC);
  QRectF_setRect(FTempRect, X, Y, W, H);
  QPainter_fillRect(FPainter, FTempRect, @QC);
end;

procedure TPixieQtCanvas.FillRoundedRect(X, Y, W, H: Single;
  const Radius: TPixieBorderRadiuses; Color: TPixieWebColor);
var
  QC: TQColor;
  Path: QPainterPathH;
  Brush: QBrushH;
begin
  if (FPainter = nil) or (Color.Alpha = 0) then Exit;
  MakeColor(Color, QC);

  if Radius.HasRadius then
  begin
    Path := QPainterPath_Create;
    Brush := QBrush_Create(@QC);
    try
      RoundedRectPath(Path, X, Y, W, H, Radius);
      QPainter_fillPath(FPainter, Path, Brush);
    finally
      QBrush_Destroy(Brush);
      QPainterPath_Destroy(Path);
    end;
  end
  else
  begin
    QRectF_setRect(FTempRect, X, Y, W, H);
    QPainter_fillRect(FPainter, FTempRect, @QC);
  end;
end;

// ---------------------------------------------------------------------------
// Gradients
// ---------------------------------------------------------------------------

procedure TPixieQtCanvas.FillLinearGradient(X, Y, W, H: Single;
  const Radius: TPixieBorderRadiuses;
  const Gradient: TPixieLinearGradientLayer);
var
  Grad: QLinearGradientH;
  Brush: QBrushH;
  Path: QPainterPathH;
  I: Integer;
  Cp: TPixieColorPoint;
  QC: TQColor;
begin
  if (FPainter = nil) or (Gradient = nil) then Exit;
  if Gradient.ColorPoints.Count < 2 then Exit;

  Grad := QLinearGradient_Create(
    Gradient.StartPt.X, Gradient.StartPt.Y,
    Gradient.EndPt.X, Gradient.EndPt.Y);
  try
    for I := 0 to Gradient.ColorPoints.Count - 1 do
    begin
      Cp := Gradient.ColorPoints[I];
      MakeColor(Cp.Color, QC);
      QGradient_setColorAt(QGradientH(Grad), Cp.Offset, @QC);
    end;

    Brush := QBrush_Create(QGradientH(Grad));
    try
      if Radius.HasRadius then
      begin
        Path := QPainterPath_Create;
        try
          RoundedRectPath(Path, X, Y, W, H, Radius);
          QPainter_fillPath(FPainter, Path, Brush);
        finally
          QPainterPath_Destroy(Path);
        end;
      end
      else
      begin
        QRectF_setRect(FTempRect, X, Y, W, H);
        QPainter_fillRect(FPainter, FTempRect, Brush);
      end;
    finally
      QBrush_Destroy(Brush);
    end;
  finally
    QLinearGradient_Destroy(Grad);
  end;
end;

procedure TPixieQtCanvas.FillRadialGradient(X, Y, W, H: Single;
  const Radius: TPixieBorderRadiuses;
  const Gradient: TPixieRadialGradientLayer);
var
  Grad: QRadialGradientH;
  Brush: QBrushH;
  Path: QPainterPathH;
  I: Integer;
  Cp: TPixieColorPoint;
  QC: TQColor;
  Cx, Cy, Rx, Ry: Single;
begin
  if (FPainter = nil) or (Gradient = nil) then Exit;
  if Gradient.ColorPoints.Count < 2 then Exit;

  Cx := Gradient.Position.X;
  Cy := Gradient.Position.Y;
  Rx := Gradient.Radius.X;
  Ry := Gradient.Radius.Y;
  if (Rx < 0.001) or (Ry < 0.001) then Exit;

  // Create circular gradient with Rx; for elliptical, scale Y axis
  Grad := QRadialGradient_Create(Cx, Cy, Rx);
  try
    QRadialGradient_setFocalPoint(Grad, Cx, Cy);

    for I := 0 to Gradient.ColorPoints.Count - 1 do
    begin
      Cp := Gradient.ColorPoints[I];
      MakeColor(Cp.Color, QC);
      QGradient_setColorAt(QGradientH(Grad), Cp.Offset, @QC);
    end;

    Brush := QBrush_Create(QGradientH(Grad));
    try
      if Abs(Rx - Ry) < 0.001 then
      begin
        // Circular — draw directly
        if Radius.HasRadius then
        begin
          Path := QPainterPath_Create;
          try
            RoundedRectPath(Path, X, Y, W, H, Radius);
            QPainter_fillPath(FPainter, Path, Brush);
          finally
            QPainterPath_Destroy(Path);
          end;
        end
        else
        begin
          QRectF_setRect(FTempRect, X, Y, W, H);
          QPainter_fillRect(FPainter, FTempRect, Brush);
        end;
      end
      else
      begin
        // Elliptical — scale Y axis to map circle to ellipse
        QPainter_save(FPainter);
        try
          QPainter_scale(FPainter, 1.0, Ry / Rx);

          if Radius.HasRadius then
          begin
            Path := QPainterPath_Create;
            try
              RoundedRectPath(Path, X, Y * Rx / Ry, W, H * Rx / Ry, Radius);
              QPainter_fillPath(FPainter, Path, Brush);
            finally
              QPainterPath_Destroy(Path);
            end;
          end
          else
          begin
            QRectF_setRect(FTempRect, X, Y * Rx / Ry, W, H * Rx / Ry);
            QPainter_fillRect(FPainter, FTempRect, Brush);
          end;
        finally
          QPainter_restore(FPainter);
        end;
      end;
    finally
      QBrush_Destroy(Brush);
    end;
  finally
    QRadialGradient_Destroy(Grad);
  end;
end;

procedure TPixieQtCanvas.FillConicGradient(X, Y, W, H: Single;
  const Radius: TPixieBorderRadiuses;
  const Gradient: TPixieConicGradientLayer);
var
  Grad: QConicalGradientH;
  Brush: QBrushH;
  Path: QPainterPathH;
  I: Integer;
  Cp: TPixieColorPoint;
  QC: TQColor;
  Cx, Cy, QtAngle, QtOffset: Single;
begin
  if (FPainter = nil) or (Gradient = nil) then Exit;
  if Gradient.ColorPoints.Count < 2 then Exit;

  Cx := Gradient.Position.X;
  Cy := Gradient.Position.Y;

  // Convert CSS angle (0=top, CW) to Qt angle (0=right, CCW)
  QtAngle := 90 - Gradient.Angle;

  Grad := QConicalGradient_Create(Cx, Cy, QtAngle);
  try
    // Reverse color stop offsets: CSS goes CW, Qt goes CCW
    for I := 0 to Gradient.ColorPoints.Count - 1 do
    begin
      Cp := Gradient.ColorPoints[I];
      MakeColor(Cp.Color, QC);
      QtOffset := 1 - Cp.Offset;
      if QtOffset < 0 then QtOffset := 0;
      if QtOffset > 1 then QtOffset := 1;
      QGradient_setColorAt(QGradientH(Grad), QtOffset, @QC);
    end;

    Brush := QBrush_Create(QGradientH(Grad));
    try
      if Radius.HasRadius then
      begin
        Path := QPainterPath_Create;
        try
          RoundedRectPath(Path, X, Y, W, H, Radius);
          QPainter_fillPath(FPainter, Path, Brush);
        finally
          QPainterPath_Destroy(Path);
        end;
      end
      else
      begin
        QRectF_setRect(FTempRect, X, Y, W, H);
        QPainter_fillRect(FPainter, FTempRect, Brush);
      end;
    finally
      QBrush_Destroy(Brush);
    end;
  finally
    QConicalGradient_Destroy(Grad);
  end;
end;

// ---------------------------------------------------------------------------
// Borders
// ---------------------------------------------------------------------------

procedure TPixieQtCanvas.DrawBorderSide(const Border: TPixieBorder;
  X1, Y1, X2, Y2: Single);
var
  QC: TQColor;
  Pen: QPenH;
  LineW, Offset, Dx, Dy, Len, Nx, Ny: Single;
  Dashes: TQRealArray;
  P1, P2: TQtPointF;
begin
  if (Border.Width <= 0) or (Border.Style = bsNone) or
     (Border.Style = bsHidden) then
    Exit;

  MakeColor(Border.Color, QC);

  // Double border: two lines of width/3 separated by width/3 gap
  if Border.Style = bsDouble then
  begin
    LineW := Border.Width / 3;
    if LineW < 1 then LineW := 1;
    Dx := X2 - X1;
    Dy := Y2 - Y1;
    Len := Sqrt(Dx * Dx + Dy * Dy);
    if Len < 0.001 then Exit;
    Nx := -Dy / Len;
    Ny := Dx / Len;
    Offset := Border.Width / 2 - LineW / 2;

    Pen := QPen_Create(@QC);
    try
      QPen_setWidthF(Pen, LineW);
      QPainter_setPen(FPainter, Pen);

      // Outer line
      P1.x := X1 - Nx * Offset; P1.y := Y1 - Ny * Offset;
      P2.x := X2 - Nx * Offset; P2.y := Y2 - Ny * Offset;
      QPainter_drawLine(FPainter, PQtPointF(@P1), PQtPointF(@P2));

      // Inner line
      P1.x := X1 + Nx * Offset; P1.y := Y1 + Ny * Offset;
      P2.x := X2 + Nx * Offset; P2.y := Y2 + Ny * Offset;
      QPainter_drawLine(FPainter, PQtPointF(@P1), PQtPointF(@P2));
    finally
      QPen_Destroy(Pen);
    end;
    Exit;
  end;

  Pen := QPen_Create(@QC);
  try
    QPen_setWidthF(Pen, Border.Width);

    case Border.Style of
      bsDotted:
      begin
        // Dash pattern is in pen-width units
        SetLength(Dashes, 2);
        Dashes[0] := 1;
        Dashes[1] := 1;
        QPen_setDashPattern(Pen, @Dashes);
        QPen_setCapStyle(Pen, QtRoundCap);
      end;
      bsDashed:
      begin
        SetLength(Dashes, 2);
        Dashes[0] := 3;
        Dashes[1] := 3;
        QPen_setDashPattern(Pen, @Dashes);
      end;
    end;

    QPainter_setPen(FPainter, Pen);

    P1.x := X1; P1.y := Y1;
    P2.x := X2; P2.y := Y2;
    QPainter_drawLine(FPainter, PQtPointF(@P1), PQtPointF(@P2));
  finally
    QPen_Destroy(Pen);
  end;
end;

// Fills the areas of the filled sides of a border, a path per colour
procedure TPixieQtCanvas.FillBorderAreas(const Fills: TPixieBorderFills);
var
  G, I, K: Integer;
  QC: TQColor;
  Path: QPainterPathH;
  Brush: QBrushH;
begin
  QPainter_save(FPainter);
  QPainter_setRenderHint(FPainter, QPainterAntialiasing, True);
  for G := 0 to Fills.Count - 1 do
  begin
    MakeColor(Fills.Groups[G].Color, QC);
    Path := QPainterPath_Create;
    Brush := QBrush_Create(@QC);
    try
      for I := 0 to Fills.Groups[G].Count - 1 do
      begin
        QPainterPath_moveTo(Path, Fills.Groups[G].Quads[I][0].X,
          Fills.Groups[G].Quads[I][0].Y);
        for K := 1 to 3 do
          QPainterPath_lineTo(Path, Fills.Groups[G].Quads[I][K].X,
            Fills.Groups[G].Quads[I][K].Y);
        QPainterPath_closeSubpath(Path);
      end;
      QPainter_fillPath(FPainter, Path, Brush);
    finally
      QBrush_Destroy(Brush);
      QPainterPath_Destroy(Path);
    end;
  end;
  QPainter_restore(FPainter);
end;

procedure TPixieQtCanvas.DrawBorders(const Borders: TPixieBorders;
  const Pos: TPixiePosition; IsRoot: Boolean);
var
  X, Y, W, H: Single;
  QC: TQColor;
  Pen: QPenH;
  Path: QPainterPathH;
  M: QTransformH;
  M11, M22, Dx, Dy: Double;
  Snap: Boolean;
  EL, ET, ER, EB, WL, WT, WR, WB: Double;
  Fills: TPixieBorderFills;
begin
  if FPainter = nil then Exit;
  if not Borders.IsVisible then Exit;

  X := Pos.X;
  Y := Pos.Y;
  W := Pos.Width;
  H := Pos.Height;

  if Borders.Radius.HasRadius then
  begin
    if (Borders.Top.Width > 0) and (Borders.Top.Style <> bsNone) then
    begin
      MakeColor(Borders.Top.Color, QC);
      Pen := QPen_Create(@QC);
      try
        QPen_setWidthF(Pen, Borders.Top.Width);
        QPainter_setPen(FPainter, Pen);
        QPainter_setBrush(FPainter, QtNoBrush);
        Path := QPainterPath_Create;
        try
          RoundedRectPath(Path, X, Y, W, H, Borders.Radius);
          QPainter_drawPath(FPainter, Path);
        finally
          QPainterPath_Destroy(Path);
        end;
      finally
        QPen_Destroy(Pen);
      end;
      Exit;
    end;
  end;

  // Filled sides (solid and the 3D styles) as areas on whole device pixels,
  // so thin borders stay crisp, meeting on the diagonals of the corners as
  // in browsers; dotted, dashed and double sides are stroked
  M := QPainter_transform(FPainter);
  M11 := QTransform_m11(M);
  M22 := QTransform_m22(M);
  Dx := QTransform_m31(M);
  Dy := QTransform_m32(M);
  Snap := (QTransform_m12(M) = 0) and (QTransform_m21(M) = 0) and
    (QTransform_m13(M) = 0) and (QTransform_m23(M) = 0) and
    (M11 > 0) and (M22 > 0);
  PixieBorderBox(Borders, X, Y, W, H, Snap, M11, M22, Dx, Dy,
    EL, ET, ER, EB, WL, WT, WR, WB);
  PixieBorderFills(Borders, EL, ET, ER, EB, WL, WT, WR, WB, Fills);
  FillBorderAreas(Fills);
  if not PixieBorderIsFilled(Borders.Top) then
    DrawBorderSide(Borders.Top,
      X, Y + Borders.Top.Width / 2,
      X + W, Y + Borders.Top.Width / 2);
  if not PixieBorderIsFilled(Borders.Right) then
    DrawBorderSide(Borders.Right,
      X + W - Borders.Right.Width / 2, Y,
      X + W - Borders.Right.Width / 2, Y + H);
  if not PixieBorderIsFilled(Borders.Bottom) then
    DrawBorderSide(Borders.Bottom,
      X, Y + H - Borders.Bottom.Width / 2,
      X + W, Y + H - Borders.Bottom.Width / 2);
  if not PixieBorderIsFilled(Borders.Left) then
    DrawBorderSide(Borders.Left,
      X + Borders.Left.Width / 2, Y,
      X + Borders.Left.Width / 2, Y + H);
end;

// ---------------------------------------------------------------------------
// Font management
// ---------------------------------------------------------------------------

// The layers of colour glyphs (COLR) Qt draws in colour: Qt5 none (the
// outlines of the glyphs), Qt6 versions 0 and 1 since Qt 6.9
function QtColorLevel: Integer;
{$IFDEF LCLqt6}
var
  S: string;
  Major, Minor, P: Integer;
{$ENDIF}
begin
  Result := -1;
  {$IFDEF LCLqt6}
  S := string(QtVersion);
  P := Pos('.', S);
  Major := StrToIntDef(Copy(S, 1, P - 1), 6);
  Delete(S, 1, P);
  P := Pos('.', S);
  if P = 0 then
    P := Length(S) + 1;
  Minor := StrToIntDef(Copy(S, 1, P - 1), 0);
  if (Major > 6) or ((Major = 6) and (Minor >= 9)) then
    Result := 1;
  {$ENDIF}
end;

function TPixieQtCanvas.CreateFont(
  const Descr: TPixieFontDescription;
  out Metrics: TPixieFontMetrics): TPixieFontHandle;
var
  Info: TPixieQtFont;
  FontH: QFontH;
  FM: QFontMetricsH;
  WFamily: WideString;
  ResolvedFamily: string;
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
  Names: TPixieStringArray;
  LineAscent, LineDescent, LineHeight: Double;
  {$ENDIF}
begin
  Result := 0;

  Info := TPixieQtFont.Create;
  Info.DecorationLine := Descr.DecorationLine;

  // Resolve CSS font-family list
  ResolvedFamily := PixieResolveFontFamily(Descr.Family, CheckQtFont);
  WFamily := UTF8Decode(ResolvedFamily);
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
  // The families of the list as fontconfig has them (Qt adds the fonts of
  // @font-face to the configuration of fontconfig as application fonts)
  Names := PixieResolveFontFamilies(Descr.Family, CheckQtFont);
  if (Length(Names) > 0) and PixieFontconfigAvailable then
  begin
    Names[0] := ResolvedFamily;
    Info.Families := TPixieFcFamilies.Create(nil, Names, Descr.Weight,
      Descr.Style = fstItalic, QtColorLevel);
    SetLength(Info.ListHandles, Info.Families.Count);
    SetLength(Info.ListMetrics, Info.Families.Count);
  end;
  {$ENDIF}

  FontH := QFont_Create(@WFamily);

  // Set pixel size
  Info.PixelSize := Round(Descr.Size);
  QFont_setPixelSize(FontH, Info.PixelSize);

  // Set weight (Qt5 and Qt6 use different scales)
  {$IF DEFINED(LCLqt) OR DEFINED(LCLqt5)}
  Info.QtWeight := CssWeightToQt5(Descr.Weight);
  {$ENDIF}
  {$IFDEF LCLqt6}
  Info.QtWeight := Descr.Weight;
  {$ENDIF}
  QFont_setWeight(FontH, Info.QtWeight);

  // Set style
  Info.Italic := Descr.Style = fstItalic;
  QFont_setItalic(FontH, Info.Italic);

  // Set small-caps (Qt synthesises if the font lacks native support)
  if Descr.Variant = fvSmallCaps then
    QFont_setCapitalization(FontH, QFontSmallCaps);

  Info.Handle := FontH;

  // Get metrics — QFontMetrics works without an active painter
  FM := QFontMetrics_Create(FontH);
  Info.MetricsHandle := FM;

  Metrics.Ascent := QFontMetrics_ascent(FM);
  Metrics.Descent := QFontMetrics_descent(FM);
  Metrics.Height := QFontMetrics_height(FM);
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
  // The lines as the other canvases and the PDF have them (the text is
  // drawn on the baseline, Metrics.Ascent below the top)
  if PixieFcLineMetrics(nil, ResolvedFamily, Descr.Weight,
    Descr.Style = fstItalic, Descr.Size, LineAscent, LineDescent,
    LineHeight) then
  begin
    Metrics.Ascent := LineAscent;
    Metrics.Descent := LineHeight - LineAscent;
    Metrics.Height := LineHeight;
  end;
  {$ENDIF}
  Metrics.XHeight := QFontMetrics_xHeight(FM);
  if Metrics.XHeight = 0 then
    Metrics.XHeight := Descr.Size * 0.5;

  Metrics.FontSize := Descr.Size;
  Metrics.ChWidth := QFontMetrics_averageCharWidth(FM);
  if Metrics.ChWidth = 0 then
    Metrics.ChWidth := Descr.Size * 0.6;
  Metrics.DrawSpaces := True;
  Metrics.CalcShifts;
  Info.Metrics := Metrics;

  Result := TPixieFontHandle(Info);
end;

procedure TPixieQtCanvas.DoDeleteFont(Handle: TPixieFontHandle);
begin
  if Handle <> 0 then
    TPixieQtFont(Handle).Free;
end;

{$IF DEFINED(LCLqt5) OR DEFINED(LCLqt6)}
{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
// With fontconfig the font is written to a temporary file, which Qt adds
// to the configuration as an application font: its tables can then be
// read (TPixieFcFamilies), as of the fonts of the Cairo canvas
var
  GQtFontFiles: TStringList; // file names, Objects = QFontDatabase id + 1
  GQtFontNext: Integer;

function QtFontDir: string;
begin
  Result := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'pixie-qtfonts-' + IntToStr(GetProcessID) + PathDelim;
end;
{$ENDIF}

// @font-face fonts are registered as application fonts; Handle is the
// QFontDatabase font id + 1, so that 0 stays invalid
function TPixieQtCanvas.InstallFontFromMemory(Data: Pointer; Size: Integer;
  out Handle: PtrUInt): Boolean;
var
  Bytes: QByteArrayH;
  Id: Integer;
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
  FileName: string;
  W: WideString;
  Stream: TFileStream;
  {$ENDIF}
begin
  Result := False;
  Handle := 0;
  if (Data = nil) or (Size <= 0) then Exit;
  Id := -1;
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
  FileName := '';
  if ForceDirectories(QtFontDir) then
  begin
    Inc(GQtFontNext);
    FileName := QtFontDir + 'font' + IntToStr(GQtFontNext) + '.ttf';
    try
      Stream := TFileStream.Create(FileName, fmCreate);
      try
        Stream.WriteBuffer(Data^, Size);
      finally
        Stream.Free;
      end;
      W := UTF8Decode(FileName);
      Id := QFontDatabase_addApplicationFont(@W);
    except
      Id := -1;
    end;
    if Id < 0 then
    begin
      DeleteFile(FileName);
      FileName := '';
    end;
  end;
  if Id < 0 then
  {$ENDIF}
  begin
    Bytes := QByteArray_Create(PAnsiChar(Data), Size);
    try
      Id := QFontDatabase_addApplicationFontFromData(Bytes);
    finally
      QByteArray_Destroy(Bytes);
    end;
  end;
  if Id < 0 then Exit;
  Handle := PtrUInt(Id) + 1;
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
  if FileName <> '' then
  begin
    if GQtFontFiles = nil then
      GQtFontFiles := TStringList.Create;
    GQtFontFiles.AddObject(FileName, TObject(Handle));
  end;
  {$ENDIF}
  Result := True;
end;

procedure TPixieQtCanvas.UninstallFont(Handle: PtrUInt);
{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
var
  I: Integer;
{$ENDIF}
begin
  if Handle = 0 then Exit;
  QFontDatabase_removeApplicationFont(Integer(Handle - 1));
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
  if GQtFontFiles = nil then Exit;
  I := GQtFontFiles.IndexOfObject(TObject(Handle));
  if I < 0 then Exit;
  DeleteFile(GQtFontFiles[I]);
  GQtFontFiles.Delete(I);
  if GQtFontFiles.Count = 0 then
  begin
    RemoveDir(QtFontDir);
    FreeAndNil(GQtFontFiles);
  end;
  {$ENDIF}
end;
{$ENDIF}

// Text of emoji presentation (an emoji, a character of emoji with U+FE0F,
// an emoji sequence) is drawn in colour with the emoji font, as by Qt 6.9
// and later, which choose the font of emoji by the emoji segmenter. Older
// versions take the first font that has the character (the font of the
// text has many emoji in black and white), so the canvas draws the runs of
// emoji presentation with the font of the generic family "emoji" itself:
// the family fontconfig gives for it (the colour emoji font of the
// system). Qt5 does not resolve the name "emoji" the same way in every
// process, so the family is asked for by its name. Where there is no
// fontconfig (Windows, macOS) the text is drawn as before.
var
  GQtEmojiRuns: Integer = -1;
  GQtEmojiFamily: WideString = '';

// The family of the generic family "emoji" of fontconfig; '' if none
function QtFontconfigEmojiFamily: WideString;
{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
const
  FcMatchPattern = 0;
var
  Lib: TLibHandle;
  FcPatternCreate: function: Pointer; cdecl;
  FcPatternDestroy: procedure(P: Pointer); cdecl;
  FcPatternAddString: function(P: Pointer; Obj, S: PAnsiChar): LongInt;
    cdecl;
  FcPatternGetString: function(P: Pointer; Obj: PAnsiChar; N: LongInt;
    out S: PAnsiChar): LongInt; cdecl;
  FcConfigSubstitute: function(Config, P: Pointer; Kind: LongInt): LongInt;
    cdecl;
  FcDefaultSubstitute: procedure(P: Pointer); cdecl;
  FcFontMatch: function(Config, P: Pointer; out Res: LongInt): Pointer;
    cdecl;
  P, R: Pointer;
  Res: LongInt;
  S: PAnsiChar;
begin
  Result := '';
  Lib := LoadLibrary('libfontconfig.so.1');
  if Lib = NilHandle then Exit;
  try
    @FcPatternCreate := GetProcedureAddress(Lib, 'FcPatternCreate');
    @FcPatternDestroy := GetProcedureAddress(Lib, 'FcPatternDestroy');
    @FcPatternAddString := GetProcedureAddress(Lib, 'FcPatternAddString');
    @FcPatternGetString := GetProcedureAddress(Lib, 'FcPatternGetString');
    @FcConfigSubstitute := GetProcedureAddress(Lib, 'FcConfigSubstitute');
    @FcDefaultSubstitute := GetProcedureAddress(Lib, 'FcDefaultSubstitute');
    @FcFontMatch := GetProcedureAddress(Lib, 'FcFontMatch');
    if not Assigned(FcPatternCreate) or not Assigned(FcPatternDestroy) or
       not Assigned(FcPatternAddString) or not Assigned(FcPatternGetString) or
       not Assigned(FcConfigSubstitute) or
       not Assigned(FcDefaultSubstitute) or not Assigned(FcFontMatch) then
      Exit;
    P := FcPatternCreate();
    if P = nil then Exit;
    FcPatternAddString(P, 'family', 'emoji');
    // The configuration of the application (Qt's)
    FcConfigSubstitute(nil, P, FcMatchPattern);
    FcDefaultSubstitute(P);
    R := FcFontMatch(nil, P, Res);
    FcPatternDestroy(P);
    if R = nil then Exit;
    if FcPatternGetString(R, 'family', 0, S) = 0 then
      Result := UTF8Decode(UTF8String(S));
    FcPatternDestroy(R);
  finally
    UnloadLibrary(Lib);
  end;
end;
{$ELSE}
begin
  Result := '';
end;
{$ENDIF}

function QtEmojiRuns: Boolean;
{$IFDEF LCLqt6}
var
  S: string;
  Major, Minor, P: Integer;
{$ENDIF}
begin
  if GQtEmojiRuns < 0 then
  begin
    GQtEmojiFamily := QtFontconfigEmojiFamily;
    GQtEmojiRuns := 1;
    if GQtEmojiFamily = '' then
      GQtEmojiRuns := 0;
    {$IFDEF LCLqt6}
    S := string(QtVersion);
    P := Pos('.', S);
    Major := StrToIntDef(Copy(S, 1, P - 1), 6);
    Delete(S, 1, P);
    P := Pos('.', S);
    if P = 0 then
      P := Length(S) + 1;
    Minor := StrToIntDef(Copy(S, 1, P - 1), 0);
    if (Major > 6) or ((Major = 6) and (Minor >= 9)) then
      GQtEmojiRuns := 0;
    {$ENDIF}
  end;
  Result := GQtEmojiRuns = 1;
end;

// The font and metrics of the runs of emoji presentation of a font
function QtEmojiMetrics(Info: TPixieQtFont): QFontMetricsH;
begin
  if Info.EmojiHandle = nil then
  begin
    Info.EmojiHandle := QFont_Create(@GQtEmojiFamily);
    QFont_setPixelSize(Info.EmojiHandle, Info.PixelSize);
    QFont_setWeight(Info.EmojiHandle, Info.QtWeight);
    QFont_setItalic(Info.EmojiHandle, Info.Italic);
    Info.EmojiMetrics := QFontMetrics_Create(Info.EmojiHandle);
  end;
  Result := Info.EmojiMetrics;
end;

// The font of family Index of the list of a font (0: the font itself)
procedure QtListFont(Info: TPixieQtFont; Index: Integer; out Font: QFontH;
  out Metrics: QFontMetricsH);
var
  W: WideString;
begin
  if Index <= 0 then
  begin
    Font := Info.Handle;
    Metrics := Info.MetricsHandle;
    Exit;
  end;
  // A family of the font fallback is added to the list when needed
  if Index >= Length(Info.ListHandles) then
  begin
    SetLength(Info.ListHandles, Index + 1);
    SetLength(Info.ListMetrics, Index + 1);
  end;
  if Info.ListHandles[Index] = nil then
  begin
    {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
    // By the name Qt knows the font of the family by
    W := UTF8Decode(Info.Families.FontFamily(Index));
    {$ENDIF}
    Info.ListHandles[Index] := QFont_Create(@W);
    QFont_setPixelSize(Info.ListHandles[Index], Info.PixelSize);
    QFont_setWeight(Info.ListHandles[Index], Info.QtWeight);
    QFont_setItalic(Info.ListHandles[Index], Info.Italic);
    if QFont_capitalization(Info.Handle) = QFontSmallCaps then
      QFont_setCapitalization(Info.ListHandles[Index], QFontSmallCaps);
    Info.ListMetrics[Index] := QFontMetrics_Create(Info.ListHandles[Index]);
  end;
  Font := Info.ListHandles[Index];
  Metrics := Info.ListMetrics[Index];
end;

// The text of a run of emoji presentation as Qt is given it: without
// U+FE0F, which the emoji font need not have (Noto Color Emoji has not):
// Qt would take it from another font and so break the sequence (a keycap,
// a flag of ZWJ) into runs of two fonts
function QtEmojiText(const Text: string): WideString;
begin
  Result := UTF8Decode(StringReplace(Text, #$EF#$B8#$8F, '', [rfReplaceAll]));
end;

// The end of the run of Text at Index: characters all of emoji
// presentation or all not
function QtEmojiRunEnd(const Text: string; Index: Integer;
  out Emoji: Boolean): Integer;
var
  E: Boolean;
  J: Integer;
begin
  Result := EmojiClusterEnd(Text, Index, Emoji);
  while Result <= Length(Text) do
  begin
    J := EmojiClusterEnd(Text, Result, E);
    if E <> Emoji then Break;
    Result := J;
  end;
end;

type
  // A piece of a text drawn with one font: its text as Qt is given it
  TPixieQtSegment = record
    Text: WideString;
    Font: QFontH;
    Metrics: QFontMetricsH;
    Own: Boolean;  // in the font of a family of the list (QtSegments)
  end;
  TPixieQtSegments = array of TPixieQtSegment;

{$IFDEF LCLqt6}
const
  QTextOptionDisableEmojiParsing = $40;

// From Qt 6.9 Qt draws emoji sequences in its emoji fonts whatever the
// font of the text has (a font without colour glyphs is passed over): a
// piece in the font of a family of the list is laid out without that
function QtOwnOption: QTextOptionH;
begin
  Result := QTextOption_Create();
  QTextOption_setFlags(Result, QTextOptionDisableEmojiParsing);
end;
{$ENDIF}

// The advance of a piece of text, as QFontMetrics gives it
function QtSegmentWidth(const Seg: TPixieQtSegment): Integer;
{$IFDEF LCLqt6}
var
  Opt: QTextOptionH;
  L: QTextLayoutH;
  Line: QTextLineH;
{$ENDIF}
begin
  {$IFDEF LCLqt6}
  if Seg.Own then
  begin
    Opt := QtOwnOption;
    L := QTextLayout_Create(@Seg.Text, Seg.Font, nil);
    try
      QTextLayout_setTextOption(L, Opt);
      QTextLayout_beginLayout(L);
      Line := QTextLine_Create();
      try
        QTextLayout_createLine(L, Line);
        QTextLine_setLineWidth(Line, 100000);
        QTextLayout_endLayout(L);
        Result := Round(QTextLine_horizontalAdvance(Line));
      finally
        QTextLine_Destroy(Line);
      end;
    finally
      QTextLayout_Destroy(L);
      QTextOption_Destroy(Opt);
    end;
    Exit;
  end;
  {$ENDIF}
  Result := QFontMetrics_width(Seg.Metrics, @Seg.Text);
end;

// Draws a piece of text with its baseline at Pt
procedure QtSegmentDraw(Painter: QPainterH; const Pt: TQtPointF;
  const Seg: TPixieQtSegment);
{$IFDEF LCLqt6}
var
  Opt: QTextOptionH;
  R: QRectFH;
{$ENDIF}
begin
  QPainter_setFont(Painter, Seg.Font);
  {$IFDEF LCLqt6}
  if Seg.Own then
  begin
    Opt := QtOwnOption;
    R := QRectF_Create(Pt.x, Pt.y - QFontMetrics_ascent(Seg.Metrics),
      100000, 100000);
    try
      QPainter_drawText(Painter, R, @Seg.Text, Opt);
    finally
      QRectF_Destroy(R);
      QTextOption_Destroy(Opt);
    end;
    Exit;
  end;
  {$ENDIF}
  QPainter_drawText(Painter, PQtPointF(@Pt), @Seg.Text);
end;

// The pieces of a text (UTF-8, bytes From..To-1) the font draws, not in a
// run of a family of the list: the runs of emoji presentation in the emoji
// font (QtEmojiRuns), else all in the font
procedure QtAddPlain(Info: TPixieQtFont; const Text: string;
  From, To_: Integer; var Segs: TPixieQtSegments; var N: Integer);
var
  J: Integer;
  Emoji: Boolean;
  S: string;

  procedure Add(const W: WideString; F: QFontH; M: QFontMetricsH);
  begin
    if W = '' then Exit;
    if N >= Length(Segs) then
      SetLength(Segs, N * 2 + 4);
    Segs[N].Text := W;
    Segs[N].Font := F;
    Segs[N].Metrics := M;
    Segs[N].Own := False;
    Inc(N);
  end;

begin
  if From >= To_ then Exit;
  S := Copy(Text, From, To_ - From);
  if not (QtEmojiRuns and HasEmojiPresentation(S)) then
  begin
    Add(UTF8Decode(S), Info.Handle, Info.MetricsHandle);
    Exit;
  end;
  From := 1;
  while From <= Length(S) do
  begin
    J := QtEmojiRunEnd(S, From, Emoji);
    if Emoji then
    begin
      QtEmojiMetrics(Info);
      Add(QtEmojiText(Copy(S, From, J - From)), Info.EmojiHandle,
        Info.EmojiMetrics);
    end
    else
      Add(UTF8Decode(Copy(S, From, J - From)), Info.Handle,
        Info.MetricsHandle);
    From := J;
  end;
end;

// The pieces of a text, each with its font; nil: the whole text in the
// font of the text
function QtSegments(Info: TPixieQtFont;
  const Text: string): TPixieQtSegments;
var
  Runs: TPixieFamilyRuns;
  I, N, P: Integer;
  S: string;
begin
  Result := nil;
  Runs := nil;
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
  if Info.Families <> nil then
    Runs := Info.Families.Runs(Text);
  {$ENDIF}
  if (Runs = nil) and not (QtEmojiRuns and HasEmojiPresentation(Text)) then
    Exit;
  N := 0;
  P := 1;
  for I := 0 to High(Runs) do
  begin
    QtAddPlain(Info, Text, P, Runs[I].Start + 1, Result, N);
    if N >= Length(Result) then
      SetLength(Result, N * 2 + 4);
    S := Copy(Text, Runs[I].Start + 1, Runs[I].Len);
    // Without the selectors: the family is chosen (Qt would choose the
    // font again by them)
    if Runs[I].Emoji then
      Result[N].Text := QtEmojiText(S)
    else if Runs[I].SetFont then
      Result[N].Text := UTF8Decode(StringReplace(S, #$EF#$B8#$8E, '',
        [rfReplaceAll]))
    else
      Result[N].Text := UTF8Decode(S);
    QtListFont(Info, Runs[I].Family, Result[N].Font, Result[N].Metrics);
    Result[N].Own := True;
    Inc(N);
    P := Runs[I].Start + Runs[I].Len + 1;
  end;
  QtAddPlain(Info, Text, P, Length(Text) + 1, Result, N);
  SetLength(Result, N);
end;

function TPixieQtCanvas.DoMeasureText(const Text: string;
  Handle: TPixieFontHandle): TPixiePixel;
var
  Info: TPixieQtFont;
  WStr: WideString;
  Segs: TPixieQtSegments;
  I: Integer;
begin
  Result := 0;
  if Handle = 0 then Exit;
  Info := TPixieQtFont(Handle);
  if Info.MetricsHandle = nil then
  begin
    Result := Length(Text) * Info.Metrics.ChWidth;
    Exit;
  end;

  // Each piece with its font
  Segs := QtSegments(Info, Text);
  if Segs <> nil then
  begin
    for I := 0 to High(Segs) do
      Result := Result + QtSegmentWidth(Segs[I]);
    Exit;
  end;

  WStr := UTF8Decode(Text);
  Result := QFontMetrics_width(Info.MetricsHandle, @WStr);
end;

procedure TPixieQtCanvas.DrawText(const Text: string;
  Handle: TPixieFontHandle; Color: TPixieWebColor;
  X, Y, W, H: Single);
var
  Info: TPixieQtFont;
  QC: TQColor;
  WStr: WideString;
  Pt: TQtPointF;
  Segs: TPixieQtSegments;
  I: Integer;
begin
  if (Handle = 0) or (FPainter = nil) then Exit;
  Info := TPixieQtFont(Handle);
  if Info.Handle = nil then Exit;

  // Text decoration is drawn at the element level (TPixieHtmlTag.DrawBackground)

  QPainter_setFont(FPainter, Info.Handle);
  MakeColor(Color, QC);
  QPainter_setPen(FPainter, @QC);

  // QPainter_drawText uses baseline position; Y is box top, so add ascent
  Pt.x := X;
  Pt.y := Y + Info.Metrics.Ascent;
  Segs := QtSegments(Info, Text);
  if Segs <> nil then
  begin
    // Each piece with its font, on the baseline of the text, one after the
    // other by their advances (as DoMeasureText)
    for I := 0 to High(Segs) do
    begin
      QtSegmentDraw(FPainter, Pt, Segs[I]);
      Pt.x := Pt.x + QtSegmentWidth(Segs[I]);
    end;
    Exit;
  end;
  WStr := UTF8Decode(Text);
  QPainter_drawText(FPainter, PQtPointF(@Pt), @WStr);
end;

procedure TPixieQtCanvas.StrokeTextAtBaseline(const Text: string;
  Handle: TPixieFontHandle; const Metrics: TPixieFontMetrics;
  Color: TPixieWebColor; Width: Single; X, BaselineY: Single);
var
  Info: TPixieQtFont;
  QC: TQColor;
  WStr: WideString;
  Path: QPainterPathH;
  Pen: QPenH;
  Segs: TPixieQtSegments;
  I: Integer;
  PX: Double;
begin
  if (Handle = 0) or (FPainter = nil) or (Width <= 0) then Exit;
  Info := TPixieQtFont(Handle);
  if Info.Handle = nil then Exit;

  WStr := UTF8Decode(Text);
  if Length(WStr) = 0 then Exit;

  // Create path from text outline
  Path := QPainterPath_Create;
  try
    Segs := QtSegments(Info, Text);
    if Segs = nil then
      QPainterPath_addText(Path, X, BaselineY, Info.Handle, @WStr)
    else
    begin
      // Each piece with its font (as DrawText)
      PX := X;
      for I := 0 to High(Segs) do
      begin
        QPainterPath_addText(Path, PX, BaselineY, Segs[I].Font,
          @Segs[I].Text);
        PX := PX + QtSegmentWidth(Segs[I]);
      end;
    end;
    // Stroke the text outline
    MakeColor(Color, QC);
    Pen := QPen_Create(@QC);
    try
      QPen_setWidthF(Pen, Width);
      QPainter_setPen(FPainter, Pen);
      QPainter_setBrush(FPainter, QtNoBrush);
      QPainter_drawPath(FPainter, Path);
    finally
      QPen_Destroy(Pen);
    end;
  finally
    QPainterPath_Destroy(Path);
  end;
end;

function TPixieQtCanvas.PtToPx(Pt: Single): TPixiePixel;
begin
  // Exact, as CSS defines 1pt = 96/72 px: truncating lost thin lengths
  Result := Pt * 96.0 / 72.0;
end;

// ---------------------------------------------------------------------------
// Image
// ---------------------------------------------------------------------------

function TPixieQtCanvas.DecodeImageFile(
  const Path: string): TPixieImageHandle;
var
  Pic: TPicture;
  Bmp: TBitmap;
  RawImage: TLazIntfImage;
  PixelBuf: PByte;
  Pitch, ImgX, ImgY, ImgW, ImgH: Integer;
  Colour: TFPColor;
  Dst: PByte;
  A, R, G, B: Byte;
  Info: TPixieQtImage;
begin
  Result := 0;

  Pic := TPicture.Create;
  try
    try
      Pic.LoadFromFile(Path);
    except
      Exit;
    end;

    ImgW := Pic.Width;
    ImgH := Pic.Height;
    if (ImgW <= 0) or (ImgH <= 0) then Exit;

    Bmp := TBitmap.Create;
    try
      Bmp.PixelFormat := pf32bit;
      Bmp.SetSize(ImgW, ImgH);
      Bmp.Canvas.Draw(0, 0, Pic.Graphic);

      RawImage := Bmp.CreateIntfImage;
      try
        Pitch := ImgW * 4;
        GetMem(PixelBuf, Pitch * ImgH);

        // Copy pixels as premultiplied BGRA (ARGB32_Premultiplied
        // on little-endian is BGRA in memory)
        for ImgY := 0 to ImgH - 1 do
        begin
          Dst := PixelBuf + ImgY * Pitch;
          for ImgX := 0 to ImgW - 1 do
          begin
            Colour := RawImage.Colors[ImgX, ImgY];
            A := Colour.Alpha shr 8;
            if A = 0 then
            begin
              Dst^ := 0; Inc(Dst);
              Dst^ := 0; Inc(Dst);
              Dst^ := 0; Inc(Dst);
              Dst^ := 0; Inc(Dst);
            end
            else if A = 255 then
            begin
              Dst^ := Colour.Blue shr 8; Inc(Dst);
              Dst^ := Colour.Green shr 8; Inc(Dst);
              Dst^ := Colour.Red shr 8; Inc(Dst);
              Dst^ := A; Inc(Dst);
            end
            else
            begin
              R := Colour.Red shr 8;
              G := Colour.Green shr 8;
              B := Colour.Blue shr 8;
              Dst^ := B * A div 255; Inc(Dst);
              Dst^ := G * A div 255; Inc(Dst);
              Dst^ := R * A div 255; Inc(Dst);
              Dst^ := A; Inc(Dst);
            end;
          end;
        end;

        Info := TPixieQtImage.Create;
        Info.Handle := QImage_Create(PByte(PixelBuf), ImgW, ImgH, Pitch,
          QImageFormat_ARGB32_Premultiplied);
        Info.PixelData := PixelBuf;
        Info.ImgWidth := ImgW;
        Info.ImgHeight := ImgH;
        Result := TPixieImageHandle(Info);
      finally
        RawImage.Free;
      end;
    finally
      Bmp.Free;
    end;
  finally
    Pic.Free;
  end;
end;

function TPixieQtCanvas.LoadImage(
  const Path: string): TPixieImageHandle;
var
  Resolved: string;
  WPath: WideString;
  Img: QImageH;
  Info: TPixieQtImage;
begin
  Result := 0;

  Resolved := ExpandFileName(Path);
  if not FileExists(Resolved) then Exit;

  // SVG — load via renderer
  if LowerCase(ExtractFileExt(Resolved)) = '.svg' then
  begin
    Result := LoadSvgFile(Resolved);
    Exit;
  end;

  // Try native Qt image loading (PNG, JPEG, GIF, BMP, etc.)
  WPath := UTF8Decode(Resolved);
  Img := QImage_Create(PWideString(@WPath));
  if (Img <> nil) and (not QImage_isNull(Img)) then
  begin
    Info := TPixieQtImage.Create;
    Info.Handle := Img;
    Info.ImgWidth := QImage_width(Img);
    Info.ImgHeight := QImage_height(Img);
    Result := TPixieImageHandle(Info);
    Exit;
  end;

  if Img <> nil then
    QImage_Destroy(Img);

  // Fallback: decode via LCL
  Result := DecodeImageFile(Resolved);

  // LCL failed — try libwebp for .webp files
  if (Result = 0) and
     (LowerCase(ExtractFileExt(Resolved)) = '.webp') then
    Result := LoadWebPFile(Resolved);
end;

function TPixieQtCanvas.LoadImageFromPixels(Width, Height: Integer;
  Pixels: Pointer; Pitch: Integer): TPixieImageHandle;
var
  Info: TPixieQtImage;
  BufSize: Integer;
  PixelCopy: Pointer;
begin
  Result := 0;
  if (Width <= 0) or (Height <= 0) or (Pixels = nil) then Exit;

  // QImage references the data pointer directly (no copy),
  // so we make our own copy that outlives the caller's buffer
  BufSize := Pitch * Height;
  GetMem(PixelCopy, BufSize);
  Move(Pixels^, PixelCopy^, BufSize);

  Info := TPixieQtImage.Create;
  Info.Handle := QImage_Create(PByte(PixelCopy), Width, Height, Pitch,
    QImageFormat_ARGB32_Premultiplied);
  Info.PixelData := PixelCopy;
  Info.ImgWidth := Width;
  Info.ImgHeight := Height;
  Result := TPixieImageHandle(Info);
end;

procedure TPixieQtCanvas.FreeImage(Handle: TPixieImageHandle);
begin
  if Handle <> 0 then
    TPixieQtImage(Handle).Free;
end;

procedure TPixieQtCanvas.GetImageSize(Handle: TPixieImageHandle;
  out W, H: Single);
var
  Info: TPixieQtImage;
begin
  W := 0;
  H := 0;
  if Handle = 0 then Exit;
  Info := TPixieQtImage(Handle);
  W := Info.ImgWidth;
  H := Info.ImgHeight;
end;

function TPixieQtCanvas.GetImageAspectInfo(Handle: TPixieImageHandle;
  out AspectRatio: Single): Boolean;
var
  Info: TPixieQtImage;
begin
  AspectRatio := 0;
  Result := False;
  if Handle = 0 then Exit;
  Info := TPixieQtImage(Handle);
  Result := Info.AspectOnly;
  if Result then
    AspectRatio := Info.AspectRatio;
end;

procedure TPixieQtCanvas.DrawImage(Handle: TPixieImageHandle;
  DstX, DstY, DstW, DstH: Single);
var
  Info: TPixieQtImage;
begin
  if (Handle = 0) or (FPainter = nil) then Exit;
  Info := TPixieQtImage(Handle);
  if (Info.ImgWidth <= 0) or (Info.ImgHeight <= 0) then Exit;

  // SVG rendering via canvas path API
  if Info.SvgRenderer <> nil then
  begin
    TPixieSvgCanvasRenderer(Info.SvgRenderer).RenderToRect(
      DstX, DstY, DstW, DstH);
    Exit;
  end;

  if Info.Handle = nil then Exit;

  QRectF_setRect(FTempRect, DstX, DstY, DstW, DstH);
  QPainter_drawImage(FPainter, FTempRect, Info.Handle);
end;

procedure TPixieQtCanvas.FillTiledImage(Handle: TPixieImageHandle;
  TileX, TileY, TileW, TileH: Single;
  FillX, FillY, FillW, FillH: Single);
var
  Info: TPixieQtImage;
  Brush: QBrushH;
  Transform: QTransformH;
  Origin: TQtPointF;
begin
  if (Handle = 0) or (FPainter = nil) then Exit;
  Info := TPixieQtImage(Handle);
  if (Info.ImgWidth <= 0) or (Info.ImgHeight <= 0) then Exit;

  // SVG images: fall back to base-class per-tile loop
  if Info.SvgRenderer <> nil then
  begin
    inherited;
    Exit;
  end;

  if Info.Handle = nil then Exit;
  if (TileW <= 0) or (TileH <= 0) then Exit;

  Brush := QBrush_Create(Info.Handle);
  try
    // Scale the texture to tile size
    Transform := QTransform_Create(
      TileW / Info.ImgWidth, 0,
      0, TileH / Info.ImgHeight,
      0, 0);
    try
      QBrush_setTransform(Brush, Transform);
    finally
      QTransform_Destroy(Transform);
    end;

    // Position the tile grid origin
    Origin.X := TileX;
    Origin.Y := TileY;
    QPainter_setBrushOrigin(FPainter, PQtPointF(@Origin));

    QRectF_setRect(FTempRect, FillX, FillY, FillW, FillH);
    QPainter_fillRect(FPainter, FTempRect, Brush);
  finally
    QBrush_Destroy(Brush);
  end;
end;

// ---------------------------------------------------------------------------
// Simple shapes (list markers and form controls)
// ---------------------------------------------------------------------------

procedure TPixieQtCanvas.FillEllipse(X, Y, W, H: Single;
  Color: TPixieWebColor);
var
  QC: TQColor;
  Brush: QBrushH;
begin
  if (FPainter = nil) or (Color.Alpha = 0) then Exit;
  MakeColor(Color, QC);

  Brush := QBrush_Create(@QC);
  try
    QPainter_setPen(FPainter, QtNoPen);
    QPainter_setBrush(FPainter, Brush);
    QRectF_setRect(FTempRect, X, Y, W, H);
    QPainter_drawEllipse(FPainter, FTempRect);
  finally
    QBrush_Destroy(Brush);
  end;
end;

procedure TPixieQtCanvas.DrawEllipse(X, Y, W, H: Single;
  Color: TPixieWebColor; StrokeWidth: Single);
var
  QC: TQColor;
  Pen: QPenH;
begin
  if (FPainter = nil) or (Color.Alpha = 0) then Exit;
  MakeColor(Color, QC);

  Pen := QPen_Create(@QC);
  try
    QPen_setWidthF(Pen, StrokeWidth);
    QPainter_setPen(FPainter, Pen);
    QPainter_setBrush(FPainter, QtNoBrush);
    QRectF_setRect(FTempRect, X, Y, W, H);
    QPainter_drawEllipse(FPainter, FTempRect);
  finally
    QPen_Destroy(Pen);
  end;
end;

procedure TPixieQtCanvas.DrawRect(X, Y, W, H: Single;
  Color: TPixieWebColor; StrokeWidth: Single);
var
  QC: TQColor;
  Pen: QPenH;
begin
  if (FPainter = nil) or (Color.Alpha = 0) then Exit;
  MakeColor(Color, QC);

  Pen := QPen_Create(@QC);
  try
    QPen_setWidthF(Pen, StrokeWidth);
    QPainter_setPen(FPainter, Pen);
    QPainter_setBrush(FPainter, QtNoBrush);
    QRectF_setRect(FTempRect, X, Y, W, H);
    QPainter_drawRect(FPainter, FTempRect);
  finally
    QPen_Destroy(Pen);
  end;
end;

procedure TPixieQtCanvas.DrawLine(X1, Y1, X2, Y2: Single;
  Color: TPixieWebColor; StrokeWidth: Single;
  Style: TPixieTextDecorationStyle);
var
  QC: TQColor;
  Pen: QPenH;
  P1, P2: TQtPointF;
  Dashes: TQRealArray;
begin
  if (FPainter = nil) or (Color.Alpha = 0) then Exit;
  MakeColor(Color, QC);

  Pen := QPen_Create(@QC);
  try
    QPen_setWidthF(Pen, StrokeWidth);
    if Style = tdsDotted then
    begin
      SetLength(Dashes, 2);
      Dashes[0] := 1;
      Dashes[1] := 2;
      QPen_setDashPattern(Pen, @Dashes);
      QPen_setCapStyle(Pen, QtRoundCap);
    end
    else if Style = tdsDashed then
    begin
      SetLength(Dashes, 2);
      Dashes[0] := 3;
      Dashes[1] := 2;
      QPen_setDashPattern(Pen, @Dashes);
    end;
    QPainter_setPen(FPainter, Pen);
    P1.x := X1; P1.y := Y1;
    P2.x := X2; P2.y := Y2;
    QPainter_drawLine(FPainter, PQtPointF(@P1), PQtPointF(@P2));
  finally
    QPen_Destroy(Pen);
  end;
end;

procedure TPixieQtCanvas.StrokePolyline(const Points: array of Single;
  Color: TPixieWebColor; StrokeWidth: Single);
var
  Count, I: Integer;
  QC: TQColor;
  QtPts: array of TQtPointF;
  Pen: QPenH;
begin
  Count := Length(Points) div 2;
  if (FPainter = nil) or (Color.Alpha = 0) or (Count < 2) then Exit;

  SetLength(QtPts, Count);
  for I := 0 to Count - 1 do
  begin
    QtPts[I].x := Points[I * 2];
    QtPts[I].y := Points[I * 2 + 1];
  end;

  MakeColor(Color, QC);
  Pen := QPen_Create(@QC);
  try
    QPen_setWidthF(Pen, StrokeWidth);
    QPen_setCapStyle(Pen, QtRoundCap);
    QPen_setJoinStyle(Pen, QtRoundJoin);
    QPainter_setPen(FPainter, Pen);
    QPainter_drawPolyline(FPainter, PQtPointF(@QtPts[0]), Count);
  finally
    QPen_Destroy(Pen);
  end;
end;

// ---------------------------------------------------------------------------
// Path API
// ---------------------------------------------------------------------------

procedure TPixieQtCanvas.BeginPath;
begin
  if FCurrentPath <> nil then
    QPainterPath_Destroy(FCurrentPath);
  FCurrentPath := QPainterPath_Create;
end;

procedure TPixieQtCanvas.MoveTo(X, Y: Single);
begin
  if FCurrentPath = nil then
    FCurrentPath := QPainterPath_Create;
  QPainterPath_moveTo(FCurrentPath, X, Y);
end;

procedure TPixieQtCanvas.LineTo(X, Y: Single);
begin
  if FCurrentPath = nil then Exit;
  QPainterPath_lineTo(FCurrentPath, X, Y);
end;

procedure TPixieQtCanvas.CurveTo(X1, Y1, X2, Y2, X3, Y3: Single);
begin
  if FCurrentPath = nil then Exit;
  QPainterPath_cubicTo(FCurrentPath, X1, Y1, X2, Y2, X3, Y3);
end;

procedure TPixieQtCanvas.ClosePath;
begin
  if FCurrentPath = nil then Exit;
  QPainterPath_closeSubpath(FCurrentPath);
end;

procedure TPixieQtCanvas.FillPath(Color: TPixieWebColor;
  FillRule: TPixieFillRule);
var
  QC: TQColor;
  Brush: QBrushH;
begin
  if (FPainter = nil) or (FCurrentPath = nil) then Exit;
  if Color.Alpha > 0 then
  begin
    if FillRule = frEvenOdd then
      QPainterPath_setFillRule(FCurrentPath, QtOddEvenFill)
    else
      QPainterPath_setFillRule(FCurrentPath, QtWindingFill);
    MakeColor(Color, QC);
    Brush := QBrush_Create(@QC);
    try
      QPainter_fillPath(FPainter, FCurrentPath, Brush);
    finally
      QBrush_Destroy(Brush);
    end;
  end;
  QPainterPath_Destroy(FCurrentPath);
  FCurrentPath := nil;
end;

procedure TPixieQtCanvas.StrokePath(Color: TPixieWebColor;
  Width: Single);
var
  QC: TQColor;
  Pen: QPenH;
begin
  if (FPainter = nil) or (FCurrentPath = nil) then Exit;
  if Color.Alpha > 0 then
  begin
    MakeColor(Color, QC);
    Pen := QPen_Create(@QC);
    try
      QPen_setWidthF(Pen, Width);
      QPen_setCapStyle(Pen, CapMap[FPathLineCap]);
      QPen_setJoinStyle(Pen, JoinMap[FPathLineJoin]);
      ApplyDashPattern(Pen, Width);
      QPainter_setPen(FPainter, Pen);
      QPainter_setBrush(FPainter, QtNoBrush);
      QPainter_drawPath(FPainter, FCurrentPath);
    finally
      QPen_Destroy(Pen);
    end;
  end;
  QPainterPath_Destroy(FCurrentPath);
  FCurrentPath := nil;
end;

procedure TPixieQtCanvas.FillAndStrokePath(FillColor: TPixieWebColor;
  StrokeColor: TPixieWebColor; StrokeWidth: Single;
  FillRule: TPixieFillRule);
var
  QC: TQColor;
  Brush: QBrushH;
  Pen: QPenH;
begin
  if (FPainter = nil) or (FCurrentPath = nil) then Exit;
  if FillRule = frEvenOdd then
    QPainterPath_setFillRule(FCurrentPath, QtOddEvenFill)
  else
    QPainterPath_setFillRule(FCurrentPath, QtWindingFill);
  if FillColor.Alpha > 0 then
  begin
    MakeColor(FillColor, QC);
    Brush := QBrush_Create(@QC);
    try
      QPainter_fillPath(FPainter, FCurrentPath, Brush);
    finally
      QBrush_Destroy(Brush);
    end;
  end;
  if StrokeColor.Alpha > 0 then
  begin
    MakeColor(StrokeColor, QC);
    Pen := QPen_Create(@QC);
    try
      QPen_setWidthF(Pen, StrokeWidth);
      QPen_setCapStyle(Pen, CapMap[FPathLineCap]);
      QPen_setJoinStyle(Pen, JoinMap[FPathLineJoin]);
      ApplyDashPattern(Pen, StrokeWidth);
      QPainter_setPen(FPainter, Pen);
      QPainter_setBrush(FPainter, QtNoBrush);
      QPainter_drawPath(FPainter, FCurrentPath);
    finally
      QPen_Destroy(Pen);
    end;
  end;
  QPainterPath_Destroy(FCurrentPath);
  FCurrentPath := nil;
end;

procedure TPixieQtCanvas.DiscardPath;
begin
  if FCurrentPath <> nil then
  begin
    QPainterPath_Destroy(FCurrentPath);
    FCurrentPath := nil;
  end;
end;

procedure TPixieQtCanvas.StrokePathLinearGradient(
  const Gradient: TPixieLinearGradientLayer; Width: Single);
var
  Grad: QLinearGradientH;
  Brush: QBrushH;
  Pen: QPenH;
  I: Integer;
  Cp: TPixieColorPoint;
  QC: TQColor;
begin
  if (FPainter = nil) or (FCurrentPath = nil) or (Gradient = nil) then Exit;
  if Gradient.ColorPoints.Count < 2 then
  begin
    QPainterPath_Destroy(FCurrentPath);
    FCurrentPath := nil;
    Exit;
  end;
  Grad := QLinearGradient_Create(
    Gradient.StartPt.X, Gradient.StartPt.Y,
    Gradient.EndPt.X, Gradient.EndPt.Y);
  try
    for I := 0 to Gradient.ColorPoints.Count - 1 do
    begin
      Cp := Gradient.ColorPoints[I];
      MakeColor(Cp.Color, QC);
      QGradient_setColorAt(QGradientH(Grad), Cp.Offset, @QC);
    end;
    Brush := QBrush_Create(QGradientH(Grad));
    try
      Pen := QPen_Create(Brush, Width);
      try
        ApplyDashPattern(Pen, Width);
        QPainter_setPen(FPainter, Pen);
        QPainter_setBrush(FPainter, QtNoBrush);
        QPainter_drawPath(FPainter, FCurrentPath);
      finally
        QPen_Destroy(Pen);
      end;
    finally
      QBrush_Destroy(Brush);
    end;
  finally
    QLinearGradient_Destroy(Grad);
  end;
  QPainterPath_Destroy(FCurrentPath);
  FCurrentPath := nil;
end;

procedure TPixieQtCanvas.StrokePathRadialGradient(
  const Gradient: TPixieRadialGradientLayer; Width: Single);
var
  Grad: QRadialGradientH;
  Brush: QBrushH;
  Pen: QPenH;
  I: Integer;
  Cp: TPixieColorPoint;
  QC: TQColor;
begin
  if (FPainter = nil) or (FCurrentPath = nil) or (Gradient = nil) then Exit;
  if Gradient.ColorPoints.Count < 2 then
  begin
    QPainterPath_Destroy(FCurrentPath);
    FCurrentPath := nil;
    Exit;
  end;
  Grad := QRadialGradient_Create(
    Gradient.Position.X, Gradient.Position.Y, Gradient.Radius.X);
  try
    for I := 0 to Gradient.ColorPoints.Count - 1 do
    begin
      Cp := Gradient.ColorPoints[I];
      MakeColor(Cp.Color, QC);
      QGradient_setColorAt(QGradientH(Grad), Cp.Offset, @QC);
    end;
    Brush := QBrush_Create(QGradientH(Grad));
    try
      Pen := QPen_Create(Brush, Width);
      try
        ApplyDashPattern(Pen, Width);
        QPainter_setPen(FPainter, Pen);
        QPainter_setBrush(FPainter, QtNoBrush);
        QPainter_drawPath(FPainter, FCurrentPath);
      finally
        QPen_Destroy(Pen);
      end;
    finally
      QBrush_Destroy(Brush);
    end;
  finally
    QRadialGradient_Destroy(Grad);
  end;
  QPainterPath_Destroy(FCurrentPath);
  FCurrentPath := nil;
end;

procedure TPixieQtCanvas.ClipPath(FillRule: TPixieFillRule);
begin
  if (FPainter = nil) or (FCurrentPath = nil) then Exit;
  if FillRule = frEvenOdd then
    QPainterPath_setFillRule(FCurrentPath, QtOddEvenFill)
  else
    QPainterPath_setFillRule(FCurrentPath, QtWindingFill);
  QPainter_setClipPath(FPainter, FCurrentPath, QtIntersectClip);
  QPainterPath_Destroy(FCurrentPath);
  FCurrentPath := nil;
end;

procedure TPixieQtCanvas.ConcatMatrix(A, B, C, D, E, F: Single);
var
  Transform: QTransformH;
begin
  if FPainter = nil then Exit;
  Transform := QTransform_Create(A, B, C, D, E, F);
  try
    QPainter_setWorldTransform(FPainter, Transform, True);
  finally
    QTransform_Destroy(Transform);
  end;
end;

// ---------------------------------------------------------------------------
// SVG loading
// ---------------------------------------------------------------------------

function TPixieQtCanvas.LoadSvgFile(
  const Path: string): TPixieImageHandle;
var
  Stream: TFileStream;
  Buf: Pointer;
  BufSize: Integer;
begin
  Result := 0;
  if not FileExists(Path) then Exit;
  try
    Stream := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
    try
      BufSize := Stream.Size;
      if BufSize <= 0 then Exit;
      GetMem(Buf, BufSize);
      try
        Stream.ReadBuffer(Buf^, BufSize);
        Result := LoadSvgFromData(Buf, BufSize);
      finally
        FreeMem(Buf);
      end;
    finally
      Stream.Free;
    end;
  except
  end;
end;

function TPixieQtCanvas.LoadSvgFromData(Data: Pointer;
  Size: Integer): TPixieImageHandle;
var
  Info: TPixieQtImage;
  Renderer: TPixieSvgCanvasRenderer;
  W, H: Single;
begin
  Result := 0;
  if (Data = nil) or (Size <= 0) then Exit;

  Renderer := TPixieSvgCanvasRenderer.Create(Self);
  if not Renderer.ParseSvg(Data, Size, W, H) then
  begin
    Renderer.Free;
    Exit;
  end;

  Info := TPixieQtImage.Create;
  Info.SvgRenderer := Renderer;
  Info.ImgWidth := Round(W);
  Info.ImgHeight := Round(H);
  Info.AspectOnly := not Renderer.HasExplicitSize;
  Info.AspectRatio := Renderer.GetAspectRatio;
  Result := TPixieImageHandle(Info);
end;

// ---------------------------------------------------------------------------
// Scale / View size
// ---------------------------------------------------------------------------

procedure TPixieQtCanvas.SetViewSize(W, H: Integer; ACanvasScale: Single);
begin
  FViewWidth := W;
  FViewHeight := H;
end;

// ---------------------------------------------------------------------------
// Offscreen rendering
// ---------------------------------------------------------------------------

procedure TPixieQtCanvas.GetTransformScale(out ScaleX, ScaleY: Single);
var
  T: QTransformH;
begin
  if FPainter = nil then
  begin
    ScaleX := 1;
    ScaleY := 1;
    Exit;
  end;
  T := QPainter_transform(FPainter);
  ScaleX := Sqrt(Sqr(QTransform_m11(T)) + Sqr(QTransform_m21(T)));
  ScaleY := Sqrt(Sqr(QTransform_m12(T)) + Sqr(QTransform_m22(T)));
end;

function TPixieQtCanvas.BeginTileRender(Width, Height: Integer): Boolean;
{$IFNDEF LCLqt}
var
  QC: TQColor;
{$ENDIF}
begin
  Result := False;
  FTileImage := QImage_Create(Width, Height, QImageFormat_ARGB32_Premultiplied);
  if FTileImage = nil then Exit;

  // Clear to transparent
  {$IFDEF LCLqt}
  QImage_fill(FTileImage, $00000000);
  {$ELSE}
  QC.ColorSpec := 1;
  QC.Alpha := 0;
  QC.r := 0; QC.g := 0; QC.b := 0;
  QC.Pad := 0;
  QImage_fill(FTileImage, @QC);
  {$ENDIF}

  // Save current state
  FTileSavedPainter := FPainter;
  FTileSavedStateTop := FStateTop;
  FTileSavedOpacityTop := FOpacityTop;
  FTileSavedOpacity := FCurrentOpacity;
  FTileSavedViewW := FViewWidth;
  FTileSavedViewH := FViewHeight;

  FPainter := QPainter_Create(QPaintDeviceH(FTileImage));
  if FPainter = nil then
  begin
    QImage_Destroy(FTileImage);
    FTileImage := nil;
    FPainter := FTileSavedPainter;
    Exit;
  end;

  FStateTop := 0;
  FOpacityTop := 0;
  FCurrentOpacity := 1.0;
  FViewWidth := Width;
  FViewHeight := Height;
  QPainter_setRenderHint(FPainter, QPainterAntialiasing, True);
  QPainter_setRenderHint(FPainter, QPainterTextAntialiasing, True);
  QPainter_setRenderHint(FPainter, QPainterSmoothPixmapTransform, True);
  QPainter_setBackgroundMode(FPainter, QtTransparentMode);
  Result := True;
end;

function TPixieQtCanvas.EndTileRender: TPixieImageHandle;
var
  W, H, Stride: Integer;
  Pixels: PByte;
begin
  Result := 0;
  // End offscreen painting
  if FPainter <> nil then
  begin
    QPainter_end(FPainter);
    QPainter_Destroy(FPainter);
  end;

  // Restore main canvas state
  FPainter := FTileSavedPainter;
  FStateTop := FTileSavedStateTop;
  FOpacityTop := FTileSavedOpacityTop;
  FCurrentOpacity := FTileSavedOpacity;
  FViewWidth := FTileSavedViewW;
  FViewHeight := FTileSavedViewH;

  if FTileImage = nil then Exit;
  W := QImage_width(FTileImage);
  H := QImage_height(FTileImage);
  Stride := QImage_bytesPerLine(FTileImage);
  Pixels := QImage_bits(FTileImage);
  if Pixels <> nil then
    Result := LoadImageFromPixels(W, H, Pixels, Stride);
  QImage_Destroy(FTileImage);
  FTileImage := nil;
end;

function TPixieQtCanvas.BeginOffscreenPaint(Width, Height: Integer): QImageH;
var
  QC: TQColor;
begin
  Result := QImage_Create(Width, Height, QImageFormat_ARGB32_Premultiplied);
  if Result = nil then Exit;

  // Fill white background
  {$IFDEF LCLqt}
  QImage_fill(Result, $FFFFFFFF);
  {$ELSE}
  QC.ColorSpec := 1; // QColor::Rgb
  QC.Alpha := $FFFF;
  QC.r := $FFFF; QC.g := $FFFF; QC.b := $FFFF;
  QC.Pad := 0;
  QImage_fill(Result, @QC);
  {$ENDIF}

  // Create painter on the image
  FPainter := QPainter_Create(QPaintDeviceH(Result));
  if FPainter = nil then
  begin
    QImage_Destroy(Result);
    Result := nil;
    Exit;
  end;

  FStateTop := 0;
  FOpacityTop := 0;
  FCurrentOpacity := 1.0;
  FViewWidth := Width;
  FViewHeight := Height;

  QPainter_setRenderHint(FPainter, QPainterAntialiasing, True);
  QPainter_setRenderHint(FPainter, QPainterTextAntialiasing, True);
  QPainter_setRenderHint(FPainter, QPainterSmoothPixmapTransform, True);
  QPainter_setBackgroundMode(FPainter, QtTransparentMode);
end;

procedure TPixieQtCanvas.EndOffscreenPaint;
begin
  if FPainter <> nil then
  begin
    QPainter_end(FPainter);
    QPainter_Destroy(FPainter);
    FPainter := nil;
  end;
end;

procedure TPixieQtCanvas.SaveImageToPng(Image: QImageH; const FileName: string);
var
  WPath: WideString;
begin
  if Image = nil then Exit;
  WPath := UTF8Decode(FileName);
  QImage_save(Image, @WPath, 'PNG');
end;

procedure TPixieQtCanvas.BeginOffscreen(Width, Height: Integer;
  ClearColor: TPixieWebColor);
{$IFNDEF LCLqt}
var
  QC: TQColor;
{$ENDIF}
begin
  if FOffscreenImage <> nil then
    EndOffscreen;
  FOffscreenImage := QImage_Create(Width, Height,
    QImageFormat_ARGB32_Premultiplied);
  if FOffscreenImage = nil then Exit;
  {$IFDEF LCLqt}
  QImage_fill(FOffscreenImage,
    (LongWord(ClearColor.Alpha) shl 24) or
    (LongWord(ClearColor.Red) shl 16) or
    (LongWord(ClearColor.Green) shl 8) or
    LongWord(ClearColor.Blue));
  {$ELSE}
  QC.ColorSpec := 1;
  QC.Alpha := ClearColor.Alpha or (ClearColor.Alpha shl 8);
  QC.r := ClearColor.Red or (ClearColor.Red shl 8);
  QC.g := ClearColor.Green or (ClearColor.Green shl 8);
  QC.b := ClearColor.Blue or (ClearColor.Blue shl 8);
  QC.Pad := 0;
  QImage_fill(FOffscreenImage, @QC);
  {$ENDIF}
  FPainter := QPainter_Create(QPaintDeviceH(FOffscreenImage));
  if FPainter = nil then
  begin
    QImage_Destroy(FOffscreenImage);
    FOffscreenImage := nil;
    Exit;
  end;
  FStateTop := 0;
  FOpacityTop := 0;
  FCurrentOpacity := 1.0;
  FViewWidth := Width;
  FViewHeight := Height;
  QPainter_setRenderHint(FPainter, QPainterAntialiasing, True);
  QPainter_setRenderHint(FPainter, QPainterTextAntialiasing, True);
  QPainter_setRenderHint(FPainter, QPainterSmoothPixmapTransform, True);
  QPainter_setBackgroundMode(FPainter, QtTransparentMode);
end;

procedure TPixieQtCanvas.EndOffscreen;
begin
  if FPainter <> nil then
  begin
    QPainter_end(FPainter);
    QPainter_Destroy(FPainter);
    FPainter := nil;
  end;
  if FOffscreenImage <> nil then
  begin
    QImage_Destroy(FOffscreenImage);
    FOffscreenImage := nil;
  end;
end;

procedure TPixieQtCanvas.SaveAsPng(Stream: TStream);
var
  W, H, Stride: Integer;
  Pixels: PByte;
begin
  if FOffscreenImage = nil then Exit;
  W := QImage_width(FOffscreenImage);
  H := QImage_height(FOffscreenImage);
  Stride := QImage_bytesPerLine(FOffscreenImage);
  Pixels := QImage_bits(FOffscreenImage);
  if Pixels = nil then Exit;
  WritePngStream(Stream, Pixels, W, H, Stride);
end;

procedure TPixieQtCanvas.SaveAsBmp(Stream: TStream);
var
  W, H, Stride: Integer;
  Pixels: PByte;
begin
  if FOffscreenImage = nil then Exit;
  W := QImage_width(FOffscreenImage);
  H := QImage_height(FOffscreenImage);
  Stride := QImage_bytesPerLine(FOffscreenImage);
  Pixels := QImage_bits(FOffscreenImage);
  if Pixels = nil then Exit;
  WriteBmpStream(Stream, Pixels, W, H, Stride);
end;


end.
