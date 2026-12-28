unit Pixie.Canvas.Pdf;

// PDF content stream implementation of TPixieCanvas.
// All drawing is accumulated as PDF operators, text is measured
// using TrueType font metrics, and results are written to PDF objects
// via TPixiePdfWriter.

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

interface

uses
  SysUtils, Classes, Math, Generics.Collections,
  Pixie.Types, Pixie.WebColor, Pixie.Borders,
  Pixie.GradientLayer, Pixie.FontDescription,
  Pixie.Canvas, Pixie.TrueType, Pixie.PdfWriter, Pixie.PdfFontMatch;

type
  TPixieUInt16List = TList<UInt16>;

  // How fonts are embedded in the PDF: only the glyphs used in the document
  // (smaller files) or the whole font file (the text stays editable with
  // any glyph of the font)
  // How fonts are written to the PDF: pfeSubset embeds only the glyphs used
  // in the document (small files), pfeFullFont embeds the whole font files,
  // pfeNone embeds no font data at all (smallest files; the viewer draws the
  // text with an installed font of that name or a substitute, so the result
  // depends on the reader's system). The font files are still needed to
  // lay out the text.
  TPixiePdfFontEmbedding = (pfeSubset, pfeFullFont, pfeNone);

  TPixieUInt32List = TList<UInt32>;
  TPixieIntegerList = TList<Integer>;
  TPixieCodepointIndexMap = TDictionary<UInt32, Integer>;
  TPixiePdfObjectRefList = TList<TPixiePdfObject>;

  // A colour glyph of layers (COLR) the view draws in colour: a form
  // XObject in units of the font, drawn at the glyph, that paints with
  // glyphs of the embedded font (Info: its name and object in the
  // XObjects of the pages). ColorDependent: a marker of a glyph whose
  // forms depend on the colour of the text.
  TPixiePdfColorGlyph = class
    Info: TObject;
    Obj: TPixiePdfObject;
    ColorDependent: Boolean;
  end;

  { TPixiePdfFontFace }

  // One embedded font per font file: every size of it shares the PDF font
  // objects and the subset of used glyphs (the size is set by Tf)
  TPixiePdfFontFace = class
    TtFont: TPixieTrueTypeFont;
    PdfName: AnsiString;      // e.g. /F1
    Type0ObjId: Integer;      // PDF object id for the Type0 font
    CidFontObjId: Integer;
    DescriptorObjId: Integer;
    FontFileObjId: Integer;
    ToUnicodeObjId: Integer;
    UsedGlyphs: TPixieGlyphMap; // glyph ID -> codepoint
    // pfeNone: text is written with one-byte character codes of simple
    // TrueType fonts; each run of 255 characters gets its own font object
    // ("code page", resource names F1, F1_1, F1_2...)
    Chars: TPixieUInt32List;            // code index -> codepoint
    CharCodes: TPixieCodepointIndexMap; // codepoint -> code index
    PageObjIds: TPixieIntegerList;      // font object id of each code page
    // A font of colour bitmap glyphs (Noto Color Emoji): written as Type 3
    // fonts of one-byte codes (code pages as above) whose glyphs draw the
    // PNG images of the font, as the view draws them
    Bitmaps: Boolean;
    // Colour glyphs of layers drawn in colour, as the view draws them;
    // ColorGlyphs: of each glyph drawn, nil if it is not one
    Colr: Boolean;
    ColorGlyphs: TObjectDictionary<UInt64, TPixiePdfColorGlyph>;
    // The forms of its colour glyphs and the resources they share
    ColrForms: TPixiePdfObjectRefList;
    ColrStates: TDictionary<AnsiString, AnsiString>;
    ColrExtGState, ColrShading, ColrXObject: AnsiString;
    ColrNames: Integer;
    // Colour glyphs without an outline of their own: the glyph of their
    // layers that draws their invisible text (CIDToGIDMap)
    TextGlyphs: TDictionary<UInt16, UInt16>;
    // The text of the glyphs of sequences (ToUnicode): by glyph id, by
    // PdfGlyphCode or glyph id in a font of colour bitmaps
    SeqTexts: TDictionary<UInt32, string>;
    constructor Create;
    destructor Destroy; override;
  end;

  TPixiePdfFontFaceList = TObjectList<TPixiePdfFontFace>;

  { TPixiePdfInstalledFont }

  // A font installed from memory (@font-face, InstallFontFromMemory). It is
  // kept until the canvas is destroyed, also after UninstallFont, because
  // font infos and faces of the document may still refer to it.
  TPixiePdfInstalledFont = class
    TtFont: TPixieTrueTypeFont;
    Family: string;   // family name read from the font (as the container)
    Active: Boolean;  // False after UninstallFont
    destructor Destroy; override;
  end;

  TPixiePdfInstalledFontList = TObjectList<TPixiePdfInstalledFont>;

  { TPixiePdfFontInfo }

  TPixiePdfFontInfo = class;

  // A glyph of a text shaped by the text system of the view: the glyph of
  // a font, at X, Y from the start of the text on the baseline (pixels,
  // Y down)
  TPixiePdfShapedGlyph = record
    Font: TPixiePdfFontInfo;
    Glyph: UInt16;
    X, Y: Single;
  end;

  // An emoji sequence (or another cluster of characters) as the view
  // draws it: its glyphs and advance; Valid False: drawn by its characters
  TPixiePdfShaped = class
    Valid: Boolean;
    Width: Single;
    Glyphs: TArray<TPixiePdfShapedGlyph>;
  end;

  TPixiePdfFontInfo = class
    TtFont: TPixieTrueTypeFont;
    Face: TPixiePdfFontFace;
    FamilyName: string;
    // The CSS font-family list the font was made for (the view draws runs
    // of emoji and text presentation in a family of the list)
    CssFamily: string;
    FontSize: TPixiePixel;
    DecorationLine: Integer;
    Metrics: TPixieFontMetrics;
    // Bold asked for and the view of this platform emboldens the face (see
    // PdfSyntheticBold): the text is filled and stroked (rendering mode 2)
    SyntheticBold: Boolean;
    // Italic asked for and the view slants the face (no italic face): the
    // text matrix is skewed by PdfObliqueSkew
    SyntheticOblique: Boolean;
    // Extra advance of each glyph of synthetic bold text, in pixels (the
    // emboldening of DirectWrite makes the glyphs wider)
    BoldAdvance: Single;
    // Weight and style asked for (font fallback asks with them)
    Weight: Integer;
    Italic: Boolean;
    // The font of each character drawn with this font (FontForChar): the
    // character and its variation selector (high 32 bits)
    CharFonts: TDictionary<UInt64, TPixiePdfFontInfo>;
    // Ascent of the face in a run of text of the view (GTK: Pango), in
    // pixels: the baseline of a text whose faces are this font
    RunAscent: Single;
    // How far the baseline of the lines of the font (Metrics.Ascent) is
    // below RunAscent, where the view draws a text of its faces
    BaselineShift: Single;
    // pvbLayout: the baseline of a text of this font, from the top of its
    // text layout in the view (D2D: the line of the layout has the line
    // gap of the font); 0: the ascent of the face
    LayoutAscent: Single;
    // A font of the font fallback of the text, made with the metrics of
    // its file: not a font the view makes for its family
    Fallback: Boolean;
    // The emoji sequences of the texts of this font, as the view draws
    // them (ShapedSequence)
    Sequences: TObjectDictionary<string, TPixiePdfShaped>;
    destructor Destroy; override;
  end;

  // Synthetic bold and oblique of a face as the view shows it; Matched:
  // decided by the text system of the view (TPixieFontMatcher)
  TPixiePdfFontSim = record
    Matched: Boolean;
    Bold: Boolean;
    Oblique: Boolean;
    // Ascent of the face in the view, in ems; 0 if not known
    Ascent: Single;
  end;

  TPixiePdfFontInfoList = TObjectList<TPixiePdfFontInfo>;

  { TPixiePdfLinkInfo }

  // A link area on a page, in PDF points
  TPixiePdfLinkInfo = class
    Page: TPixiePdfObject;
    X1, Y1, X2, Y2: Single;
    Url: string;              // absolute URL or '#name'
  end;

  TPixiePdfLinkInfoList = TObjectList<TPixiePdfLinkInfo>;

  // Where a '#name' link goes: a page and a point on it, in PDF points
  TPixiePdfLinkTarget = record
    Page: TPixiePdfObject;
    X, Y: Single;
  end;

  TPixiePdfLinkTargetMap = TDictionary<string, TPixiePdfLinkTarget>;

  { TPixiePdfImageInfo }

  TPixiePdfImageInfo = class
    PdfName: AnsiString;      // e.g. /Im1
    ObjId: Integer;
    SmaskObjId: Integer;
    ImgWidth: Integer;
    ImgHeight: Integer;
  end;

  TPixiePdfImageInfoList = TObjectList<TPixiePdfImageInfo>;

  { TPixiePdfSavedState }

  TPixiePdfSavedState = record
    Dummy: Integer;
  end;

  { TPixiePdfCanvas }

  TPixiePdfCanvas = class(TPixieCanvas)
  private
    FWriter: TPixiePdfWriter;
    FPageHeight: Single;       // in points
    FFontCache: TPixieTrueTypeFontCache;
    FFonts: TPixiePdfFontInfoList;
    // Font file lookups of this export: the font folders are read once
    FFontFiles: TPixieFontFileIndex;
    // Faces chosen by the text system of the view, where there is one
    FMatcher: TPixieFontMatcher;
    FFaces: TPixiePdfFontFaceList;
    FInstalledFonts: TPixiePdfInstalledFontList;
    FImages: TPixiePdfImageInfoList;
    FContentStream: TMemoryStream;
    FFontCounter: Integer;
    FImageCounter: Integer;
    FGsCounter: Integer;
    FShadingCounter: Integer;
    FCurrentPage: TPixiePdfObject;
    FAllPages: TPixiePdfObjectRefList;
    FResourceFonts: AnsiString;
    FResourceXObjects: AnsiString;
    FResourceExtGState: AnsiString;
    FResourceShading: AnsiString;
    FOpacityStack: array[0..31] of Single;
    FOpacityTop: Integer;
    FFontEmbedding: TPixiePdfFontEmbedding;
    FLinks: TPixiePdfLinkInfoList;
    FLinkTargets: TPixiePdfLinkTargetMap;
    FCreateLinks: Boolean;
    // Rows of the page where text is drawn (SetTextBand), and the save
    // levels that tell whether a matrix moved the coordinates away from
    // the page's
    FTextBandTop, FTextBandBottom: Single;
    FHasTextBand: Boolean;
    FStateLevel, FMatrixLevel: Integer;

    procedure Emit(const S: AnsiString);
    procedure EmitLn(const S: AnsiString);
    procedure EmitDashPattern;
    function PxToPt(V: Single): Single;
    function PxToY(V: Single): Single;
    procedure SetPdfColor(const C: TPixieWebColor; Fill: Boolean);
    procedure BuildRoundedRectPath(X, Y, W, H: Single;
      const R: TPixieBorderRadiuses);
    function FindInstalledFont(const Family: string;
      Weight: Integer; Italic: Boolean): TPixieTrueTypeFont;
    function FontFromFile(const Path: string; FaceIndex: Integer;
      const Variation: string): TPixieTrueTypeFont;
    function MatchedFont(const M: TPixieFontMatch): TPixieTrueTypeFont;
    function FindOrCreateFont(const Family: string;
      Weight: Integer; Italic: Boolean): TPixieTrueTypeFont; overload;
    function FindOrCreateFont(const Family: string;
      Weight: Integer; Italic: Boolean; Size: Single;
      out Sim: TPixiePdfFontSim): TPixieTrueTypeFont; overload;
    function AllocFontName: AnsiString;
    function FindOrCreateFace(TtFont: TPixieTrueTypeFont): TPixiePdfFontFace;
    function SimpleFontCode(Face: TPixiePdfFontFace; Codepoint: UInt32;
      out Page: Integer): Integer;
    function AllocImageName: AnsiString;
    function AllocGsName: AnsiString;
    function AllocShadingName: AnsiString;
    procedure EmitBezierEllipse(CX, CY, RX, RY: Single);
    procedure RegisterFontUsedGlyph(Info: TPixiePdfFontInfo;
      GlyphId: UInt16; Codepoint: UInt32);
    function NewFallbackInfo(Primary: TPixiePdfFontInfo;
      TtFont: TPixieTrueTypeFont; const Family: string; ASize: Single;
      Bold, Oblique: Boolean): TPixiePdfFontInfo;
    function FontInfoForMatch(Primary: TPixiePdfFontInfo;
      const M: TPixieFontMatch; FbScale: Single): TPixiePdfFontInfo;
    function ShapedSequence(Info: TPixiePdfFontInfo;
      const Text: string; Start: Integer; var Next: Integer): TPixiePdfShaped;
    procedure EmitTextRun(RunFont: TPixiePdfFontInfo; RunPage: Integer;
      const Hex: AnsiString; RunStartX, BaselineY: Single;
      const Color: TPixieWebColor);
    procedure DrawShaped(Sh: TPixiePdfShaped; const Text: string;
      X, BaselineY: Single; const Color: TPixieWebColor);
    function SequenceGlyph(F: TPixiePdfFontInfo; G: UInt16;
      const Text: string): Boolean;
    function FindFallbackFontInfo(Primary: TPixiePdfFontInfo;
      Codepoint: UInt32; Selector: UInt32 = 0): TPixiePdfFontInfo;
    procedure FaceSimulations(TtFont: TPixieTrueTypeFont;
      const Sim: TPixiePdfFontSim; Weight: Integer; Italic: Boolean;
      Size: Single; out Bold, Oblique: Boolean);
    function FontForChar(Info: TPixiePdfFontInfo;
      Codepoint, Next: UInt32): TPixiePdfFontInfo;
    function BuildType2Function(const C0, C1: TPixieWebColor): TPixiePdfObject;
    function BuildColorFunction(
      ColorPoints: TPixieColorPointList): TPixiePdfObject;
    procedure EmitClipPath(X, Y, W, H: Single;
      const Radius: TPixieBorderRadiuses);
    procedure BuildFontObjects(Face: TPixiePdfFontFace);
    procedure BuildSimpleFontObjects(Face: TPixiePdfFontFace);
    {$IFDEF FPC}
    procedure BuildBitmapFontObjects(Face: TPixiePdfFontFace);
    function FaceEmbedded(Face: TPixiePdfFontFace): Boolean;
    function ColorGlyph(Font: TPixiePdfFontInfo; GlyphId: UInt16;
      Fg: TPixieWebColor): TPixiePdfColorGlyph;
    procedure DrawColorGlyph(Font: TPixiePdfFontInfo;
      CG: TPixiePdfColorGlyph; GlyphId: UInt16; X, BaselineY: Single;
      const Fg: TPixieWebColor; InSpan: Boolean = False);
    procedure BuildColorGlyphs(Face: TPixiePdfFontFace);
    {$ENDIF}
    procedure FinalizeFonts;
    procedure FinalizeLinks;
    procedure FinalizePageResources;
    {$IFDEF FPC}
    function LoadImageFPImage(const Data: TBytes): TPixieImageHandle;
    {$ENDIF}
  public
    constructor Create(AWriter: TPixiePdfWriter;
      AFontCache: TPixieTrueTypeFontCache);
    destructor Destroy; override;

    // Page management
    procedure BeginPage(PageWidth, PageHeight: Single);
    procedure EndPage;
    // Text whose box lies wholly above Top or below Bottom (CSS px), or only
    // touches them, is not drawn: clipped away, it would still be found in
    // the text of the page. Until the next page.
    procedure SetTextBand(Top, Bottom: Single);

    // --- TPixieCanvas overrides ---

    procedure BeginPaint(DC: PtrUInt); override;
    procedure EndPaint; override;

    procedure SaveState; override;
    procedure RestoreState; override;
    procedure PushOpacity(AOpacity: Single); override;
    procedure PopOpacity; override;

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
    function DoMeasureText(const Text: string;
      Handle: TPixieFontHandle): TPixiePixel; override;
    procedure DrawText(const Text: string; Handle: TPixieFontHandle;
      Color: TPixieWebColor; X, Y, W, H: Single); override;
    function PtToPx(Pt: Single): TPixiePixel; override;

    // @font-face: the font is parsed from memory and used, measured and
    // embedded like a font found on the system
    function InstallFontFromMemory(Data: Pointer; Size: Integer;
      out Handle: PtrUInt): Boolean; override;
    procedure UninstallFont(Handle: PtrUInt); override;

    function LoadImage(const Path: string): TPixieImageHandle; override;
    function LoadImageFromPixels(Width, Height: Integer;
      Pixels: Pointer; Pitch: Integer): TPixieImageHandle; override;
    procedure FreeImage(Handle: TPixieImageHandle); override;
    procedure GetImageSize(Handle: TPixieImageHandle;
      out W, H: Single); override;
    procedure DrawImage(Handle: TPixieImageHandle;
      DstX, DstY, DstW, DstH: Single); override;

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

    function LoadSvgFromData(Data: Pointer;
      Size: Integer): TPixieImageHandle; override;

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
    procedure ClipPath(FillRule: TPixieFillRule = frNonZero); override;
    procedure ConcatMatrix(A, B, C, D, E, F: Single); override;
    function SupportsTransform: Boolean; override;

    function CollectsLinks: Boolean; override;
    procedure AddLinkArea(const Url: string;
      const R: TPixiePosition); override;
    procedure AddLinkTarget(const Name: string; X, Y: Single); override;

    // Off-screen + image export — not meaningful for the PDF canvas
    // (PDF is itself a destination format). Stubs satisfy the abstract
    // contract on TPixieCanvas.
    procedure BeginOffscreen(Width, Height: Integer;
      ClearColor: TPixieWebColor); override;
    procedure EndOffscreen; override;
    procedure SaveAsPng(Stream: TStream); override;
    procedure SaveAsBmp(Stream: TStream); override;

    property Writer: TPixiePdfWriter read FWriter;
    // Set before painting; pfeSubset by default
    property FontEmbedding: TPixiePdfFontEmbedding read FFontEmbedding
      write FFontEmbedding;
    // Write the links of the document as link annotations; True by default
    property CreateLinks: Boolean read FCreateLinks write FCreateLinks;
  end;

implementation

uses
  Pixie.Utf8, Pixie.SvgToPdf, Pixie.FontFace
  {$IFDEF FPC}
  , FPImage, FPReadPNG, FPReadBMP, FPReadGIF, FPReadJPEG
  {$ENDIF}
  ;

const
  // Bezier kappa for circle approximation
  Kappa: Single = 0.5522847498;
  // A code of a Type 3 font of colour bitmaps for a glyph no character
  // maps to (the glyph of an emoji sequence): this bit and the glyph ID
  PdfGlyphCode = UInt32($80000000);

// ---------------------------------------------------------------------------
// TPixiePdfFontFace
// ---------------------------------------------------------------------------

constructor TPixiePdfFontFace.Create;
begin
  inherited Create;
  UsedGlyphs := TPixieGlyphMap.Create;
  Chars := TPixieUInt32List.Create;
  CharCodes := TPixieCodepointIndexMap.Create;
  PageObjIds := TPixieIntegerList.Create;
  ColrForms := TPixiePdfObjectRefList.Create;
  ColrStates := TDictionary<AnsiString, AnsiString>.Create;
end;

destructor TPixiePdfFontFace.Destroy;
begin
  SeqTexts.Free;
  TextGlyphs.Free;
  ColorGlyphs.Free;
  ColrStates.Free;
  ColrForms.Free;
  PageObjIds.Free;
  CharCodes.Free;
  Chars.Free;
  UsedGlyphs.Free;
  inherited;
end;

// ---------------------------------------------------------------------------
// TPixiePdfInstalledFont
// ---------------------------------------------------------------------------

destructor TPixiePdfInstalledFont.Destroy;
begin
  TtFont.Free;
  inherited;
end;

// Resource name of a code page of a not embedded font
function FacePageName(Face: TPixiePdfFontFace; Page: Integer): AnsiString;
begin
  if Page = 0 then
    Result := Face.PdfName
  else
    Result := Face.PdfName + '_' + AnsiString(IntToStr(Page));
end;

// ---------------------------------------------------------------------------
// TPixiePdfCanvas - construction
// ---------------------------------------------------------------------------

constructor TPixiePdfCanvas.Create(AWriter: TPixiePdfWriter;
  AFontCache: TPixieTrueTypeFontCache);
begin
  inherited Create;
  FWriter := AWriter;
  FFontCache := AFontCache;
  FFonts := TPixiePdfFontInfoList.Create(True);
  FFaces := TPixiePdfFontFaceList.Create(True);
  FInstalledFonts := TPixiePdfInstalledFontList.Create(True);
  FFontFiles := TPixieFontFileIndex.Create;
  FMatcher := TPixieFontMatcher.Create;
  FImages := TPixiePdfImageInfoList.Create(True);
  FAllPages := TPixiePdfObjectRefList.Create;
  FContentStream := TMemoryStream.Create;
  FFontCounter := 0;
  FImageCounter := 0;
  FGsCounter := 0;
  FShadingCounter := 0;
  FOpacityTop := -1;
  FFontEmbedding := pfeSubset;
  FLinks := TPixiePdfLinkInfoList.Create(True);
  FLinkTargets := TPixiePdfLinkTargetMap.Create;
  FCreateLinks := True;
end;

destructor TPixiePdfCanvas.Destroy;
begin
  FLinkTargets.Free;
  FLinks.Free;
  FAllPages.Free;
  FContentStream.Free;
  FImages.Free;
  FFonts.Free;
  FFaces.Free;
  // After the infos and faces, which refer to the installed fonts
  FInstalledFonts.Free;
  FFontFiles.Free;
  FMatcher.Free;
  inherited;
end;

// ---------------------------------------------------------------------------
// Content stream writing
// ---------------------------------------------------------------------------

procedure TPixiePdfCanvas.Emit(const S: AnsiString);
begin
  if Length(S) > 0 then
    FContentStream.Write(S[1], Length(S));
end;

procedure TPixiePdfCanvas.EmitLn(const S: AnsiString);
begin
  Emit(S + #10);
end;

procedure TPixiePdfCanvas.EmitDashPattern;
var
  DashStr: AnsiString;
  I: Integer;
begin
  if Length(FPathDashArray) > 0 then
  begin
    DashStr := '[';
    for I := 0 to High(FPathDashArray) do
    begin
      if I > 0 then DashStr := DashStr + ' ';
      DashStr := DashStr + PdfFloat(PxToPt(FPathDashArray[I]));
    end;
    DashStr := DashStr + '] ' + PdfFloat(PxToPt(FPathDashOffset)) + ' d';
    EmitLn(DashStr);
  end;
end;

// ---------------------------------------------------------------------------
// Coordinate transforms: Pixie px (top-left, Y-down) -> PDF pt (bottom-left, Y-up)
// ---------------------------------------------------------------------------

function TPixiePdfCanvas.PxToPt(V: Single): Single;
begin
  Result := V * 72.0 / 96.0;
end;

function TPixiePdfCanvas.PxToY(V: Single): Single;
begin
  // Convert Pixie Y (px, top-down) to PDF Y (pt, bottom-up)
  Result := FPageHeight - V * 72.0 / 96.0;
end;

// ---------------------------------------------------------------------------
// PDF color operators
// ---------------------------------------------------------------------------

procedure TPixiePdfCanvas.SetPdfColor(const C: TPixieWebColor; Fill: Boolean);
var
  R, G, B: Single;
begin
  R := C.Red / 255.0;
  G := C.Green / 255.0;
  B := C.Blue / 255.0;
  if Fill then
    EmitLn(PdfFloat(R) + ' ' + PdfFloat(G) + ' ' + PdfFloat(B) + ' rg')
  else
    EmitLn(PdfFloat(R) + ' ' + PdfFloat(G) + ' ' + PdfFloat(B) + ' RG');
end;

// ---------------------------------------------------------------------------
// Rounded rect path
// ---------------------------------------------------------------------------

procedure TPixiePdfCanvas.BuildRoundedRectPath(X, Y, W, H: Single;
  const R: TPixieBorderRadiuses);
var
  PX, PY, PW, PH: Single;
  RTlX, RTlY, RTrX, RTrY, RBrX, RBrY, RBlX, RBlY: Single;
begin
  PX := PxToPt(X);
  PY := PxToY(Y + H); // bottom-left in PDF coords
  PW := PxToPt(W);
  PH := PxToPt(H);
  RTlX := PxToPt(R.TopLeftX);
  RTlY := PxToPt(R.TopLeftY);
  RTrX := PxToPt(R.TopRightX);
  RTrY := PxToPt(R.TopRightY);
  RBrX := PxToPt(R.BottomRightX);
  RBrY := PxToPt(R.BottomRightY);
  RBlX := PxToPt(R.BottomLeftX);
  RBlY := PxToPt(R.BottomLeftY);

  // Start at top-left, after the top-left radius (in PDF: top = PY + PH)
  EmitLn(PdfFloat(PX + RTlX) + ' ' + PdfFloat(PY + PH) + ' m');

  // Top edge -> top-right corner
  EmitLn(PdfFloat(PX + PW - RTrX) + ' ' + PdfFloat(PY + PH) + ' l');
  if (RTrX > 0) or (RTrY > 0) then
    EmitLn(
      PdfFloat(PX + PW - RTrX + RTrX * Kappa) + ' ' + PdfFloat(PY + PH) + ' ' +
      PdfFloat(PX + PW) + ' ' + PdfFloat(PY + PH - RTrY + RTrY * Kappa) + ' ' +
      PdfFloat(PX + PW) + ' ' + PdfFloat(PY + PH - RTrY) + ' c');

  // Right edge -> bottom-right corner
  EmitLn(PdfFloat(PX + PW) + ' ' + PdfFloat(PY + RBrY) + ' l');
  if (RBrX > 0) or (RBrY > 0) then
    EmitLn(
      PdfFloat(PX + PW) + ' ' + PdfFloat(PY + RBrY - RBrY * Kappa) + ' ' +
      PdfFloat(PX + PW - RBrX + RBrX * Kappa) + ' ' + PdfFloat(PY) + ' ' +
      PdfFloat(PX + PW - RBrX) + ' ' + PdfFloat(PY) + ' c');

  // Bottom edge -> bottom-left corner
  EmitLn(PdfFloat(PX + RBlX) + ' ' + PdfFloat(PY) + ' l');
  if (RBlX > 0) or (RBlY > 0) then
    EmitLn(
      PdfFloat(PX + RBlX - RBlX * Kappa) + ' ' + PdfFloat(PY) + ' ' +
      PdfFloat(PX) + ' ' + PdfFloat(PY + RBlY - RBlY * Kappa) + ' ' +
      PdfFloat(PX) + ' ' + PdfFloat(PY + RBlY) + ' c');

  // Left edge -> top-left corner
  EmitLn(PdfFloat(PX) + ' ' + PdfFloat(PY + PH - RTlY) + ' l');
  if (RTlX > 0) or (RTlY > 0) then
    EmitLn(
      PdfFloat(PX) + ' ' + PdfFloat(PY + PH - RTlY + RTlY * Kappa) + ' ' +
      PdfFloat(PX + RTlX - RTlX * Kappa) + ' ' + PdfFloat(PY + PH) + ' ' +
      PdfFloat(PX + RTlX) + ' ' + PdfFloat(PY + PH) + ' c');
end;

// ---------------------------------------------------------------------------
// Bezier ellipse (4 curves)
// ---------------------------------------------------------------------------

procedure TPixiePdfCanvas.EmitBezierEllipse(CX, CY, RX, RY: Single);
var
  KX, KY: Single;
begin
  KX := RX * Kappa;
  KY := RY * Kappa;

  // Start at top
  EmitLn(PdfFloat(CX) + ' ' + PdfFloat(CY + RY) + ' m');
  // Top -> right
  EmitLn(PdfFloat(CX + KX) + ' ' + PdfFloat(CY + RY) + ' ' +
         PdfFloat(CX + RX) + ' ' + PdfFloat(CY + KY) + ' ' +
         PdfFloat(CX + RX) + ' ' + PdfFloat(CY) + ' c');
  // Right -> bottom
  EmitLn(PdfFloat(CX + RX) + ' ' + PdfFloat(CY - KY) + ' ' +
         PdfFloat(CX + KX) + ' ' + PdfFloat(CY - RY) + ' ' +
         PdfFloat(CX) + ' ' + PdfFloat(CY - RY) + ' c');
  // Bottom -> left
  EmitLn(PdfFloat(CX - KX) + ' ' + PdfFloat(CY - RY) + ' ' +
         PdfFloat(CX - RX) + ' ' + PdfFloat(CY - KY) + ' ' +
         PdfFloat(CX - RX) + ' ' + PdfFloat(CY) + ' c');
  // Left -> top
  EmitLn(PdfFloat(CX - RX) + ' ' + PdfFloat(CY + KY) + ' ' +
         PdfFloat(CX - KX) + ' ' + PdfFloat(CY + RY) + ' ' +
         PdfFloat(CX) + ' ' + PdfFloat(CY + RY) + ' c');
end;

// ---------------------------------------------------------------------------
// Font management
// ---------------------------------------------------------------------------

// Best installed (@font-face) font of the family: the nearest weight, an
// italic font only for italic text and the other way round if there is one
function TPixiePdfCanvas.FindInstalledFont(const Family: string;
  Weight: Integer; Italic: Boolean): TPixieTrueTypeFont;
var
  I, Distance, Best: Integer;
  Entry: TPixiePdfInstalledFont;
  FontItalic: Boolean;
begin
  Result := nil;
  Best := MaxInt;
  for I := 0 to FInstalledFonts.Count - 1 do
  begin
    Entry := FInstalledFonts[I];
    if not Entry.Active then Continue;
    if not SameText(Entry.Family, Family) and
       not SameText(Entry.TtFont.FamilyName, Family) then Continue;
    FontItalic := ((Entry.TtFont.FsSelection and 1) <> 0) or
      (Entry.TtFont.ItalicAngle <> 0);
    Distance := Abs(Integer(Entry.TtFont.WeightClass) - Weight);
    if FontItalic <> Italic then
      Inc(Distance, 1000);
    if Distance < Best then
    begin
      Result := Entry.TtFont;
      Best := Distance;
    end;
  end;
end;

// A face of a font file (Variation: the instance of a variable font), kept
// in the font cache by file, face and instance
function TPixiePdfCanvas.FontFromFile(const Path: string; FaceIndex: Integer;
  const Variation: string): TPixieTrueTypeFont;
var
  Key: string;
begin
  Key := 'file:' + LowerCase(Path) + '|' + IntToStr(FaceIndex) + '|' +
    Variation;
  if FFontCache.TryGetValue(Key, Result) then
    Exit;
  Result := TPixieTrueTypeFont.Create;
  if Result.LoadFromFile(Path, FaceIndex) then
  begin
    if Variation <> '' then
      Result.SetVariation(Variation);
    FFontCache.Add(Key, Result);
  end
  else
  begin
    Result.Free;
    Result := nil;
  end;
end;

// The font of a match of the font matcher: a font of the document or of
// the system, the instance the view draws of a variable font
function TPixiePdfCanvas.MatchedFont(
  const M: TPixieFontMatch): TPixieTrueTypeFont;
var
  I: Integer;
  Key: string;
  Data: TBytes;
  Stream: TBytesStream;
begin
  Result := nil;
  if M.MemoryFont = 0 then
    Exit(FontFromFile(M.Path, M.FaceIndex, M.Variation));
  I := Integer(M.MemoryFont) - 1;
  if (I < 0) or (I >= FInstalledFonts.Count) then Exit;
  Result := FInstalledFonts[I].TtFont;
  if M.Variation = '' then Exit;
  Key := 'mem:' + IntToStr(I) + '|' + M.Variation;
  if FFontCache.TryGetValue(Key, Result) then Exit;
  Data := FInstalledFonts[I].TtFont.GetFullData;
  Result := TPixieTrueTypeFont.Create;
  Stream := TBytesStream.Create(Data);
  try
    if not Result.LoadFromStream(Stream) then
    begin
      FreeAndNil(Result);
      Exit(FInstalledFonts[I].TtFont);
    end;
  finally
    Stream.Free;
  end;
  Result.SetVariation(M.Variation);
  FFontCache.Add(Key, Result);
end;

function TPixiePdfCanvas.FindOrCreateFont(const Family: string;
  Weight: Integer; Italic: Boolean): TPixieTrueTypeFont;
var
  Sim: TPixiePdfFontSim;
begin
  Result := FindOrCreateFont(Family, Weight, Italic, 0, Sim);
end;

function TPixiePdfCanvas.FindOrCreateFont(const Family: string;
  Weight: Integer; Italic: Boolean; Size: Single;
  out Sim: TPixiePdfFontSim): TPixieTrueTypeFont;
var
  Key, FilePath: string;
  M: TPixieFontMatch;
  I: Integer;
begin
  Sim.Matched := False;
  Sim.Bold := False;
  Sim.Oblique := False;
  Sim.Ascent := 0;

  // The face the view uses (Windows: DirectWrite, as the D2D canvas):
  // the same file and face, and the same simulations
  if FMatcher.Available and FMatcher.Match(Family, Weight, Italic, M,
    Size) then
  begin
    Result := MatchedFont(M);
    if Result <> nil then
    begin
      // RuleSimulations: the face only, CreateFont applies the rules
      Sim.Matched := not M.RuleSimulations;
      Sim.Bold := M.SimulatedBold;
      Sim.Oblique := M.SimulatedOblique;
      Sim.Ascent := M.Ascent;
      Exit;
    end;
  end;

  // Fonts of the document (@font-face) come before the system fonts and
  // the fonts put in the font cache, as in a browser
  Result := FindInstalledFont(Family, Weight, Italic);
  if Result <> nil then
    Exit;

  Key := LowerCase(Family) + ':' + IntToStr(Weight) + ':' +
    IntToStr(Ord(Italic));

  if FFontCache.TryGetValue(Key, Result) then
    Exit;

  FilePath := FFontFiles.Find(Family, Weight, Italic);
  if FilePath = '' then
  begin
    // Try default sans-serif
    {$IFDEF MSWINDOWS}
    FilePath := FFontFiles.Find('Segoe UI', Weight, Italic);
    if FilePath = '' then
      FilePath := FFontFiles.Find('Arial', Weight, Italic);
    {$ENDIF}
    {$IFDEF LINUX}
    FilePath := FFontFiles.Find('DejaVu Sans', Weight, Italic);
    {$ENDIF}
    {$IFDEF DARWIN}
    FilePath := FFontFiles.Find('Helvetica', Weight, Italic);
    {$ENDIF}
  end;

  Result := TPixieTrueTypeFont.Create;
  if (FilePath <> '') and Result.LoadFromFile(FilePath) then
    FFontCache.Add(Key, Result)
  else
  begin
    Result.Free;
    Result := nil;
  end;
end;

function TPixiePdfCanvas.AllocFontName: AnsiString;
begin
  Inc(FFontCounter);
  Result := 'F' + AnsiString(IntToStr(FFontCounter));
end;

function TPixiePdfCanvas.FindOrCreateFace(
  TtFont: TPixieTrueTypeFont): TPixiePdfFontFace;
var
  I: Integer;
begin
  for I := 0 to FFaces.Count - 1 do
    if FFaces[I].TtFont = TtFont then
      Exit(FFaces[I]);
  Result := TPixiePdfFontFace.Create;
  Result.TtFont := TtFont;
  Result.PdfName := AllocFontName;
  // Colour bitmaps: drawn by FreeType (GTK, Qt) and Core Text in place of
  // the outlines; the D2D canvas asks Direct2D for colour glyphs (Windows
  // 8.1 and later, ColorGlyphs >= 0), which draws the colour bitmaps (sbix)
  // in place of the outlines too (measured on Windows 10: the WIC render
  // target of pixmeas); without colour glyphs only the fonts that have no
  // outlines are drawn as bitmaps
  {$IFDEF FPC}
  {$IFDEF MSWINDOWS}
  if FMatcher.ColorGlyphs >= 0 then
    Result.Bitmaps := TtFont.HasColorBitmaps
  else
    Result.Bitmaps := TtFont.IsBitmapOnly;
  {$ELSE}
  Result.Bitmaps := TtFont.HasColorBitmaps;
  {$ENDIF}
  {$ENDIF}
  Result.Colr := not Result.Bitmaps and TtFont.HasColr and
    (FMatcher.ColorGlyphs >= 0);
  FFaces.Add(Result);
end;

function TPixiePdfCanvas.SimpleFontCode(Face: TPixiePdfFontFace;
  Codepoint: UInt32; out Page: Integer): Integer;
var
  Idx: Integer;
begin
  if not Face.CharCodes.TryGetValue(Codepoint, Idx) then
  begin
    Idx := Face.Chars.Count;
    Face.Chars.Add(Codepoint);
    Face.CharCodes.Add(Codepoint, Idx);
  end;
  // Codes 1..255; code 0 is left unused
  Page := Idx div 255;
  Result := Idx mod 255 + 1;
end;

function TPixiePdfCanvas.AllocImageName: AnsiString;
begin
  Inc(FImageCounter);
  Result := 'Im' + AnsiString(IntToStr(FImageCounter));
end;

function TPixiePdfCanvas.AllocGsName: AnsiString;
begin
  Inc(FGsCounter);
  Result := 'GS' + AnsiString(IntToStr(FGsCounter));
end;

function TPixiePdfCanvas.AllocShadingName: AnsiString;
begin
  Inc(FShadingCounter);
  Result := 'Sh' + AnsiString(IntToStr(FShadingCounter));
end;

// ---------------------------------------------------------------------------
// Gradient helpers
// ---------------------------------------------------------------------------

function TPixiePdfCanvas.BuildType2Function(
  const C0, C1: TPixieWebColor): TPixiePdfObject;
begin
  Result := FWriter.AllocObject;
  Result.AddEntry('FunctionType', '2');
  Result.AddEntry('Domain', '[0 1]');
  Result.AddEntry('C0', '[' + PdfFloat(C0.Red / 255.0) + ' ' +
    PdfFloat(C0.Green / 255.0) + ' ' + PdfFloat(C0.Blue / 255.0) + ']');
  Result.AddEntry('C1', '[' + PdfFloat(C1.Red / 255.0) + ' ' +
    PdfFloat(C1.Green / 255.0) + ' ' + PdfFloat(C1.Blue / 255.0) + ']');
  Result.AddEntry('N', '1');
end;

function TPixiePdfCanvas.BuildColorFunction(
  ColorPoints: TPixieColorPointList): TPixiePdfObject;
var
  I, N: Integer;
  SubFuncs: TPixiePdfObjectRefList;
  FuncsStr, BoundsStr, EncodeStr: AnsiString;
begin
  N := ColorPoints.Count;
  if N < 2 then
  begin
    Result := nil;
    Exit;
  end;

  if N = 2 then
  begin
    Result := BuildType2Function(ColorPoints[0].Color,
      ColorPoints[1].Color);
    Exit;
  end;

  // N >= 3: build stitching function (Type 3)
  SubFuncs := TPixiePdfObjectRefList.Create;
  try
    for I := 0 to N - 2 do
      SubFuncs.Add(BuildType2Function(ColorPoints[I].Color,
        ColorPoints[I + 1].Color));

    FuncsStr := '[';
    for I := 0 to SubFuncs.Count - 1 do
      FuncsStr := FuncsStr + PdfRef(SubFuncs[I].Id) + ' ';
    FuncsStr := FuncsStr + ']';

    BoundsStr := '[';
    for I := 1 to N - 2 do
      BoundsStr := BoundsStr + PdfFloat(ColorPoints[I].Offset) + ' ';
    BoundsStr := BoundsStr + ']';

    EncodeStr := '[';
    for I := 0 to N - 2 do
      EncodeStr := EncodeStr + '0 1 ';
    EncodeStr := EncodeStr + ']';

    Result := FWriter.AllocObject;
    Result.AddEntry('FunctionType', '3');
    Result.AddEntry('Domain', '[0 1]');
    Result.AddEntry('Functions', FuncsStr);
    Result.AddEntry('Bounds', BoundsStr);
    Result.AddEntry('Encode', EncodeStr);
  finally
    SubFuncs.Free;
  end;
end;

procedure TPixiePdfCanvas.EmitClipPath(X, Y, W, H: Single;
  const Radius: TPixieBorderRadiuses);
var
  HasR: Boolean;
  PX, PY, PW, PH: Single;
begin
  HasR := (Radius.TopLeftX > 0) or (Radius.TopLeftY > 0) or
          (Radius.TopRightX > 0) or (Radius.TopRightY > 0) or
          (Radius.BottomRightX > 0) or (Radius.BottomRightY > 0) or
          (Radius.BottomLeftX > 0) or (Radius.BottomLeftY > 0);

  if HasR then
  begin
    BuildRoundedRectPath(X, Y, W, H, Radius);
    EmitLn('W n');
  end
  else
  begin
    PX := PxToPt(X);
    PY := PxToY(Y + H);
    PW := PxToPt(W);
    PH := PxToPt(H);
    EmitLn(PdfFloat(PX) + ' ' + PdfFloat(PY) + ' ' +
           PdfFloat(PW) + ' ' + PdfFloat(PH) + ' re W n');
  end;
end;

procedure TPixiePdfCanvas.RegisterFontUsedGlyph(Info: TPixiePdfFontInfo;
  GlyphId: UInt16; Codepoint: UInt32);
begin
  // Codepoint 0: a glyph of the layers of a colour glyph, without text
  if not Info.Face.UsedGlyphs.ContainsKey(GlyphId) then
    Info.Face.UsedGlyphs.Add(GlyphId, Codepoint)
  else if (Codepoint <> 0) and (Info.Face.UsedGlyphs[GlyphId] = 0) then
    Info.Face.UsedGlyphs[GlyphId] := Codepoint;
end;

// Below, with the rules of the platforms
function PdfSyntheticBold(Weight: Integer; TtFont: TPixieTrueTypeFont;
  Size: Single; FromFontFace: Boolean): Boolean; forward;
function PdfSyntheticOblique(Italic: Boolean;
  TtFont: TPixieTrueTypeFont): Boolean; forward;

// A font of the font fallback: the face at the size, with the metrics of
// its file
function TPixiePdfCanvas.NewFallbackInfo(Primary: TPixiePdfFontInfo;
  TtFont: TPixieTrueTypeFont; const Family: string; ASize: Single;
  Bold, Oblique: Boolean): TPixiePdfFontInfo;
var
  Scale: Single;
  SpaceGlyph: UInt16;
begin
  Result := TPixiePdfFontInfo.Create;
  Result.TtFont := TtFont;
  Result.FamilyName := Family;
  Result.Fallback := True;
  Result.FontSize := ASize;
  Result.DecorationLine := Primary.DecorationLine;
  Result.SyntheticBold := Bold;
  Result.SyntheticOblique := Oblique;
  Result.Weight := Primary.Weight;
  Result.Italic := Primary.Italic;
  {$IFDEF MSWINDOWS}
  if Bold then
    Result.BoldAdvance := Round(TtFont.UnitsPerEm / 50) *
      (ASize / TtFont.UnitsPerEm);
  {$ENDIF}
  Result.Face := FindOrCreateFace(TtFont);

  Scale := ASize / TtFont.UnitsPerEm;
  Result.Metrics := Primary.Metrics;
  Result.Metrics.Ascent := TtFont.Ascent * Scale;
  Result.RunAscent := Result.Metrics.Ascent;
  Result.Metrics.Descent := Abs(TtFont.Descent) * Scale;
  Result.Metrics.Height := Result.Metrics.Ascent + Result.Metrics.Descent;
  if TtFont.XHeight > 0 then
    Result.Metrics.XHeight := TtFont.XHeight * Scale
  else
    Result.Metrics.XHeight := Result.Metrics.Ascent * 0.53;
  SpaceGlyph := TtFont.CharToGlyph(Ord('0'));
  if SpaceGlyph <> 0 then
    Result.Metrics.ChWidth := TtFont.GetGlyphWidth(SpaceGlyph) * Scale
  else
    Result.Metrics.ChWidth := ASize * 0.5;
  FFonts.Add(Result);
end;

// The font of a face the view takes for characters of a text of the font
// Primary (font fallback, emoji presentation), drawn at its size times
// FbScale, with its simulations; Primary itself for its own face
function TPixiePdfCanvas.FontInfoForMatch(Primary: TPixiePdfFontInfo;
  const M: TPixieFontMatch; FbScale: Single): TPixiePdfFontInfo;
var
  I: Integer;
  TtFont: TPixieTrueTypeFont;
  Size: Single;
  Bold, Oblique: Boolean;
begin
  Result := nil;
  TtFont := MatchedFont(M);
  if TtFont = nil then Exit;
  if (TtFont = Primary.TtFont) and (Abs(FbScale - 1) < 0.001) then
    Exit(Primary);
  Size := Primary.FontSize * FbScale;
  if M.RuleSimulations then
  begin
    // Qt: the view asks the fallback face with the weight and style of
    // the text, with the same rules as for the face of the text
    Bold := PdfSyntheticBold(Primary.Weight, TtFont, Size,
      M.MemoryFont <> 0);
    Oblique := PdfSyntheticOblique(Primary.Italic, TtFont);
  end
  else
  begin
    Bold := M.SimulatedBold;
    Oblique := M.SimulatedOblique;
  end;
  for I := 0 to FFonts.Count - 1 do
  begin
    Result := FFonts[I];
    if (Result.TtFont = TtFont) and
       (Abs(Result.FontSize - Size) < 0.01) and
       (Result.SyntheticBold = Bold) and
       (Result.SyntheticOblique = Oblique) and
       (Result.DecorationLine = Primary.DecorationLine) then
      Exit;
  end;
  Result := NewFallbackInfo(Primary, TtFont, TtFont.FamilyName, Size, Bold,
    Oblique);
  if M.Ascent > 0 then
    Result.RunAscent := M.Ascent * Size;
end;

function TPixiePdfCanvas.FindFallbackFontInfo(Primary: TPixiePdfFontInfo;
  Codepoint: UInt32; Selector: UInt32): TPixiePdfFontInfo;
const
  FallbackFamilies: array[0..8] of string = (
    {$IFDEF MSWINDOWS}
    'Microsoft YaHei',   // Chinese
    'Yu Gothic',         // Japanese
    'Malgun Gothic',     // Korean
    'Arial Unicode MS',  // Broad coverage
    'Segoe UI Symbol',   // Symbols
    'Segoe UI Emoji',    // Emoji
    'Noto Sans',         // Cross-platform
    'Noto Emoji',        // Monochrome emoji
    'Symbola'            // Broad Unicode coverage
    {$ENDIF}
    {$IFDEF LINUX}
    'Noto Sans CJK SC',
    'Noto Sans CJK JP',
    'Noto Sans CJK KR',
    'WenQuanYi Micro Hei',
    'Noto Sans',
    'DejaVu Sans',
    'Liberation Sans',
    'Noto Emoji',        // Monochrome emoji (glyf outlines)
    'Symbola'            // Broad Unicode coverage
    {$ENDIF}
    {$IFDEF DARWIN}
    'PingFang SC',
    'Hiragino Sans',
    'Apple SD Gothic Neo',
    'Arial Unicode MS',
    'Noto Sans CJK SC',
    'Helvetica Neue',
    'Noto Sans',
    'Noto Emoji',        // Monochrome emoji
    'Apple Symbols'      // Symbols and pictographs
    {$ENDIF}
  );
var
  I, J: Integer;
  GlyphId: UInt16;
  TtFont: TPixieTrueTypeFont;
  M: TPixieFontMatch;
  FbScale: Single;
begin
  // The font the view falls back to (Windows: the system font fallback of
  // DirectWrite, as the text layouts of the D2D canvas), with its
  // simulations and size
  if FMatcher.Available then
  begin
    Result := nil;
    if not FMatcher.MatchFallback(Primary.FamilyName, Primary.Weight,
      Primary.Italic, Codepoint, M, FbScale, Selector,
      Primary.FontSize, Primary.CssFamily) then Exit;
    TtFont := MatchedFont(M);
    // The face of the text, unless the view draws it at another size
    // (Qt: a face of colour bitmaps, see TPixieFontMatcher.MatchFallback)
    if (TtFont = nil) or (TtFont.CharToGlyph(Codepoint) = 0) or
       ((TtFont = Primary.TtFont) and (Abs(FbScale - 1) < 0.001)) then
      Exit;
    Result := FontInfoForMatch(Primary, M, FbScale);
    Exit;
  end;

  // Check if any already-loaded fallback font has this glyph
  for I := 0 to FFonts.Count - 1 do
  begin
    Result := FFonts[I];
    if (Result.TtFont <> nil) and (Result.TtFont <> Primary.TtFont) and
       (Abs(Result.FontSize - Primary.FontSize) < 0.01) then
    begin
      GlyphId := Result.TtFont.CharToGlyph(Codepoint);
      if (GlyphId <> 0) and Result.TtFont.HasGlyphOutline(GlyphId) then
        Exit;
    end;
  end;

  // Try each fallback family
  for J := Low(FallbackFamilies) to High(FallbackFamilies) do
  begin
    TtFont := FindOrCreateFont(FallbackFamilies[J], 400, False);
    if (TtFont <> nil) and (TtFont <> Primary.TtFont) then
    begin
      GlyphId := TtFont.CharToGlyph(Codepoint);
      // Verify the glyph has outline data (rejects colour-only emoji fonts)
      if (GlyphId <> 0) and TtFont.HasGlyphOutline(GlyphId) then
      begin
        // Create a new TPixiePdfFontInfo for this fallback
        Result := NewFallbackInfo(Primary, TtFont, FallbackFamilies[J],
          Primary.FontSize, False, False);
        Exit;
      end;
    end;
  end;

  Result := nil;
end;

// ---------------------------------------------------------------------------
// Font PDF object construction
// ---------------------------------------------------------------------------

// Encode a Unicode codepoint as a hex string in UTF-16BE for ToUnicode CMap.
// BMP codepoints produce 4 hex digits; supplementary plane produces 8 (surrogate pair).
// Variation selectors are default ignorable: the text systems of the views
// (HarfBuzz, DirectWrite, Core Text) draw nothing for them and give them
// no advance
function IsVariationSelector(Cp: UInt32): Boolean;
begin
  Result := ((Cp >= $FE00) and (Cp <= $FE0F)) or
    ((Cp >= $E0100) and (Cp <= $E01EF));
end;

// The character of Text at byte I, 0 at the end
function PeekUtf8Char(const Text: string; I: Integer): UInt32;
begin
  if I > Length(Text) then
    Result := 0
  else
    Result := ReadUtf8Char(Text, I);
end;

destructor TPixiePdfFontInfo.Destroy;
begin
  Sequences.Free;
  CharFonts.Free;
  inherited Destroy;
end;

// Synthetic bold and oblique of the face of a font: as the text system of
// the view decided them, else by the rules of the view of this platform
procedure TPixiePdfCanvas.FaceSimulations(TtFont: TPixieTrueTypeFont;
  const Sim: TPixiePdfFontSim; Weight: Integer; Italic: Boolean;
  Size: Single; out Bold, Oblique: Boolean);
var
  I: Integer;
  FromFontFace: Boolean;
begin
  if Sim.Matched then
  begin
    Bold := Sim.Bold;
    Oblique := Sim.Oblique;
    Exit;
  end;
  FromFontFace := False;
  for I := 0 to FInstalledFonts.Count - 1 do
    if FInstalledFonts[I].TtFont = TtFont then
    begin
      FromFontFace := True;
      Break;
    end;
  Bold := PdfSyntheticBold(Weight, TtFont, Size, FromFontFace);
  Oblique := PdfSyntheticOblique(Italic, TtFont);
end;

// The font of a character: the font of the text, else the font the view
// falls back to. A character followed by U+FE0F (emoji presentation) gets
// the font the view gives the emoji sequence, even if the font of the text
// has it (the view draws a heart with U+FE0F in colour, not in DejaVu)
function TPixiePdfCanvas.FontForChar(Info: TPixiePdfFontInfo;
  Codepoint, Next: UInt32): TPixiePdfFontInfo;
var
  Selector: UInt32;
  Key: UInt64;
begin
  if not FMatcher.Available then
  begin
    if Info.TtFont.CharToGlyph(Codepoint) <> 0 then
      Exit(Info);
    Result := FindFallbackFontInfo(Info, Codepoint);
    if Result = nil then
      Result := Info;
    Exit;
  end;
  // The text system of the view is asked for each character, also one the
  // font of the text has: it can take another font for it (Pango takes a
  // colour emoji font for an emoji, whatever font of the family has it)
  Selector := 0;
  if (Next = $FE0E) or (Next = $FE0F) then
    Selector := Next;
  Key := UInt64(Codepoint) or (UInt64(Selector) shl 32);
  if Info.CharFonts = nil then
    Info.CharFonts := TDictionary<UInt64, TPixiePdfFontInfo>.Create
  else if Info.CharFonts.TryGetValue(Key, Result) then
    Exit;
  Result := FindFallbackFontInfo(Info, Codepoint, Selector);
  if Result = nil then
    Result := Info;
  Info.CharFonts.Add(Key, Result);
end;

function CodepointToUtf16Hex(Cp: UInt32): AnsiString;
var
  Hi, Lo: UInt16;
begin
  if Cp <= $FFFF then
    Result := AnsiString(IntToHex(Cp, 4))
  else begin
    Hi := UInt16(((Cp - $10000) shr 10) + $D800);
    Lo := UInt16(((Cp - $10000) and $3FF) + $DC00);
    Result := AnsiString(IntToHex(Hi, 4) + IntToHex(Lo, 4));
  end;
end;

// The end (the byte after it) of an emoji sequence that starts with the
// character C, whose next character is at byte J of Text; 0 if there is
// none. A sequence is drawn as the view shapes it: a pair of regional
// indicators (flag), or a character with emoji modifiers (skin tones),
// a combining keycap, tags (subdivision flags) or characters joined by
// U+200D (ZWJ). A variation selector alone is not a sequence (FontForChar
// takes the font it asks for).
function EmojiSequenceEnd(const Text: string; J: Integer;
  C: UInt32): Integer;
var
  K, L: Integer;
  N, N2: UInt32;
  Joined: Boolean;
begin
  Result := 0;
  if (C >= $1F1E6) and (C <= $1F1FF) then
  begin
    K := J;
    N := PeekUtf8Char(Text, K);
    if (N >= $1F1E6) and (N <= $1F1FF) then
    begin
      ReadUtf8Char(Text, K);
      Result := K;
    end;
    Exit;
  end;
  Joined := False;
  while J <= Length(Text) do
  begin
    K := J;
    N := ReadUtf8Char(Text, K);
    if (N = $FE0E) or (N = $FE0F) then
      J := K
    else if ((N >= $1F3FB) and (N <= $1F3FF)) or (N = $20E3) or
       ((N >= $E0020) and (N <= $E007F)) then
    begin
      J := K;
      Joined := True;
    end
    // ZWJ of emoji (scripts below U+2000 join their letters by shaping
    // the whole text, which the PDF does not do)
    else if (N = $200D) and (C >= $2000) and (K <= Length(Text)) then
    begin
      L := K;
      N2 := ReadUtf8Char(Text, L);
      if N2 = 0 then Break;
      J := L;
      Joined := True;
    end
    else
      Break;
  end;
  if Joined then
    Result := J;
end;

// The emoji sequence of Text that starts at byte Start, as the view draws
// it, if there is one there (Next: the byte after the first character,
// moved after the sequence); nil: the characters are drawn one by one.
// The glyphs come from the text system of the view, in faces drawn by
// glyph (embedded fonts and colour bitmaps).
function TPixiePdfCanvas.ShapedSequence(Info: TPixiePdfFontInfo;
  const Text: string; Start: Integer; var Next: Integer): TPixiePdfShaped;
var
  C: UInt32;
  K, E, I: Integer;
  Seq: string;
  R: TPixieShapedText;
  F: TPixiePdfFontInfo;
begin
  Result := nil;
  if not FMatcher.Available then Exit;
  K := Start;
  C := ReadUtf8Char(Text, K);
  E := EmojiSequenceEnd(Text, K, C);
  if E = 0 then Exit;
  Seq := Copy(Text, Start, E - Start);
  if Info.Sequences = nil then
    Info.Sequences := TObjectDictionary<string, TPixiePdfShaped>.Create(
      [doOwnsValues]);
  if not Info.Sequences.TryGetValue(Seq, Result) then
  begin
    Result := TPixiePdfShaped.Create;
    Info.Sequences.Add(Seq, Result);
    if FMatcher.Shape(Info.FamilyName, Info.Weight, Info.Italic,
      Info.FontSize, Seq, R, Info.CssFamily) then
    begin
      Result.Valid := True;
      Result.Width := R.Width;
      SetLength(Result.Glyphs, Length(R.Glyphs));
      for I := 0 to High(R.Glyphs) do
      begin
        F := FontInfoForMatch(Info, R.Glyphs[I].M, R.Glyphs[I].Scale);
        if (F = nil) or (R.Glyphs[I].Glyph > $FFFF) or
           (R.Glyphs[I].Glyph >= UInt32(F.TtFont.NumGlyphs)) or
           not (FaceEmbedded(F.Face) or F.Face.Bitmaps) then
        begin
          Result.Valid := False;
          Break;
        end;
        Result.Glyphs[I].Font := F;
        Result.Glyphs[I].Glyph := R.Glyphs[I].Glyph;
        Result.Glyphs[I].X := R.Glyphs[I].X;
        Result.Glyphs[I].Y := R.Glyphs[I].Y;
      end;
    end;
  end;
  if Result.Valid then
    Next := E
  else
    Result := nil;
end;

// UTF-16BE hex of a text, for an ActualText string
function PdfUtf16Hex(const Text: string): AnsiString;
var
  I: Integer;
  C: UInt32;
begin
  Result := '';
  I := 1;
  while I <= Length(Text) do
  begin
    C := ReadUtf8Char(Text, I);
    if C = 0 then Break;
    Result := Result + CodepointToUtf16Hex(C);
  end;
end;

// A sequence drawn as one glyph of no character of its own (a ligature of
// the font): the text of the sequence becomes the text of the glyph in the
// ToUnicode map, False if the glyph has another text
function TPixiePdfCanvas.SequenceGlyph(F: TPixiePdfFontInfo; G: UInt16;
  const Text: string): Boolean;
var
  Key, C, Cp: UInt32;
  I: Integer;
  S: string;
begin
  Result := False;
  if F.Face.Bitmaps then
    // Glyph codes are apart from the codes of characters
    Key := PdfGlyphCode or G
  else
  begin
    if not FaceEmbedded(F.Face) then Exit;
    Key := G;
    // The glyph of a character of the sequence (one with selectors)
    I := 1;
    while I <= Length(Text) do
    begin
      C := ReadUtf8Char(Text, I);
      if C = 0 then Break;
      if F.Face.TtFont.CharToGlyph(C) = G then Exit;
    end;
    // A glyph already drawn for a character
    if F.Face.UsedGlyphs.TryGetValue(G, Cp) and (Cp <> 0) and
      ((F.Face.SeqTexts = nil) or not F.Face.SeqTexts.ContainsKey(Key)) then
      Exit;
  end;
  if F.Face.SeqTexts = nil then
    F.Face.SeqTexts := TDictionary<UInt32, string>.Create;
  if F.Face.SeqTexts.TryGetValue(Key, S) then
    Exit(S = Text);
  F.Face.SeqTexts.Add(Key, Text);
  Result := True;
end;

// The glyphs of a shaped sequence, each where the view puts it, marked
// with the characters of the sequence (ActualText) for the text of the PDF
procedure TPixiePdfCanvas.DrawShaped(Sh: TPixiePdfShaped;
  const Text: string; X, BaselineY: Single; const Color: TPixieWebColor);
var
  I, Code, Page: Integer;
  F: TPixiePdfFontInfo;
  G: UInt16;
  CG: TPixiePdfColorGlyph;
  First: UInt32;
  InSpan: Boolean;
begin
  // The glyphs of the sequence stand for its first character in the
  // ToUnicode map (a glyph of no character would be read as the character
  // of its glyph id by PDFium, which can turn the text to right-to-left)
  I := 1;
  First := ReadUtf8Char(Text, I);
  // One glyph of a ligature: its text is the sequence, without ActualText.
  // PDFium (Chrome) on Linux and macOS leaves out the characters beyond
  // U+FFFF of an ActualText, and the whole text when no other is left
  // (flags); from the ToUnicode map it reads them
  InSpan := not ((Length(Sh.Glyphs) = 1) and
    SequenceGlyph(Sh.Glyphs[0].Font, Sh.Glyphs[0].Glyph, Text));
  if InSpan then
    EmitLn('/Span << /ActualText <FEFF' + PdfUtf16Hex(Text) + '> >> BDC');
  for I := 0 to High(Sh.Glyphs) do
  begin
    F := Sh.Glyphs[I].Font;
    G := Sh.Glyphs[I].Glyph;
    RegisterFontUsedGlyph(F, G, First);
    if F.Face.Colr then
    begin
      CG := ColorGlyph(F, G, Color);
      if CG <> nil then
      begin
        DrawColorGlyph(F, CG, G, X + Sh.Glyphs[I].X,
          BaselineY + Sh.Glyphs[I].Y, Color, InSpan);
        Continue;
      end;
    end;
    if F.Face.Bitmaps then
    begin
      // A code of the glyph itself (no character has it)
      Code := SimpleFontCode(F.Face, PdfGlyphCode or G, Page);
      EmitTextRun(F, Page, AnsiString(LowerCase(IntToHex(Code, 2))),
        X + Sh.Glyphs[I].X, BaselineY + Sh.Glyphs[I].Y, Color);
    end
    else
      EmitTextRun(F, 0, AnsiString(LowerCase(IntToHex(G, 4))),
        X + Sh.Glyphs[I].X, BaselineY + Sh.Glyphs[I].Y, Color);
  end;
  if InSpan then
    EmitLn('EMC');
  // The colour of the text again (a colour glyph sets its own)
  SetPdfColor(Color, True);
end;

// PDF name of the embedded font: the PostScript name (or the family name)
// without characters that are not allowed in a name; a subset is prefixed
// with a six-letter tag derived from the glyph set, as PDF requires for
// font subsets (e.g. ABCDEF+PTSans-Regular)
function PdfFontBaseName(TtFont: TPixieTrueTypeFont;
  UsedGlyphs: TPixieGlyphMap; Subset: Boolean): AnsiString;
var
  Name, Tag: AnsiString;
  S: string;
  I: Integer;
  Hash: UInt64;
  Pair: TPair<UInt16, UInt32>;
begin
  S := TtFont.PostScriptName;
  if S = '' then
    S := TtFont.FamilyName;
  Name := '';
  for I := 1 to Length(S) do
    if (S[I] > ' ') and (S[I] <= '~') and
       not CharInSet(S[I], ['(', ')', '<', '>', '[', ']', '{', '}', '/',
         '%', '#']) then
      Name := Name + AnsiChar(S[I]);
  if Name = '' then
    Name := 'Font';
  if not Subset then
    Exit(Name);

  // Hash of the name and the glyph ids, independent of the map order
  Hash := 2166136261;
  for I := 1 to Length(Name) do
    Hash := ((Hash xor Ord(Name[I])) * 16777619) and $FFFFFFFF;
  for Pair in UsedGlyphs do
    Hash := Hash xor (((UInt64(Pair.Key) + 1) * 2654435761) and $FFFFFFFF);
  SetLength(Tag, 6);
  for I := 1 to 6 do
  begin
    Tag[I] := AnsiChar(Ord('A') + Hash mod 26);
    Hash := Hash div 26;
  end;
  Result := Tag + '+' + Name;
end;

procedure TPixiePdfCanvas.BuildFontObjects(Face: TPixiePdfFontFace);
var
  FontFile, Descriptor, CidFont, Type0, ToUnicode: TPixiePdfObject;
  FontData: TBytes;
  WArray: AnsiString;
  I, J, ChunkSize: Integer;
  Pair: TPair<UInt16, UInt32>;
  SortedGlyphs: TPixieUInt16List;
  GlyphId: UInt16;
  AdvWidth: UInt16;
  Scale: Single;
  CmapStr: AnsiString;
  Flags: Integer;
  Asc, Desc: Single;
  BaseName: AnsiString;
  FullData: TBytes;
  Subset, Cff: Boolean;
  MapObj: TPixiePdfObject;
  Map: TBytes;
  MaxCid: Integer;
  MapPair: TPair<UInt16, UInt16>;
  SeqText: string;
begin
  // A font is also created for text that is measured but never drawn; it
  // has no glyphs and no page refers to it, so it is not written at all
  if (Face.TtFont = nil) or (Face.UsedGlyphs.Count = 0) then Exit;
  {$IFDEF FPC}
  if Face.Bitmaps then
  begin
    BuildBitmapFontObjects(Face);
    Exit;
  end;
  {$ENDIF}
  if not FaceEmbedded(Face) then
  begin
    BuildSimpleFontObjects(Face);
    Exit;
  end;

  Scale := 1000.0 / Face.TtFont.UnitsPerEm;

  // 1. The font program, Flate-compressed. PostScript outlines (CFF):
  // FontFile3, a CID-keyed CFF of the glyphs used (all of them when the
  // whole font is embedded), whose CIDs are the glyph ids of the font.
  // TrueType outlines: FontFile2, the subset or the whole .ttf; a font
  // collection (.ttc) cannot be embedded as it is, so its font is always
  // written as a subset.
  Cff := Face.TtFont.HasCffOutlines;
  if Cff then
  begin
    Subset := FFontEmbedding <> pfeFullFont;
    BaseName := PdfFontBaseName(Face.TtFont, Face.UsedGlyphs, Subset);
    FontData := Face.TtFont.BuildCffSubset(Face.UsedGlyphs, not Subset,
      BaseName);
    Cff := FontData <> nil;
  end;
  if not Cff then
  begin
    FullData := Face.TtFont.GetFullData;
    Subset := (FFontEmbedding <> pfeFullFont) or
      ((Length(FullData) >= 4) and (FullData[0] = Ord('t')) and
       (FullData[1] = Ord('t')) and (FullData[2] = Ord('c')) and
       (FullData[3] = Ord('f')));
    if Subset then
    begin
      FontData := Face.TtFont.BuildSubsetFont(Face.UsedGlyphs);
      // BuildSubsetFont returns the whole font when it cannot subset it
      if Pointer(FontData) = Pointer(FullData) then
        Subset := False;
    end
    else
      FontData := FullData;
    BaseName := PdfFontBaseName(Face.TtFont, Face.UsedGlyphs, Subset);
  end;

  FontFile := FWriter.AllocObject;
  Face.FontFileObjId := FontFile.Id;
  if Cff then
    FontFile.AddEntry('Subtype', '/CIDFontType0C')
  else
    FontFile.AddEntry('Length1', AnsiString(IntToStr(Length(FontData))));
  FontFile.SetStream(FontData, True);

  // 2. FontDescriptor
  Descriptor := FWriter.AllocObject;
  Face.DescriptorObjId := Descriptor.Id;
  Flags := 32; // Nonsymbolic
  if Face.TtFont.ItalicAngle <> 0 then
    Flags := Flags or 64; // Italic
  if Face.TtFont.WeightClass >= 700 then
    Flags := Flags or (1 shl 18); // ForceBold

  Asc := Face.TtFont.Ascent * Scale;
  Desc := Face.TtFont.Descent * Scale;

  Descriptor.AddEntry('Type', '/FontDescriptor');
  Descriptor.AddEntry('FontName', '/' + BaseName);
  Descriptor.AddEntry('Flags', AnsiString(IntToStr(Flags)));
  Descriptor.AddEntry('FontBBox', PdfRect(
    Face.TtFont.BBoxXMin * Scale,
    Face.TtFont.BBoxYMin * Scale,
    Face.TtFont.BBoxXMax * Scale,
    Face.TtFont.BBoxYMax * Scale));
  Descriptor.AddEntry('ItalicAngle', PdfFloat(Face.TtFont.ItalicAngle));
  Descriptor.AddEntry('Ascent', PdfFloat(Asc));
  Descriptor.AddEntry('Descent', PdfFloat(Desc));
  Descriptor.AddEntry('CapHeight',
    PdfFloat(Face.TtFont.CapHeight * Scale));
  Descriptor.AddEntry('StemV', '80');
  if Cff then
    Descriptor.AddEntry('FontFile3', PdfRef(FontFile.Id))
  else
    Descriptor.AddEntry('FontFile2', PdfRef(FontFile.Id));

  // 3. /W array (glyph widths for used glyphs)
  SortedGlyphs := TPixieUInt16List.Create;
  try
    for Pair in Face.UsedGlyphs do
      SortedGlyphs.Add(Pair.Key);
    SortedGlyphs.Sort;

    WArray := '[';
    for I := 0 to SortedGlyphs.Count - 1 do
    begin
      GlyphId := SortedGlyphs[I];
      AdvWidth := Face.TtFont.GetGlyphWidth(GlyphId);
      WArray := WArray + AnsiString(IntToStr(GlyphId)) + ' [' +
        PdfFloat(AdvWidth * Scale) + '] ';
    end;
    WArray := WArray + ']';
  finally
    SortedGlyphs.Free;
  end;

  // 4. CIDFontType2 (TrueType), CIDFontType0 (CFF)
  CidFont := FWriter.AllocObject;
  Face.CidFontObjId := CidFont.Id;
  CidFont.AddEntry('Type', '/Font');
  if Cff then
    CidFont.AddEntry('Subtype', '/CIDFontType0')
  else
    CidFont.AddEntry('Subtype', '/CIDFontType2');
  CidFont.AddEntry('BaseFont', '/' + BaseName);
  CidFont.AddEntry('CIDSystemInfo',
    '<< /Registry (Adobe) /Ordering (Identity) /Supplement 0 >>');
  CidFont.AddEntry('FontDescriptor', PdfRef(Descriptor.Id));
  CidFont.AddEntry('W', WArray);
  CidFont.AddEntry('DW', '1000');
  // CFF: the charset of the subset maps the CIDs to its glyphs
  if not Cff then
  begin
    if (Face.TextGlyphs <> nil) and (Face.TextGlyphs.Count > 0) then
    begin
      // The codes of colour glyphs without an outline drawn by a glyph of
      // their layers: readers (MuPDF, PDFium) leave out the text of a
      // glyph of an empty box. The text is invisible, its glyph is not seen
      MaxCid := 0;
      for Pair in Face.UsedGlyphs do
        if Pair.Key > MaxCid then
          MaxCid := Pair.Key;
      SetLength(Map, (MaxCid + 1) * 2);
      for I := 0 to MaxCid do
      begin
        Map[I * 2] := Byte(I shr 8);
        Map[I * 2 + 1] := Byte(I);
      end;
      for MapPair in Face.TextGlyphs do
        if MapPair.Key <= MaxCid then
        begin
          Map[MapPair.Key * 2] := Byte(MapPair.Value shr 8);
          Map[MapPair.Key * 2 + 1] := Byte(MapPair.Value);
        end;
      MapObj := FWriter.AllocObject;
      MapObj.SetStream(Map, True);
      CidFont.AddEntry('CIDToGIDMap', PdfRef(MapObj.Id));
    end
    else
      CidFont.AddEntry('CIDToGIDMap', '/Identity');
  end;

  // 5. ToUnicode CMap
  ToUnicode := FWriter.AllocObject;
  Face.ToUnicodeObjId := ToUnicode.Id;

  CmapStr :=
    '/CIDInit /ProcSet findresource begin'#10 +
    '12 dict begin'#10 +
    'begincmap'#10 +
    '/CIDSystemInfo'#10 +
    '<< /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def'#10 +
    '/CMapName /Adobe-Identity-UCS def'#10 +
    '/CMapType 2 def'#10 +
    '1 begincodespacerange'#10 +
    '<0000> <FFFF>'#10 +
    'endcodespacerange'#10;

  // Build bfchar entries
  SortedGlyphs := TPixieUInt16List.Create;
  try
    // Glyphs of characters (not the layers of colour glyphs)
    for Pair in Face.UsedGlyphs do
      if Pair.Value <> 0 then
        SortedGlyphs.Add(Pair.Key);
    SortedGlyphs.Sort;

    if SortedGlyphs.Count > 0 then
    begin
      I := 0;
      while I < SortedGlyphs.Count do
      begin
        ChunkSize := SortedGlyphs.Count - I;
        if ChunkSize > 100 then
          ChunkSize := 100;
        CmapStr := CmapStr +
          AnsiString(IntToStr(ChunkSize)) + ' beginbfchar'#10;
        for J := I to I + ChunkSize - 1 do
        begin
          GlyphId := SortedGlyphs[J];
          // The glyph of a ligature: the text of its sequence
          if (Face.SeqTexts <> nil) and
            Face.SeqTexts.TryGetValue(GlyphId, SeqText) then
            CmapStr := CmapStr +
              '<' + AnsiString(IntToHex(GlyphId, 4)) + '> ' +
              '<' + PdfUtf16Hex(SeqText) + '>'#10
          else
            CmapStr := CmapStr +
              '<' + AnsiString(IntToHex(GlyphId, 4)) + '> ' +
              '<' + CodepointToUtf16Hex(Face.UsedGlyphs[GlyphId]) + '>'#10;
        end;
        CmapStr := CmapStr + 'endbfchar'#10;
        Inc(I, ChunkSize);
      end;
    end;
  finally
    SortedGlyphs.Free;
  end;

  CmapStr := CmapStr +
    'endcmap'#10 +
    'CMapName currentdict /CMap defineresource pop'#10 +
    'end'#10 +
    'end'#10;

  ToUnicode.SetStream(TEncoding.ASCII.GetBytes(string(CmapStr)), True);

  // 6. Type0 (composite font root)
  Type0 := FWriter.AllocObject;
  Face.Type0ObjId := Type0.Id;
  Type0.AddEntry('Type', '/Font');
  Type0.AddEntry('Subtype', '/Type0');
  Type0.AddEntry('BaseFont', '/' + BaseName);
  Type0.AddEntry('Encoding', '/Identity-H');
  Type0.AddEntry('DescendantFonts', '[' + PdfRef(CidFont.Id) + ']');
  Type0.AddEntry('ToUnicode', PdfRef(ToUnicode.Id));

  BuildColorGlyphs(Face);
end;

type
  TPdfAglName = record
    C: Word;
    N: AnsiString;
  end;

const
  // The Adobe Glyph List for New Fonts (AGLFN 1.7) above ASCII, by
  // character: the names viewers know best (aogonek, sacute, Euro...)
  PdfAglNames: array[0..490] of TPdfAglName = (
    (C: $00A1; N: 'exclamdown'),
    (C: $00A2; N: 'cent'),
    (C: $00A3; N: 'sterling'),
    (C: $00A4; N: 'currency'),
    (C: $00A5; N: 'yen'),
    (C: $00A6; N: 'brokenbar'),
    (C: $00A7; N: 'section'),
    (C: $00A8; N: 'dieresis'),
    (C: $00A9; N: 'copyright'),
    (C: $00AA; N: 'ordfeminine'),
    (C: $00AB; N: 'guillemotleft'),
    (C: $00AC; N: 'logicalnot'),
    (C: $00AE; N: 'registered'),
    (C: $00AF; N: 'macron'),
    (C: $00B0; N: 'degree'),
    (C: $00B1; N: 'plusminus'),
    (C: $00B4; N: 'acute'),
    (C: $00B5; N: 'mu'),
    (C: $00B6; N: 'paragraph'),
    (C: $00B7; N: 'periodcentered'),
    (C: $00B8; N: 'cedilla'),
    (C: $00BA; N: 'ordmasculine'),
    (C: $00BB; N: 'guillemotright'),
    (C: $00BC; N: 'onequarter'),
    (C: $00BD; N: 'onehalf'),
    (C: $00BE; N: 'threequarters'),
    (C: $00BF; N: 'questiondown'),
    (C: $00C0; N: 'Agrave'),
    (C: $00C1; N: 'Aacute'),
    (C: $00C2; N: 'Acircumflex'),
    (C: $00C3; N: 'Atilde'),
    (C: $00C4; N: 'Adieresis'),
    (C: $00C5; N: 'Aring'),
    (C: $00C6; N: 'AE'),
    (C: $00C7; N: 'Ccedilla'),
    (C: $00C8; N: 'Egrave'),
    (C: $00C9; N: 'Eacute'),
    (C: $00CA; N: 'Ecircumflex'),
    (C: $00CB; N: 'Edieresis'),
    (C: $00CC; N: 'Igrave'),
    (C: $00CD; N: 'Iacute'),
    (C: $00CE; N: 'Icircumflex'),
    (C: $00CF; N: 'Idieresis'),
    (C: $00D0; N: 'Eth'),
    (C: $00D1; N: 'Ntilde'),
    (C: $00D2; N: 'Ograve'),
    (C: $00D3; N: 'Oacute'),
    (C: $00D4; N: 'Ocircumflex'),
    (C: $00D5; N: 'Otilde'),
    (C: $00D6; N: 'Odieresis'),
    (C: $00D7; N: 'multiply'),
    (C: $00D8; N: 'Oslash'),
    (C: $00D9; N: 'Ugrave'),
    (C: $00DA; N: 'Uacute'),
    (C: $00DB; N: 'Ucircumflex'),
    (C: $00DC; N: 'Udieresis'),
    (C: $00DD; N: 'Yacute'),
    (C: $00DE; N: 'Thorn'),
    (C: $00DF; N: 'germandbls'),
    (C: $00E0; N: 'agrave'),
    (C: $00E1; N: 'aacute'),
    (C: $00E2; N: 'acircumflex'),
    (C: $00E3; N: 'atilde'),
    (C: $00E4; N: 'adieresis'),
    (C: $00E5; N: 'aring'),
    (C: $00E6; N: 'ae'),
    (C: $00E7; N: 'ccedilla'),
    (C: $00E8; N: 'egrave'),
    (C: $00E9; N: 'eacute'),
    (C: $00EA; N: 'ecircumflex'),
    (C: $00EB; N: 'edieresis'),
    (C: $00EC; N: 'igrave'),
    (C: $00ED; N: 'iacute'),
    (C: $00EE; N: 'icircumflex'),
    (C: $00EF; N: 'idieresis'),
    (C: $00F0; N: 'eth'),
    (C: $00F1; N: 'ntilde'),
    (C: $00F2; N: 'ograve'),
    (C: $00F3; N: 'oacute'),
    (C: $00F4; N: 'ocircumflex'),
    (C: $00F5; N: 'otilde'),
    (C: $00F6; N: 'odieresis'),
    (C: $00F7; N: 'divide'),
    (C: $00F8; N: 'oslash'),
    (C: $00F9; N: 'ugrave'),
    (C: $00FA; N: 'uacute'),
    (C: $00FB; N: 'ucircumflex'),
    (C: $00FC; N: 'udieresis'),
    (C: $00FD; N: 'yacute'),
    (C: $00FE; N: 'thorn'),
    (C: $00FF; N: 'ydieresis'),
    (C: $0100; N: 'Amacron'),
    (C: $0101; N: 'amacron'),
    (C: $0102; N: 'Abreve'),
    (C: $0103; N: 'abreve'),
    (C: $0104; N: 'Aogonek'),
    (C: $0105; N: 'aogonek'),
    (C: $0106; N: 'Cacute'),
    (C: $0107; N: 'cacute'),
    (C: $0108; N: 'Ccircumflex'),
    (C: $0109; N: 'ccircumflex'),
    (C: $010A; N: 'Cdotaccent'),
    (C: $010B; N: 'cdotaccent'),
    (C: $010C; N: 'Ccaron'),
    (C: $010D; N: 'ccaron'),
    (C: $010E; N: 'Dcaron'),
    (C: $010F; N: 'dcaron'),
    (C: $0110; N: 'Dcroat'),
    (C: $0111; N: 'dcroat'),
    (C: $0112; N: 'Emacron'),
    (C: $0113; N: 'emacron'),
    (C: $0114; N: 'Ebreve'),
    (C: $0115; N: 'ebreve'),
    (C: $0116; N: 'Edotaccent'),
    (C: $0117; N: 'edotaccent'),
    (C: $0118; N: 'Eogonek'),
    (C: $0119; N: 'eogonek'),
    (C: $011A; N: 'Ecaron'),
    (C: $011B; N: 'ecaron'),
    (C: $011C; N: 'Gcircumflex'),
    (C: $011D; N: 'gcircumflex'),
    (C: $011E; N: 'Gbreve'),
    (C: $011F; N: 'gbreve'),
    (C: $0120; N: 'Gdotaccent'),
    (C: $0121; N: 'gdotaccent'),
    (C: $0124; N: 'Hcircumflex'),
    (C: $0125; N: 'hcircumflex'),
    (C: $0126; N: 'Hbar'),
    (C: $0127; N: 'hbar'),
    (C: $0128; N: 'Itilde'),
    (C: $0129; N: 'itilde'),
    (C: $012A; N: 'Imacron'),
    (C: $012B; N: 'imacron'),
    (C: $012C; N: 'Ibreve'),
    (C: $012D; N: 'ibreve'),
    (C: $012E; N: 'Iogonek'),
    (C: $012F; N: 'iogonek'),
    (C: $0130; N: 'Idotaccent'),
    (C: $0131; N: 'dotlessi'),
    (C: $0132; N: 'IJ'),
    (C: $0133; N: 'ij'),
    (C: $0134; N: 'Jcircumflex'),
    (C: $0135; N: 'jcircumflex'),
    (C: $0138; N: 'kgreenlandic'),
    (C: $0139; N: 'Lacute'),
    (C: $013A; N: 'lacute'),
    (C: $013D; N: 'Lcaron'),
    (C: $013E; N: 'lcaron'),
    (C: $013F; N: 'Ldot'),
    (C: $0140; N: 'ldot'),
    (C: $0141; N: 'Lslash'),
    (C: $0142; N: 'lslash'),
    (C: $0143; N: 'Nacute'),
    (C: $0144; N: 'nacute'),
    (C: $0147; N: 'Ncaron'),
    (C: $0148; N: 'ncaron'),
    (C: $0149; N: 'napostrophe'),
    (C: $014A; N: 'Eng'),
    (C: $014B; N: 'eng'),
    (C: $014C; N: 'Omacron'),
    (C: $014D; N: 'omacron'),
    (C: $014E; N: 'Obreve'),
    (C: $014F; N: 'obreve'),
    (C: $0150; N: 'Ohungarumlaut'),
    (C: $0151; N: 'ohungarumlaut'),
    (C: $0152; N: 'OE'),
    (C: $0153; N: 'oe'),
    (C: $0154; N: 'Racute'),
    (C: $0155; N: 'racute'),
    (C: $0158; N: 'Rcaron'),
    (C: $0159; N: 'rcaron'),
    (C: $015A; N: 'Sacute'),
    (C: $015B; N: 'sacute'),
    (C: $015C; N: 'Scircumflex'),
    (C: $015D; N: 'scircumflex'),
    (C: $015E; N: 'Scedilla'),
    (C: $015F; N: 'scedilla'),
    (C: $0160; N: 'Scaron'),
    (C: $0161; N: 'scaron'),
    (C: $0164; N: 'Tcaron'),
    (C: $0165; N: 'tcaron'),
    (C: $0166; N: 'Tbar'),
    (C: $0167; N: 'tbar'),
    (C: $0168; N: 'Utilde'),
    (C: $0169; N: 'utilde'),
    (C: $016A; N: 'Umacron'),
    (C: $016B; N: 'umacron'),
    (C: $016C; N: 'Ubreve'),
    (C: $016D; N: 'ubreve'),
    (C: $016E; N: 'Uring'),
    (C: $016F; N: 'uring'),
    (C: $0170; N: 'Uhungarumlaut'),
    (C: $0171; N: 'uhungarumlaut'),
    (C: $0172; N: 'Uogonek'),
    (C: $0173; N: 'uogonek'),
    (C: $0174; N: 'Wcircumflex'),
    (C: $0175; N: 'wcircumflex'),
    (C: $0176; N: 'Ycircumflex'),
    (C: $0177; N: 'ycircumflex'),
    (C: $0178; N: 'Ydieresis'),
    (C: $0179; N: 'Zacute'),
    (C: $017A; N: 'zacute'),
    (C: $017B; N: 'Zdotaccent'),
    (C: $017C; N: 'zdotaccent'),
    (C: $017D; N: 'Zcaron'),
    (C: $017E; N: 'zcaron'),
    (C: $017F; N: 'longs'),
    (C: $0192; N: 'florin'),
    (C: $01A0; N: 'Ohorn'),
    (C: $01A1; N: 'ohorn'),
    (C: $01AF; N: 'Uhorn'),
    (C: $01B0; N: 'uhorn'),
    (C: $01E6; N: 'Gcaron'),
    (C: $01E7; N: 'gcaron'),
    (C: $01FA; N: 'Aringacute'),
    (C: $01FB; N: 'aringacute'),
    (C: $01FC; N: 'AEacute'),
    (C: $01FD; N: 'aeacute'),
    (C: $01FE; N: 'Oslashacute'),
    (C: $01FF; N: 'oslashacute'),
    (C: $02C6; N: 'circumflex'),
    (C: $02C7; N: 'caron'),
    (C: $02D8; N: 'breve'),
    (C: $02D9; N: 'dotaccent'),
    (C: $02DA; N: 'ring'),
    (C: $02DB; N: 'ogonek'),
    (C: $02DC; N: 'tilde'),
    (C: $02DD; N: 'hungarumlaut'),
    (C: $0300; N: 'gravecomb'),
    (C: $0301; N: 'acutecomb'),
    (C: $0303; N: 'tildecomb'),
    (C: $0309; N: 'hookabovecomb'),
    (C: $0323; N: 'dotbelowcomb'),
    (C: $0384; N: 'tonos'),
    (C: $0385; N: 'dieresistonos'),
    (C: $0386; N: 'Alphatonos'),
    (C: $0387; N: 'anoteleia'),
    (C: $0388; N: 'Epsilontonos'),
    (C: $0389; N: 'Etatonos'),
    (C: $038A; N: 'Iotatonos'),
    (C: $038C; N: 'Omicrontonos'),
    (C: $038E; N: 'Upsilontonos'),
    (C: $038F; N: 'Omegatonos'),
    (C: $0390; N: 'iotadieresistonos'),
    (C: $0391; N: 'Alpha'),
    (C: $0392; N: 'Beta'),
    (C: $0393; N: 'Gamma'),
    (C: $0395; N: 'Epsilon'),
    (C: $0396; N: 'Zeta'),
    (C: $0397; N: 'Eta'),
    (C: $0398; N: 'Theta'),
    (C: $0399; N: 'Iota'),
    (C: $039A; N: 'Kappa'),
    (C: $039B; N: 'Lambda'),
    (C: $039C; N: 'Mu'),
    (C: $039D; N: 'Nu'),
    (C: $039E; N: 'Xi'),
    (C: $039F; N: 'Omicron'),
    (C: $03A0; N: 'Pi'),
    (C: $03A1; N: 'Rho'),
    (C: $03A3; N: 'Sigma'),
    (C: $03A4; N: 'Tau'),
    (C: $03A5; N: 'Upsilon'),
    (C: $03A6; N: 'Phi'),
    (C: $03A7; N: 'Chi'),
    (C: $03A8; N: 'Psi'),
    (C: $03AA; N: 'Iotadieresis'),
    (C: $03AB; N: 'Upsilondieresis'),
    (C: $03AC; N: 'alphatonos'),
    (C: $03AD; N: 'epsilontonos'),
    (C: $03AE; N: 'etatonos'),
    (C: $03AF; N: 'iotatonos'),
    (C: $03B0; N: 'upsilondieresistonos'),
    (C: $03B1; N: 'alpha'),
    (C: $03B2; N: 'beta'),
    (C: $03B3; N: 'gamma'),
    (C: $03B4; N: 'delta'),
    (C: $03B5; N: 'epsilon'),
    (C: $03B6; N: 'zeta'),
    (C: $03B7; N: 'eta'),
    (C: $03B8; N: 'theta'),
    (C: $03B9; N: 'iota'),
    (C: $03BA; N: 'kappa'),
    (C: $03BB; N: 'lambda'),
    (C: $03BD; N: 'nu'),
    (C: $03BE; N: 'xi'),
    (C: $03BF; N: 'omicron'),
    (C: $03C0; N: 'pi'),
    (C: $03C1; N: 'rho'),
    (C: $03C2; N: 'sigma1'),
    (C: $03C3; N: 'sigma'),
    (C: $03C4; N: 'tau'),
    (C: $03C5; N: 'upsilon'),
    (C: $03C6; N: 'phi'),
    (C: $03C7; N: 'chi'),
    (C: $03C8; N: 'psi'),
    (C: $03C9; N: 'omega'),
    (C: $03CA; N: 'iotadieresis'),
    (C: $03CB; N: 'upsilondieresis'),
    (C: $03CC; N: 'omicrontonos'),
    (C: $03CD; N: 'upsilontonos'),
    (C: $03CE; N: 'omegatonos'),
    (C: $03D1; N: 'theta1'),
    (C: $03D2; N: 'Upsilon1'),
    (C: $03D5; N: 'phi1'),
    (C: $03D6; N: 'omega1'),
    (C: $1E80; N: 'Wgrave'),
    (C: $1E81; N: 'wgrave'),
    (C: $1E82; N: 'Wacute'),
    (C: $1E83; N: 'wacute'),
    (C: $1E84; N: 'Wdieresis'),
    (C: $1E85; N: 'wdieresis'),
    (C: $1EF2; N: 'Ygrave'),
    (C: $1EF3; N: 'ygrave'),
    (C: $2012; N: 'figuredash'),
    (C: $2013; N: 'endash'),
    (C: $2014; N: 'emdash'),
    (C: $2017; N: 'underscoredbl'),
    (C: $2018; N: 'quoteleft'),
    (C: $2019; N: 'quoteright'),
    (C: $201A; N: 'quotesinglbase'),
    (C: $201B; N: 'quotereversed'),
    (C: $201C; N: 'quotedblleft'),
    (C: $201D; N: 'quotedblright'),
    (C: $201E; N: 'quotedblbase'),
    (C: $2020; N: 'dagger'),
    (C: $2021; N: 'daggerdbl'),
    (C: $2022; N: 'bullet'),
    (C: $2024; N: 'onedotenleader'),
    (C: $2025; N: 'twodotenleader'),
    (C: $2026; N: 'ellipsis'),
    (C: $2030; N: 'perthousand'),
    (C: $2032; N: 'minute'),
    (C: $2033; N: 'second'),
    (C: $2039; N: 'guilsinglleft'),
    (C: $203A; N: 'guilsinglright'),
    (C: $203C; N: 'exclamdbl'),
    (C: $2044; N: 'fraction'),
    (C: $20A1; N: 'colonmonetary'),
    (C: $20A3; N: 'franc'),
    (C: $20A4; N: 'lira'),
    (C: $20A7; N: 'peseta'),
    (C: $20AB; N: 'dong'),
    (C: $20AC; N: 'Euro'),
    (C: $2111; N: 'Ifraktur'),
    (C: $2118; N: 'weierstrass'),
    (C: $211C; N: 'Rfraktur'),
    (C: $211E; N: 'prescription'),
    (C: $2122; N: 'trademark'),
    (C: $2126; N: 'Omega'),
    (C: $212E; N: 'estimated'),
    (C: $2135; N: 'aleph'),
    (C: $2153; N: 'onethird'),
    (C: $2154; N: 'twothirds'),
    (C: $215B; N: 'oneeighth'),
    (C: $215C; N: 'threeeighths'),
    (C: $215D; N: 'fiveeighths'),
    (C: $215E; N: 'seveneighths'),
    (C: $2190; N: 'arrowleft'),
    (C: $2191; N: 'arrowup'),
    (C: $2192; N: 'arrowright'),
    (C: $2193; N: 'arrowdown'),
    (C: $2194; N: 'arrowboth'),
    (C: $2195; N: 'arrowupdn'),
    (C: $21A8; N: 'arrowupdnbse'),
    (C: $21B5; N: 'carriagereturn'),
    (C: $21D0; N: 'arrowdblleft'),
    (C: $21D1; N: 'arrowdblup'),
    (C: $21D2; N: 'arrowdblright'),
    (C: $21D3; N: 'arrowdbldown'),
    (C: $21D4; N: 'arrowdblboth'),
    (C: $2200; N: 'universal'),
    (C: $2202; N: 'partialdiff'),
    (C: $2203; N: 'existential'),
    (C: $2205; N: 'emptyset'),
    (C: $2206; N: 'Delta'),
    (C: $2207; N: 'gradient'),
    (C: $2208; N: 'element'),
    (C: $2209; N: 'notelement'),
    (C: $220B; N: 'suchthat'),
    (C: $220F; N: 'product'),
    (C: $2211; N: 'summation'),
    (C: $2212; N: 'minus'),
    (C: $2217; N: 'asteriskmath'),
    (C: $221A; N: 'radical'),
    (C: $221D; N: 'proportional'),
    (C: $221E; N: 'infinity'),
    (C: $221F; N: 'orthogonal'),
    (C: $2220; N: 'angle'),
    (C: $2227; N: 'logicaland'),
    (C: $2228; N: 'logicalor'),
    (C: $2229; N: 'intersection'),
    (C: $222A; N: 'union'),
    (C: $222B; N: 'integral'),
    (C: $2234; N: 'therefore'),
    (C: $223C; N: 'similar'),
    (C: $2245; N: 'congruent'),
    (C: $2248; N: 'approxequal'),
    (C: $2260; N: 'notequal'),
    (C: $2261; N: 'equivalence'),
    (C: $2264; N: 'lessequal'),
    (C: $2265; N: 'greaterequal'),
    (C: $2282; N: 'propersubset'),
    (C: $2283; N: 'propersuperset'),
    (C: $2284; N: 'notsubset'),
    (C: $2286; N: 'reflexsubset'),
    (C: $2287; N: 'reflexsuperset'),
    (C: $2295; N: 'circleplus'),
    (C: $2297; N: 'circlemultiply'),
    (C: $22A5; N: 'perpendicular'),
    (C: $22C5; N: 'dotmath'),
    (C: $2302; N: 'house'),
    (C: $2310; N: 'revlogicalnot'),
    (C: $2320; N: 'integraltp'),
    (C: $2321; N: 'integralbt'),
    (C: $2329; N: 'angleleft'),
    (C: $232A; N: 'angleright'),
    (C: $2500; N: 'SF100000'),
    (C: $2502; N: 'SF110000'),
    (C: $250C; N: 'SF010000'),
    (C: $2510; N: 'SF030000'),
    (C: $2514; N: 'SF020000'),
    (C: $2518; N: 'SF040000'),
    (C: $251C; N: 'SF080000'),
    (C: $2524; N: 'SF090000'),
    (C: $252C; N: 'SF060000'),
    (C: $2534; N: 'SF070000'),
    (C: $253C; N: 'SF050000'),
    (C: $2550; N: 'SF430000'),
    (C: $2551; N: 'SF240000'),
    (C: $2552; N: 'SF510000'),
    (C: $2553; N: 'SF520000'),
    (C: $2554; N: 'SF390000'),
    (C: $2555; N: 'SF220000'),
    (C: $2556; N: 'SF210000'),
    (C: $2557; N: 'SF250000'),
    (C: $2558; N: 'SF500000'),
    (C: $2559; N: 'SF490000'),
    (C: $255A; N: 'SF380000'),
    (C: $255B; N: 'SF280000'),
    (C: $255C; N: 'SF270000'),
    (C: $255D; N: 'SF260000'),
    (C: $255E; N: 'SF360000'),
    (C: $255F; N: 'SF370000'),
    (C: $2560; N: 'SF420000'),
    (C: $2561; N: 'SF190000'),
    (C: $2562; N: 'SF200000'),
    (C: $2563; N: 'SF230000'),
    (C: $2564; N: 'SF470000'),
    (C: $2565; N: 'SF480000'),
    (C: $2566; N: 'SF410000'),
    (C: $2567; N: 'SF450000'),
    (C: $2568; N: 'SF460000'),
    (C: $2569; N: 'SF400000'),
    (C: $256A; N: 'SF540000'),
    (C: $256B; N: 'SF530000'),
    (C: $256C; N: 'SF440000'),
    (C: $2580; N: 'upblock'),
    (C: $2584; N: 'dnblock'),
    (C: $2588; N: 'block'),
    (C: $258C; N: 'lfblock'),
    (C: $2590; N: 'rtblock'),
    (C: $2591; N: 'ltshade'),
    (C: $2592; N: 'shade'),
    (C: $2593; N: 'dkshade'),
    (C: $25A0; N: 'filledbox'),
    (C: $25A1; N: 'H22073'),
    (C: $25AA; N: 'H18543'),
    (C: $25AB; N: 'H18551'),
    (C: $25AC; N: 'filledrect'),
    (C: $25B2; N: 'triagup'),
    (C: $25BA; N: 'triagrt'),
    (C: $25BC; N: 'triagdn'),
    (C: $25C4; N: 'triaglf'),
    (C: $25CA; N: 'lozenge'),
    (C: $25CB; N: 'circle'),
    (C: $25CF; N: 'H18533'),
    (C: $25D8; N: 'invbullet'),
    (C: $25D9; N: 'invcircle'),
    (C: $25E6; N: 'openbullet'),
    (C: $263A; N: 'smileface'),
    (C: $263B; N: 'invsmileface'),
    (C: $263C; N: 'sun'),
    (C: $2640; N: 'female'),
    (C: $2642; N: 'male'),
    (C: $2660; N: 'spade'),
    (C: $2663; N: 'club'),
    (C: $2665; N: 'heart'),
    (C: $2666; N: 'diamond'),
    (C: $266A; N: 'musicalnote'),
    (C: $266B; N: 'musicalnotedbl')
  );

// Glyph name of a character for the /Differences encoding of a not embedded
// font: the standard name (ASCII and the Adobe Glyph List for New Fonts),
// uniXXXX (or uXXXXX) for the rest, which viewers map back to Unicode to
// find the glyph in the installed font. MuPDF (SumatraPDF) finds a glyph of
// its substitute fonts by the standard name only: with uniXXXX for the
// letters of Latin-1 and Latin Extended-A they were left out
function PdfGlyphName(Cp: UInt32): AnsiString;
const
  AsciiNames: array[32..126] of AnsiString = (
    'space', 'exclam', 'quotedbl', 'numbersign', 'dollar', 'percent',
    'ampersand', 'quotesingle', 'parenleft', 'parenright', 'asterisk',
    'plus', 'comma', 'hyphen', 'period', 'slash', 'zero', 'one', 'two',
    'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'colon',
    'semicolon', 'less', 'equal', 'greater', 'question', 'at',
    'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M',
    'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z',
    'bracketleft', 'backslash', 'bracketright', 'asciicircum',
    'underscore', 'grave',
    'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l', 'm',
    'n', 'o', 'p', 'q', 'r', 's', 't', 'u', 'v', 'w', 'x', 'y', 'z',
    'braceleft', 'bar', 'braceright', 'asciitilde');
var
  Lo, Hi, Mid: Integer;
begin
  if (Cp >= 32) and (Cp <= 126) then
    Exit(AsciiNames[Cp]);
  Lo := Low(PdfAglNames);
  Hi := High(PdfAglNames);
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if PdfAglNames[Mid].C = Cp then
      Exit(PdfAglNames[Mid].N)
    else if PdfAglNames[Mid].C < Cp then
      Lo := Mid + 1
    else
      Hi := Mid - 1;
  end;
  if Cp <= $FFFF then
    Result := 'uni' + AnsiString(IntToHex(Cp, 4))
  else
    Result := 'u' + AnsiString(IntToHex(Cp, 5));
end;

// pfeNone: a font descriptor without font file, shared by simple TrueType
// fonts with one-byte codes, 255 characters each, carrying the glyph names,
// the widths used for the layout and a ToUnicode map
procedure TPixiePdfCanvas.BuildSimpleFontObjects(Face: TPixiePdfFontFace);
var
  Descriptor, Font, ToUnicode: TPixiePdfObject;
  BaseName, Diffs, Widths, CmapStr: AnsiString;
  Scale: Single;
  Flags, Page, First, Count, K: Integer;
  Cp: UInt32;
begin
  if Face.Chars.Count = 0 then Exit;
  Scale := 1000.0 / Face.TtFont.UnitsPerEm;
  BaseName := PdfFontBaseName(Face.TtFont, Face.UsedGlyphs, False);

  Descriptor := FWriter.AllocObject;
  Face.DescriptorObjId := Descriptor.Id;
  Flags := 32; // Nonsymbolic
  if Face.TtFont.ItalicAngle <> 0 then
    Flags := Flags or 64; // Italic
  if Face.TtFont.WeightClass >= 700 then
    Flags := Flags or (1 shl 18); // ForceBold
  Descriptor.AddEntry('Type', '/FontDescriptor');
  Descriptor.AddEntry('FontName', '/' + BaseName);
  Descriptor.AddEntry('Flags', AnsiString(IntToStr(Flags)));
  Descriptor.AddEntry('FontBBox', PdfRect(
    Face.TtFont.BBoxXMin * Scale,
    Face.TtFont.BBoxYMin * Scale,
    Face.TtFont.BBoxXMax * Scale,
    Face.TtFont.BBoxYMax * Scale));
  Descriptor.AddEntry('ItalicAngle', PdfFloat(Face.TtFont.ItalicAngle));
  Descriptor.AddEntry('Ascent', PdfFloat(Face.TtFont.Ascent * Scale));
  Descriptor.AddEntry('Descent', PdfFloat(Face.TtFont.Descent * Scale));
  Descriptor.AddEntry('CapHeight',
    PdfFloat(Face.TtFont.CapHeight * Scale));
  Descriptor.AddEntry('StemV', '80');

  for Page := 0 to (Face.Chars.Count - 1) div 255 do
  begin
    First := Page * 255;
    Count := Min(255, Face.Chars.Count - First);
    Diffs := '[1';
    Widths := '[';
    CmapStr :=
      '/CIDInit /ProcSet findresource begin'#10 +
      '12 dict begin'#10 +
      'begincmap'#10 +
      '/CIDSystemInfo'#10 +
      '<< /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def'#10 +
      '/CMapName /Adobe-Identity-UCS def'#10 +
      '/CMapType 2 def'#10 +
      '1 begincodespacerange'#10 +
      '<00> <FF>'#10 +
      'endcodespacerange'#10;
    for K := 0 to Count - 1 do
    begin
      Cp := Face.Chars[First + K];
      Diffs := Diffs + ' /' + PdfGlyphName(Cp);
      Widths := Widths + PdfFloat(Face.TtFont.GetGlyphWidth(
        Face.TtFont.CharToGlyph(Cp)) * Scale) + ' ';
      if K mod 100 = 0 then
        CmapStr := CmapStr + AnsiString(IntToStr(Min(100, Count - K))) +
          ' beginbfchar'#10;
      CmapStr := CmapStr + '<' + AnsiString(IntToHex(K + 1, 2)) + '> <' +
        CodepointToUtf16Hex(Cp) + '>'#10;
      if (K mod 100 = 99) or (K = Count - 1) then
        CmapStr := CmapStr + 'endbfchar'#10;
    end;
    Diffs := Diffs + ']';
    Widths := Widths + ']';
    CmapStr := CmapStr +
      'endcmap'#10 +
      'CMapName currentdict /CMap defineresource pop'#10 +
      'end'#10 +
      'end'#10;

    ToUnicode := FWriter.AllocObject;
    ToUnicode.SetStream(TEncoding.ASCII.GetBytes(string(CmapStr)), True);

    Font := FWriter.AllocObject;
    Font.AddEntry('Type', '/Font');
    Font.AddEntry('Subtype', '/TrueType');
    Font.AddEntry('BaseFont', '/' + BaseName);
    Font.AddEntry('FirstChar', '1');
    Font.AddEntry('LastChar', AnsiString(IntToStr(Count)));
    Font.AddEntry('Widths', Widths);
    Font.AddEntry('FontDescriptor', PdfRef(Descriptor.Id));
    Font.AddEntry('Encoding', '<< /Type /Encoding /BaseEncoding ' +
      '/WinAnsiEncoding /Differences ' + Diffs + ' >>');
    Font.AddEntry('ToUnicode', PdfRef(ToUnicode.Id));
    Face.PageObjIds.Add(Font.Id);
  end;
end;

{$IFDEF FPC}
// Type 3 fonts of the colour bitmap glyphs of a font, 255 characters each:
// each glyph draws the PNG image of the font (only the glyphs used), placed
// and scaled as FreeType and cairo place the bitmap of the strike, with
// the advance of the font; a ToUnicode map keeps the text
procedure TPixiePdfCanvas.BuildBitmapFontObjects(Face: TPixiePdfFontFace);
var
  Font, ToUnicode, Proc, Descriptor: TPixiePdfObject;
  Images: TDictionary<UInt16, TPixieImageHandle>;
  Img: TPixieImageHandle;
  Diffs, Widths, CmapStr, Procs, XObjs, Ops, Name, BaseName: AnsiString;
  Scale, K2, Adv, BL, BB, BR, BT: Single;
  Page, First, Count, K, Ppem, L, T, W, H, NEnt: Integer;
  Ent: AnsiString;
  HasBox: Boolean;
  Cp: UInt32;
  G: UInt16;
  Png: TBytes;
  SeqText: string;
begin
  if Face.Chars.Count = 0 then Exit;
  Scale := 1000.0 / Face.TtFont.UnitsPerEm;
  BaseName := PdfFontBaseName(Face.TtFont, Face.UsedGlyphs, False);
  Images := TDictionary<UInt16, TPixieImageHandle>.Create;
  try
    for Page := 0 to (Face.Chars.Count - 1) div 255 do
    begin
      First := Page * 255;
      Count := Min(255, Face.Chars.Count - First);
      // Code 0: a glyph of no ink half an em wide, never drawn. Poppler
      // (Evince, Okular) guesses the size of the glyphs of a Type 3 font
      // from the width of its first glyph, taken for half an em: from an
      // emoji (1.25 em) it took the text 2.5 times as large, whose box
      // went over the row above and put the emoji of a row in other lines
      Proc := FWriter.AllocObject;
      Proc.SetStream(TEncoding.ASCII.GetBytes('500 0 0 0 0 0 d1'#10), True);
      Diffs := '[0 /g0';
      Widths := '[500 ';
      Procs := '<< /g0 ' + PdfRef(Proc.Id);
      XObjs := '<<';
      HasBox := False;
      BL := 0; BB := 0; BR := 0; BT := 0;
      CmapStr :=
        '/CIDInit /ProcSet findresource begin'#10 +
        '12 dict begin'#10 +
        'begincmap'#10 +
        '/CIDSystemInfo'#10 +
        '<< /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def'#10 +
        '/CMapName /Adobe-Identity-UCS def'#10 +
        '/CMapType 2 def'#10 +
        '1 begincodespacerange'#10 +
        '<00> <FF>'#10 +
        'endcodespacerange'#10;
      Ent := '';
      NEnt := 0;
      for K := 0 to Count - 1 do
      begin
        Cp := Face.Chars[First + K];
        if Cp and PdfGlyphCode <> 0 then
          G := Cp and $FFFF
        else
          G := Face.TtFont.CharToGlyph(Cp);
        Name := 'g' + AnsiString(IntToStr(K + 1));
        Adv := Face.TtFont.GetGlyphWidth(G) * Scale;
        Diffs := Diffs + ' /' + Name;
        Widths := Widths + PdfFloat(Adv) + ' ';
        // d0: the glyph has its own colours
        Ops := PdfFloat(Adv) + ' 0 d0'#10;
        if not Images.TryGetValue(G, Img) then
        begin
          Img := 0;
          if Face.TtFont.GetColorBitmap(G, Png, Ppem, L, T, W, H) then
            Img := LoadImageFPImage(Png);
          Images.Add(G, Img);
        end;
        if (Img <> 0) and Face.TtFont.GetColorBitmap(G, Png, Ppem, L, T, W,
          H) then
        begin
          // Strike pixels to glyph space (1000 units per em)
          K2 := 1000.0 / Ppem;
          Ops := Ops + 'q ' + PdfFloat(W * K2) + ' 0 0 ' + PdfFloat(H * K2) +
            ' ' + PdfFloat(L * K2) + ' ' + PdfFloat((T - H) * K2) +
            ' cm /' + TPixiePdfImageInfo(Img).PdfName + ' Do Q'#10;
          if Pos('/' + TPixiePdfImageInfo(Img).PdfName + ' ', XObjs) = 0 then
            XObjs := XObjs + ' /' + TPixiePdfImageInfo(Img).PdfName + ' ' +
              PdfRef(TPixiePdfImageInfo(Img).ObjId) + ' ';
          if not HasBox then
          begin
            BL := L * K2; BB := (T - H) * K2; BR := (L + W) * K2; BT := T * K2;
            HasBox := True;
          end
          else
          begin
            BL := Min(BL, L * K2); BB := Min(BB, (T - H) * K2);
            BR := Max(BR, (L + W) * K2); BT := Max(BT, T * K2);
          end;
        end;
        Proc := FWriter.AllocObject;
        Proc.SetStream(TEncoding.ASCII.GetBytes(string(Ops)), True);
        Procs := Procs + ' /' + Name + ' ' + PdfRef(Proc.Id);
        // The text of a glyph of a sequence is its ActualText, or the
        // sequence for the glyph of a ligature
        if Cp and PdfGlyphCode = 0 then
        begin
          Ent := Ent + '<' + AnsiString(IntToHex(K + 1, 2)) + '> <' +
            CodepointToUtf16Hex(Cp) + '>'#10;
          Inc(NEnt);
        end
        else if (Face.SeqTexts <> nil) and
          Face.SeqTexts.TryGetValue(Cp, SeqText) then
        begin
          Ent := Ent + '<' + AnsiString(IntToHex(K + 1, 2)) + '> <' +
            PdfUtf16Hex(SeqText) + '>'#10;
          Inc(NEnt);
        end;
        if (NEnt = 100) or ((K = Count - 1) and (NEnt > 0)) then
        begin
          CmapStr := CmapStr + AnsiString(IntToStr(NEnt)) +
            ' beginbfchar'#10 + Ent + 'endbfchar'#10;
          Ent := '';
          NEnt := 0;
        end;
      end;
      Diffs := Diffs + ']';
      Widths := Widths + ']';
      Procs := Procs + ' >>';
      XObjs := XObjs + '>>';
      CmapStr := CmapStr +
        'endcmap'#10 +
        'CMapName currentdict /CMap defineresource pop'#10 +
        'end'#10 +
        'end'#10;

      ToUnicode := FWriter.AllocObject;
      ToUnicode.SetStream(TEncoding.ASCII.GetBytes(string(CmapStr)), True);

      // The name of the font, for viewers and tools (symbolic: own glyphs)
      Descriptor := FWriter.AllocObject;
      Descriptor.AddEntry('Type', '/FontDescriptor');
      Descriptor.AddEntry('FontName', '/' + BaseName);
      Descriptor.AddEntry('Flags', '4');
      Descriptor.AddEntry('FontBBox', PdfRect(BL, BB, BR, BT));
      Descriptor.AddEntry('ItalicAngle', '0');

      Font := FWriter.AllocObject;
      Font.AddEntry('Type', '/Font');
      Font.AddEntry('Subtype', '/Type3');
      Font.AddEntry('Name', '/' + BaseName);
      Font.AddEntry('FontDescriptor', PdfRef(Descriptor.Id));
      Font.AddEntry('FontBBox', PdfRect(BL, BB, BR, BT));
      Font.AddEntry('FontMatrix', '[0.001 0 0 0.001 0 0]');
      Font.AddEntry('CharProcs', Procs);
      Font.AddEntry('Encoding', '<< /Type /Encoding /Differences ' + Diffs +
        ' >>');
      Font.AddEntry('FirstChar', '0');
      Font.AddEntry('LastChar', AnsiString(IntToStr(Count)));
      Font.AddEntry('Widths', Widths);
      Font.AddEntry('Resources', '<< /XObject ' + XObjs + ' >>');
      Font.AddEntry('ToUnicode', PdfRef(ToUnicode.Id));
      Face.PageObjIds.Add(Font.Id);
    end;
  finally
    Images.Free;
  end;
end;
{$ENDIF}

procedure TPixiePdfCanvas.FinalizeFonts;
var
  I: Integer;
begin
  for I := 0 to FFaces.Count - 1 do
    BuildFontObjects(FFaces[I]);
end;

// PDF string of a URI: UTF-8 with bytes outside printable ASCII
// percent-encoded, as URIs in link actions are 7-bit ASCII
function PdfUriString(const Url: string): AnsiString;
const
  HexDigits: array[0..15] of AnsiChar = '0123456789ABCDEF';
var
  U8: RawByteString;
  I: Integer;
  B: Byte;
begin
  {$IFDEF FPC}
  U8 := RawByteString(Url);
  {$ELSE}
  U8 := UTF8Encode(Url);
  {$ENDIF}
  Result := '(';
  for I := 1 to Length(U8) do
  begin
    B := Ord(U8[I]);
    if (B <= 32) or (B >= 127) then
      Result := Result + '%' + HexDigits[B shr 4] + HexDigits[B and 15]
    else if AnsiChar(B) in ['(', ')', '\'] then
      Result := Result + '\' + AnsiChar(B)
    else
      Result := Result + AnsiChar(B);
  end;
  Result := Result + ')';
end;

// Link annotations, listed in /Annots of their pages. A '#name' link goes
// to the element with that id or name; '#' and '#top' without such an
// element go to the start of the document, as in browsers; a link to a
// missing target is not written.
procedure TPixiePdfCanvas.FinalizeLinks;
var
  I, J: Integer;
  Link: TPixiePdfLinkInfo;
  Annot: TPixiePdfObject;
  Annots, Dest: AnsiString;
  Name: string;
  Target: TPixiePdfLinkTarget;
begin
  for I := 0 to FAllPages.Count - 1 do
  begin
    Annots := '';
    for J := 0 to FLinks.Count - 1 do
    begin
      Link := FLinks[J];
      if Link.Page <> FAllPages[I] then
        Continue;
      Dest := '';
      if Link.Url[1] = '#' then
      begin
        Name := Copy(Link.Url, 2, MaxInt);
        if FLinkTargets.TryGetValue(Name, Target) then
          Dest := '[' + PdfRef(Target.Page.Id) + ' /XYZ ' +
            PdfFloat(Target.X) + ' ' + PdfFloat(Target.Y) + ' null]'
        else if (Name = '') or (LowerCase(Name) = 'top') then
          Dest := '[' + PdfRef(FAllPages[0].Id) + ' /Fit]'
        else
          Continue;
      end;
      Annot := FWriter.AllocObject;
      Annot.AddEntry('Type', '/Annot');
      Annot.AddEntry('Subtype', '/Link');
      Annot.AddEntry('Rect', PdfRect(Link.X1, Link.Y1, Link.X2, Link.Y2));
      Annot.AddEntry('Border', '[0 0 0]');
      if Dest <> '' then
        Annot.AddEntry('Dest', Dest)
      else
        Annot.AddEntry('A', '<< /S /URI /URI ' + PdfUriString(Link.Url) +
          ' >>');
      Annots := Annots + PdfRef(Annot.Id) + ' ';
    end;
    if Annots <> '' then
      FAllPages[I].SetEntry('Annots', '[' + Annots + ']');
  end;
end;

procedure TPixiePdfCanvas.FinalizePageResources;
var
  I, J: Integer;
  FontsDict, XObjDict: AnsiString;
begin
  // Build font resource dictionary string
  FontsDict := '<< ';
  for I := 0 to FFaces.Count - 1 do
  begin
    if FFaces[I].Type0ObjId <> 0 then
      FontsDict := FontsDict + '/' + FFaces[I].PdfName + ' ' +
        PdfRef(FFaces[I].Type0ObjId) + ' ';
    for J := 0 to FFaces[I].PageObjIds.Count - 1 do
      FontsDict := FontsDict + '/' + FacePageName(FFaces[I], J) + ' ' +
        PdfRef(FFaces[I].PageObjIds[J]) + ' ';
  end;
  FontsDict := FontsDict + '>>';
  FResourceFonts := FontsDict;

  // Build XObject dictionary for images
  XObjDict := '<< ';
  for I := 0 to FImages.Count - 1 do
    XObjDict := XObjDict + '/' + FImages[I].PdfName + ' ' +
      PdfRef(FImages[I].ObjId) + ' ';
  XObjDict := XObjDict + '>>';
  FResourceXObjects := XObjDict;
end;

// ---------------------------------------------------------------------------
// Page management
// ---------------------------------------------------------------------------

procedure TPixiePdfCanvas.BeginPage(PageWidth, PageHeight: Single);
begin
  FPageHeight := PageHeight;
  FContentStream.Size := 0;
  FCurrentPage := FWriter.AllocPage(PageWidth, PageHeight);
  FAllPages.Add(FCurrentPage);
  FHasTextBand := False;
  FStateLevel := 0;
  FMatrixLevel := -1;
end;

procedure TPixiePdfCanvas.SetTextBand(Top, Bottom: Single);
begin
  FTextBandTop := Top;
  FTextBandBottom := Bottom;
  FHasTextBand := True;
end;

procedure TPixiePdfCanvas.EndPage;
var
  ContentObj: TPixiePdfObject;
  Buf: TBytes;
begin
  // Create content stream object
  ContentObj := FWriter.AllocObject;
  SetLength(Buf, FContentStream.Size);
  if FContentStream.Size > 0 then
  begin
    FContentStream.Position := 0;
    FContentStream.Read(Buf[0], Length(Buf));
  end;
  ContentObj.SetStream(Buf, True);

  FCurrentPage.AddEntry('Contents', PdfRef(ContentObj.Id));

  // Resources will be finalized later when all fonts are known
  // Store the page for later resource assignment
end;

// ---------------------------------------------------------------------------
// TPixieCanvas overrides
// ---------------------------------------------------------------------------

procedure TPixiePdfCanvas.BeginPaint(DC: PtrUInt);
begin
  // No-op for PDF
end;

procedure TPixiePdfCanvas.EndPaint;
var
  I: Integer;
  ResStr: AnsiString;
begin
  // Finalize all font objects and assign resources to pages
  FinalizeFonts;
  FinalizeLinks;
  FinalizePageResources;

  // Build combined resource string
  ResStr := '<< /Font ' + FResourceFonts +
    ' /XObject ' + FResourceXObjects;
  if FResourceExtGState <> '' then
    ResStr := ResStr + ' /ExtGState << ' + FResourceExtGState + ' >>';
  if FResourceShading <> '' then
    ResStr := ResStr + ' /Shading << ' + FResourceShading + ' >>';
  ResStr := ResStr + ' >>';

  // Set resources on all pages
  for I := 0 to FAllPages.Count - 1 do
    FAllPages[I].SetEntry('Resources', ResStr);
end;

procedure TPixiePdfCanvas.SaveState;
begin
  Inc(FStateLevel);
  EmitLn('q');
end;

procedure TPixiePdfCanvas.RestoreState;
begin
  Dec(FStateLevel);
  // The matrix went with the state it was set in
  if FStateLevel < FMatrixLevel then
    FMatrixLevel := -1;
  EmitLn('Q');
end;

procedure TPixiePdfCanvas.PushOpacity(AOpacity: Single);
var
  GsName: AnsiString;
  GsObj: TPixiePdfObject;
  Effective: Single;
begin
  // Compose with parent opacity
  if (FOpacityTop >= 0) and (FOpacityTop <= High(FOpacityStack)) then
    Effective := AOpacity * FOpacityStack[FOpacityTop]
  else
    Effective := AOpacity;

  Inc(FOpacityTop);
  if FOpacityTop <= High(FOpacityStack) then
    FOpacityStack[FOpacityTop] := Effective;

  // Create ExtGState object
  GsObj := FWriter.AllocObject;
  GsObj.AddEntry('Type', '/ExtGState');
  GsObj.AddEntry('ca', PdfFloat(Effective));
  GsObj.AddEntry('CA', PdfFloat(Effective));

  GsName := AllocGsName;
  FResourceExtGState := FResourceExtGState + '/' + GsName + ' ' +
    PdfRef(GsObj.Id) + ' ';

  Inc(FStateLevel);
  EmitLn('q');
  EmitLn('/' + GsName + ' gs');
end;

procedure TPixiePdfCanvas.PopOpacity;
begin
  if FOpacityTop >= 0 then
    Dec(FOpacityTop);
  Dec(FStateLevel);
  if FStateLevel < FMatrixLevel then
    FMatrixLevel := -1;
  EmitLn('Q');
end;

procedure TPixiePdfCanvas.SetClipRect(const R: TPixiePosition;
  const Radius: TPixieBorderRadiuses);
var
  HasR: Boolean;
  PX, PY, PW, PH: Single;
begin
  HasR := (Radius.TopLeftX > 0) or (Radius.TopLeftY > 0) or
          (Radius.TopRightX > 0) or (Radius.TopRightY > 0) or
          (Radius.BottomRightX > 0) or (Radius.BottomRightY > 0) or
          (Radius.BottomLeftX > 0) or (Radius.BottomLeftY > 0);

  if HasR then
  begin
    BuildRoundedRectPath(R.X, R.Y, R.Width, R.Height, Radius);
    EmitLn('W n');
  end
  else
  begin
    PX := PxToPt(R.X);
    PY := PxToY(R.Y + R.Height);
    PW := PxToPt(R.Width);
    PH := PxToPt(R.Height);
    EmitLn(PdfFloat(PX) + ' ' + PdfFloat(PY) + ' ' +
           PdfFloat(PW) + ' ' + PdfFloat(PH) + ' re W n');
  end;
end;

procedure TPixiePdfCanvas.FillRect(X, Y, W, H: Single;
  Color: TPixieWebColor);
var
  PX, PY, PW, PH: Single;
begin
  if Color.Alpha = 0 then Exit;
  PX := PxToPt(X);
  PY := PxToY(Y + H);
  PW := PxToPt(W);
  PH := PxToPt(H);
  if Color.Alpha < 255 then
    PushOpacity(Color.Alpha / 255.0);
  SetPdfColor(Color, True);
  EmitLn(PdfFloat(PX) + ' ' + PdfFloat(PY) + ' ' +
         PdfFloat(PW) + ' ' + PdfFloat(PH) + ' re f');
  if Color.Alpha < 255 then
    PopOpacity;
end;

procedure TPixiePdfCanvas.FillRoundedRect(X, Y, W, H: Single;
  const Radius: TPixieBorderRadiuses; Color: TPixieWebColor);
var
  HasR: Boolean;
begin
  if Color.Alpha = 0 then Exit;

  HasR := (Radius.TopLeftX > 0) or (Radius.TopLeftY > 0) or
          (Radius.TopRightX > 0) or (Radius.TopRightY > 0) or
          (Radius.BottomRightX > 0) or (Radius.BottomRightY > 0) or
          (Radius.BottomLeftX > 0) or (Radius.BottomLeftY > 0);

  if HasR then
  begin
    if Color.Alpha < 255 then
      PushOpacity(Color.Alpha / 255.0);
    SetPdfColor(Color, True);
    BuildRoundedRectPath(X, Y, W, H, Radius);
    EmitLn('f');
    if Color.Alpha < 255 then
      PopOpacity;
  end
  else
    FillRect(X, Y, W, H, Color);
end;

procedure TPixiePdfCanvas.FillLinearGradient(X, Y, W, H: Single;
  const Radius: TPixieBorderRadiuses;
  const Gradient: TPixieLinearGradientLayer);
var
  ColorFunc, ShadingObj: TPixiePdfObject;
  ShName: AnsiString;
  X0, Y0, X1, Y1: Single;
  I: Integer;
  AvgAlpha: Single;
  GsObj: TPixiePdfObject;
  GsName: AnsiString;
begin
  if Gradient.ColorPoints.Count < 2 then Exit;

  ColorFunc := BuildColorFunction(Gradient.ColorPoints);
  if ColorFunc = nil then Exit;

  // Convert gradient endpoints from px to PDF pt
  X0 := PxToPt(Gradient.StartPt.X);
  Y0 := PxToY(Gradient.StartPt.Y);
  X1 := PxToPt(Gradient.EndPt.X);
  Y1 := PxToY(Gradient.EndPt.Y);

  // Create shading object (Type 2 = axial)
  ShadingObj := FWriter.AllocObject;
  ShadingObj.AddEntry('ShadingType', '2');
  ShadingObj.AddEntry('ColorSpace', '/DeviceRGB');
  ShadingObj.AddEntry('Coords', '[' + PdfFloat(X0) + ' ' + PdfFloat(Y0) +
    ' ' + PdfFloat(X1) + ' ' + PdfFloat(Y1) + ']');
  ShadingObj.AddEntry('Function', PdfRef(ColorFunc.Id));
  ShadingObj.AddEntry('Extend', '[true true]');

  ShName := AllocShadingName;
  FResourceShading := FResourceShading + '/' + ShName + ' ' +
    PdfRef(ShadingObj.Id) + ' ';

  // Check average alpha for opacity
  AvgAlpha := 0;
  for I := 0 to Gradient.ColorPoints.Count - 1 do
    AvgAlpha := AvgAlpha + Gradient.ColorPoints[I].Color.Alpha;
  if Gradient.ColorPoints.Count > 0 then
    AvgAlpha := AvgAlpha / Gradient.ColorPoints.Count / 255.0;

  EmitLn('q');

  // Apply opacity if needed
  if AvgAlpha < 1.0 then
  begin
    GsObj := FWriter.AllocObject;
    GsObj.AddEntry('Type', '/ExtGState');
    GsObj.AddEntry('ca', PdfFloat(AvgAlpha));
    GsObj.AddEntry('CA', PdfFloat(AvgAlpha));
    GsName := AllocGsName;
    FResourceExtGState := FResourceExtGState + '/' + GsName + ' ' +
      PdfRef(GsObj.Id) + ' ';
    EmitLn('/' + GsName + ' gs');
  end;

  // Clip to the box
  EmitClipPath(X, Y, W, H, Radius);

  // Paint shading
  EmitLn('/' + ShName + ' sh');
  EmitLn('Q');
end;

procedure TPixiePdfCanvas.FillRadialGradient(X, Y, W, H: Single;
  const Radius: TPixieBorderRadiuses;
  const Gradient: TPixieRadialGradientLayer);
var
  ColorFunc, ShadingObj: TPixiePdfObject;
  ShName: AnsiString;
  CX, CY, MaxR, ScaleX, ScaleY: Single;
  I: Integer;
  AvgAlpha: Single;
  GsObj: TPixiePdfObject;
  GsName: AnsiString;
  IsEllipse: Boolean;
begin
  if Gradient.ColorPoints.Count < 2 then Exit;

  ColorFunc := BuildColorFunction(Gradient.ColorPoints);
  if ColorFunc = nil then Exit;

  // Determine if elliptical
  IsEllipse := Abs(Gradient.Radius.X - Gradient.Radius.Y) > 0.01;

  if IsEllipse then
  begin
    // Use the larger radius for the circle shading, then scale via CTM
    MaxR := Max(PxToPt(Gradient.Radius.X), PxToPt(Gradient.Radius.Y));
    ScaleX := PxToPt(Gradient.Radius.X) / MaxR;
    ScaleY := PxToPt(Gradient.Radius.Y) / MaxR;
    // Shading centre must be pre-divided by the scale so it maps correctly
    CX := PxToPt(Gradient.Position.X) / ScaleX;
    CY := PxToY(Gradient.Position.Y) / ScaleY;
  end
  else
  begin
    MaxR := PxToPt(Gradient.Radius.X);
    CX := PxToPt(Gradient.Position.X);
    CY := PxToY(Gradient.Position.Y);
    ScaleX := 1;
    ScaleY := 1;
  end;

  // Create shading object (Type 3 = radial)
  ShadingObj := FWriter.AllocObject;
  ShadingObj.AddEntry('ShadingType', '3');
  ShadingObj.AddEntry('ColorSpace', '/DeviceRGB');
  ShadingObj.AddEntry('Coords', '[' + PdfFloat(CX) + ' ' + PdfFloat(CY) +
    ' 0 ' + PdfFloat(CX) + ' ' + PdfFloat(CY) + ' ' +
    PdfFloat(MaxR) + ']');
  ShadingObj.AddEntry('Function', PdfRef(ColorFunc.Id));
  ShadingObj.AddEntry('Extend', '[true true]');

  ShName := AllocShadingName;
  FResourceShading := FResourceShading + '/' + ShName + ' ' +
    PdfRef(ShadingObj.Id) + ' ';

  // Check average alpha
  AvgAlpha := 0;
  for I := 0 to Gradient.ColorPoints.Count - 1 do
    AvgAlpha := AvgAlpha + Gradient.ColorPoints[I].Color.Alpha;
  if Gradient.ColorPoints.Count > 0 then
    AvgAlpha := AvgAlpha / Gradient.ColorPoints.Count / 255.0;

  EmitLn('q');

  // Apply opacity if needed
  if AvgAlpha < 1.0 then
  begin
    GsObj := FWriter.AllocObject;
    GsObj.AddEntry('Type', '/ExtGState');
    GsObj.AddEntry('ca', PdfFloat(AvgAlpha));
    GsObj.AddEntry('CA', PdfFloat(AvgAlpha));
    GsName := AllocGsName;
    FResourceExtGState := FResourceExtGState + '/' + GsName + ' ' +
      PdfRef(GsObj.Id) + ' ';
    EmitLn('/' + GsName + ' gs');
  end;

  // Clip to the box
  EmitClipPath(X, Y, W, H, Radius);

  // Apply elliptical CTM if needed
  if IsEllipse then
    EmitLn(PdfFloat(ScaleX) + ' 0 0 ' + PdfFloat(ScaleY) + ' 0 0 cm');

  // Paint shading
  EmitLn('/' + ShName + ' sh');
  EmitLn('Q');
end;

procedure TPixiePdfCanvas.FillConicGradient(X, Y, W, H: Single;
  const Radius: TPixieBorderRadiuses;
  const Gradient: TPixieConicGradientLayer);
var
  C: TPixieWebColor;
begin
  // Simplified: fill with first color
  if Gradient.ColorPoints.Count > 0 then
  begin
    C := Gradient.ColorPoints[0].Color;
    FillRoundedRect(X, Y, W, H, Radius, C);
  end;
end;

// ---------------------------------------------------------------------------
// Borders
// ---------------------------------------------------------------------------

procedure TPixiePdfCanvas.DrawBorders(const Borders: TPixieBorders;
  const Pos: TPixiePosition; IsRoot: Boolean);

  procedure DrawSideLines(const Border: TPixieBorder;
    X1, Y1, X2, Y2: Single);
  var
    PX1, PY1, PX2, PY2, PW, LineW, Len, Nx, Ny, Offset: Single;
  begin
    // Double: two lines of a third of the width with a third between
    // them, as the canvases of the view draw it
    if Border.Style = bsDouble then
    begin
      LineW := Border.Width / 3;
      if LineW < 1 then
        LineW := 1;
      Len := Sqrt(Sqr(X2 - X1) + Sqr(Y2 - Y1));
      if Len < 0.001 then Exit;
      Nx := -(Y2 - Y1) / Len;
      Ny := (X2 - X1) / Len;
      Offset := Border.Width / 2 - LineW / 2;
      SetPdfColor(Border.Color, False);
      EmitLn(PdfFloat(PxToPt(LineW)) + ' w');
      EmitLn('[] 0 d');
      EmitLn(PdfFloat(PxToPt(X1 - Nx * Offset)) + ' ' +
        PdfFloat(PxToY(Y1 - Ny * Offset)) + ' m ' +
        PdfFloat(PxToPt(X2 - Nx * Offset)) + ' ' +
        PdfFloat(PxToY(Y2 - Ny * Offset)) + ' l S');
      EmitLn(PdfFloat(PxToPt(X1 + Nx * Offset)) + ' ' +
        PdfFloat(PxToY(Y1 + Ny * Offset)) + ' m ' +
        PdfFloat(PxToPt(X2 + Nx * Offset)) + ' ' +
        PdfFloat(PxToY(Y2 + Ny * Offset)) + ' l S');
      Exit;
    end;

    PW := PxToPt(Border.Width);
    PX1 := PxToPt(X1);
    PY1 := PxToY(Y1);
    PX2 := PxToPt(X2);
    PY2 := PxToY(Y2);

    SetPdfColor(Border.Color, False);
    EmitLn(PdfFloat(PW) + ' w');

    // Dash pattern and line cap
    case Border.Style of
      bsDotted:
      begin
        EmitLn('1 J'); // round cap for round dots
        EmitLn('[0 ' + PdfFloat(PW * 2) + '] 0 d');
      end;
      bsDashed:
        EmitLn('[' + PdfFloat(PW * 3) + ' ' + PdfFloat(PW * 3) + '] 0 d');
    else
      EmitLn('[] 0 d');
    end;

    EmitLn(PdfFloat(PX1) + ' ' + PdfFloat(PY1) + ' m ' +
           PdfFloat(PX2) + ' ' + PdfFloat(PY2) + ' l S');

    // Reset line cap if changed
    if Border.Style = bsDotted then
      EmitLn('0 J');
  end;

  procedure DrawSide(const Border: TPixieBorder;
    X1, Y1, X2, Y2: Single);
  begin
    if (Border.Width <= 0) or (Border.Style = bsNone) or
       (Border.Style = bsHidden) or (Border.Color.Alpha = 0) then Exit;
    if Border.Color.Alpha < 255 then
      PushOpacity(Border.Color.Alpha / 255.0);
    try
      DrawSideLines(Border, X1, Y1, X2, Y2);
    finally
      if Border.Color.Alpha < 255 then
        PopOpacity;
    end;
  end;

  // Filled sides (solid and the 3D styles) as areas meeting on the
  // diagonals of the corners, as in the view
  procedure FillAreas(const Fills: TPixieBorderFills);
  var
    G, I, K: Integer;
    A: Byte;
  begin
    for G := 0 to Fills.Count - 1 do
    begin
      A := Fills.Groups[G].Color.Alpha;
      if A = 0 then Continue;
      if A < 255 then
        PushOpacity(A / 255.0);
      SetPdfColor(Fills.Groups[G].Color, True);
      for I := 0 to Fills.Groups[G].Count - 1 do
      begin
        EmitLn(PdfFloat(PxToPt(Fills.Groups[G].Quads[I][0].X)) + ' ' +
          PdfFloat(PxToY(Fills.Groups[G].Quads[I][0].Y)) + ' m');
        for K := 1 to 3 do
          EmitLn(PdfFloat(PxToPt(Fills.Groups[G].Quads[I][K].X)) + ' ' +
            PdfFloat(PxToY(Fills.Groups[G].Quads[I][K].Y)) + ' l');
        EmitLn('h');
      end;
      EmitLn('f');
      if A < 255 then
        PopOpacity;
    end;
  end;

var
  X, Y, W, H: Single;
  HasR: Boolean;
  PW: Single;
  EL, ET, ER, EB, WL, WT, WR, WB: Double;
  Fills: TPixieBorderFills;
  OneColor: Boolean;
begin
  if not Borders.IsVisible then Exit;

  X := Pos.X;
  Y := Pos.Y;
  W := Pos.Width;
  H := Pos.Height;

  HasR := (Borders.Radius.TopLeftX > 0) or (Borders.Radius.TopLeftY > 0) or
          (Borders.Radius.TopRightX > 0) or (Borders.Radius.TopRightY > 0) or
          (Borders.Radius.BottomRightX > 0) or (Borders.Radius.BottomRightY > 0) or
          (Borders.Radius.BottomLeftX > 0) or (Borders.Radius.BottomLeftY > 0);

  if HasR then
  begin
    // Stroke a rounded rect path using the top border's style
    if (Borders.Top.Width > 0) and (Borders.Top.Style <> bsNone) and
       (Borders.Top.Style <> bsHidden) and (Borders.Top.Color.Alpha > 0) then
    begin
      if Borders.Top.Color.Alpha < 255 then
        PushOpacity(Borders.Top.Color.Alpha / 255.0);
      PW := PxToPt(Borders.Top.Width);
      SetPdfColor(Borders.Top.Color, False);
      EmitLn(PdfFloat(PW) + ' w');
      case Borders.Top.Style of
        bsDotted:
        begin
          EmitLn('1 J');
          EmitLn('[0 ' + PdfFloat(PW * 2) + '] 0 d');
        end;
        bsDashed:
          EmitLn('[' + PdfFloat(PW * 3) + ' ' + PdfFloat(PW * 3) + '] 0 d');
      else
        EmitLn('[] 0 d');
      end;
      BuildRoundedRectPath(X, Y, W, H, Borders.Radius);
      EmitLn('S');
      if Borders.Top.Style = bsDotted then
        EmitLn('0 J');
      if Borders.Top.Color.Alpha < 255 then
        PopOpacity;
    end;
    Exit;
  end;

  PixieBorderBox(Borders, X, Y, W, H, False, 1, 1, 0, 0,
    EL, ET, ER, EB, WL, WT, WR, WB);
  PixieBorderFills(Borders, EL, ET, ER, EB, WL, WT, WR, WB, Fills);
  // Sides of one opaque colour look the same as lines, and some readers
  // (PDFium) draw thin filled areas wider than lines: they stay lines
  OneColor := (Fills.Count = 1) and (Fills.Groups[0].Color.Alpha = 255);
  if not OneColor then
    FillAreas(Fills);
  // Dotted, dashed and double sides are lines in any case
  if OneColor or not PixieBorderIsFilled(Borders.Top) then
    DrawSide(Borders.Top,
      X, Y + Borders.Top.Width / 2,
      X + W, Y + Borders.Top.Width / 2);
  if OneColor or not PixieBorderIsFilled(Borders.Right) then
    DrawSide(Borders.Right,
      X + W - Borders.Right.Width / 2, Y,
      X + W - Borders.Right.Width / 2, Y + H);
  if OneColor or not PixieBorderIsFilled(Borders.Bottom) then
    DrawSide(Borders.Bottom,
      X, Y + H - Borders.Bottom.Width / 2,
      X + W, Y + H - Borders.Bottom.Width / 2);
  if OneColor or not PixieBorderIsFilled(Borders.Left) then
    DrawSide(Borders.Left,
      X + Borders.Left.Width / 2, Y,
      X + Borders.Left.Width / 2, Y + H);
end;

// ---------------------------------------------------------------------------
// Font creation and text
// ---------------------------------------------------------------------------

function TPixiePdfCanvas.InstallFontFromMemory(Data: Pointer; Size: Integer;
  out Handle: PtrUInt): Boolean;
var
  Stream: TMemoryStream;
  TtFont: TPixieTrueTypeFont;
  Entry: TPixiePdfInstalledFont;
begin
  Result := False;
  Handle := 0;
  if (Data = nil) or (Size <= 0) then Exit;

  TtFont := TPixieTrueTypeFont.Create;
  Stream := TMemoryStream.Create;
  try
    Stream.WriteBuffer(Data^, Size);
    if not TtFont.LoadFromStream(Stream) then
    begin
      TtFont.Free;
      Exit;
    end;
  finally
    Stream.Free;
  end;

  Entry := TPixiePdfInstalledFont.Create;
  Entry.TtFont := TtFont;
  // The container substitutes the CSS family with this name
  Entry.Family := PixieGetTtfFamilyName(Data, Size);
  if Entry.Family = '' then
    Entry.Family := TtFont.FamilyName;
  Entry.Active := True;
  FInstalledFonts.Add(Entry);
  Handle := PtrUInt(FInstalledFonts.Count); // 1-based index
  FMatcher.AddMemoryFont(Handle, Data, Size);
  Result := True;
end;

procedure TPixiePdfCanvas.UninstallFont(Handle: PtrUInt);
begin
  // Only hidden from new fonts: the font object stays until Destroy
  if (Handle >= 1) and (Handle <= PtrUInt(FInstalledFonts.Count)) then
  begin
    FInstalledFonts[Integer(Handle) - 1].Active := False;
    FMatcher.RemoveMemoryFont(Handle);
  end;
end;

var
  // Font matcher of the canvas resolving a CSS family list (CreateFont)
  GPdfFontMatcher: TPixieFontMatcher = nil;

function CheckPdfFont(const Name: string): Boolean;
begin
  // The view takes the first family of the list that is there (Windows:
  // as CheckFontCb of the D2D canvas). Without a font matcher all names
  // are taken: the font files are looked up by FindOrCreateFont.
  if (GPdfFontMatcher <> nil) and GPdfFontMatcher.Available then
    Result := GPdfFontMatcher.HasFamily(Name)
  else
    Result := True;
end;

const
  // Slant of synthetic oblique text (shift to the right per unit of
  // height), as the view of this platform slants a face that has no
  // italic: Qt on Linux FT_GlyphSlot_Oblique of FreeType (0x366A / 65536),
  // Windows DirectWrite (measured), macOS none (the Core Graphics canvas
  // does not slant), GTK the matrix of fontconfig 90-synthetic.conf
  {$IF (DEFINED(LCLqt) OR DEFINED(LCLqt5) OR DEFINED(LCLqt6)) AND DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
  PdfObliqueSkew = 0.2126;
  {$ELSEIF DEFINED(MSWINDOWS)}
  PdfObliqueSkew = 0.34;
  {$ELSEIF DEFINED(DARWIN)}
  PdfObliqueSkew = 0;
  {$ELSE}
  PdfObliqueSkew = 0.2;
  {$ENDIF}

// Synthetic oblique where no font matcher decides it: italic asked for and
// the face is not italic, where the view slants such faces
function PdfSyntheticOblique(Italic: Boolean;
  TtFont: TPixieTrueTypeFont): Boolean;
begin
  Result := Italic and (PdfObliqueSkew <> 0) and
    ((TtFont.FsSelection and 1) = 0) and (TtFont.ItalicAngle = 0);
end;

{$IF (DEFINED(LCLqt) OR DEFINED(LCLqt5) OR DEFINED(LCLqt6)) AND DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
// Monospaced face: 'i' as wide as 'M' (FreeType reads post.isFixedPitch;
// the two agree for real fonts)
function PdfIsMonospaced(TtFont: TPixieTrueTypeFont): Boolean;
var
  GI, GM: UInt16;
begin
  GI := TtFont.CharToGlyph(Ord('i'));
  GM := TtFont.CharToGlyph(Ord('M'));
  Result := (GI <> 0) and (GM <> 0) and
    (TtFont.GetGlyphWidth(GI) = TtFont.GetGlyphWidth(GM));
end;
{$ENDIF}

// Synthetic bold: True when the view of this program, on this platform,
// emboldens the face, so that the PDF looks like the preview. Each view
// leaves the decision to its text system, with different rules (Weight is
// the CSS weight asked for, the face weight is usWeightClass):
//   Qt on Linux (FreeType engine): Weight 700 or more (QFont::Bold), the
//     face not bold (fsSelection bit 5), its weight below 700, not
//     monospaced, smaller than 64 px;
//   Windows (D2D, DirectWrite): face weight 550 or less, Weight above 550
//     and more than 100 above the face (measured with DirectWrite);
//   macOS (Core Graphics canvas): @font-face fonts when Weight is more than
//     200 above the face, system fonts at more than 600 when the face is
//     not bold, as TPixieCGCanvas does;
//   GTK (cairo/Pango, fontconfig 90-synthetic.conf): Weight 700 or more
//     (fontconfig bold) and face weight 500 or less (fontconfig medium).
// The order is the one of TPixieControlBase, which picks the view canvas.
function PdfSyntheticBold(Weight: Integer; TtFont: TPixieTrueTypeFont;
  Size: Single; FromFontFace: Boolean): Boolean;
var
  Face: Integer;
begin
  Face := TtFont.WeightClass;
  {$IF (DEFINED(LCLqt) OR DEFINED(LCLqt5) OR DEFINED(LCLqt6)) AND DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
  Result := (Weight >= 700) and ((TtFont.FsSelection and $20) = 0) and
    (Face < 700) and (Round(Size) < 64) and not PdfIsMonospaced(TtFont);
  {$ELSEIF DEFINED(MSWINDOWS)}
  Result := (Face <= 550) and (Weight > 550) and (Weight > Face + 100);
  {$ELSEIF DEFINED(DARWIN)}
  if FromFontFace then
    Result := Weight > Face + 200
  else
    Result := (Weight > 600) and ((TtFont.FsSelection and $20) = 0);
  {$ELSE}
  Result := (Weight >= 700) and (Face <= 500);
  {$ENDIF}
end;

function TPixiePdfCanvas.CreateFont(const Descr: TPixieFontDescription;
  out Metrics: TPixieFontMetrics): TPixieFontHandle;
var
  Info: TPixiePdfFontInfo;
  TtFont: TPixieTrueTypeFont;
  Family: string;
  Scale: Single;
  SpaceGlyph: UInt16;
  I: Integer;
  Synthetic, Oblique, FromFontFace: Boolean;
  Sim: TPixiePdfFontSim;
  VM: TPixieViewMetrics;
  LineAscent, LineDescent, LineHeight: Double;
begin
  FillChar(Metrics, SizeOf(Metrics), 0);

  GPdfFontMatcher := FMatcher;
  try
    Family := PixieResolveFontFamily(Descr.Family, CheckPdfFont);
  finally
    GPdfFontMatcher := nil;
  end;

  TtFont := FindOrCreateFont(Family, Descr.Weight,
    Descr.Style = fstItalic, Descr.Size, Sim);
  if TtFont = nil then
  begin
    Result := 0;
    Exit;
  end;

  FaceSimulations(TtFont, Sim, Descr.Weight, Descr.Style = fstItalic,
    Descr.Size, Synthetic, Oblique);

  // Reuse existing font info if same font and size (avoids duplicate
  // PDF font objects and ensures glyph registration is shared)
  for I := 0 to FFonts.Count - 1 do
  begin
    Info := FFonts[I];
    // the same family, weight and style: the metrics and the font fallback
    // of the view are those of the family
    if (Info.TtFont = TtFont) and not Info.Fallback and
       (Abs(Info.FontSize - Descr.Size) < 0.01) and
       (Info.DecorationLine = Descr.DecorationLine) and
       (Info.SyntheticBold = Synthetic) and
       (Info.SyntheticOblique = Oblique) and
       (Info.FamilyName = Family) and (Info.CssFamily = Descr.Family) and
       (Info.Weight = Descr.Weight) and
       (Info.Italic = (Descr.Style = fstItalic)) then
    begin
      Metrics := Info.Metrics;
      Result := TPixieFontHandle(Info);
      Exit;
    end;
  end;

  Info := TPixiePdfFontInfo.Create;
  Info.TtFont := TtFont;
  Info.FamilyName := Family;
  Info.CssFamily := Descr.Family;
  Info.FontSize := Descr.Size;
  Info.DecorationLine := Descr.DecorationLine;
  Info.SyntheticBold := Synthetic;
  Info.SyntheticOblique := Oblique;
  Info.Weight := Descr.Weight;
  Info.Italic := Descr.Style = fstItalic;
  {$IFDEF MSWINDOWS}
  // DirectWrite widens each glyph of emboldened text by 1/50 em (rounded
  // to font units), measured with the D2D canvas
  if Synthetic then
    Info.BoldAdvance := Round(TtFont.UnitsPerEm / 50) *
      (Descr.Size / TtFont.UnitsPerEm);
  {$ENDIF}
  Info.Face := FindOrCreateFace(TtFont);
  FFonts.Add(Info);

  // Compute metrics (in CSS pixels)
  Scale := Descr.Size / TtFont.UnitsPerEm;
  Metrics.FontSize := Descr.Size;
  Metrics.Ascent := TtFont.Ascent * Scale;
  Metrics.Descent := Abs(TtFont.Descent) * Scale;
  Metrics.Height := Metrics.Ascent + Metrics.Descent;

  if TtFont.XHeight > 0 then
    Metrics.XHeight := TtFont.XHeight * Scale
  else
    Metrics.XHeight := Metrics.Ascent * 0.53;

  // ch width (width of '0')
  SpaceGlyph := TtFont.CharToGlyph(Ord('0'));
  if SpaceGlyph <> 0 then
    Metrics.ChWidth := TtFont.GetGlyphWidth(SpaceGlyph) * Scale
  else
    Metrics.ChWidth := Descr.Size * 0.5;

  // The face lays text out with its ascent (as the view lays out a run of
  // it); the metrics of the font are those the view gives it, which can
  // come from another font of the family (GTK: the one that has the
  // language of the text) and include the line gap
  Info.RunAscent := Metrics.Ascent;
  if Sim.Ascent > 0 then
    Info.RunAscent := Sim.Ascent * Descr.Size;
  if FMatcher.Available and FMatcher.ViewMetrics(Family, Descr.Weight,
    Descr.Style = fstItalic, Descr.Size, VM) then
  begin
    Metrics.Ascent := VM.Ascent;
    Metrics.Descent := VM.Descent;
    Metrics.Height := VM.Height;
    Metrics.XHeight := VM.XHeight;
    Metrics.ChWidth := VM.ChWidth;
  end;
  // The lines as the view has them
  if FMatcher.Available and FMatcher.LineMetrics(Family, Descr.Weight,
    Descr.Style = fstItalic, Descr.Size, LineAscent, LineDescent,
    LineHeight) then
  begin
    Info.BaselineShift := LineAscent - Info.RunAscent;
    Metrics.Ascent := LineAscent;
    Metrics.Descent := LineHeight - LineAscent;
    Metrics.Height := LineHeight;
  end;
  // The view draws each text in a text layout: its baseline is where the
  // layout puts it for the font
  if FMatcher.Available and (FMatcher.Baseline = pvbLayout) and
    not FMatcher.TextBaseline(Family, Descr.Weight,
    Descr.Style = fstItalic, Descr.Size, ' ', Info.LayoutAscent) then
    Info.LayoutAscent := 0;

  Metrics.SubShift := Metrics.Ascent * 0.25;
  Metrics.SuperShift := Metrics.Ascent * 0.35;
  // The spaces between words are drawn, as by the canvases of the view:
  // glyphs of no ink that give the text of the PDF its spaces. Without them
  // viewers guessed the spaces from the gaps, and MuPDF (SumatraPDF) found
  // none after an emoji
  Metrics.DrawSpaces := True;

  Info.Metrics := Metrics;

  Result := TPixieFontHandle(Info);
end;

procedure TPixiePdfCanvas.DoDeleteFont(Handle: TPixieFontHandle);
begin
  // Fonts are owned by FFonts list and freed on canvas destroy
  // Do not delete individual fonts here — they are needed for PDF writing
end;

function TPixiePdfCanvas.DoMeasureText(const Text: string;
  Handle: TPixieFontHandle): TPixiePixel;
var
  Info, UseFont: TPixiePdfFontInfo;
  Scale: Single;
  I, Len: Integer;
  Codepoint: UInt32;
  GlyphId, PrevGlyph: UInt16;
  TotalWidth: Single;
  Start: Integer;
  Sh: TPixiePdfShaped;
begin
  Result := 0;
  if Handle = 0 then Exit;
  Info := TPixiePdfFontInfo(Handle);
  if Info.TtFont = nil then Exit;

  Scale := Info.FontSize / Info.TtFont.UnitsPerEm;
  TotalWidth := 0;
  PrevGlyph := 0;
  I := 1;
  Len := Length(Text);

  while I <= Len do
  begin
    Start := I;
    Codepoint := ReadUtf8Char(Text, I);
    if Codepoint = 0 then Break;
    // An emoji sequence: the advance the view gives it
    Sh := ShapedSequence(Info, Text, Start, I);
    if Sh <> nil then
    begin
      TotalWidth := TotalWidth + Sh.Width;
      PrevGlyph := 0;
      Continue;
    end;

    if IsVariationSelector(Codepoint) then
      Continue;
    UseFont := FontForChar(Info, Codepoint, PeekUtf8Char(Text, I));
    if UseFont <> Info then
    begin
      GlyphId := UseFont.TtFont.CharToGlyph(Codepoint);
      TotalWidth := TotalWidth + UseFont.TtFont.GetGlyphWidth(GlyphId) *
        (UseFont.FontSize / UseFont.TtFont.UnitsPerEm);
      PrevGlyph := 0;
      Continue;
    end;
    GlyphId := Info.TtFont.CharToGlyph(Codepoint);
    // Kerning of the pair, as DrawText draws it
    if PrevGlyph <> 0 then
      TotalWidth := TotalWidth +
        Info.TtFont.GetKerning(PrevGlyph, GlyphId) * Scale;
    PrevGlyph := GlyphId;
    TotalWidth := TotalWidth + Info.TtFont.GetGlyphWidth(GlyphId) * Scale;
    // Emboldening widens the glyphs that have an outline (not spaces)
    if (Info.BoldAdvance > 0) and Info.TtFont.HasGlyphOutline(GlyphId) then
      TotalWidth := TotalWidth + Info.BoldAdvance;
  end;

  Result := TotalWidth;
end;

// A face is embedded with its glyphs: always for colour glyphs, which are
// drawn with the glyphs of their layers
function TPixiePdfCanvas.FaceEmbedded(Face: TPixiePdfFontFace): Boolean;
begin
  Result := (FFontEmbedding <> pfeNone) or Face.Colr;
end;

// ---------------------------------------------------------------------------
// Colour glyphs of layers (COLR versions 0 and 1)
// ---------------------------------------------------------------------------

type
  TPdfColrMatrix = array[0..5] of Double;
  TPdfColrValues = array[0..3] of Double;

  // Writes the paint graph of a colour glyph as PDF content in units of
  // the font: a glyph clips with its outline (text of the embedded font in
  // clipping mode), solid colours fill the clip, linear and radial
  // gradients are shadings (extend modes by stitching functions, the
  // alpha of their stops by a soft mask), sweep gradients wedges of one
  // degree, transforms cm, composite modes blend modes or alpha masks of
  // isolated groups. Region: the box the glyph covers (in units of the
  // font), Acc: the matrix of the current space into the space of the
  // glyph.
  TPdfColrWriter = class
    Canvas: TPixiePdfCanvas;
    Font: TPixiePdfFontInfo;
    Face: TPixiePdfFontFace;
    Fg: TPixieWebColor;
    UsesFg: Boolean;
    Region: array[0..3] of Double;
    Acc: TPdfColrMatrix;
    // The first glyph of the layers with an outline, -1 if none
    OutlineGlyph: Integer;
    function NewName(const Prefix: AnsiString): AnsiString;
    function LocalBox(out X0, Y0, X1, Y1: Double): Boolean;
    function FillRect: AnsiString;
    function Color(Palette: UInt16; Alpha: Double;
      out V: TPdfColrValues): Boolean;
    function AlphaState(A: Double): AnsiString;
    function FormObj(const Content: AnsiString; Isolated,
      Luminosity: Boolean): TPixiePdfObject;
    function Form(const Content: AnsiString): AnsiString;
    function Masked(const Content, Mask: AnsiString;
      Invert: Boolean): AnsiString;
    function GradientFunction(P: TPixieColrPaint; Lo, Hi: Double;
      AlphaChannel: Boolean): AnsiString;
    function Shading(P: TPixieColrPaint; const Kind, Coords: AnsiString;
      Lo, Hi: Double; ExtendLo, ExtendHi: Boolean): AnsiString;
    function NormalizedStops(P: TPixieColrPaint; out S0, S1: Double): Boolean;
    function Linear(P: TPixieColrPaint): AnsiString;
    function Radial(P: TPixieColrPaint): AnsiString;
    function Sweep(P: TPixieColrPaint): AnsiString;
    function Composite(P: TPixieColrPaint): AnsiString;
    function Paint(P: TPixieColrPaint): AnsiString;
  end;

function ColrMul(const M, A: TPdfColrMatrix): TPdfColrMatrix;
begin
  Result[0] := M[0] * A[0] + M[1] * A[2];
  Result[1] := M[0] * A[1] + M[1] * A[3];
  Result[2] := M[2] * A[0] + M[3] * A[2];
  Result[3] := M[2] * A[1] + M[3] * A[3];
  Result[4] := M[4] * A[0] + M[5] * A[2] + A[4];
  Result[5] := M[4] * A[1] + M[5] * A[3] + A[5];
end;

function ColrNum(V: Double): AnsiString;
begin
  Result := PdfFloat(V);
end;

function TPdfColrWriter.NewName(const Prefix: AnsiString): AnsiString;
begin
  Inc(Face.ColrNames);
  Result := Prefix + AnsiString(IntToStr(Face.ColrNames));
end;

// The box of the region of the glyph in the current space
function TPdfColrWriter.LocalBox(out X0, Y0, X1, Y1: Double): Boolean;
var
  Det, X, Y: Double;
  Inv: TPdfColrMatrix;
  I: Integer;
begin
  Det := Acc[0] * Acc[3] - Acc[1] * Acc[2];
  Result := Abs(Det) > 1e-12;
  X0 := Region[0]; Y0 := Region[1]; X1 := Region[2]; Y1 := Region[3];
  if not Result then Exit;
  Inv[0] := Acc[3] / Det;
  Inv[1] := -Acc[1] / Det;
  Inv[2] := -Acc[2] / Det;
  Inv[3] := Acc[0] / Det;
  Inv[4] := (Acc[2] * Acc[5] - Acc[3] * Acc[4]) / Det;
  Inv[5] := (Acc[1] * Acc[4] - Acc[0] * Acc[5]) / Det;
  for I := 0 to 3 do
  begin
    if I and 1 = 0 then X := Region[0] else X := Region[2];
    if I and 2 = 0 then Y := Region[1] else Y := Region[3];
    if I = 0 then
    begin
      X0 := Inv[0] * X + Inv[2] * Y + Inv[4];
      X1 := X0;
      Y0 := Inv[1] * X + Inv[3] * Y + Inv[5];
      Y1 := Y0;
    end
    else
    begin
      X0 := Min(X0, Inv[0] * X + Inv[2] * Y + Inv[4]);
      X1 := Max(X1, Inv[0] * X + Inv[2] * Y + Inv[4]);
      Y0 := Min(Y0, Inv[1] * X + Inv[3] * Y + Inv[5]);
      Y1 := Max(Y1, Inv[1] * X + Inv[3] * Y + Inv[5]);
    end;
  end;
end;

// A rectangle over the region (filled within the current clip)
function TPdfColrWriter.FillRect: AnsiString;
var
  X0, Y0, X1, Y1: Double;
begin
  Result := '';
  if not LocalBox(X0, Y0, X1, Y1) then Exit;
  Result := ColrNum(X0 - 1) + ' ' + ColrNum(Y0 - 1) + ' ' +
    ColrNum(X1 - X0 + 2) + ' ' + ColrNum(Y1 - Y0 + 2) + ' re f'#10;
end;

// A colour of the palette (or of the text) with an alpha: red, green,
// blue, alpha
function TPdfColrWriter.Color(Palette: UInt16; Alpha: Double;
  out V: TPdfColrValues): Boolean;
var
  R, G, B, A: Byte;
begin
  Result := True;
  if Palette = $FFFF then
  begin
    V[0] := Fg.Red / 255; V[1] := Fg.Green / 255; V[2] := Fg.Blue / 255;
    V[3] := Alpha;
    Exit;
  end;
  Result := Font.TtFont.GetPaletteColor(Palette, R, G, B, A);
  V[0] := R / 255; V[1] := G / 255; V[2] := B / 255;
  V[3] := Alpha * A / 255;
end;

// An ExtGState of a fill alpha, '' for opaque
function TPdfColrWriter.AlphaState(A: Double): AnsiString;
var
  Key: AnsiString;
begin
  Result := '';
  if A >= 0.999 then Exit;
  Key := 'a' + ColrNum(A);
  if not Face.ColrStates.TryGetValue(Key, Result) then
  begin
    Result := NewName('g');
    Face.ColrExtGState := Face.ColrExtGState + '/' + Result + ' << /ca ' +
      ColrNum(Max(A, 0)) + ' >> ';
    Face.ColrStates.Add(Key, Result);
  end;
  Result := '/' + Result + ' gs ';
end;

// A form XObject of content in the current space (a transparency group)
function TPdfColrWriter.FormObj(const Content: AnsiString; Isolated,
  Luminosity: Boolean): TPixiePdfObject;
var
  X0, Y0, X1, Y1: Double;
  Group: AnsiString;
begin
  LocalBox(X0, Y0, X1, Y1);
  Result := Canvas.FWriter.AllocObject;
  Result.AddEntry('Type', '/XObject');
  Result.AddEntry('Subtype', '/Form');
  Result.AddEntry('BBox', PdfRect(X0 - 2, Y0 - 2, X1 + 2, Y1 + 2));
  Group := '<< /S /Transparency';
  if Isolated then
    Group := Group + ' /I true';
  if Luminosity then
    Group := Group + ' /CS /DeviceGray';
  Result.AddEntry('Group', Group + ' >>');
  Result.SetStream(TEncoding.ASCII.GetBytes(string(Content)), True);
  Face.ColrForms.Add(Result);
end;

// An isolated group of content, by its name in the XObjects
function TPdfColrWriter.Form(const Content: AnsiString): AnsiString;
var
  Obj: TPixiePdfObject;
begin
  Obj := FormObj(Content, True, False);
  Result := NewName('x');
  Face.ColrXObject := Face.ColrXObject + '/' + Result + ' ' +
    PdfRef(Obj.Id) + ' ';
end;

// Content shown through the alpha of other content (its complement for
// Invert), both as groups
function TPdfColrWriter.Masked(const Content, Mask: AnsiString;
  Invert: Boolean): AnsiString;
var
  Gs, M: AnsiString;
begin
  Result := '';
  if Content = '' then Exit;
  if Mask = '' then
  begin
    if Invert then
      Result := Content;
    Exit;
  end;
  M := '<< /Type /Mask /S /Alpha /G ' +
    PdfRef(FormObj(Mask, True, False).Id);
  if Invert then
    M := M + ' /TR << /FunctionType 2 /Domain [0 1] /C0 [1] /C1 [0] /N 1 >>';
  Gs := NewName('g');
  Face.ColrExtGState := Face.ColrExtGState + '/' + Gs + ' << /SMask ' +
    M + ' >> >> ';
  Result := 'q /' + Gs + ' gs /' + Form(Content) + ' Do Q'#10;
end;

function TPdfColrWriter.NormalizedStops(P: TPixieColrPaint;
  out S0, S1: Double): Boolean;
var
  I, J: Integer;
  T: TPixieColrStop;
begin
  // Sorted by offset (stable)
  for I := 1 to High(P.Stops) do
  begin
    T := P.Stops[I];
    J := I - 1;
    while (J >= 0) and (P.Stops[J].Offset > T.Offset) do
    begin
      P.Stops[J + 1] := P.Stops[J];
      Dec(J);
    end;
    P.Stops[J + 1] := T;
  end;
  Result := Length(P.Stops) > 0;
  S0 := 0;
  S1 := 0;
  if not Result then Exit;
  S0 := P.Stops[0].Offset;
  S1 := P.Stops[High(P.Stops)].Offset;
  for I := 0 to High(P.Stops) do
    if P.Stops[I].Palette = $FFFF then
      UsesFg := True;
end;

// The function of a colour line over [Lo, Hi] of the normalized line
// (0: first stop, 1: last stop), with its extend mode: colours (or the
// alpha of the stops)
function TPdfColrWriter.GradientFunction(P: TPixieColrPaint; Lo, Hi: Double;
  AlphaChannel: Boolean): AnsiString;
var
  S0, S1, U0, U1, M, K, A, B: Double;
  I, J, N: Integer;
  V0, V1: TPdfColrValues;
  Base, Funcs, Bounds, Encode: AnsiString;
  Cuts: array of Double;

  function Values(const V: TPdfColrValues): AnsiString;
  begin
    if AlphaChannel then
      Result := '[' + ColrNum(V[3]) + ']'
    else
      Result := '[' + ColrNum(V[0]) + ' ' + ColrNum(V[1]) + ' ' +
        ColrNum(V[2]) + ']';
  end;

  function Constant(const V: TPdfColrValues): AnsiString;
  begin
    Result := '<< /FunctionType 2 /Domain [0 1] /C0 ' + Values(V) +
      ' /C1 ' + Values(V) + ' /N 1 >>';
  end;

  procedure AddCut(X: Double);
  begin
    if (X > Lo + 1e-6) and (X < Hi - 1e-6) then
    begin
      SetLength(Cuts, Length(Cuts) + 1);
      Cuts[High(Cuts)] := X;
    end;
  end;

begin
  NormalizedStops(P, S0, S1);
  N := Length(P.Stops);
  // The base function over [0, 1]: segments between stops
  Funcs := '';
  Bounds := '';
  Encode := '';
  J := 0;
  if S1 - S0 >= 1e-9 then
    for I := 0 to N - 2 do
    begin
      U0 := (P.Stops[I].Offset - S0) / (S1 - S0);
      U1 := (P.Stops[I + 1].Offset - S0) / (S1 - S0);
      if U1 - U0 < 1e-6 then Continue;
      Color(P.Stops[I].Palette, P.Stops[I].Alpha, V0);
      Color(P.Stops[I + 1].Palette, P.Stops[I + 1].Alpha, V1);
      if J > 0 then
        Bounds := Bounds + ColrNum(U0) + ' ';
      Funcs := Funcs + '<< /FunctionType 2 /Domain [0 1] /C0 ' +
        Values(V0) + ' /C1 ' + Values(V1) + ' /N 1 >> ';
      Encode := Encode + '0 1 ';
      Inc(J);
    end;
  Color(P.Stops[0].Palette, P.Stops[0].Alpha, V0);
  Color(P.Stops[N - 1].Palette, P.Stops[N - 1].Alpha, V1);
  if J = 0 then
    Base := Constant(V1)
  else if J = 1 then
    Base := Trim(Funcs)
  else
    Base := '<< /FunctionType 3 /Domain [0 1] /Functions [' + Funcs +
      '] /Bounds [' + Trim(Bounds) + '] /Encode [' + Trim(Encode) + '] >>';
  if (Abs(Lo) < 1e-9) and (Abs(Hi - 1) < 1e-9) then
    Exit(Base);
  // Segments of [Lo, Hi]: periods (repeat, reflect) or the pads
  Cuts := nil;
  if P.Extend in [1, 2] then
  begin
    for I := Ceil(Lo) to Floor(Hi) do
      AddCut(I);
  end
  else
  begin
    AddCut(0);
    AddCut(1);
  end;
  Funcs := '';
  Bounds := '';
  Encode := '';
  for I := 0 to Length(Cuts) do
  begin
    if I = 0 then A := Lo else A := Cuts[I - 1];
    if I = Length(Cuts) then B := Hi else B := Cuts[I];
    if I > 0 then
      Bounds := Bounds + ColrNum(A) + ' ';
    M := (A + B) / 2;
    if P.Extend in [1, 2] then
    begin
      K := Floor(M);
      if (P.Extend = 2) and Odd(Round(K)) then
        Encode := Encode + ColrNum(1 - (A - K)) + ' ' +
          ColrNum(1 - (B - K)) + ' '
      else
        Encode := Encode + ColrNum(A - K) + ' ' + ColrNum(B - K) + ' ';
      Funcs := Funcs + Base + ' ';
    end
    else if B <= 1e-9 then
    begin
      Funcs := Funcs + Constant(V0) + ' ';
      Encode := Encode + '0 1 ';
    end
    else if A >= 1 - 1e-9 then
    begin
      Funcs := Funcs + Constant(V1) + ' ';
      Encode := Encode + '0 1 ';
    end
    else
    begin
      Funcs := Funcs + Base + ' ';
      Encode := Encode + ColrNum(Max(A, 0)) + ' ' + ColrNum(Min(B, 1)) + ' ';
    end;
  end;
  if Cuts = nil then
    Exit('<< /FunctionType 3 /Domain [' + ColrNum(Lo) + ' ' + ColrNum(Hi) +
      '] /Functions [' + Funcs + '] /Bounds [] /Encode [' + Trim(Encode) +
      '] >>');
  Result := '<< /FunctionType 3 /Domain [' + ColrNum(Lo) + ' ' +
    ColrNum(Hi) + '] /Functions [' + Funcs + '] /Bounds [' + Trim(Bounds) +
    '] /Encode [' + Trim(Encode) + '] >>';
end;

// A gradient as a shading (Kind 2 axial, 3 radial), with a soft mask of
// the alpha of its stops when not opaque
function TPdfColrWriter.Shading(P: TPixieColrPaint;
  const Kind, Coords: AnsiString; Lo, Hi: Double;
  ExtendLo, ExtendHi: Boolean): AnsiString;
var
  Ext, Name, MaskName, Gs: AnsiString;
  I: Integer;
  Opaque: Boolean;
  V: TPdfColrValues;

  function Make(Gray: Boolean): AnsiString;
  var
    Obj: TPixiePdfObject;
    Space: AnsiString;
  begin
    if Gray then Space := '/DeviceGray' else Space := '/DeviceRGB';
    Obj := Canvas.FWriter.AllocObject;
    Obj.AddEntry('ShadingType', Kind);
    Obj.AddEntry('ColorSpace', Space);
    Obj.AddEntry('Coords', '[' + Coords + ']');
    Obj.AddEntry('Domain', '[' + ColrNum(Lo) + ' ' + ColrNum(Hi) + ']');
    Obj.AddEntry('Function', GradientFunction(P, Lo, Hi, Gray));
    Obj.AddEntry('Extend', Ext);
    Result := NewName('s');
    Face.ColrShading := Face.ColrShading + '/' + Result + ' ' +
      PdfRef(Obj.Id) + ' ';
  end;

begin
  Ext := '[';
  if ExtendLo then Ext := Ext + 'true ' else Ext := Ext + 'false ';
  if ExtendHi then Ext := Ext + 'true]' else Ext := Ext + 'false]';
  Opaque := True;
  for I := 0 to High(P.Stops) do
  begin
    Color(P.Stops[I].Palette, P.Stops[I].Alpha, V);
    if V[3] < 0.999 then
      Opaque := False;
  end;
  Name := Make(False);
  if Opaque then
    Exit('/' + Name + ' sh'#10);
  MaskName := Make(True);
  Gs := NewName('g');
  Face.ColrExtGState := Face.ColrExtGState + '/' + Gs +
    ' << /SMask << /Type /Mask /S /Luminosity /G ' +
    PdfRef(FormObj('/' + MaskName + ' sh'#10, True, True).Id) + ' >> >> ';
  Result := 'q /' + Gs + ' gs /' + Name + ' sh Q'#10;
end;

// Linear gradient: the line from p0 to p1 projected onto the normal of
// p0-p2, then the stops normalized to their first and last offsets
function TPdfColrWriter.Linear(P: TPixieColrPaint): AnsiString;
var
  S0, S1, Nx, Ny, Dot, Len2, Qx0, Qy0, Qx1, Qy1, Dx, Dy, U, Lo, Hi: Double;
  X0, Y0, X1, Y1, Px, Py: Double;
  I: Integer;
  V: TPdfColrValues;
begin
  Result := '';
  if not NormalizedStops(P, S0, S1) then Exit;
  Nx := P.P[5] - P.P[1];
  Ny := P.P[0] - P.P[4];
  Len2 := Nx * Nx + Ny * Ny;
  Dx := P.P[2] - P.P[0];
  Dy := P.P[3] - P.P[1];
  if Len2 > 1e-9 then
  begin
    Dot := (Dx * Nx + Dy * Ny) / Len2;
    Dx := Dot * Nx;
    Dy := Dot * Ny;
  end;
  if (S1 - S0 < 1e-9) or (Dx * Dx + Dy * Dy < 1e-9) then
  begin
    // No line: the colour of the last stop
    Color(P.Stops[High(P.Stops)].Palette, P.Stops[High(P.Stops)].Alpha, V);
    Exit('q ' + AlphaState(V[3]) + ColrNum(V[0]) + ' ' + ColrNum(V[1]) +
      ' ' + ColrNum(V[2]) + ' rg ' + FillRect + 'Q'#10);
  end;
  Qx0 := P.P[0] + S0 * Dx; Qy0 := P.P[1] + S0 * Dy;
  Qx1 := P.P[0] + S1 * Dx; Qy1 := P.P[1] + S1 * Dy;
  Lo := 0;
  Hi := 1;
  if P.Extend in [1, 2] then
  begin
    // The periods over the region
    LocalBox(X0, Y0, X1, Y1);
    Len2 := Sqr(Qx1 - Qx0) + Sqr(Qy1 - Qy0);
    for I := 0 to 3 do
    begin
      if I and 1 = 0 then Px := X0 else Px := X1;
      if I and 2 = 0 then Py := Y0 else Py := Y1;
      U := ((Px - Qx0) * (Qx1 - Qx0) + (Py - Qy0) * (Qy1 - Qy0)) / Len2;
      Lo := Min(Lo, Floor(U));
      Hi := Max(Hi, Ceil(U));
    end;
    Lo := Max(Lo, -64);
    Hi := Min(Hi, 65);
  end;
  Result := Shading(P, '2', ColrNum(Qx0 + Lo * (Qx1 - Qx0)) + ' ' +
    ColrNum(Qy0 + Lo * (Qy1 - Qy0)) + ' ' +
    ColrNum(Qx0 + Hi * (Qx1 - Qx0)) + ' ' +
    ColrNum(Qy0 + Hi * (Qy1 - Qy0)), Lo, Hi, True, True);
end;

// Radial gradient of two circles, the stops normalized as for linear
function TPdfColrWriter.Radial(P: TPixieColrPaint): AnsiString;
var
  S0, S1, Cx0, Cy0, R0, Cx1, Cy1, R1, Lo, Hi, T, Zero: Double;
  X0, Y0, X1, Y1: Double;
  ExtLo: Boolean;
  N: Integer;

  procedure At(U: Double; out X, Y, R: Double);
  begin
    X := Cx0 + U * (Cx1 - Cx0);
    Y := Cy0 + U * (Cy1 - Cy0);
    R := R0 + U * (R1 - R0);
  end;

  function Covers(U: Double): Boolean;
  var
    X, Y, R: Double;
  begin
    At(U, X, Y, R);
    Result := (R >= 0) and
      (Sqrt(Sqr(X0 - X) + Sqr(Y0 - Y)) <= R) and
      (Sqrt(Sqr(X1 - X) + Sqr(Y0 - Y)) <= R) and
      (Sqrt(Sqr(X0 - X) + Sqr(Y1 - Y)) <= R) and
      (Sqrt(Sqr(X1 - X) + Sqr(Y1 - Y)) <= R);
  end;

  function Circle(U: Double): AnsiString;
  var
    X, Y, R: Double;
  begin
    At(U, X, Y, R);
    Result := ColrNum(X) + ' ' + ColrNum(Y) + ' ' + ColrNum(Max(R, 0));
  end;

begin
  Result := '';
  if not NormalizedStops(P, S0, S1) then Exit;
  if S1 - S0 < 1e-9 then
    S1 := S0 + 1;
  // The circles at the first and the last stop
  Cx0 := P.P[0] + S0 * (P.P[3] - P.P[0]);
  Cy0 := P.P[1] + S0 * (P.P[4] - P.P[1]);
  R0 := P.P[2] + S0 * (P.P[5] - P.P[2]);
  Cx1 := P.P[0] + S1 * (P.P[3] - P.P[0]);
  Cy1 := P.P[1] + S1 * (P.P[4] - P.P[1]);
  R1 := P.P[2] + S1 * (P.P[5] - P.P[2]);
  // Where the radius is 0 (circles of negative radii are not drawn)
  Zero := -1e9;
  if Abs(R1 - R0) > 1e-9 then
    Zero := -R0 / (R1 - R0);
  Lo := 0;
  Hi := 1;
  ExtLo := True;
  if R0 < 0 then
  begin
    if R1 <= 0 then Exit;
    Lo := Zero;
    ExtLo := False;
  end;
  if P.Extend in [1, 2] then
  begin
    LocalBox(X0, Y0, X1, Y1);
    N := 0;
    T := Hi;
    while not Covers(T) and (N < 64) do
    begin
      T := T + 1;
      Inc(N);
    end;
    Hi := T;
    N := 0;
    T := Lo;
    while ExtLo and (N < 64) and not Covers(T) do
    begin
      if (R1 > R0) and (Zero > T - 1) then
      begin
        T := Zero;
        ExtLo := False;
        Break;
      end;
      T := T - 1;
      Inc(N);
    end;
    Lo := T;
  end;
  Result := Shading(P, '3', Circle(Lo) + ' ' + Circle(Hi), Lo, Hi, ExtLo,
    True);
end;

// Sweep gradient (counter-clockwise from the x axis; the stops go from the
// start angle to the end angle): a shading of Coons patches, sectors of a
// circle over the region whose colour goes along the angle, split at the
// angles of the stops (the colour between them is linear in the angle)
// and every 10 degrees (the arcs are Bezier curves)
function TPdfColrWriter.Sweep(P: TPixieColrPaint): AnsiString;
const
  MaxCoord = 4294967295.0;
var
  S0, S1, A0, A1, Rad, X0, Y0, X1, Y1, Cx, Cy, Span, Ang, T, U: Double;
  Lo, Hi: Double;
  Angles: array of Double;
  I, J, K, N, Periods: Integer;
  Opaque: Boolean;
  V: TPdfColrValues;
  Data: TBytes;
  DPos: Integer;
  Name, MaskName, Gs: AnsiString;

  // The colour at an angle (degrees)
  procedure AngleColor(Ang: Double; out C: TPdfColrValues);
  var
    Q, I: Integer;
    U, T, F: Double;
    C0, C1: TPdfColrValues;
  begin
    // The normalized line: 0 at the first stop, 1 at the last
    U := ((Ang - A0) / (A1 - A0) - S0) / (S1 - S0);
    if P.Extend = 1 then
      U := U - Floor(U)
    else if P.Extend = 2 then
    begin
      T := U - 2 * Floor(U / 2);
      if T > 1 then U := 2 - T else U := T;
    end;
    T := S0 + Max(0, Min(1, U)) * (S1 - S0);
    Q := High(P.Stops);
    Color(P.Stops[Q].Palette, P.Stops[Q].Alpha, C);
    if T <= P.Stops[0].Offset then
    begin
      Color(P.Stops[0].Palette, P.Stops[0].Alpha, C);
      Exit;
    end;
    for I := 0 to Q - 1 do
      if (T >= P.Stops[I].Offset) and (T <= P.Stops[I + 1].Offset) and
         (P.Stops[I + 1].Offset > P.Stops[I].Offset) then
      begin
        F := (T - P.Stops[I].Offset) /
          (P.Stops[I + 1].Offset - P.Stops[I].Offset);
        Color(P.Stops[I].Palette, P.Stops[I].Alpha, C0);
        Color(P.Stops[I + 1].Palette, P.Stops[I + 1].Alpha, C1);
        C[0] := C0[0] + F * (C1[0] - C0[0]);
        C[1] := C0[1] + F * (C1[1] - C0[1]);
        C[2] := C0[2] + F * (C1[2] - C0[2]);
        C[3] := C0[3] + F * (C1[3] - C0[3]);
        Exit;
      end;
  end;

  procedure AddAngle(A: Double);
  begin
    if (A > 1e-6) and (A < 360 - 1e-6) and (Length(Angles) < 4000) then
    begin
      SetLength(Angles, Length(Angles) + 1);
      Angles[High(Angles)] := A;
    end;
  end;

  procedure PutU(V: Double; Bytes: Integer);
  var
    Q: QWord;
    B: Integer;
  begin
    Q := QWord(Round(V));
    for B := Bytes - 1 downto 0 do
    begin
      Data[DPos] := Byte(Q shr (B * 8));
      Inc(DPos);
    end;
  end;

  procedure PutPoint(X, Y: Double);
  begin
    PutU(Max(0, Min(1, (X - Lo) / (Hi - Lo))) * MaxCoord, 4);
    PutU(Max(0, Min(1, (Y - Lo) / (Hi - Lo))) * MaxCoord, 4);
  end;

  procedure PutColor(const C: TPdfColrValues; Gray: Boolean);
  begin
    if Gray then
      PutU(Max(0, Min(1, C[3])) * 65535, 2)
    else
    begin
      PutU(Max(0, Min(1, C[0])) * 65535, 2);
      PutU(Max(0, Min(1, C[1])) * 65535, 2);
      PutU(Max(0, Min(1, C[2])) * 65535, 2);
    end;
  end;

  // The patches of the sectors (colours, or the alpha for Gray)
  function Make(Gray: Boolean): AnsiString;
  var
    Q, Z: Integer;
    Ba, Bb, Kappa, Ax, Ay, Bx, By, C1x, C1y, C2x, C2y: Double;
    Ca, Cb: TPdfColrValues;
    Obj: TPixiePdfObject;
    Space, Dec: AnsiString;
  begin
    Q := 1 + 24 * 4;
    if Gray then Q := Q + 4 * 2 else Q := Q + 4 * 6;
    SetLength(Data, Q * (Length(Angles) - 1));
    DPos := 0;
    for Z := 0 to High(Angles) - 1 do
    begin
      Ba := Angles[Z] * Pi / 180;
      Bb := Angles[Z + 1] * Pi / 180;
      // Colours just inside the sector (a stop of two colours is a step)
      AngleColor(Angles[Z] + 1e-4, Ca);
      AngleColor(Angles[Z + 1] - 1e-4, Cb);
      Ax := Cx + Rad * Cos(Ba); Ay := Cy + Rad * Sin(Ba);
      Bx := Cx + Rad * Cos(Bb); By := Cy + Rad * Sin(Bb);
      Kappa := 4 / 3 * Tan((Bb - Ba) / 4) * Rad;
      C1x := Ax - Kappa * Sin(Ba); C1y := Ay + Kappa * Cos(Ba);
      C2x := Bx + Kappa * Sin(Bb); C2y := By - Kappa * Cos(Bb);
      Data[DPos] := 0;
      Inc(DPos);
      // Edges: the centre (degenerate), centre to B, the arc B to A,
      // A to the centre; corner colours centre(a), centre(b), B, A
      PutPoint(Cx, Cy); PutPoint(Cx, Cy); PutPoint(Cx, Cy); PutPoint(Cx, Cy);
      PutPoint(Cx + (Bx - Cx) / 3, Cy + (By - Cy) / 3);
      PutPoint(Cx + 2 * (Bx - Cx) / 3, Cy + 2 * (By - Cy) / 3);
      PutPoint(Bx, By);
      PutPoint(C2x, C2y);
      PutPoint(C1x, C1y);
      PutPoint(Ax, Ay);
      PutPoint(Ax + (Cx - Ax) / 3, Ay + (Cy - Ay) / 3);
      PutPoint(Ax + 2 * (Cx - Ax) / 3, Ay + 2 * (Cy - Ay) / 3);
      PutColor(Ca, Gray);
      PutColor(Cb, Gray);
      PutColor(Cb, Gray);
      PutColor(Ca, Gray);
    end;
    if Gray then
    begin
      Space := '/DeviceGray';
      Dec := ' 0 1';
    end
    else
    begin
      Space := '/DeviceRGB';
      Dec := ' 0 1 0 1 0 1';
    end;
    Obj := Canvas.FWriter.AllocObject;
    Obj.AddEntry('ShadingType', '6');
    Obj.AddEntry('ColorSpace', Space);
    Obj.AddEntry('BitsPerCoordinate', '32');
    Obj.AddEntry('BitsPerComponent', '16');
    Obj.AddEntry('BitsPerFlag', '8');
    Obj.AddEntry('Decode', '[' + ColrNum(Lo) + ' ' + ColrNum(Hi) + ' ' +
      ColrNum(Lo) + ' ' + ColrNum(Hi) + Dec + ']');
    Obj.SetStream(Data, True);
    Result := NewName('s');
    Face.ColrShading := Face.ColrShading + '/' + Result + ' ' +
      PdfRef(Obj.Id) + ' ';
  end;

begin
  Result := '';
  if not NormalizedStops(P, S0, S1) then Exit;
  Cx := P.P[0];
  Cy := P.P[1];
  A0 := P.P[2] * 180;
  A1 := P.P[3] * 180;
  if Abs(A1 - A0) < 1e-6 then Exit;
  if S1 - S0 < 1e-9 then
    S1 := S0 + 1e-6;
  LocalBox(X0, Y0, X1, Y1);
  Rad := Max(Max(Sqrt(Sqr(X0 - Cx) + Sqr(Y0 - Cy)),
    Sqrt(Sqr(X1 - Cx) + Sqr(Y0 - Cy))),
    Max(Sqrt(Sqr(X0 - Cx) + Sqr(Y1 - Cy)),
    Sqrt(Sqr(X1 - Cx) + Sqr(Y1 - Cy)))) * 1.05 + 2;
  Lo := Min(Cx, Cy) - Rad * 1.5;
  Hi := Max(Cx, Cy) + Rad * 1.5;
  // The angles of the sectors: every 10 degrees and the angles of the
  // stops (over the periods of the line within the circle)
  Angles := nil;
  for K := 0 to 36 do
    AddAngle(K * 10);
  Span := (S1 - S0) * (A1 - A0);
  Periods := 0;
  if P.Extend in [1, 2] then
    Periods := Min(200, Ceil(360 / Max(Abs(Span), 1e-3)) + 1);
  for K := -Periods to Periods do
    for J := 0 to High(P.Stops) do
    begin
      U := (P.Stops[J].Offset - S0) / (S1 - S0);
      if (P.Extend = 2) and Odd(K) then
        T := K + 1 - U
      else
        T := K + U;
      Ang := A0 + (S0 + T * (S1 - S0)) * (A1 - A0);
      AddAngle(Ang);
    end;
  // Sorted, with 0 and 360, without duplicates
  SetLength(Angles, Length(Angles) + 2);
  Angles[High(Angles) - 1] := 0;
  Angles[High(Angles)] := 360;
  for I := 1 to High(Angles) do
  begin
    T := Angles[I];
    J := I - 1;
    while (J >= 0) and (Angles[J] > T) do
    begin
      Angles[J + 1] := Angles[J];
      Dec(J);
    end;
    Angles[J + 1] := T;
  end;
  N := 1;
  for I := 1 to High(Angles) do
    if Angles[I] - Angles[N - 1] > 1e-3 then
    begin
      Angles[N] := Angles[I];
      Inc(N);
    end;
  Angles[N - 1] := 360;
  SetLength(Angles, N);
  Opaque := True;
  for J := 0 to High(P.Stops) do
  begin
    Color(P.Stops[J].Palette, P.Stops[J].Alpha, V);
    if V[3] < 0.999 then Opaque := False;
  end;
  Name := Make(False);
  if Opaque then
    Exit('/' + Name + ' sh'#10);
  MaskName := Make(True);
  Gs := NewName('g');
  Face.ColrExtGState := Face.ColrExtGState + '/' + Gs +
    ' << /SMask << /Type /Mask /S /Luminosity /G ' +
    PdfRef(FormObj('/' + MaskName + ' sh'#10, True, True).Id) + ' >> >> ';
  Result := 'q /' + Gs + ' gs /' + Name + ' sh Q'#10;
end;

// Composite modes of COLR: Porter-Duff modes by alpha masks, the others
// by the blend modes of PDF (plus by screen), in an isolated group
function TPdfColrWriter.Composite(P: TPixieColrPaint): AnsiString;
const
  Blends: array[12..27] of AnsiString = ('Screen', 'Screen', 'Overlay',
    'Darken', 'Lighten', 'ColorDodge', 'ColorBurn', 'HardLight', 'SoftLight',
    'Difference', 'Exclusion', 'Multiply', 'Hue', 'Saturation', 'Color',
    'Luminosity');
var
  Src, Dst, Gs: AnsiString;
begin
  Src := Paint(P.Children[0]);
  Dst := Paint(P.Children[1]);
  case P.Mode of
    0: Result := '';
    1: Result := Src;
    2: Result := Dst;
    3: Result := Dst + Src;
    4: Result := Src + Dst;
    5: Result := Masked(Src, Dst, False);
    6: Result := Masked(Dst, Src, False);
    7: Result := Masked(Src, Dst, True);
    8: Result := Masked(Dst, Src, True);
    9: Result := Dst + Masked(Src, Dst, False);
    10: Result := Src + Masked(Dst, Src, False);
    11: Result := Masked(Src, Dst, True) + Masked(Dst, Src, True);
    12..27:
      begin
        Result := Dst;
        if Src <> '' then
        begin
          Gs := NewName('g');
          Face.ColrExtGState := Face.ColrExtGState + '/' + Gs + ' << /BM /' +
            Blends[P.Mode] + ' >> ';
          Result := Result + 'q /' + Gs + ' gs /' + Form(Src) + ' Do Q'#10;
        end;
      end;
  else
    Result := Dst + Src;
  end;
  if (P.Mode >= 5) and (Result <> '') then
    Result := 'q /' + Form(Result) + ' Do Q'#10;
end;

function TPdfColrWriter.Paint(P: TPixieColrPaint): AnsiString;
var
  I: Integer;
  V: TPdfColrValues;
  Saved: TPdfColrMatrix;
  M: TPdfColrMatrix;
  Child, GlyphPath: AnsiString;
begin
  Result := '';
  if P = nil then Exit;
  case P.Kind of
    cpkLayers:
      for I := 0 to High(P.Children) do
        Result := Result + Paint(P.Children[I]);
    cpkSolid:
      if Color(P.Palette, P.Alpha, V) then
      begin
        Result := 'q ' + AlphaState(V[3]);
        // The colour of the text: the fill colour the glyph is drawn with
        if P.Palette <> $FFFF then
          Result := Result + ColrNum(V[0]) + ' ' + ColrNum(V[1]) + ' ' +
            ColrNum(V[2]) + ' rg ';
        Result := Result + FillRect + 'Q'#10;
      end;
    cpkLinear:
      Result := Linear(P);
    cpkRadial:
      Result := Radial(P);
    cpkSweep:
      Result := Sweep(P);
    cpkGlyph:
      begin
        Child := Paint(P.Children[0]);
        if Child <> '' then
        begin
          // The outline of the glyph as a path clips the paint. A glyph of
          // text in the clipping mode would do the same, but readers take
          // it for text: PDFium (Edge, Chrome) puts its glyph id in the
          // text of the page, ActualText or not.
          if Font.TtFont.GetGlyphPdfPath(P.Glyph, GlyphPath) then
          begin
            if GlyphPath <> '' then
            begin
              Result := 'q ' + GlyphPath + 'W n'#10 + Child + 'Q'#10;
              if OutlineGlyph < 0 then
                OutlineGlyph := P.Glyph;
            end;
          end
          else
          begin
            // No glyf table (CFF outlines): a glyph of the font
            Canvas.RegisterFontUsedGlyph(Font, P.Glyph, 0);
            Result := 'q BT /C ' +
              AnsiString(IntToStr(Font.TtFont.UnitsPerEm)) + ' Tf 7 Tr <' +
              AnsiString(IntToHex(P.Glyph, 4)) + '> Tj ET'#10 + Child + 'Q'#10;
          end;
        end;
      end;
    cpkClip:
      begin
        Child := Paint(P.Children[0]);
        if Child <> '' then
          Result := 'q ' + ColrNum(P.P[0]) + ' ' + ColrNum(P.P[1]) + ' ' +
            ColrNum(P.P[2] - P.P[0]) + ' ' + ColrNum(P.P[3] - P.P[1]) +
            ' re W n'#10 + Child + 'Q'#10;
      end;
    cpkTransform:
      begin
        Saved := Acc;
        for I := 0 to 5 do
          M[I] := P.P[I];
        Acc := ColrMul(M, Acc);
        Child := Paint(P.Children[0]);
        Acc := Saved;
        if Child <> '' then
          Result := 'q ' + ColrNum(M[0]) + ' ' + ColrNum(M[1]) + ' ' +
            ColrNum(M[2]) + ' ' + ColrNum(M[3]) + ' ' + ColrNum(M[4]) + ' ' +
            ColrNum(M[5]) + ' cm'#10 + Child + 'Q'#10;
      end;
    cpkComposite:
      Result := Composite(P);
  end;
end;

// The colour glyph of a glyph of a font whose colour glyphs are drawn, nil
// if the glyph is not one: COLR version 1 where the view draws it, else
// the layers of version 0. A glyph whose gradients take the colour of the
// text has a form for each colour of text.
function TPixiePdfCanvas.ColorGlyph(Font: TPixiePdfFontInfo;
  GlyphId: UInt16; Fg: TPixieWebColor): TPixiePdfColorGlyph;
var
  Face: TPixiePdfFontFace;
  Key: UInt64;
  Root, L, G, S: TPixieColrPaint;
  Layers: TPixieColrLayers;
  W: TPdfColrWriter;
  Content: AnsiString;
  Img: TPixiePdfImageInfo;
  Marker: TPixiePdfColorGlyph;
  I: Integer;
begin
  Face := Font.Face;
  if Face.ColorGlyphs = nil then
    Face.ColorGlyphs := TObjectDictionary<UInt64, TPixiePdfColorGlyph>.Create(
      [doOwnsValues]);
  Key := GlyphId;
  if Face.ColorGlyphs.TryGetValue(Key, Result) then
  begin
    if (Result = nil) or not Result.ColorDependent then Exit;
    Key := GlyphId or (UInt64(Fg.Red) shl 16) or (UInt64(Fg.Green) shl 24) or
      (UInt64(Fg.Blue) shl 32) or (UInt64(1) shl 40);
    if Face.ColorGlyphs.TryGetValue(Key, Result) then Exit;
  end;
  Result := nil;
  Root := nil;
  if FMatcher.ColorGlyphs >= 1 then
    Root := Face.TtFont.GetColrPaint(GlyphId);
  if (Root = nil) and Face.TtFont.GetColrLayers(GlyphId, Layers) then
  begin
    // Version 0: layers of glyphs filled with a colour
    Root := TPixieColrPaint.Create;
    Root.Kind := cpkLayers;
    SetLength(Root.Children, Length(Layers));
    for I := 0 to High(Layers) do
    begin
      L := TPixieColrPaint.Create;
      L.Kind := cpkGlyph;
      L.Glyph := Layers[I].Glyph;
      S := TPixieColrPaint.Create;
      S.Kind := cpkSolid;
      S.Palette := Layers[I].Palette;
      S.Alpha := 1;
      SetLength(L.Children, 1);
      L.Children[0] := S;
      Root.Children[I] := L;
    end;
  end;
  if Root = nil then
  begin
    Face.ColorGlyphs.AddOrSetValue(Key, nil);
    Exit;
  end;
  W := TPdfColrWriter.Create;
  try
    W.Canvas := Self;
    W.Font := Font;
    W.Face := Face;
    W.Fg := Fg;
    if Root.Kind = cpkClip then
    begin
      W.Region[0] := Root.P[0]; W.Region[1] := Root.P[1];
      W.Region[2] := Root.P[2]; W.Region[3] := Root.P[3];
    end
    else
    begin
      // Without a clip box the view does not clip the glyph: the box of
      // the font with a margin of an em for the transforms
      I := Face.TtFont.UnitsPerEm;
      W.Region[0] := Face.TtFont.BBoxXMin - I;
      W.Region[1] := Face.TtFont.BBoxYMin - I;
      W.Region[2] := Face.TtFont.BBoxXMax + I;
      W.Region[3] := Face.TtFont.BBoxYMax + I;
    end;
    W.Acc[0] := 1; W.Acc[1] := 0; W.Acc[2] := 0;
    W.Acc[3] := 1; W.Acc[4] := 0; W.Acc[5] := 0;
    W.OutlineGlyph := -1;
    Content := W.Paint(Root);
    // The invisible text of a glyph without an outline: drawn by a glyph of
    // its layers (in the subset as a glyph without text)
    if (W.OutlineGlyph >= 0) and not Face.TtFont.HasCffOutlines and
      not Face.TtFont.HasGlyphOutline(GlyphId) then
    begin
      if Face.TextGlyphs = nil then
        Face.TextGlyphs := TDictionary<UInt16, UInt16>.Create;
      if not Face.TextGlyphs.ContainsKey(GlyphId) then
      begin
        Face.TextGlyphs.Add(GlyphId, UInt16(W.OutlineGlyph));
        RegisterFontUsedGlyph(Font, UInt16(W.OutlineGlyph), 0);
      end;
    end;
    Result := TPixiePdfColorGlyph.Create;
    Result.Obj := FWriter.AllocObject;
    Result.Obj.AddEntry('Type', '/XObject');
    Result.Obj.AddEntry('Subtype', '/Form');
    Result.Obj.AddEntry('BBox', PdfRect(W.Region[0], W.Region[1],
      W.Region[2], W.Region[3]));
    Result.Obj.SetStream(TEncoding.ASCII.GetBytes(string(Content)), True);
    Face.ColrForms.Add(Result.Obj);
    Img := TPixiePdfImageInfo.Create;
    Img.PdfName := AllocImageName;
    Img.ObjId := Result.Obj.Id;
    FImages.Add(Img);
    Result.Info := Img;
    if W.UsesFg and (Key = GlyphId) then
    begin
      Marker := TPixiePdfColorGlyph.Create;
      Marker.ColorDependent := True;
      Face.ColorGlyphs.AddOrSetValue(GlyphId, Marker);
      Key := GlyphId or (UInt64(Fg.Red) shl 16) or (UInt64(Fg.Green) shl 24) or
        (UInt64(Fg.Blue) shl 32) or (UInt64(1) shl 40);
    end;
    Face.ColorGlyphs.AddOrSetValue(Key, Result);
  finally
    W.Free;
    Root.Free;
  end;
end;

// The form of a colour glyph at the glyph origin, scaled from units of the
// font to the size of the text (slanted for synthetic oblique), with the
// colour of the text as fill colour. The text of the glyph is the glyph
// itself, drawn invisible (as the text of scans): the glyphs of the layers
// have no text (an empty ActualText).
// InSpan: drawn in a span whose ActualText is the text of the glyph, which
// covers its layers too. A span of no text in it made MuPDF (SumatraPDF)
// repeat the ends of the text of an emoji sequence of more glyphs
procedure TPixiePdfCanvas.DrawColorGlyph(Font: TPixiePdfFontInfo;
  CG: TPixiePdfColorGlyph; GlyphId: UInt16; X, BaselineY: Single;
  const Fg: TPixieWebColor; InSpan: Boolean);
var
  K, Skew: Single;
begin
  K := Font.FontSize * 72.0 / 96.0 / Font.TtFont.UnitsPerEm;
  Skew := 0;
  if Font.SyntheticOblique then
    Skew := K * PdfObliqueSkew;
  // The mode of rendering text belongs to the graphics state: restored
  EmitLn('q BT /' + FacePageName(Font.Face, 0) + ' ' +
    PdfFloat(Font.FontSize * 72.0 / 96.0) + ' Tf 3 Tr');
  if Font.SyntheticOblique then
    EmitLn('1 0 ' + PdfFloat(PdfObliqueSkew) + ' 1 ' + PdfFloat(PxToPt(X)) +
      ' ' + PdfFloat(PxToY(BaselineY)) + ' Tm')
  else
    EmitLn(PdfFloat(PxToPt(X)) + ' ' + PdfFloat(PxToY(BaselineY)) + ' Td');
  EmitLn('<' + AnsiString(IntToHex(GlyphId, 4)) + '> Tj ET Q');
  if not InSpan then
    EmitLn('/Span << /ActualText <FEFF> >> BDC');
  EmitLn('q ' + PdfFloat(Fg.Red / 255) + ' ' + PdfFloat(Fg.Green / 255) +
    ' ' + PdfFloat(Fg.Blue / 255) + ' rg ' + PdfFloat(K) + ' 0 ' +
    PdfFloat(Skew) + ' ' + PdfFloat(K) + ' ' + PdfFloat(PxToPt(X)) + ' ' +
    PdfFloat(PxToY(BaselineY)) + ' cm /' +
    TPixiePdfImageInfo(CG.Info).PdfName + ' Do Q');
  if not InSpan then
    EmitLn('EMC');
end;

// The resources of the forms of the colour glyphs of a face, once its font
// object is known: the font (as /C) and the states, shadings and groups
// of the paints
procedure TPixiePdfCanvas.BuildColorGlyphs(Face: TPixiePdfFontFace);
var
  Res: TPixiePdfObject;
  I: Integer;
begin
  if Face.ColrForms.Count = 0 then Exit;
  Res := FWriter.AllocObject;
  Res.AddEntry('Font', '<< /C ' + PdfRef(Face.Type0ObjId) + ' >>');
  if Face.ColrExtGState <> '' then
    Res.AddEntry('ExtGState', '<< ' + Face.ColrExtGState + '>>');
  if Face.ColrShading <> '' then
    Res.AddEntry('Shading', '<< ' + Face.ColrShading + '>>');
  if Face.ColrXObject <> '' then
    Res.AddEntry('XObject', '<< ' + Face.ColrXObject + '>>');
  for I := 0 to Face.ColrForms.Count - 1 do
    Face.ColrForms[I].AddEntry('Resources', PdfRef(Res.Id));
end;

// A run of glyphs of a font (Hex: the codes of a TJ array) on the baseline
procedure TPixiePdfCanvas.EmitTextRun(RunFont: TPixiePdfFontInfo;
  RunPage: Integer; const Hex: AnsiString; RunStartX, BaselineY: Single;
  const Color: TPixieWebColor);
var
  Pt, StrokeW, X0, Y0: Single;
  {$IFDEF DARWIN}
  Ratio: Single;
  {$ENDIF}
begin
  if Hex = '' then Exit;
  Pt := RunFont.FontSize * 72.0 / 96.0;
  X0 := PxToPt(RunStartX);
  Y0 := PxToY(BaselineY);
  if RunFont.SyntheticBold then
  begin
    // Fill and stroke the glyphs with the text colour. The stroke is a
    // parameter of the text: the text stays text (selectable, same
    // glyphs of the same font) and stays sharp at any zoom. q/Q keep the
    // rendering mode, the line width and the character spacing to this
    // run. The stroke is as thick as the view makes the glyphs:
    {$IF DEFINED(MSWINDOWS)}
    // DirectWrite grows the outline by 1/50 em to the right and upwards
    // (measured): a stroke of that width, moved by half of it so that
    // the left side and the baseline stay; each glyph is wider by
    // BoldAdvance (character spacing)
    StrokeW := Pt / 50;
    X0 := X0 + StrokeW / 2;
    Y0 := Y0 + StrokeW / 2;
    {$ELSEIF NOT DEFINED(DARWIN)}
    // FreeType (FT_GlyphSlot_Embolden in cairo, the same in the FreeType
    // engine of Qt) grows the outline by 1/24 em to the right and upwards
    // (measured with GTK2 and Qt5): a stroke of that width, moved by half
    // of it so that the left side and the baseline stay; advances do not
    // change, as in the view (HarfBuzz advances)
    StrokeW := Pt / 24;
    X0 := X0 + StrokeW / 2;
    Y0 := Y0 + StrokeW / 2;
    {$ELSE}
    // as the Core Graphics canvas (SyntheticBoldWidth, as in Chrome and
    // Skia): 1/24 of the font size up to 9px, 1/32 from 36px, in between
    // linearly; advances do not change, as in the view
    if RunFont.FontSize <= 9 then
      Ratio := 1 / 24
    else if RunFont.FontSize >= 36 then
      Ratio := 1 / 32
    else
      Ratio := 1 / 24 + (RunFont.FontSize - 9) / (36 - 9) *
        (1 / 32 - 1 / 24);
    StrokeW := Pt * Ratio;
    {$ENDIF}
    EmitLn('q');
    SetPdfColor(Color, False);
    EmitLn(PdfFloat(StrokeW) + ' w');
    EmitLn('1 j');
  end;
  EmitLn('BT');
  EmitLn('/' + FacePageName(RunFont.Face, RunPage) + ' ' + PdfFloat(Pt) +
    ' Tf');
  if RunFont.SyntheticBold then
  begin
    EmitLn('2 Tr');
    if RunFont.BoldAdvance > 0 then
      EmitLn(PdfFloat(PxToPt(RunFont.BoldAdvance)) + ' Tc');
  end;
  if RunFont.SyntheticOblique then
    // Slanted around the baseline, as the view slants the glyphs
    EmitLn('1 0 ' + PdfFloat(PdfObliqueSkew) + ' 1 ' + PdfFloat(X0) +
      ' ' + PdfFloat(Y0) + ' Tm')
  else
    EmitLn(PdfFloat(X0) + ' ' + PdfFloat(Y0) + ' Td');
  // Hex: glyph codes and the kerning between them (a TJ array)
  EmitLn('[<' + Hex + '>] TJ');
  EmitLn('ET');
  if RunFont.SyntheticBold then
    EmitLn('Q');
end;

procedure TPixiePdfCanvas.DrawText(const Text: string;
  Handle: TPixieFontHandle; Color: TPixieWebColor;
  X, Y, W, H: Single);

  procedure FlushRun(RunFont: TPixiePdfFontInfo; RunPage: Integer;
    const Hex: AnsiString; RunStartX, BaselineY: Single);
  begin
    EmitTextRun(RunFont, RunPage, Hex, RunStartX, BaselineY, Color);
  end;

var
  Info, CurFont: TPixiePdfFontInfo;
  Scale, TextY, CurX, RunStartX, GlyphW, Asc: Single;
  I, Len: Integer;
  Codepoint: UInt32;
  GlyphId: UInt16;
  HexStr: AnsiString;
  UseFont: TPixiePdfFontInfo;
  Code, Page, CurPage, Kern: Integer;
  PrevGlyph: UInt16;
  KernAdjust, Cancel: Single;
  CG: TPixiePdfColorGlyph;
  Start, K: Integer;
  Sh: TPixiePdfShaped;
  Other: Boolean;
  LayoutBaseline: Single;
  VsEnd: Integer;
  VsSpan: Boolean;
begin
  if Handle = 0 then Exit;
  // Off the page (only where no matrix moved the coordinates)
  if FHasTextBand and (FMatrixLevel < 0) and
     ((Y >= FTextBandBottom) or (Y + H <= FTextBandTop)) then
    Exit;
  Info := TPixiePdfFontInfo(Handle);
  if Info.TtFont = nil then Exit;

  Scale := Info.FontSize / Info.TtFont.UnitsPerEm;
  // The baseline where the view puts it
  case FMatcher.Baseline of
    pvbMetrics:
      TextY := Y + Info.Metrics.Ascent;
    pvbLine:
      begin
        // The top of the line of the faces of the text
        Asc := 0;
        I := 1;
        Len := Length(Text);
        while I <= Len do
        begin
          Start := I;
          Codepoint := ReadUtf8Char(Text, I);
          if Codepoint = 0 then Break;
          Sh := ShapedSequence(Info, Text, Start, I);
          if Sh <> nil then
          begin
            for K := 0 to High(Sh.Glyphs) do
              if Sh.Glyphs[K].Font.RunAscent > Asc then
                Asc := Sh.Glyphs[K].Font.RunAscent;
            Continue;
          end;
          if IsVariationSelector(Codepoint) then
            Continue;
          UseFont := FontForChar(Info, Codepoint, PeekUtf8Char(Text, I));
          if UseFont.RunAscent > Asc then
            Asc := UseFont.RunAscent;
        end;
        if Asc = 0 then
          Asc := Info.RunAscent;
        TextY := Y + Asc + Info.BaselineShift;
      end;
    pvbLayout:
      begin
        // The view lays the text out with the faces of its characters: a
        // face of the font fallback or of an emoji sequence can make the
        // line higher than the font, and its baseline lower. Only then is
        // the text system asked (one layout of the text).
        if Info.LayoutAscent > 0 then
          TextY := Y + Info.LayoutAscent
        else
          TextY := Y + Info.TtFont.Ascent * Scale;
        Other := False;
        I := 1;
        Len := Length(Text);
        while (I <= Len) and not Other do
        begin
          Start := I;
          Codepoint := ReadUtf8Char(Text, I);
          if Codepoint = 0 then Break;
          if ShapedSequence(Info, Text, Start, I) <> nil then
            Other := True
          else if not IsVariationSelector(Codepoint) and
            (FontForChar(Info, Codepoint, PeekUtf8Char(Text, I)) <> Info) then
            Other := True;
        end;
        if Other and FMatcher.TextBaseline(Info.FamilyName, Info.Weight,
          Info.Italic, Info.FontSize, Text, LayoutBaseline,
          Info.CssFamily) then
          TextY := Y + LayoutBaseline;
      end;
  else
    TextY := Y + Info.TtFont.Ascent * Scale;
  end;

  SetPdfColor(Color, True);

  CurFont := Info;
  CurPage := 0;
  CurX := X;
  RunStartX := X;
  HexStr := '';
  PrevGlyph := 0;
  Cancel := 0;
  I := 1;
  Len := Length(Text);
  while I <= Len do
  begin
    Start := I;
    Codepoint := ReadUtf8Char(Text, I);
    if Codepoint = 0 then Break;
    // An emoji sequence: its glyphs as the view draws them
    Sh := ShapedSequence(Info, Text, Start, I);
    if Sh <> nil then
    begin
      FlushRun(CurFont, CurPage, HexStr, RunStartX, TextY);
      HexStr := '';
      DrawShaped(Sh, Copy(Text, Start, I - Start), CurX, TextY, Color);
      CurX := CurX + Sh.Width;
      RunStartX := CurX;
      PrevGlyph := 0;
      Cancel := 0;
      Continue;
    end;

    if IsVariationSelector(Codepoint) then
      Continue;
    UseFont := FontForChar(Info, Codepoint, PeekUtf8Char(Text, I));

    // Font changed — flush the accumulated run
    if UseFont <> CurFont then
    begin
      FlushRun(CurFont, CurPage, HexStr, RunStartX, TextY);
      HexStr := '';
      RunStartX := CurX;
      CurFont := UseFont;
      CurPage := 0;
      PrevGlyph := 0;
      Cancel := 0;
    end;

    // Get glyph from the active font
    GlyphId := CurFont.TtFont.CharToGlyph(Codepoint);
    RegisterFontUsedGlyph(CurFont, GlyphId, Codepoint);

    // Kerning of the pair (as DoMeasureText): the glyph moves by it. Cancel:
    // the character spacing of synthetic bold after a glyph without an
    // outline, which the view does not widen
    KernAdjust := Cancel;
    Cancel := 0;
    Kern := 0;
    if PrevGlyph <> 0 then
      Kern := CurFont.TtFont.GetKerning(PrevGlyph, GlyphId);
    PrevGlyph := GlyphId;
    if Kern <> 0 then
    begin
      CurX := CurX + Kern * (CurFont.FontSize / CurFont.TtFont.UnitsPerEm);
      // In thousandths of the font size, subtracted from the position
      KernAdjust := KernAdjust - Kern * 1000 / CurFont.TtFont.UnitsPerEm;
      if HexStr = '' then
        RunStartX := CurX;
    end;
    CG := nil;
    if CurFont.Face.Colr then
      CG := ColorGlyph(CurFont, GlyphId, Color);
    // A character with variation selectors (U+FE0F, U+FE0E): its glyph
    // stands for the character only in the ToUnicode map, so it gets the
    // whole text as ActualText, in a span of its own, as copying from the
    // view gives it. Not a glyph without an outline in a run of glyf
    // outlines (base glyphs of some colour fonts the view does not draw in
    // colour): PDFium leaves the text of an empty box out of the page and
    // reads it only in the run of its neighbours
    VsEnd := I;
    while (VsEnd <= Len) and IsVariationSelector(PeekUtf8Char(Text, VsEnd)) do
      ReadUtf8Char(Text, VsEnd);
    VsSpan := (VsEnd > I) and ((CG <> nil) or CurFont.Face.Bitmaps or
      CurFont.TtFont.HasCffOutlines or
      CurFont.TtFont.HasGlyphOutline(GlyphId));
    if VsSpan then
    begin
      FlushRun(CurFont, CurPage, HexStr, RunStartX, TextY);
      HexStr := '';
      RunStartX := CurX;
      EmitLn('/Span << /ActualText <FEFF' +
        PdfUtf16Hex(Copy(Text, Start, VsEnd - Start)) + '> >> BDC');
    end;
    GlyphW := CurFont.TtFont.GetGlyphWidth(GlyphId) *
      (CurFont.FontSize / CurFont.TtFont.UnitsPerEm);
    // A colour glyph: drawn by itself, the run goes on after it
    if CG <> nil then
    begin
      FlushRun(CurFont, CurPage, HexStr, RunStartX, TextY);
      HexStr := '';
      DrawColorGlyph(CurFont, CG, GlyphId, CurX, TextY, Color, VsSpan);
      if VsSpan then
        EmitLn('EMC');
      CurX := CurX + GlyphW;
      RunStartX := CurX;
      Cancel := 0;
      Continue;
    end;
    if not FaceEmbedded(CurFont.Face) or CurFont.Face.Bitmaps then
    begin
      // Not embedded, or colour bitmaps (Type 3): one-byte code in a code
      // page of the font
      Code := SimpleFontCode(CurFont.Face, Codepoint, Page);
      if Page <> CurPage then
      begin
        FlushRun(CurFont, CurPage, HexStr, RunStartX, TextY);
        HexStr := '';
        RunStartX := CurX;
        CurPage := Page;
        KernAdjust := 0;
      end;
      if (KernAdjust <> 0) and (HexStr <> '') then
        HexStr := HexStr + '>' + PdfFloat(KernAdjust) + '<';
      HexStr := HexStr + AnsiString(LowerCase(IntToHex(Code, 2)));
    end
    else
    begin
      if (KernAdjust <> 0) and (HexStr <> '') then
        HexStr := HexStr + '>' + PdfFloat(KernAdjust) + '<';
      HexStr := HexStr + AnsiString(LowerCase(IntToHex(GlyphId, 4)));
    end;
    CurX := CurX + GlyphW;
    if CurFont.BoldAdvance > 0 then
    begin
      if CurFont.TtFont.HasGlyphOutline(GlyphId) then
        CurX := CurX + CurFont.BoldAdvance
      else
        Cancel := CurFont.BoldAdvance / CurFont.FontSize * 1000;
    end;
    if VsSpan then
    begin
      FlushRun(CurFont, CurPage, HexStr, RunStartX, TextY);
      HexStr := '';
      RunStartX := CurX;
      EmitLn('EMC');
    end;
  end;

  // Flush remaining run
  FlushRun(CurFont, CurPage, HexStr, RunStartX, TextY);
end;

function TPixiePdfCanvas.PtToPx(Pt: Single): TPixiePixel;
begin
  // Exact, as CSS defines 1pt = 96/72 px: truncating lost thin lengths
  Result := Pt * 96.0 / 72.0;
end;

// ---------------------------------------------------------------------------
// Image
// ---------------------------------------------------------------------------

{$IFDEF FPC}
function TPixiePdfCanvas.LoadImageFPImage(
  const Data: TBytes): TPixieImageHandle;
var
  Img: TFPMemoryImage;
  Stream: TBytesStream;
  X, Y, W, H: Integer;
  C: TFPColor;
  Pixels: TBytes;
  Idx: Integer;
begin
  Result := 0;
  Img := TFPMemoryImage.Create(0, 0);
  try
    Stream := TBytesStream.Create(Data);
    try
      try
        Img.LoadFromStream(Stream);
      except
        Exit;
      end;
    finally
      Stream.Free;
    end;
    W := Img.Width;
    H := Img.Height;
    if (W <= 0) or (H <= 0) then Exit;

    // Convert to BGRA pixel array (matches LoadImageFromPixels expectation)
    SetLength(Pixels, W * H * 4);
    Idx := 0;
    for Y := 0 to H - 1 do
      for X := 0 to W - 1 do
      begin
        C := Img.Colors[X, Y];
        Pixels[Idx] := Byte(C.Blue shr 8);  Inc(Idx);
        Pixels[Idx] := Byte(C.Green shr 8); Inc(Idx);
        Pixels[Idx] := Byte(C.Red shr 8);   Inc(Idx);
        Pixels[Idx] := Byte(C.Alpha shr 8); Inc(Idx);
      end;

    Result := LoadImageFromPixels(W, H, @Pixels[0], W * 4);
  finally
    Img.Free;
  end;
end;
{$ENDIF}

function TPixiePdfCanvas.LoadImage(const Path: string): TPixieImageHandle;
var
  Resolved: string;
  Stream: TFileStream;
  ImgData: TBytes;
  ImgObj: TPixiePdfObject;
  Info: TPixiePdfImageInfo;
  W, H: Integer;
  IsJpeg: Boolean;
  SofLen: Integer;
  I: Integer;
begin
  Result := 0;
  Resolved := ExpandFileName(Path);
  if not FileExists(Resolved) then Exit;

  // Detect SVG by file extension
  if LowerCase(ExtractFileExt(Resolved)) = '.svg' then
  begin
    try
      Stream := TFileStream.Create(Resolved, fmOpenRead or fmShareDenyNone);
      try
        if Stream.Size < 4 then Exit;
        SetLength(ImgData, Stream.Size);
        Stream.ReadBuffer(ImgData[0], Length(ImgData));
      finally
        Stream.Free;
      end;
    except
      Exit;
    end;
    Result := LoadSvgFromData(@ImgData[0], Length(ImgData));
    Exit;
  end;

  try
    Stream := TFileStream.Create(Resolved, fmOpenRead or fmShareDenyNone);
    try
      if Stream.Size < 4 then Exit;
      SetLength(ImgData, Stream.Size);
      Stream.ReadBuffer(ImgData[0], Length(ImgData));
    finally
      Stream.Free;
    end;
  except
    Exit;
  end;

  // Detect JPEG by FF D8 FF header
  IsJpeg := (ImgData[0] = $FF) and (ImgData[1] = $D8) and (ImgData[2] = $FF);

  if IsJpeg then
  begin
    // Parse JPEG SOF marker for dimensions
    W := 0;
    H := 0;
    I := 2;
    while I < Length(ImgData) - 8 do
    begin
      if ImgData[I] = $FF then
      begin
        if (ImgData[I + 1] >= $C0) and (ImgData[I + 1] <= $C3) then
        begin
          H := (ImgData[I + 5] shl 8) or ImgData[I + 6];
          W := (ImgData[I + 7] shl 8) or ImgData[I + 8];
          Break;
        end;
        SofLen := (ImgData[I + 2] shl 8) or ImgData[I + 3];
        Inc(I, 2 + SofLen);
      end
      else
        Inc(I);
    end;

    if (W = 0) or (H = 0) then Exit;

    ImgObj := FWriter.AllocObject;
    ImgObj.AddEntry('Type', '/XObject');
    ImgObj.AddEntry('Subtype', '/Image');
    ImgObj.AddEntry('Width', AnsiString(IntToStr(W)));
    ImgObj.AddEntry('Height', AnsiString(IntToStr(H)));
    ImgObj.AddEntry('ColorSpace', '/DeviceRGB');
    ImgObj.AddEntry('BitsPerComponent', '8');
    ImgObj.AddEntry('Filter', '/DCTDecode');
    ImgObj.SetStream(ImgData, False); // JPEG is already compressed
    ImgObj.CompressStream := False;

    Info := TPixiePdfImageInfo.Create;
    Info.PdfName := AllocImageName;
    Info.ObjId := ImgObj.Id;
    Info.SmaskObjId := 0;
    Info.ImgWidth := W;
    Info.ImgHeight := H;
    FImages.Add(Info);
    Result := TPixieImageHandle(Info);
  end
  {$IFDEF FPC}
  else
  begin
    // Decode PNG/BMP/GIF via FPImage and create from raw pixels
    Result := LoadImageFPImage(ImgData);
  end
  {$ENDIF}
  ;
end;

function TPixiePdfCanvas.LoadImageFromPixels(Width, Height: Integer;
  Pixels: Pointer; Pitch: Integer): TPixieImageHandle;
var
  ImgObj, SmaskObj: TPixiePdfObject;
  Info: TPixiePdfImageInfo;
  RgbData, AlphaData: TBytes;
  X, Y: Integer;
  Src: PByte;
  HasAlpha: Boolean;
  B, G, R, A: Byte;
  RgbIdx, AlphaIdx: Integer;
begin
  Result := 0;
  if (Width <= 0) or (Height <= 0) or (Pixels = nil) then Exit;

  // Split BGRA pixels into RGB + Alpha
  SetLength(RgbData, Width * Height * 3);
  SetLength(AlphaData, Width * Height);
  HasAlpha := False;
  RgbIdx := 0;
  AlphaIdx := 0;

  for Y := 0 to Height - 1 do
  begin
    Src := PByte(Pixels) + Y * Pitch;
    for X := 0 to Width - 1 do
    begin
      B := Src^; Inc(Src);
      G := Src^; Inc(Src);
      R := Src^; Inc(Src);
      A := Src^; Inc(Src);

      // Un-premultiply alpha
      if (A > 0) and (A < 255) then
      begin
        R := Min(255, R * 255 div A);
        G := Min(255, G * 255 div A);
        B := Min(255, B * 255 div A);
      end;

      RgbData[RgbIdx] := R; Inc(RgbIdx);
      RgbData[RgbIdx] := G; Inc(RgbIdx);
      RgbData[RgbIdx] := B; Inc(RgbIdx);
      AlphaData[AlphaIdx] := A; Inc(AlphaIdx);

      if A <> 255 then HasAlpha := True;
    end;
  end;

  // Create SMask if needed
  SmaskObj := nil;
  if HasAlpha then
  begin
    SmaskObj := FWriter.AllocObject;
    SmaskObj.AddEntry('Type', '/XObject');
    SmaskObj.AddEntry('Subtype', '/Image');
    SmaskObj.AddEntry('Width', AnsiString(IntToStr(Width)));
    SmaskObj.AddEntry('Height', AnsiString(IntToStr(Height)));
    SmaskObj.AddEntry('ColorSpace', '/DeviceGray');
    SmaskObj.AddEntry('BitsPerComponent', '8');
    SmaskObj.SetStream(AlphaData, True);
  end;

  // Create image object
  ImgObj := FWriter.AllocObject;
  ImgObj.AddEntry('Type', '/XObject');
  ImgObj.AddEntry('Subtype', '/Image');
  ImgObj.AddEntry('Width', AnsiString(IntToStr(Width)));
  ImgObj.AddEntry('Height', AnsiString(IntToStr(Height)));
  ImgObj.AddEntry('ColorSpace', '/DeviceRGB');
  ImgObj.AddEntry('BitsPerComponent', '8');
  if SmaskObj <> nil then
    ImgObj.AddEntry('SMask', PdfRef(SmaskObj.Id));
  ImgObj.SetStream(RgbData, True);

  Info := TPixiePdfImageInfo.Create;
  Info.PdfName := AllocImageName;
  Info.ObjId := ImgObj.Id;
  if SmaskObj <> nil then
    Info.SmaskObjId := SmaskObj.Id
  else
    Info.SmaskObjId := 0;
  Info.ImgWidth := Width;
  Info.ImgHeight := Height;
  FImages.Add(Info);
  Result := TPixieImageHandle(Info);
end;

procedure TPixiePdfCanvas.FreeImage(Handle: TPixieImageHandle);
begin
  // Images are owned by FImages list; freed on canvas destroy
end;

procedure TPixiePdfCanvas.GetImageSize(Handle: TPixieImageHandle;
  out W, H: Single);
var
  Info: TPixiePdfImageInfo;
begin
  W := 0;
  H := 0;
  if Handle = 0 then Exit;
  Info := TPixiePdfImageInfo(Handle);
  W := Info.ImgWidth;
  H := Info.ImgHeight;
end;

procedure TPixiePdfCanvas.DrawImage(Handle: TPixieImageHandle;
  DstX, DstY, DstW, DstH: Single);
var
  Info: TPixiePdfImageInfo;
  PX, PY, PW, PH: Single;
begin
  if Handle = 0 then Exit;
  Info := TPixiePdfImageInfo(Handle);

  PW := PxToPt(DstW);
  PH := PxToPt(DstH);
  PX := PxToPt(DstX);
  PY := PxToY(DstY + DstH); // bottom-left in PDF

  EmitLn('q');
  // Transformation matrix: scale and translate
  EmitLn(PdfFloat(PW) + ' 0 0 ' + PdfFloat(PH) + ' ' +
         PdfFloat(PX) + ' ' + PdfFloat(PY) + ' cm');
  EmitLn('/' + Info.PdfName + ' Do');
  EmitLn('Q');
end;

// ---------------------------------------------------------------------------
// Shapes
// ---------------------------------------------------------------------------

procedure TPixiePdfCanvas.FillEllipse(X, Y, W, H: Single;
  Color: TPixieWebColor);
var
  CX, CY, RX, RY: Single;
begin
  if Color.Alpha = 0 then Exit;
  CX := PxToPt(X + W / 2);
  CY := PxToY(Y + H / 2);
  RX := PxToPt(W / 2);
  RY := PxToPt(H / 2);

  SetPdfColor(Color, True);
  EmitBezierEllipse(CX, CY, RX, RY);
  EmitLn('f');
end;

procedure TPixiePdfCanvas.DrawEllipse(X, Y, W, H: Single;
  Color: TPixieWebColor; StrokeWidth: Single);
var
  CX, CY, RX, RY: Single;
begin
  if Color.Alpha = 0 then Exit;
  CX := PxToPt(X + W / 2);
  CY := PxToY(Y + H / 2);
  RX := PxToPt(W / 2);
  RY := PxToPt(H / 2);

  SetPdfColor(Color, False);
  EmitLn(PdfFloat(PxToPt(StrokeWidth)) + ' w');
  EmitBezierEllipse(CX, CY, RX, RY);
  EmitLn('S');
end;

procedure TPixiePdfCanvas.DrawRect(X, Y, W, H: Single;
  Color: TPixieWebColor; StrokeWidth: Single);
var
  PX, PY, PW, PH: Single;
begin
  if Color.Alpha = 0 then Exit;
  PX := PxToPt(X);
  PY := PxToY(Y + H);
  PW := PxToPt(W);
  PH := PxToPt(H);

  SetPdfColor(Color, False);
  EmitLn(PdfFloat(PxToPt(StrokeWidth)) + ' w');
  EmitLn(PdfFloat(PX) + ' ' + PdfFloat(PY) + ' ' +
         PdfFloat(PW) + ' ' + PdfFloat(PH) + ' re S');
end;

procedure TPixiePdfCanvas.DrawLine(X1, Y1, X2, Y2: Single;
  Color: TPixieWebColor; StrokeWidth: Single;
  Style: TPixieTextDecorationStyle);
var
  PtW: Single;
begin
  if Color.Alpha = 0 then Exit;
  SetPdfColor(Color, False);
  PtW := PxToPt(StrokeWidth);
  EmitLn(PdfFloat(PtW) + ' w');
  if Style = tdsDotted then
    EmitLn('[' + PdfFloat(PtW) + ' ' + PdfFloat(PtW * 2) + '] 0 d')
  else if Style = tdsDashed then
    EmitLn('[' + PdfFloat(PtW * 3) + ' ' + PdfFloat(PtW * 2) + '] 0 d')
  else
    EmitLn('[] 0 d');
  EmitLn(PdfFloat(PxToPt(X1)) + ' ' + PdfFloat(PxToY(Y1)) + ' m ' +
         PdfFloat(PxToPt(X2)) + ' ' + PdfFloat(PxToY(Y2)) + ' l S');
end;

procedure TPixiePdfCanvas.StrokePolyline(const Points: array of Single;
  Color: TPixieWebColor; StrokeWidth: Single);
var
  I, Count: Integer;
begin
  Count := Length(Points) div 2;
  if (Count < 2) or (Color.Alpha = 0) then Exit;

  SetPdfColor(Color, False);
  EmitLn(PdfFloat(PxToPt(StrokeWidth)) + ' w');
  EmitLn('[] 0 d');

  EmitLn(PdfFloat(PxToPt(Points[0])) + ' ' +
         PdfFloat(PxToY(Points[1])) + ' m');
  for I := 1 to Count - 1 do
    EmitLn(PdfFloat(PxToPt(Points[I * 2])) + ' ' +
           PdfFloat(PxToY(Points[I * 2 + 1])) + ' l');
  EmitLn('S');
end;

// ---------------------------------------------------------------------------
// SVG loading
// ---------------------------------------------------------------------------

function TPixiePdfCanvas.LoadSvgFromData(Data: Pointer;
  Size: Integer): TPixieImageHandle;
var
  Renderer: TPixieSvgRenderer;
  Info: TPixiePdfImageInfo;
  ObjId: Integer;
  W, H: Single;
begin
  Result := 0;
  if (Data = nil) or (Size <= 0) then Exit;

  Renderer := TPixieSvgRenderer.Create(FWriter, FFontCache);
  try
    ObjId := Renderer.RenderToFormXObject(Data, Size, W, H);
  finally
    Renderer.Free;
  end;

  if ObjId = 0 then Exit;

  Info := TPixiePdfImageInfo.Create;
  Info.PdfName := AllocImageName;
  Info.ObjId := ObjId;
  Info.SmaskObjId := 0;
  Info.ImgWidth := Round(W);
  Info.ImgHeight := Round(H);
  FImages.Add(Info);
  Result := TPixieImageHandle(Info);
end;

// ---------------------------------------------------------------------------
// Path API
// ---------------------------------------------------------------------------

procedure TPixiePdfCanvas.BeginPath;
begin
  // PDF has implicit path state — nothing to do
end;

procedure TPixiePdfCanvas.MoveTo(X, Y: Single);
begin
  EmitLn(PdfFloat(PxToPt(X)) + ' ' + PdfFloat(PxToY(Y)) + ' m');
end;

procedure TPixiePdfCanvas.LineTo(X, Y: Single);
begin
  EmitLn(PdfFloat(PxToPt(X)) + ' ' + PdfFloat(PxToY(Y)) + ' l');
end;

procedure TPixiePdfCanvas.CurveTo(X1, Y1, X2, Y2, X3, Y3: Single);
begin
  EmitLn(PdfFloat(PxToPt(X1)) + ' ' + PdfFloat(PxToY(Y1)) + ' ' +
         PdfFloat(PxToPt(X2)) + ' ' + PdfFloat(PxToY(Y2)) + ' ' +
         PdfFloat(PxToPt(X3)) + ' ' + PdfFloat(PxToY(Y3)) + ' c');
end;

procedure TPixiePdfCanvas.ClosePath;
begin
  EmitLn('h');
end;

procedure TPixiePdfCanvas.FillPath(Color: TPixieWebColor;
  FillRule: TPixieFillRule);
begin
  if Color.Alpha = 0 then Exit;
  SetPdfColor(Color, True);
  if FillRule = frEvenOdd then
    EmitLn('f*')
  else
    EmitLn('f');
end;

procedure TPixiePdfCanvas.StrokePath(Color: TPixieWebColor;
  Width: Single);
begin
  if Color.Alpha = 0 then Exit;
  if FPathLineCap <> lcButt then
    EmitLn(AnsiString(IntToStr(Ord(FPathLineCap)) + ' J'));
  if FPathLineJoin <> ljMiter then
    EmitLn(AnsiString(IntToStr(Ord(FPathLineJoin)) + ' j'));
  EmitDashPattern;
  SetPdfColor(Color, False);
  EmitLn(PdfFloat(PxToPt(Width)) + ' w');
  EmitLn('S');
end;

procedure TPixiePdfCanvas.FillAndStrokePath(FillColor: TPixieWebColor;
  StrokeColor: TPixieWebColor; StrokeWidth: Single;
  FillRule: TPixieFillRule);
begin
  if FPathLineCap <> lcButt then
    EmitLn(AnsiString(IntToStr(Ord(FPathLineCap)) + ' J'));
  if FPathLineJoin <> ljMiter then
    EmitLn(AnsiString(IntToStr(Ord(FPathLineJoin)) + ' j'));
  EmitDashPattern;
  SetPdfColor(FillColor, True);
  SetPdfColor(StrokeColor, False);
  EmitLn(PdfFloat(PxToPt(StrokeWidth)) + ' w');
  if FillRule = frEvenOdd then
    EmitLn('B*')
  else
    EmitLn('B');
end;

procedure TPixiePdfCanvas.ClipPath(FillRule: TPixieFillRule);
begin
  if FillRule = frEvenOdd then
    EmitLn('W* n')
  else
    EmitLn('W n');
end;

procedure TPixiePdfCanvas.ConcatMatrix(A, B, C, D, E, F: Single);
begin
  // Note: PDF uses a different coordinate system (Y-up).
  // This method emits the raw cm operator; the caller is responsible
  // for coordinate conversion if needed. SVG rendering uses SvgToPdf
  // which handles its own coordinate system.
  if (FMatrixLevel < 0) or (FStateLevel < FMatrixLevel) then
    FMatrixLevel := FStateLevel;
  EmitLn(PdfFloat(A) + ' ' + PdfFloat(B) + ' ' +
         PdfFloat(C) + ' ' + PdfFloat(D) + ' ' +
         PdfFloat(PxToPt(E)) + ' ' + PdfFloat(PxToY(F)) + ' cm');
end;

function TPixiePdfCanvas.CollectsLinks: Boolean;
begin
  Result := FCreateLinks and (FCurrentPage <> nil);
end;

procedure TPixiePdfCanvas.AddLinkArea(const Url: string;
  const R: TPixiePosition);
var
  Link: TPixiePdfLinkInfo;
begin
  if not CollectsLinks or (Url = '') or (R.Width <= 0) or
     (R.Height <= 0) then
    Exit;
  Link := TPixiePdfLinkInfo.Create;
  Link.Page := FCurrentPage;
  Link.Url := Url;
  Link.X1 := PxToPt(R.X);
  Link.Y1 := PxToY(R.Y + R.Height);
  Link.X2 := PxToPt(R.X + R.Width);
  Link.Y2 := PxToY(R.Y);
  FLinks.Add(Link);
end;

procedure TPixiePdfCanvas.AddLinkTarget(const Name: string; X, Y: Single);
var
  Target: TPixiePdfLinkTarget;
begin
  // The first element with the name wins, as in browsers
  if not CollectsLinks or (Name = '') or FLinkTargets.ContainsKey(Name) then
    Exit;
  Target.Page := FCurrentPage;
  Target.X := PxToPt(X);
  Target.Y := PxToY(Y);
  FLinkTargets.Add(Name, Target);
end;

function TPixiePdfCanvas.SupportsTransform: Boolean;
begin
  // The HTML CSS-transform path passes relative draw-space matrices, which the
  // per-primitive PDF coordinate conversion cannot honour. Opt out so those
  // elements render untransformed in PDF rather than mis-placed off-page.
  Result := False;
end;

procedure TPixiePdfCanvas.BeginOffscreen(Width, Height: Integer;
  ClearColor: TPixieWebColor);
begin
end;

procedure TPixiePdfCanvas.EndOffscreen;
begin
end;

procedure TPixiePdfCanvas.SaveAsPng(Stream: TStream);
begin
end;

procedure TPixiePdfCanvas.SaveAsBmp(Stream: TStream);
begin
end;

end.
