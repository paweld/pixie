unit Pixie.PdfFontMatch;

// Font selection of the PDF canvas made by the text system of the view of
// this program, so that the PDF uses the faces of the preview: the same
// file and face, and the same synthetic bold and oblique.
//
// Windows: DirectWrite, as TPixieD2DCanvas does it. System fonts come from
// the system font collection; fonts installed from memory (@font-face)
// from a custom collection made of the same font data, where a family is
// found by its Win32 family name (the name the container gives the canvas)
// and asked for with the stretch of its faces. GetFirstMatchingFont picks
// the face and tells the simulations, as for the text layouts of the view.
// The glyphs of emoji sequences come from a text layout of the text, made
// as the D2D canvas makes it, drawn by a text renderer that keeps them.
//
// GTK (Linux and other Unixes, not Qt): fontconfig, with the pattern Pango
// makes for the view, and Pango's itemization for the font fallback (see
// TPdfFcMatcher).
//
// Qt5 and Qt6 on Linux (x86): the font database of Qt, with the QFont of
// the view (QFontInfo) and QTextLayout for the font fallback and the
// shaping of emoji sequences (see TPdfQtMatcher).
//
// Other platforms: Available is False and the PDF canvas uses its own
// lookup (see TPixiePdfCanvas.FindOrCreateFont).

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

interface

uses
  SysUtils, Classes, Generics.Collections{$IFNDEF FPC}, Pixie.Types{$ENDIF};

type
  TPixieFontMatch = record
    Path: string;           // file of a system font
    FaceIndex: Integer;     // face in a font collection file (.ttc)
    MemoryFont: PtrUInt;    // key given to AddMemoryFont, 0: system font
    SimulatedBold: Boolean;
    SimulatedOblique: Boolean;
    // Instance of a variable font the view draws ('' = the default one):
    // 'instance=N' (named instance) and/or axis values ('wght=550,...'),
    // for TPixieTrueTypeFont.SetVariation
    Variation: string;
    // The text system of the view chose the face only: the PDF canvas
    // decides synthetic bold and oblique by the rules of the view of this
    // platform (Qt: they depend on the size), not SimulatedBold/Oblique
    RuleSimulations: Boolean;
    // Ascent of the face in a run of text of the view, in ems (GTK: as
    // Pango lays it out); 0 if not known
    Ascent: Single;
  end;

  // Font metrics the view gives a font (family, weight, style and size):
  // CSS pixels
  TPixieViewMetrics = record
    Ascent, Descent, Height, XHeight, ChWidth: Single;
  end;

  // Where the view puts the baseline of a text drawn at Y: Y plus the
  // ascent of the face of the font (pvbFont), of its metrics (pvbMetrics,
  // Qt: QPainter::drawText at the ascent of QFontMetrics), or the highest
  // ascent of the faces of the text (pvbLine, GTK: the top of a Pango
  // layout at Y), or the baseline of the layout of the text (pvbLayout,
  // D2D: the IDWriteTextLayout the canvas draws a text with, whose line
  // takes the faces of all its characters, font fallback included)
  TPixieViewBaseline = (pvbFont, pvbMetrics, pvbLine, pvbLayout);

  TPixieFallbackMatch = record
    Found: Boolean;
    M: TPixieFontMatch;
    Scale: Single;
  end;

  // A glyph of a text as the text system of the view lays it out: the
  // glyph of a face (M), drawn at the font size times Scale, at X, Y from
  // the start of the text on the baseline (CSS pixels, Y down)
  TPixieShapedGlyph = record
    M: TPixieFontMatch;
    Scale: Single;
    Glyph: UInt32;
    X, Y: Single;
  end;

  // The glyphs of a text and its advance (CSS pixels)
  TPixieShapedText = record
    Found: Boolean;
    Glyphs: TArray<TPixieShapedGlyph>;
    Width: Single;
  end;

  TPixieFontMatcher = class
  private
    FImpl: TObject;
    FCache: TDictionary<string, TPixieFontMatch>;
    FFamilies: TDictionary<string, Boolean>;
    FFallbacks: TDictionary<string, TPixieFallbackMatch>;
    FMetrics: TDictionary<string, TPixieViewMetrics>;
    FShapes: TDictionary<string, TPixieShapedText>;
    FBaselines: TDictionary<string, Single>;
  public
    constructor Create;
    destructor Destroy; override;
    // False where the platform has no font matcher here
    function Available: Boolean;
    // A font installed from memory; Key is not 0. The data is copied.
    procedure AddMemoryFont(Key: PtrUInt; Data: Pointer; Size: Integer);
    procedure RemoveMemoryFont(Key: PtrUInt);
    // The family is there: a font installed from memory or a system font
    function HasFamily(const Family: string): Boolean;
    // The face the view uses for the family, weight and style. Size: the
    // font size in pixels (Qt keeps the face it chose for a QFont of the
    // family, weight, style and pixel size, also when fonts are installed
    // later, so the face is asked for with the QFont of the Qt canvas)
    function Match(const Family: string; Weight: Integer; Italic: Boolean;
      out M: TPixieFontMatch; Size: Single = 0): Boolean;
    // The face the view uses for a character the face of the family has
    // not (font fallback); Scale: of the font size, as the view scales it.
    // Selector: the variation selector after the character, 0 if none
    // (U+FE0F asks for the emoji presentation, which chooses the font)
    // Families: the CSS font-family list of the font, as the canvas gets
    // it (Windows: the D2D canvas draws a run of emoji or text
    // presentation in a family of the list, see PixiePresentationFamily);
    // also for Shape and TextBaseline
    function MatchFallback(const Family: string; Weight: Integer;
      Italic: Boolean; Codepoint: UInt32; out M: TPixieFontMatch;
      out Scale: Single; Selector: UInt32 = 0; Size: Single = 0;
      const Families: string = ''): Boolean;
    // The metrics the view gives the font (as the canvas of the view asks
    // the text system for them); False: not known here
    function ViewMetrics(const Family: string; Weight: Integer;
      Italic: Boolean; Size: Single; out VM: TPixieViewMetrics): Boolean;
    // The lines of normal line height of the family, weight, style and size
    // (pixels) as the view has them in place of ViewMetrics (Linux:
    // PixieFcLineMetrics); False where it takes ViewMetrics
    function LineMetrics(const Family: string; Weight: Integer;
      Italic: Boolean; Size: Single;
      out Ascent, Descent, Height: Double): Boolean;
    // The glyphs the view draws a text (UTF-8) with, in the font of the
    // family, weight, style and size (pixels): the faces the text system
    // takes for its characters and the glyphs its shaping makes of them
    // (an emoji sequence becomes one glyph of a colour font); False: not
    // known here
    function Shape(const Family: string; Weight: Integer; Italic: Boolean;
      Size: Single; const Text: string; out R: TPixieShapedText;
      const Families: string = ''): Boolean;
    function Baseline: TPixieViewBaseline;
    // pvbLayout: the baseline of the text (UTF-8) in the font of the
    // family, weight, style and size (pixels), from the top of its layout
    // in the view; False: not known here
    function TextBaseline(const Family: string; Weight: Integer;
      Italic: Boolean; Size: Single; const Text: string;
      out B: Single; const Families: string = ''): Boolean;
    // The colour glyphs of layers (COLR) the view draws in colour: -1 none
    // (the outlines of the glyphs), 0 version 0, 1 versions 0 and 1
    function ColorGlyphs: Integer;
  end;

implementation

{$IF DEFINED(FPC) AND DEFINED(UNIX) AND NOT DEFINED(DARWIN)}
  {$IF DEFINED(LCLqt) OR DEFINED(LCLqt5) OR DEFINED(LCLqt6)}
    {$IF (DEFINED(LCLqt5) OR DEFINED(LCLqt6)) AND
      (DEFINED(CPUX86_64) OR DEFINED(CPUI386))}
      {$DEFINE PIXIE_PDF_FONTCONFIG}
      {$DEFINE PIXIE_PDF_QT}
      {$IFDEF LCLqt6}
        {$DEFINE PIXIE_PDF_QT6}
      {$ENDIF}
    {$ENDIF}
  {$ELSE}
    {$DEFINE PIXIE_PDF_FONTCONFIG}
  {$ENDIF}
{$ENDIF}
// macOS with the Core Graphics canvas (the Qt widgetsets there have no
// font matcher here)
{$IF DEFINED(FPC) AND DEFINED(DARWIN) AND NOT (DEFINED(LCLqt) OR DEFINED(LCLqt5) OR DEFINED(LCLqt6))}
  {$DEFINE PIXIE_PDF_CORETEXT}
{$ENDIF}

{$IFDEF PIXIE_PDF_FONTCONFIG}
uses
  dynlibs, Pixie.FontDescription
  {$IFDEF PIXIE_PDF_QT6}, qt6{$ELSE}{$IFDEF PIXIE_PDF_QT}, qt5{$ENDIF}{$ENDIF}
  {$IFDEF PIXIE_PDF_QT}, Pixie.Utf8{$ENDIF};
{$ENDIF}

{$IFDEF PIXIE_PDF_CORETEXT}
uses
  MacOSAll, Pixie.FontFace, Pixie.FontDescription;
{$ENDIF}

{$IFDEF MSWINDOWS}
uses
  {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF}, Pixie.FontDescription;

// ---------------------------------------------------------------------------
// The DirectWrite interfaces used here (methods not called are only
// placeholders that keep the order of the virtual method tables)
// ---------------------------------------------------------------------------

const
  DWRITE_FACTORY_TYPE_ISOLATED = 1;
  DWRITE_FONT_STRETCH_NORMAL = 5;
  DWRITE_FONT_STYLE_NORMAL = 0;
  DWRITE_FONT_STYLE_ITALIC = 2;
  DWRITE_FONT_SIMULATIONS_BOLD = 1;
  DWRITE_FONT_SIMULATIONS_OBLIQUE = 2;
  DWRITE_INFORMATIONAL_STRING_WIN32_FAMILY_NAMES = 11;

type
  IPdfDWFactory = interface;
  IPdfDWFontFile = interface;
  IPdfDWFontFileStream = interface;
  IPdfDWFontFileEnumerator = interface;
  IPdfDWFontCollection = interface;
  IPdfDWFontFamily = interface;
  IPdfDWFont = interface;
  IPdfDWFontFace = interface;
  IPdfDWLocalizedStrings = interface;
  IPdfDWFontFallback = interface;
  IPdfDWTextFormat = interface;
  IPdfDWTextLayout = interface;

  IPdfDWFontFileLoader = interface(IUnknown)
  ['{727cad4e-d6af-4c9e-8a08-d695b11caa49}']
    function CreateStreamFromKey(fontFileReferenceKey: Pointer;
      fontFileReferenceKeySize: Cardinal;
      out fontFileStream: IPdfDWFontFileStream): HResult; stdcall;
  end;

  IPdfDWLocalFontFileLoader = interface(IPdfDWFontFileLoader)
  ['{b2d9f3ec-c9fe-4a11-a2ec-d86208f7c0a2}']
    function GetFilePathLengthFromKey(fontFileReferenceKey: Pointer;
      fontFileReferenceKeySize: Cardinal;
      out filePathLength: Cardinal): HResult; stdcall;
    function GetFilePathFromKey(fontFileReferenceKey: Pointer;
      fontFileReferenceKeySize: Cardinal; filePath: PWideChar;
      filePathSize: Cardinal): HResult; stdcall;
    function GetLastWriteTimeFromKey(fontFileReferenceKey: Pointer;
      fontFileReferenceKeySize: Cardinal;
      out lastWriteTime: UInt64): HResult; stdcall;
  end;

  IPdfDWFontFileStream = interface(IUnknown)
  ['{6d4865fe-0ab8-4d91-8f62-5dd6be34a3e0}']
    function ReadFileFragment(out fragmentStart: Pointer;
      fileOffset, fragmentSize: UInt64;
      out fragmentContext: Pointer): HResult; stdcall;
    procedure ReleaseFileFragment(fragmentContext: Pointer); stdcall;
    function GetFileSize(out fileSize: UInt64): HResult; stdcall;
    function GetLastWriteTime(out lastWriteTime: UInt64): HResult; stdcall;
  end;

  IPdfDWFontFileEnumerator = interface(IUnknown)
  ['{72755049-5ff7-435d-8348-4be97cfa6c7c}']
    function MoveNext(out hasCurrentFile: LongBool): HResult; stdcall;
    function GetCurrentFontFile(
      out fontFile: IPdfDWFontFile): HResult; stdcall;
  end;

  IPdfDWFontCollectionLoader = interface(IUnknown)
  ['{cca920e4-52f0-492b-bfa8-29c72ee0a468}']
    function CreateEnumeratorFromKey(factory: IPdfDWFactory;
      collectionKey: Pointer; collectionKeySize: Cardinal;
      out fontFileEnumerator: IPdfDWFontFileEnumerator): HResult; stdcall;
  end;

  IPdfDWFontFile = interface(IUnknown)
  ['{739d886a-cef5-47dc-8769-1a8b41bebbb0}']
    function GetReferenceKey(out fontFileReferenceKey: Pointer;
      out fontFileReferenceKeySize: Cardinal): HResult; stdcall;
    function GetLoader(
      out fontFileLoader: IPdfDWFontFileLoader): HResult; stdcall;
  end;

  IPdfDWFontFace = interface(IUnknown)
  ['{5f49804d-7024-4d43-bfa9-d25984f53849}']
    function GetType: Integer; stdcall;
    function GetFiles(var numberOfFiles: Cardinal;
      fontFiles: Pointer): HResult; stdcall;
    function GetIndex: Cardinal; stdcall;
    function GetSimulations: Integer; stdcall;
    function IsSymbolFont_: LongBool; stdcall;
    procedure GetMetrics_; stdcall;
    function GetGlyphCount_: Word; stdcall;
    function GetDesignGlyphMetrics_: HResult; stdcall;
    function GetGlyphIndices(codePoints: PCardinal; codePointCount: Cardinal;
      glyphIndices: PWord): HResult; stdcall;
    function TryGetFontTable(openTypeTableTag: Cardinal;
      out tableData: Pointer; out tableSize: Cardinal;
      out tableContext: Pointer; out exists: LongBool): HResult; stdcall;
    procedure ReleaseFontTable(tableContext: Pointer); stdcall;
  end;

  IPdfDWLocalizedStrings = interface(IUnknown)
  ['{08256209-099a-4b34-b86d-c22b110e7771}']
    function GetCount: Cardinal; stdcall;
    function FindLocaleName(localeName: PWideChar; out index: Cardinal;
      out exists: LongBool): HResult; stdcall;
    function GetLocaleNameLength(index: Cardinal;
      out length: Cardinal): HResult; stdcall;
    function GetLocaleName(index: Cardinal; localeName: PWideChar;
      size: Cardinal): HResult; stdcall;
    function GetStringLength(index: Cardinal;
      out length: Cardinal): HResult; stdcall;
    function GetString(index: Cardinal; stringBuffer: PWideChar;
      size: Cardinal): HResult; stdcall;
  end;

  IPdfDWFontCollection = interface(IUnknown)
  ['{a84cee02-3eea-4eee-a827-87c1a02a0fcc}']
    function GetFontFamilyCount: Cardinal; stdcall;
    function GetFontFamily(index: Cardinal;
      out fontFamily: IPdfDWFontFamily): HResult; stdcall;
    function FindFamilyName(familyName: PWideChar; out index: Cardinal;
      out exists: LongBool): HResult; stdcall;
  end;

  IPdfDWFontFamily = interface(IUnknown)
  ['{da20d8ef-812a-4c43-9802-62ec4abd7add}']
    // IDWriteFontList
    function GetFontCollection(
      out fontCollection: IPdfDWFontCollection): HResult; stdcall;
    function GetFontCount: Cardinal; stdcall;
    function GetFont(index: Cardinal; out font: IPdfDWFont): HResult; stdcall;
    // IDWriteFontFamily
    function GetFamilyNames(
      out names: IPdfDWLocalizedStrings): HResult; stdcall;
    function GetFirstMatchingFont(weight, stretch, style: Integer;
      out matchingFont: IPdfDWFont): HResult; stdcall;
  end;

  IPdfDWFont = interface(IUnknown)
  ['{acd16696-8c14-4f5d-877e-fe3fc1d32737}']
    function GetFontFamily(
      out fontFamily: IPdfDWFontFamily): HResult; stdcall;
    function GetWeight: Integer; stdcall;
    function GetStretch: Integer; stdcall;
    function GetStyle: Integer; stdcall;
    function IsSymbolFont: LongBool; stdcall;
    function GetFaceNames(out names: IPdfDWLocalizedStrings): HResult; stdcall;
    function GetInformationalStrings(informationalStringID: Integer;
      out informationalStrings: IPdfDWLocalizedStrings;
      out exists: LongBool): HResult; stdcall;
    function GetSimulations: Integer; stdcall;
    procedure GetMetrics(metrics: Pointer); stdcall;
    function HasCharacter(unicodeValue: Cardinal;
      out exists: LongBool): HResult; stdcall;
    function CreateFontFace(out fontFace: IPdfDWFontFace): HResult; stdcall;
  end;

  IPdfDWFactory = interface(IUnknown)
  ['{b859ee5a-d838-4b5b-a2e8-1adc7d93db48}']
    function GetSystemFontCollection(
      out fontCollection: IPdfDWFontCollection;
      checkForUpdates: LongBool): HResult; stdcall;
    function CreateCustomFontCollection(
      collectionLoader: IPdfDWFontCollectionLoader;
      collectionKey: Pointer; collectionKeySize: Cardinal;
      out fontCollection: IPdfDWFontCollection): HResult; stdcall;
    function RegisterFontCollectionLoader(
      fontCollectionLoader: IPdfDWFontCollectionLoader): HResult; stdcall;
    function UnregisterFontCollectionLoader(
      fontCollectionLoader: IPdfDWFontCollectionLoader): HResult; stdcall;
    function CreateFontFileReference(filePath: PWideChar;
      lastWriteTime: Pointer; out fontFile: IPdfDWFontFile): HResult; stdcall;
    function CreateCustomFontFileReference(fontFileReferenceKey: Pointer;
      fontFileReferenceKeySize: Cardinal;
      fontFileLoader: IPdfDWFontFileLoader;
      out fontFile: IPdfDWFontFile): HResult; stdcall;
    function CreateFontFace_: HResult; stdcall;
    function CreateRenderingParams_: HResult; stdcall;
    function CreateMonitorRenderingParams_: HResult; stdcall;
    function CreateCustomRenderingParams_: HResult; stdcall;
    function RegisterFontFileLoader(
      fontFileLoader: IPdfDWFontFileLoader): HResult; stdcall;
    function UnregisterFontFileLoader(
      fontFileLoader: IPdfDWFontFileLoader): HResult; stdcall;
    function CreateTextFormat(fontFamilyName: PWideChar;
      fontCollection: IPdfDWFontCollection;
      fontWeight, fontStyle, fontStretch: Integer; fontSize: Single;
      localeName: PWideChar;
      out textFormat: IPdfDWTextFormat): HResult; stdcall;
    function CreateTypography_: HResult; stdcall;
    function GetGdiInterop_: HResult; stdcall;
    function CreateTextLayout(text: PWideChar; textLength: Cardinal;
      textFormat: IPdfDWTextFormat; maxWidth, maxHeight: Single;
      out textLayout: IPdfDWTextLayout): HResult; stdcall;
  end;

  // IDWriteTextFormat: only SetWordWrapping is used
  IPdfDWTextFormat = interface(IUnknown)
  ['{9c906818-31d7-4fd3-a151-7c5e225db55a}']
    function SetTextAlignment_: HResult; stdcall;
    function SetParagraphAlignment_: HResult; stdcall;
    function SetWordWrapping(wordWrapping: Integer): HResult; stdcall;
  end;

  TPdfDWTextMetrics = record
    Left, Top, Width, WidthIncludingTrailingWhitespace, Height,
      LayoutWidth, LayoutHeight: Single;
    MaxBidiReorderingDepth, LineCount: Cardinal;
  end;

  TPdfDWLineMetrics = record
    Length, TrailingWhitespaceLength, NewlineLength: Cardinal;
    Height, Baseline: Single;
    IsTrimmed: LongBool;
  end;
  PPdfDWLineMetrics = ^TPdfDWLineMetrics;

  // DWRITE_FONT_METRICS
  TPdfDWFontMetrics = record
    DesignUnitsPerEm, Ascent, Descent: Word;
    LineGap: SmallInt;
    CapHeight, XHeight: Word;
    UnderlinePosition: SmallInt;
    UnderlineThickness: Word;
    StrikethroughPosition: SmallInt;
    StrikethroughThickness: Word;
  end;

  TPdfDWTextRange = record
    StartPosition, Length: Cardinal;
  end;

  TPdfDWGlyphOffset = record
    AdvanceOffset, AscenderOffset: Single;
  end;
  PPdfDWGlyphOffset = ^TPdfDWGlyphOffset;

  TPdfDWGlyphRun = record
    FontFace: Pointer;  // IDWriteFontFace
    FontEmSize: Single;
    GlyphCount: Cardinal;
    GlyphIndices: PWord;
    GlyphAdvances: PSingle;
    GlyphOffsets: PPdfDWGlyphOffset;
    IsSideways: LongBool;
    BidiLevel: Cardinal;
  end;
  PPdfDWGlyphRun = ^TPdfDWGlyphRun;

  // IDWriteTextRenderer (with IDWritePixelSnapping)
  IPdfDWTextRenderer = interface(IUnknown)
  ['{ef8a8135-5cc6-45fe-8825-c5a0724eb819}']
    function IsPixelSnappingDisabled(clientDrawingContext: Pointer;
      out isDisabled: LongBool): HResult; stdcall;
    function GetCurrentTransform(clientDrawingContext: Pointer;
      transform: PSingle): HResult; stdcall;
    function GetPixelsPerDip(clientDrawingContext: Pointer;
      out pixelsPerDip: Single): HResult; stdcall;
    function DrawGlyphRun(clientDrawingContext: Pointer;
      baselineOriginX, baselineOriginY: Single; measuringMode: Integer;
      glyphRun: PPdfDWGlyphRun; glyphRunDescription: Pointer;
      clientDrawingEffect: IUnknown): HResult; stdcall;
    function DrawUnderline(clientDrawingContext: Pointer;
      baselineOriginX, baselineOriginY: Single; underline: Pointer;
      clientDrawingEffect: IUnknown): HResult; stdcall;
    function DrawStrikethrough(clientDrawingContext: Pointer;
      baselineOriginX, baselineOriginY: Single; strikethrough: Pointer;
      clientDrawingEffect: IUnknown): HResult; stdcall;
    function DrawInlineObject(clientDrawingContext: Pointer;
      originX, originY: Single; inlineObject: IUnknown;
      isSideways, isRightToLeft: LongBool;
      clientDrawingEffect: IUnknown): HResult; stdcall;
  end;

  // IDWriteTextLayout: only SetFontCollection, SetFontFamilyName,
  // SetFontStretch, Draw, GetLineMetrics and GetMetrics are used
  // (25 methods of
  // IDWriteTextFormat and 30 of IDWriteTextLayout before them)
  IPdfDWTextLayout = interface(IUnknown)
  ['{53737037-6d14-410b-9bfe-0b182bb70961}']
    function T01_: HResult; stdcall;
    function T02_: HResult; stdcall;
    function T03_: HResult; stdcall;
    function T04_: HResult; stdcall;
    function T05_: HResult; stdcall;
    function T06_: HResult; stdcall;
    function T07_: HResult; stdcall;
    function T08_: HResult; stdcall;
    function T09_: HResult; stdcall;
    function T10_: HResult; stdcall;
    function T11_: HResult; stdcall;
    function T12_: HResult; stdcall;
    function T13_: HResult; stdcall;
    function T14_: HResult; stdcall;
    function T15_: HResult; stdcall;
    function T16_: HResult; stdcall;
    function T17_: HResult; stdcall;
    function T18_: HResult; stdcall;
    function T19_: HResult; stdcall;
    function T20_: HResult; stdcall;
    function T21_: HResult; stdcall;
    function T22_: HResult; stdcall;
    function T23_: HResult; stdcall;
    function T24_: HResult; stdcall;
    function T25_: HResult; stdcall;
    function L01_: HResult; stdcall;
    function L02_: HResult; stdcall;
    function SetFontCollection(fontCollection: IPdfDWFontCollection;
      textRange: TPdfDWTextRange): HResult; stdcall;
    function SetFontFamilyName(fontFamilyName: PWideChar;
      textRange: TPdfDWTextRange): HResult; stdcall;
    function L05_: HResult; stdcall;
    function L06_: HResult; stdcall;
    function SetFontStretch(fontStretch: Integer;
      textRange: TPdfDWTextRange): HResult; stdcall;
    function L08_: HResult; stdcall;
    function L09_: HResult; stdcall;
    function L10_: HResult; stdcall;
    function L11_: HResult; stdcall;
    function L12_: HResult; stdcall;
    function L13_: HResult; stdcall;
    function L14_: HResult; stdcall;
    function L15_: HResult; stdcall;
    function L16_: HResult; stdcall;
    function L17_: HResult; stdcall;
    function L18_: HResult; stdcall;
    function L19_: HResult; stdcall;
    function L20_: HResult; stdcall;
    function L21_: HResult; stdcall;
    function L22_: HResult; stdcall;
    function L23_: HResult; stdcall;
    function L24_: HResult; stdcall;
    function L25_: HResult; stdcall;
    function L26_: HResult; stdcall;
    function L27_: HResult; stdcall;
    function L28_: HResult; stdcall;
    function L29_: HResult; stdcall;
    function L30_: HResult; stdcall;
    function Draw(clientDrawingContext: Pointer;
      renderer: IPdfDWTextRenderer; originX, originY: Single): HResult; stdcall;
    function GetLineMetrics(lineMetrics: PPdfDWLineMetrics;
      maxLineCount: Cardinal; out actualLineCount: Cardinal): HResult; stdcall;
    function GetMetrics(out textMetrics: TPdfDWTextMetrics): HResult; stdcall;
  end;

  // IDWriteFactory2 (Windows 8.1): only GetSystemFontFallback is used
  IPdfDWFactory2 = interface(IUnknown)
  ['{0439fc60-ca44-4994-8dee-3a9af7b732ec}']
    // IDWriteFactory (21 methods)
    function F01_: HResult; stdcall;
    function F02_: HResult; stdcall;
    function F03_: HResult; stdcall;
    function F04_: HResult; stdcall;
    function F05_: HResult; stdcall;
    function F06_: HResult; stdcall;
    function F07_: HResult; stdcall;
    function F08_: HResult; stdcall;
    function F09_: HResult; stdcall;
    function F10_: HResult; stdcall;
    function F11_: HResult; stdcall;
    function F12_: HResult; stdcall;
    function F13_: HResult; stdcall;
    function F14_: HResult; stdcall;
    function F15_: HResult; stdcall;
    function F16_: HResult; stdcall;
    function F17_: HResult; stdcall;
    function F18_: HResult; stdcall;
    function F19_: HResult; stdcall;
    function F20_: HResult; stdcall;
    function F21_: HResult; stdcall;
    // IDWriteFactory1 (2 methods)
    function F22_: HResult; stdcall;
    function F23_: HResult; stdcall;
    // IDWriteFactory2
    function GetSystemFontFallback(
      out fontFallback: IPdfDWFontFallback): HResult; stdcall;
  end;

  IPdfDWTextAnalysisSource = interface(IUnknown)
  ['{688e1a58-5094-47c8-adc8-fbcea60ae92b}']
    function GetTextAtPosition(textPosition: Cardinal;
      out textString: PWideChar; out textLength: Cardinal): HResult; stdcall;
    function GetTextBeforePosition(textPosition: Cardinal;
      out textString: PWideChar; out textLength: Cardinal): HResult; stdcall;
    function GetParagraphReadingDirection: Integer; stdcall;
    function GetLocaleName(textPosition: Cardinal; out textLength: Cardinal;
      out localeName: PWideChar): HResult; stdcall;
    function GetNumberSubstitution(textPosition: Cardinal;
      out textLength: Cardinal;
      out numberSubstitution: IUnknown): HResult; stdcall;
  end;

  IPdfDWFontFallback = interface(IUnknown)
  ['{efa008f9-f7a1-48bf-b05c-f224713cc0ff}']
    function MapCharacters(analysisSource: IPdfDWTextAnalysisSource;
      textPosition, textLength: Cardinal;
      baseFontCollection: IPdfDWFontCollection; baseFamilyName: PWideChar;
      baseWeight, baseStyle, baseStretch: Integer;
      out mappedLength: Cardinal; out mappedFont: IPdfDWFont;
      out scale: Single): HResult; stdcall;
  end;

  // The text of one character for MapCharacters: no locale (as the text
  // formats of the D2D canvas), left to right
  TPdfAnalysisSource = class(TInterfacedObject, IPdfDWTextAnalysisSource)
  private
    FText: UnicodeString;
  public
    constructor Create(const AText: UnicodeString);
    function GetTextAtPosition(textPosition: Cardinal;
      out textString: PWideChar; out textLength: Cardinal): HResult; stdcall;
    function GetTextBeforePosition(textPosition: Cardinal;
      out textString: PWideChar; out textLength: Cardinal): HResult; stdcall;
    function GetParagraphReadingDirection: Integer; stdcall;
    function GetLocaleName(textPosition: Cardinal; out textLength: Cardinal;
      out localeName: PWideChar): HResult; stdcall;
    function GetNumberSubstitution(textPosition: Cardinal;
      out textLength: Cardinal;
      out numberSubstitution: IUnknown): HResult; stdcall;
  end;

  // A glyph run of a text layout as Draw gives it to the renderer
  TPdfDWRun = record
    Face: IPdfDWFontFace;
    EmSize, X, Y: Single;
    Glyphs: array of Word;
    Advances: array of Single;
    Offsets: array of TPdfDWGlyphOffset;
    Bad: Boolean;  // sideways or right to left
  end;

  // Keeps the glyph runs of a text layout (no pixel snapping, no transform:
  // the positions of the layout itself)
  TPdfDWRunCollector = class(TInterfacedObject, IPdfDWTextRenderer)
  public
    Runs: array of TPdfDWRun;
    function IsPixelSnappingDisabled(clientDrawingContext: Pointer;
      out isDisabled: LongBool): HResult; stdcall;
    function GetCurrentTransform(clientDrawingContext: Pointer;
      transform: PSingle): HResult; stdcall;
    function GetPixelsPerDip(clientDrawingContext: Pointer;
      out pixelsPerDip: Single): HResult; stdcall;
    function DrawGlyphRun(clientDrawingContext: Pointer;
      baselineOriginX, baselineOriginY: Single; measuringMode: Integer;
      glyphRun: PPdfDWGlyphRun; glyphRunDescription: Pointer;
      clientDrawingEffect: IUnknown): HResult; stdcall;
    function DrawUnderline(clientDrawingContext: Pointer;
      baselineOriginX, baselineOriginY: Single; underline: Pointer;
      clientDrawingEffect: IUnknown): HResult; stdcall;
    function DrawStrikethrough(clientDrawingContext: Pointer;
      baselineOriginX, baselineOriginY: Single; strikethrough: Pointer;
      clientDrawingEffect: IUnknown): HResult; stdcall;
    function DrawInlineObject(clientDrawingContext: Pointer;
      originX, originY: Single; inlineObject: IUnknown;
      isSideways, isRightToLeft: LongBool;
      clientDrawingEffect: IUnknown): HResult; stdcall;
  end;

  // Only the loader below has it: tells a memory font from a system font
  IPixiePdfMemFontLoader = interface(IUnknown)
  ['{4b1f0d2e-6c3a-4f57-9e1d-8a2b7c5d3e10}']
  end;

  TPdfDWriteCreateFactory = function(factoryType: Integer;
    const iid: TGUID; out factory): HResult; stdcall;

  TPdfMemFont = record
    Key: PtrUInt;
    Data: TBytes;
  end;

  TPdfFontAlias = record
    Name: string;       // Win32 family name, as the container gives it
    Family: string;     // DirectWrite family name
    Stretch: Integer;
  end;

  // Fonts installed from memory served to DirectWrite (as in the D2D
  // canvas); the reference key of a font file is the key of the font
  TPdfMemFontLoader = class(TInterfacedObject, IPdfDWFontFileLoader,
    IPdfDWFontCollectionLoader, IPixiePdfMemFontLoader)
  public
    Fonts: TList<TPdfMemFont>;
    constructor Create;
    destructor Destroy; override;
    function IndexOf(Key: PtrUInt): Integer;
    function CreateStreamFromKey(fontFileReferenceKey: Pointer;
      fontFileReferenceKeySize: Cardinal;
      out fontFileStream: IPdfDWFontFileStream): HResult; stdcall;
    function CreateEnumeratorFromKey(factory: IPdfDWFactory;
      collectionKey: Pointer; collectionKeySize: Cardinal;
      out fontFileEnumerator: IPdfDWFontFileEnumerator): HResult; stdcall;
  end;

  TPdfMemFontStream = class(TInterfacedObject, IPdfDWFontFileStream)
  private
    FData: TBytes;
  public
    constructor Create(const AData: TBytes);
    function ReadFileFragment(out fragmentStart: Pointer;
      fileOffset, fragmentSize: UInt64;
      out fragmentContext: Pointer): HResult; stdcall;
    procedure ReleaseFileFragment(fragmentContext: Pointer); stdcall;
    function GetFileSize(out fileSize: UInt64): HResult; stdcall;
    function GetLastWriteTime(out lastWriteTime: UInt64): HResult; stdcall;
  end;

  TPdfMemFontEnumerator = class(TInterfacedObject, IPdfDWFontFileEnumerator)
  private
    FFactory: IPdfDWFactory;
    FLoader: IPdfDWFontFileLoader;
    FKeys: array of PtrUInt;
    FIndex: Integer;
  public
    function MoveNext(out hasCurrentFile: LongBool): HResult; stdcall;
    function GetCurrentFontFile(
      out fontFile: IPdfDWFontFile): HResult; stdcall;
  end;

  TPdfDWriteMatcher = class;

  // The families of the CSS list of a font as the D2D canvas draws a text
  // with them (TPixieD2DFamilies, PixieFamilyRuns): the families of the
  // list, the first the family of the font, then the fonts of the system
  // its font fallback and Fallback give emoji no family of the list has
  TPdfDWFamilies = class
  private
    FMatcher: TPdfDWriteMatcher;
    FNames: array of string;
    FFonts: array of IPdfDWFont;
    FFaces: array of IPdfDWFontFace;
    FState: array of Integer;  // 0: not looked up, 1: found, -1: missing
    FColor: array of Boolean;
    FTables: array of TPixieFontTables;
    FVarDone: array of Boolean;
    FWeight: Integer;
    FItalic: Boolean;
    FColorLevel: Integer;
    FCount: Integer;
    FHas: TDictionary<UInt64, Boolean>;
    FRuns: TDictionary<UnicodeString, TPixieFamilyRuns>;
    FSystemFamily: array of Boolean;  // a font of the system, not the list
    FStretches: array of Integer;
    FFallbacks: TDictionary<UInt64, Integer>;
    FCover: array of Integer;
    FCoverIndex: Integer;
    procedure Lookup(Index: Integer);
    function FindEntry(Index: Integer; out Family: IPdfDWFontFamily;
      out Stretch: Integer; out Collection: IPdfDWFontCollection;
      out FamilyName: UnicodeString): Boolean;
    function SystemFamily(const Font: IPdfDWFont): Integer;
    function CoverHas(Codepoint: UInt32): Boolean;
    function Probe(Index: Integer; Codepoint: UInt32;
      out Color: Boolean): Boolean;
    function Variation(Index: Integer; Codepoint, Selector: UInt32): Boolean;
    function Fallback(Codepoint: UInt32; Color: Boolean): Integer;
  public
    constructor Create(AMatcher: TPdfDWriteMatcher; Weight: Integer;
      Italic: Boolean; ColorLevel: Integer);
    destructor Destroy; override;
    procedure Add(const Name: string);
    // After the list (fonts of the system Fallback gives emoji)
    procedure AddSystem;
    // The runs of a text and the families they are drawn in
    function Runs(const Text: UnicodeString): TPixieFamilyRuns;
    // Sets the family of the runs of the text of the layout
    procedure Apply(const Text: UnicodeString;
      const Layout: IPdfDWTextLayout);
  end;

  TPdfDWriteMatcher = class
  private
    FFactory: IPdfDWFactory;
    FFamilyLists: TObjectDictionary<string, TPdfDWFamilies>;
    FSystem: IPdfDWFontCollection;
    FLoader: TPdfMemFontLoader;
    FLoaderRef: IUnknown;  // keeps FLoader alive
    FRegistered: Boolean;
    FCollection: IPdfDWFontCollection;
    FCollectionKey: Integer;
    FDirty: Boolean;
    FAliases: array of TPdfFontAlias;
    FFallback: IPdfDWFontFallback;
    // DirectWrite of Windows 8.1 or later (IDWriteFactory2): the D2D canvas
    // draws colour glyphs
    FColorFonts: Boolean;
    procedure UpdateCollection;
    function FindFamily(const Name: string; out Family: IPdfDWFontFamily;
      out Stretch: Integer; out Collection: IPdfDWFontCollection;
      out FamilyName: UnicodeString): Boolean;
    function FaceToMatch(const Face: IPdfDWFontFace; Sims: Integer;
      out M: TPixieFontMatch): Boolean;
    function FontToMatch(const Font: IPdfDWFont;
      out M: TPixieFontMatch): Boolean;
    function FamilyList(const Families, Name: string; Weight: Integer;
      Italic: Boolean): TPdfDWFamilies;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(Key: PtrUInt; Data: Pointer; Size: Integer);
    procedure Remove(Key: PtrUInt);
    function HasFamily(const Name: string): Boolean;
    function Match(const Name: string; Weight: Integer; Italic: Boolean;
      out M: TPixieFontMatch): Boolean;
    function MatchFallback(const Name: string; Weight: Integer;
      Italic: Boolean; Codepoint, Selector: UInt32; out M: TPixieFontMatch;
      out Scale: Single; const Families: string): Boolean;
    function Shape(const Name: string; Weight: Integer; Italic: Boolean;
      Size: Single; const Text: string; out R: TPixieShapedText;
      const Families: string): Boolean;
    function TextBaseline(const Name: string; Weight: Integer;
      Italic: Boolean; Size: Single; const Text: string;
      out B: Single; const Families: string): Boolean;
    function ViewMetrics(const Name: string; Weight: Integer;
      Italic: Boolean; Size: Single; out VM: TPixieViewMetrics): Boolean;
  end;

const
  DWRITE_WORD_WRAPPING_NO_WRAP = 1;
  PdfEmptyLocale: array[0..0] of WideChar = (#0);

var
  GDWriteLib: HMODULE = 0;
  GDWriteCreateFactory: TPdfDWriteCreateFactory = nil;
  GDWriteLoaded: Boolean = False;

function LoadDWrite: Boolean;
begin
  if not GDWriteLoaded then
  begin
    GDWriteLoaded := True;
    GDWriteLib := LoadLibrary('dwrite.dll');
    if GDWriteLib <> 0 then
      @GDWriteCreateFactory := GetProcAddress(GDWriteLib,
        'DWriteCreateFactory');
  end;
  Result := Assigned(GDWriteCreateFactory);
end;

function DWString(const Strings: IPdfDWLocalizedStrings;
  Index: Cardinal): string;
var
  Len: Cardinal;
  W: UnicodeString;
begin
  Result := '';
  if Failed(Strings.GetStringLength(Index, Len)) or (Len = 0) then Exit;
  SetLength(W, Len);
  if Succeeded(Strings.GetString(Index, PWideChar(W), Len + 1)) then
    Result := string(W);
end;

{ TPdfAnalysisSource }

constructor TPdfAnalysisSource.Create(const AText: UnicodeString);
begin
  inherited Create;
  FText := AText;
end;

function TPdfAnalysisSource.GetTextAtPosition(textPosition: Cardinal;
  out textString: PWideChar; out textLength: Cardinal): HResult;
begin
  if textPosition >= Cardinal(Length(FText)) then
  begin
    textString := nil;
    textLength := 0;
  end
  else
  begin
    textString := PWideChar(FText) + textPosition;
    textLength := Cardinal(Length(FText)) - textPosition;
  end;
  Result := S_OK;
end;

function TPdfAnalysisSource.GetTextBeforePosition(textPosition: Cardinal;
  out textString: PWideChar; out textLength: Cardinal): HResult;
begin
  if (textPosition = 0) or (textPosition > Cardinal(Length(FText))) then
  begin
    textString := nil;
    textLength := 0;
  end
  else
  begin
    textString := PWideChar(FText);
    textLength := textPosition;
  end;
  Result := S_OK;
end;

function TPdfAnalysisSource.GetParagraphReadingDirection: Integer;
begin
  Result := 0; // DWRITE_READING_DIRECTION_LEFT_TO_RIGHT
end;

function TPdfAnalysisSource.GetLocaleName(textPosition: Cardinal;
  out textLength: Cardinal; out localeName: PWideChar): HResult;
begin
  if textPosition < Cardinal(Length(FText)) then
    textLength := Cardinal(Length(FText)) - textPosition
  else
    textLength := 0;
  localeName := @PdfEmptyLocale[0];
  Result := S_OK;
end;

function TPdfAnalysisSource.GetNumberSubstitution(textPosition: Cardinal;
  out textLength: Cardinal; out numberSubstitution: IUnknown): HResult;
begin
  if textPosition < Cardinal(Length(FText)) then
    textLength := Cardinal(Length(FText)) - textPosition
  else
    textLength := 0;
  numberSubstitution := nil;
  Result := S_OK;
end;

{ TPdfDWRunCollector }

function TPdfDWRunCollector.IsPixelSnappingDisabled(
  clientDrawingContext: Pointer; out isDisabled: LongBool): HResult;
begin
  isDisabled := True;
  Result := S_OK;
end;

function TPdfDWRunCollector.GetCurrentTransform(clientDrawingContext: Pointer;
  transform: PSingle): HResult;
const
  Identity: array[0..5] of Single = (1, 0, 0, 1, 0, 0);
begin
  Move(Identity[0], transform^, SizeOf(Identity));
  Result := S_OK;
end;

function TPdfDWRunCollector.GetPixelsPerDip(clientDrawingContext: Pointer;
  out pixelsPerDip: Single): HResult;
begin
  pixelsPerDip := 1;
  Result := S_OK;
end;

function TPdfDWRunCollector.DrawGlyphRun(clientDrawingContext: Pointer;
  baselineOriginX, baselineOriginY: Single; measuringMode: Integer;
  glyphRun: PPdfDWGlyphRun; glyphRunDescription: Pointer;
  clientDrawingEffect: IUnknown): HResult;
var
  N, I: Integer;
begin
  Result := S_OK;
  if (glyphRun = nil) or (glyphRun^.GlyphCount = 0) then Exit;
  N := Length(Runs);
  SetLength(Runs, N + 1);
  Runs[N].Face := IPdfDWFontFace(glyphRun^.FontFace);
  Runs[N].EmSize := glyphRun^.FontEmSize;
  Runs[N].X := baselineOriginX;
  Runs[N].Y := baselineOriginY;
  Runs[N].Bad := glyphRun^.IsSideways or Odd(glyphRun^.BidiLevel);
  SetLength(Runs[N].Glyphs, glyphRun^.GlyphCount);
  SetLength(Runs[N].Advances, glyphRun^.GlyphCount);
  SetLength(Runs[N].Offsets, glyphRun^.GlyphCount);
  for I := 0 to Integer(glyphRun^.GlyphCount) - 1 do
  begin
    Runs[N].Glyphs[I] := PWord(PByte(glyphRun^.GlyphIndices) +
      I * SizeOf(Word))^;
    if glyphRun^.GlyphAdvances <> nil then
      Runs[N].Advances[I] := PSingle(PByte(glyphRun^.GlyphAdvances) +
        I * SizeOf(Single))^
    else
      Runs[N].Advances[I] := 0;
    if glyphRun^.GlyphOffsets <> nil then
      Runs[N].Offsets[I] := PPdfDWGlyphOffset(PByte(glyphRun^.GlyphOffsets) +
        I * SizeOf(TPdfDWGlyphOffset))^
    else
    begin
      Runs[N].Offsets[I].AdvanceOffset := 0;
      Runs[N].Offsets[I].AscenderOffset := 0;
    end;
  end;
end;

function TPdfDWRunCollector.DrawUnderline(clientDrawingContext: Pointer;
  baselineOriginX, baselineOriginY: Single; underline: Pointer;
  clientDrawingEffect: IUnknown): HResult;
begin
  Result := S_OK;
end;

function TPdfDWRunCollector.DrawStrikethrough(clientDrawingContext: Pointer;
  baselineOriginX, baselineOriginY: Single; strikethrough: Pointer;
  clientDrawingEffect: IUnknown): HResult;
begin
  Result := S_OK;
end;

function TPdfDWRunCollector.DrawInlineObject(clientDrawingContext: Pointer;
  originX, originY: Single; inlineObject: IUnknown;
  isSideways, isRightToLeft: LongBool;
  clientDrawingEffect: IUnknown): HResult;
begin
  Result := S_OK;
end;

{ TPdfMemFontStream }

constructor TPdfMemFontStream.Create(const AData: TBytes);
begin
  inherited Create;
  FData := AData;
end;

function TPdfMemFontStream.ReadFileFragment(out fragmentStart: Pointer;
  fileOffset, fragmentSize: UInt64; out fragmentContext: Pointer): HResult;
begin
  fragmentContext := nil;
  if (fileOffset > UInt64(Length(FData))) or
     (fragmentSize > UInt64(Length(FData)) - fileOffset) then
  begin
    fragmentStart := nil;
    Exit(E_FAIL);
  end;
  fragmentStart := PByte(FData) + NativeUInt(fileOffset);
  Result := S_OK;
end;

procedure TPdfMemFontStream.ReleaseFileFragment(fragmentContext: Pointer);
begin
end;

function TPdfMemFontStream.GetFileSize(out fileSize: UInt64): HResult;
begin
  fileSize := Length(FData);
  Result := S_OK;
end;

function TPdfMemFontStream.GetLastWriteTime(
  out lastWriteTime: UInt64): HResult;
begin
  lastWriteTime := 0;
  Result := S_OK;
end;

{ TPdfMemFontEnumerator }

function TPdfMemFontEnumerator.MoveNext(out hasCurrentFile: LongBool): HResult;
begin
  Inc(FIndex);
  hasCurrentFile := FIndex < Length(FKeys);
  Result := S_OK;
end;

function TPdfMemFontEnumerator.GetCurrentFontFile(
  out fontFile: IPdfDWFontFile): HResult;
begin
  if (FIndex < 0) or (FIndex >= Length(FKeys)) then
  begin
    fontFile := nil;
    Exit(E_FAIL);
  end;
  Result := FFactory.CreateCustomFontFileReference(@FKeys[FIndex],
    SizeOf(PtrUInt), FLoader, fontFile);
end;

{ TPdfMemFontLoader }

constructor TPdfMemFontLoader.Create;
begin
  inherited Create;
  Fonts := TList<TPdfMemFont>.Create;
end;

destructor TPdfMemFontLoader.Destroy;
begin
  Fonts.Free;
  inherited Destroy;
end;

function TPdfMemFontLoader.IndexOf(Key: PtrUInt): Integer;
var
  I: Integer;
begin
  for I := 0 to Fonts.Count - 1 do
    if Fonts[I].Key = Key then
      Exit(I);
  Result := -1;
end;

function TPdfMemFontLoader.CreateStreamFromKey(fontFileReferenceKey: Pointer;
  fontFileReferenceKeySize: Cardinal;
  out fontFileStream: IPdfDWFontFileStream): HResult;
var
  I: Integer;
begin
  fontFileStream := nil;
  if (fontFileReferenceKey = nil) or
     (fontFileReferenceKeySize <> SizeOf(PtrUInt)) then
    Exit(E_INVALIDARG);
  I := IndexOf(PNativeUInt(fontFileReferenceKey)^);
  if I < 0 then
    Exit(E_FAIL);
  fontFileStream := TPdfMemFontStream.Create(Fonts[I].Data);
  Result := S_OK;
end;

function TPdfMemFontLoader.CreateEnumeratorFromKey(factory: IPdfDWFactory;
  collectionKey: Pointer; collectionKeySize: Cardinal;
  out fontFileEnumerator: IPdfDWFontFileEnumerator): HResult;
var
  E: TPdfMemFontEnumerator;
  I: Integer;
begin
  E := TPdfMemFontEnumerator.Create;
  E.FFactory := factory;
  E.FLoader := Self;
  SetLength(E.FKeys, Fonts.Count);
  for I := 0 to Fonts.Count - 1 do
    E.FKeys[I] := Fonts[I].Key;
  E.FIndex := -1;
  fontFileEnumerator := E;
  Result := S_OK;
end;

{ TPdfDWriteMatcher }

constructor TPdfDWriteMatcher.Create;
var
  Factory2: IPdfDWFactory2;
begin
  inherited Create;
  FFamilyLists := TObjectDictionary<string, TPdfDWFamilies>.Create(
    [doOwnsValues]);
  // An isolated factory: the loader registered below is not seen by the
  // view and goes away with the factory
  if LoadDWrite and Succeeded(GDWriteCreateFactory(
    DWRITE_FACTORY_TYPE_ISOLATED, IPdfDWFactory, FFactory)) and
    (FFactory <> nil) then
  begin
    if Failed(FFactory.GetSystemFontCollection(FSystem, False)) then
      FSystem := nil;
    // The system font fallback of the text layouts and colour glyphs of
    // the D2D canvas (Windows 8.1 and later)
    FColorFonts := Supports(FFactory, IPdfDWFactory2, Factory2);
    if not FColorFonts or
       Failed(Factory2.GetSystemFontFallback(FFallback)) then
      FFallback := nil;
  end;
  FLoader := TPdfMemFontLoader.Create;
  FLoaderRef := FLoader as IUnknown;
end;

destructor TPdfDWriteMatcher.Destroy;
begin
  FFamilyLists.Free;  // their fonts before the factory
  FFallback := nil;
  FCollection := nil;
  FSystem := nil;
  if FRegistered then
  begin
    FFactory.UnregisterFontCollectionLoader(FLoader);
    FFactory.UnregisterFontFileLoader(FLoader);
  end;
  FFactory := nil;
  FLoaderRef := nil;  // frees FLoader
  inherited Destroy;
end;

procedure TPdfDWriteMatcher.Add(Key: PtrUInt; Data: Pointer; Size: Integer);
var
  F: TPdfMemFont;
begin
  if (Key = 0) or (Data = nil) or (Size <= 0) then Exit;
  F.Key := Key;
  // A font of colour bitmaps only gets empty outlines, as the D2D canvas
  // installs it (TPixieD2DCanvas.InstallFontFromMemory)
  if not PixieAddEmptyOutlines(Data, Size, F.Data) then
  begin
    SetLength(F.Data, Size);
    Move(Data^, F.Data[0], Size);
  end;
  FLoader.Fonts.Add(F);
  FFamilyLists.Clear;
  FDirty := True;
end;

procedure TPdfDWriteMatcher.Remove(Key: PtrUInt);
var
  I: Integer;
begin
  I := FLoader.IndexOf(Key);
  if I < 0 then Exit;
  FLoader.Fonts.Delete(I);
  FFamilyLists.Clear;
  FDirty := True;
end;

// The custom collection of the fonts installed from memory and the Win32
// family names of its fonts, as TPixieD2DCanvas.UpdateFontCollection
procedure TPdfDWriteMatcher.UpdateCollection;
var
  I, J, K: Integer;
  Family: IPdfDWFontFamily;
  Font: IPdfDWFont;
  Names: IPdfDWLocalizedStrings;
  FamilyName, Name: string;
  Found: LongBool;

  function HasAlias(const S: string): Boolean;
  var
    N: Integer;
  begin
    for N := 0 to High(FAliases) do
      if SameText(FAliases[N].Name, S) then
        Exit(True);
    Result := False;
  end;

begin
  FDirty := False;
  FCollection := nil;
  FAliases := nil;
  if (FFactory = nil) or (FLoader.Fonts.Count = 0) then Exit;
  if not FRegistered then
  begin
    FFactory.RegisterFontFileLoader(FLoader);
    FFactory.RegisterFontCollectionLoader(FLoader);
    FRegistered := True;
  end;
  // DirectWrite keeps collections by key: each update gets a new key
  Inc(FCollectionKey);
  if Failed(FFactory.CreateCustomFontCollection(FLoader, @FCollectionKey,
    SizeOf(FCollectionKey), FCollection)) then
  begin
    FCollection := nil;
    Exit;
  end;
  for I := 0 to Integer(FCollection.GetFontFamilyCount) - 1 do
  begin
    if Failed(FCollection.GetFontFamily(I, Family)) or
       Failed(Family.GetFamilyNames(Names)) then Continue;
    FamilyName := DWString(Names, 0);
    for J := 0 to Integer(Family.GetFontCount) - 1 do
    begin
      if Failed(Family.GetFont(J, Font)) or
         Failed(Font.GetInformationalStrings(
           DWRITE_INFORMATIONAL_STRING_WIN32_FAMILY_NAMES, Names, Found)) or
         not Found then Continue;
      for K := 0 to Integer(Names.GetCount) - 1 do
      begin
        Name := DWString(Names, K);
        if (Name = '') or HasAlias(Name) then Continue;
        SetLength(FAliases, Length(FAliases) + 1);
        FAliases[High(FAliases)].Name := Name;
        FAliases[High(FAliases)].Family := FamilyName;
        FAliases[High(FAliases)].Stretch := Font.GetStretch;
      end;
    end;
  end;
end;

// As TPixieD2DCanvas.FindFontCollection: fonts installed from memory
// first (by Win32 family name), then system fonts. Collection and
// FamilyName are set also when the family is not there.
function TPdfDWriteMatcher.FindFamily(const Name: string;
  out Family: IPdfDWFontFamily; out Stretch: Integer;
  out Collection: IPdfDWFontCollection;
  out FamilyName: UnicodeString): Boolean;
var
  I: Integer;
  Index: Cardinal;
  Exists: LongBool;
begin
  Result := False;
  Family := nil;
  Stretch := DWRITE_FONT_STRETCH_NORMAL;
  Collection := FSystem;
  FamilyName := UnicodeString(Name);
  if FFactory = nil then Exit;
  if FDirty then
    UpdateCollection;
  for I := 0 to High(FAliases) do
    if SameText(FAliases[I].Name, Name) then
    begin
      Collection := FCollection;
      FamilyName := UnicodeString(FAliases[I].Family);
      Stretch := FAliases[I].Stretch;
      Break;
    end;
  if (Collection = nil) or (FamilyName = '') then Exit;
  if Failed(Collection.FindFamilyName(PWideChar(FamilyName), Index,
    Exists)) or not Exists then Exit;
  Result := Succeeded(Collection.GetFontFamily(Index, Family)) and
    (Family <> nil);
end;

function TPdfDWriteMatcher.HasFamily(const Name: string): Boolean;
var
  Family: IPdfDWFontFamily;
  Stretch: Integer;
  Collection: IPdfDWFontCollection;
  FamilyName: UnicodeString;
begin
  Result := FindFamily(Name, Family, Stretch, Collection, FamilyName);
end;

// The file and face of a DirectWrite font face and its simulations
function TPdfDWriteMatcher.FaceToMatch(const Face: IPdfDWFontFace;
  Sims: Integer; out M: TPixieFontMatch): Boolean;
var
  Files: array[0..7] of IPdfDWFontFile;
  FileCount, Len: Cardinal;
  Loader: IPdfDWFontFileLoader;
  Local: IPdfDWLocalFontFileLoader;
  Mem: IPixiePdfMemFontLoader;
  Key: Pointer;
  KeySize: Cardinal;
  Path: UnicodeString;
begin
  Result := False;
  M.Path := '';
  M.FaceIndex := 0;
  M.MemoryFont := 0;
  M.SimulatedBold := (Sims and DWRITE_FONT_SIMULATIONS_BOLD) <> 0;
  M.SimulatedOblique := (Sims and DWRITE_FONT_SIMULATIONS_OBLIQUE) <> 0;
  M.Variation := '';
  M.RuleSimulations := False;
  M.Ascent := 0;
  if Face = nil then Exit;
  M.FaceIndex := Face.GetIndex;
  FileCount := 0;
  if Failed(Face.GetFiles(FileCount, nil)) or (FileCount = 0) or
     (FileCount > Length(Files)) then Exit;
  if Failed(Face.GetFiles(FileCount, @Files[0])) or (Files[0] = nil) then
    Exit;
  if Failed(Files[0].GetReferenceKey(Key, KeySize)) or
     Failed(Files[0].GetLoader(Loader)) or (Loader = nil) then Exit;
  if Supports(Loader, IPixiePdfMemFontLoader, Mem) then
  begin
    if KeySize <> SizeOf(PtrUInt) then Exit;
    M.MemoryFont := PNativeUInt(Key)^;
    Result := M.MemoryFont <> 0;
  end
  else if Supports(Loader, IPdfDWLocalFontFileLoader, Local) then
  begin
    if Failed(Local.GetFilePathLengthFromKey(Key, KeySize, Len)) then Exit;
    SetLength(Path, Len);
    if Failed(Local.GetFilePathFromKey(Key, KeySize, PWideChar(Path),
      Len + 1)) then Exit;
    M.Path := string(Path);
    Result := M.Path <> '';
  end;
end;

// The file and face of a DirectWrite font and its simulations
function TPdfDWriteMatcher.FontToMatch(const Font: IPdfDWFont;
  out M: TPixieFontMatch): Boolean;
var
  Face: IPdfDWFontFace;
begin
  if (Font = nil) or Failed(Font.CreateFontFace(Face)) then
    Face := nil;
  Result := FaceToMatch(Face, 0, M);
  if Font <> nil then
  begin
    M.SimulatedBold :=
      (Font.GetSimulations and DWRITE_FONT_SIMULATIONS_BOLD) <> 0;
    M.SimulatedOblique :=
      (Font.GetSimulations and DWRITE_FONT_SIMULATIONS_OBLIQUE) <> 0;
  end;
end;

function DWWeight(Weight: Integer): Integer;
begin
  // The weights DirectWrite takes, as the D2D canvas clamps them
  Result := Weight;
  if Result < 1 then Result := 1;
  if Result > 950 then Result := 950;
end;

function DWStyle(Italic: Boolean): Integer;
begin
  if Italic then
    Result := DWRITE_FONT_STYLE_ITALIC
  else
    Result := DWRITE_FONT_STYLE_NORMAL;
end;

{ TPdfDWFamilies }

constructor TPdfDWFamilies.Create(AMatcher: TPdfDWriteMatcher;
  Weight: Integer; Italic: Boolean; ColorLevel: Integer);
begin
  inherited Create;
  FMatcher := AMatcher;
  FWeight := Weight;
  FItalic := Italic;
  FColorLevel := ColorLevel;
  FCount := 0;
  FHas := TDictionary<UInt64, Boolean>.Create;
  FRuns := TDictionary<UnicodeString, TPixieFamilyRuns>.Create;
  FFallbacks := TDictionary<UInt64, Integer>.Create;
end;

destructor TPdfDWFamilies.Destroy;
begin
  FFallbacks.Free;
  FRuns.Free;
  FHas.Free;
  inherited Destroy;
end;

procedure TPdfDWFamilies.Add(const Name: string);
var
  N: Integer;
begin
  N := Length(FNames);
  SetLength(FNames, N + 1);
  SetLength(FFonts, N + 1);
  SetLength(FFaces, N + 1);
  SetLength(FState, N + 1);
  SetLength(FColor, N + 1);
  SetLength(FTables, N + 1);
  SetLength(FVarDone, N + 1);
  SetLength(FSystemFamily, N + 1);
  SetLength(FStretches, N + 1);
  SetLength(FCover, N + 1);
  FNames[N] := Name;
  FState[N] := 0;
  FColor[N] := False;
  FVarDone[N] := False;
  FSystemFamily[N] := False;
  FStretches[N] := DWRITE_FONT_STRETCH_NORMAL;
  FCover[N] := -1;
end;

procedure TPdfDWFamilies.AddSystem;
begin
  FCount := Length(FNames);
end;

// The family of an entry: of the list as FindFamily finds it, of the
// system in the collection of the system
function TPdfDWFamilies.FindEntry(Index: Integer;
  out Family: IPdfDWFontFamily; out Stretch: Integer;
  out Collection: IPdfDWFontCollection;
  out FamilyName: UnicodeString): Boolean;
var
  I: Cardinal;
  Exists: LongBool;
begin
  if not FSystemFamily[Index] then
    Exit(FMatcher.FindFamily(FNames[Index], Family, Stretch, Collection,
      FamilyName));
  Result := False;
  Family := nil;
  Stretch := FStretches[Index];
  Collection := FMatcher.FSystem;
  FamilyName := UnicodeString(FNames[Index]);
  if (Collection = nil) or Failed(Collection.FindFamilyName(
    PWideChar(FamilyName), I, Exists)) or not Exists then Exit;
  Result := Succeeded(Collection.GetFontFamily(I, Family)) and
    (Family <> nil);
end;

// As TPixieD2DFamilies.SystemFamily
function TPdfDWFamilies.SystemFamily(const Font: IPdfDWFont): Integer;
var
  Family: IPdfDWFontFamily;
  Names: IPdfDWLocalizedStrings;
  Name: string;
  I: Integer;
begin
  Result := -1;
  if (Font = nil) or Failed(Font.GetFontFamily(Family)) or
     (Family = nil) or Failed(Family.GetFamilyNames(Names)) or
     (Names = nil) then Exit;
  Name := DWString(Names, 0);
  if Name = '' then Exit;
  for I := FCount to High(FNames) do
    if FNames[I] = Name then
      Exit(I);
  Result := Length(FNames);
  Add(Name);
  FSystemFamily[Result] := True;
  FStretches[Result] := Font.GetStretch;
end;

function TPdfDWFamilies.CoverHas(Codepoint: UInt32): Boolean;
var
  Exists: LongBool;
begin
  Result := Succeeded(FFonts[FCoverIndex].HasCharacter(Codepoint, Exists))
    and Exists;
end;

// A copy of a table of a font face; empty if it has none
function PdfDWFontTable(const Face: IPdfDWFontFace; Tag: Cardinal): TBytes;
var
  Data, Context: Pointer;
  Size: Cardinal;
  Exists: LongBool;
begin
  Result := nil;
  if Succeeded(Face.TryGetFontTable(Tag, Data, Size, Context, Exists)) and
     Exists then
  begin
    SetLength(Result, Size);
    if Size > 0 then
      Move(Data^, Result[0], Size);
    Face.ReleaseFontTable(Context);
  end;
end;

function PdfDWHasFontTable(const Face: IPdfDWFontFace;
  Tag: Cardinal): Boolean;
var
  Data, Context: Pointer;
  Size: Cardinal;
  Exists: LongBool;
begin
  Result := Succeeded(Face.TryGetFontTable(Tag, Data, Size, Context,
    Exists)) and Exists;
  if Result then
    Face.ReleaseFontTable(Context);
end;

const
  // DWRITE_MAKE_OPENTYPE_TAG of COLR, sbix, CBDT, 'SVG ', head, loca, cmap
  PdfTagColr = $524C4F43;
  PdfTagSbix = $78696273;
  PdfTagCbdt = $54444243;
  PdfTagSvg = $20475653;
  PdfTagHead = $64616568;
  PdfTagLoca = $61636F6C;
  PdfTagCmap = $70616D63;

// As TPixieD2DFamilies.Lookup
procedure TPdfDWFamilies.Lookup(Index: Integer);
var
  Family: IPdfDWFontFamily;
  Collection: IPdfDWFontCollection;
  FamilyName: UnicodeString;
  Stretch: Integer;
  Colr, Head, Loca: TBytes;
  Bitmaps: Boolean;
begin
  FState[Index] := -1;
  if FindEntry(Index, Family, Stretch, Collection, FamilyName) and
     Succeeded(Family.GetFirstMatchingFont(DWWeight(FWeight), Stretch,
       DWStyle(FItalic), FFonts[Index])) and (FFonts[Index] <> nil) then
  begin
    FState[Index] := 1;
    Colr := nil;
    Head := nil;
    Loca := nil;
    Bitmaps := False;
    if Succeeded(FFonts[Index].CreateFontFace(FFaces[Index])) and
       (FFaces[Index] <> nil) then
    begin
      Bitmaps := (FColorLevel >= 0) and
        (PdfDWHasFontTable(FFaces[Index], PdfTagSbix) or
         PdfDWHasFontTable(FFaces[Index], PdfTagCbdt) or
         PdfDWHasFontTable(FFaces[Index], PdfTagSvg));
      Colr := PdfDWFontTable(FFaces[Index], PdfTagColr);
      if Colr <> nil then
      begin
        Head := PdfDWFontTable(FFaces[Index], PdfTagHead);
        Loca := PdfDWFontTable(FFaces[Index], PdfTagLoca);
      end;
    end;
    FTables[Index].Init(Colr, Head, Loca, Bitmaps, FColorLevel);
    FColor[Index] := FTables[Index].Color;
  end;
end;

function TPdfDWFamilies.Probe(Index: Integer; Codepoint: UInt32;
  out Color: Boolean): Boolean;
var
  Key: UInt64;
  Exists: LongBool;
  Cp: Cardinal;
  Glyph: Word;
begin
  Result := False;
  Color := False;
  if (Index < 0) or (Index >= Length(FNames)) then Exit;
  if FState[Index] = 0 then
    Lookup(Index);
  if FState[Index] < 0 then Exit;
  Color := FColor[Index];
  Key := (UInt64(Index) shl 32) or Codepoint;
  if FHas.TryGetValue(Key, Result) then Exit;
  Result := Succeeded(FFonts[Index].HasCharacter(Codepoint, Exists)) and
    Exists;
  if Result and (FTables[Index].Colr <> nil) and (FFaces[Index] <> nil) then
  begin
    Cp := Codepoint;
    Glyph := 0;
    if Succeeded(FFaces[Index].GetGlyphIndices(@Cp, 1, @Glyph)) and
       FTables[Index].Blank(Glyph) then
      Result := False;
  end;
  FHas.Add(Key, Result);
end;

function TPdfDWFamilies.Variation(Index: Integer;
  Codepoint, Selector: UInt32): Boolean;
begin
  Result := False;
  if (Index < 0) or (Index >= Length(FNames)) then Exit;
  if FState[Index] = 0 then
    Lookup(Index);
  if FState[Index] < 0 then Exit;
  if not FVarDone[Index] then
  begin
    FVarDone[Index] := True;
    if FFaces[Index] <> nil then
      FTables[Index].ReadVariations(PdfDWFontTable(FFaces[Index],
        PdfTagCmap));
  end;
  Result := FTables[Index].HasVariation(Codepoint, Selector);
end;

function PdfUtf16(Codepoint: UInt32): UnicodeString; forward;

// As TPixieD2DFamilies.Fallback
function TPdfDWFamilies.Fallback(Codepoint: UInt32; Color: Boolean): Integer;
var
  Key: UInt64;
  Text: UnicodeString;
  Source: IPdfDWTextAnalysisSource;
  Mapped: Cardinal;
  Font: IPdfDWFont;
  Family: IPdfDWFontFamily;
  SysFonts: IPdfDWFontCollection;
  Scale: Single;
  I, F, Best, Cover: Integer;
  Exists: LongBool;
  C: Boolean;
begin
  Result := -1;
  SysFonts := FMatcher.FSystem;
  // Colour: a character of emoji presentation (a keycap too)
  if not (Color or PixieIsEmojiChar(Codepoint)) or (SysFonts = nil) then
    Exit;
  Key := (UInt64(Ord(Color)) shl 32) or Codepoint;
  if FFallbacks.TryGetValue(Key, F) then Exit(F);
  if FMatcher.FFallback <> nil then
  begin
    Text := PdfUtf16(Codepoint);
    Source := TPdfAnalysisSource.Create(Text);
    if Succeeded(FMatcher.FFallback.MapCharacters(
         Source, 0, Length(Text), SysFonts, nil,
         DWWeight(FWeight), DWStyle(FItalic), DWRITE_FONT_STRETCH_NORMAL,
         Mapped, Font, Scale)) and (Font <> nil) then
    begin
      F := SystemFamily(Font);
      if Probe(F, Codepoint, C) and (C = Color) then
        Result := F;
    end;
  end;
  if Result < 0 then
  begin
    Best := -1;
    for I := 0 to Integer(SysFonts.GetFontFamilyCount) - 1 do
    begin
      if Failed(SysFonts.GetFontFamily(I, Family)) or (Family = nil) or
         Failed(Family.GetFirstMatchingFont(DWWeight(FWeight),
           DWRITE_FONT_STRETCH_NORMAL, DWStyle(FItalic), Font)) or
         (Font = nil) or Failed(Font.HasCharacter(Codepoint, Exists)) or
         not Exists then
        Continue;
      F := SystemFamily(Font);
      if not Probe(F, Codepoint, C) or (C <> Color) then Continue;
      if FCover[F] < 0 then
      begin
        FCoverIndex := F;
        FCover[F] := PixieEmojiCoverage(CoverHas);
      end;
      Cover := FCover[F];
      if Cover > Best then
      begin
        Best := Cover;
        Result := F;
      end;
    end;
  end;
  FFallbacks.Add(Key, Result);
end;

function TPdfDWFamilies.Runs(const Text: UnicodeString): TPixieFamilyRuns;
begin
  Result := nil;
  if (FCount < 1) or (Text = '') then Exit;
  if FRuns.TryGetValue(Text, Result) then Exit;
  Result := PixieFamilyRunsW(Text, FCount, Probe, Variation, -1,
    Fallback);
  if FRuns.Count >= 4096 then
    FRuns.Clear;
  FRuns.Add(Text, Result);
end;

procedure TPdfDWFamilies.Apply(const Text: UnicodeString;
  const Layout: IPdfDWTextLayout);
var
  R: TPixieFamilyRuns;
  I, F, Stretch: Integer;
  Family: IPdfDWFontFamily;
  Collection: IPdfDWFontCollection;
  FamilyName: UnicodeString;
  Range: TPdfDWTextRange;
begin
  if Layout = nil then Exit;
  R := Runs(Text);
  for I := 0 to High(R) do
  begin
    F := R[I].Family;
    if (F < 0) or ((F = 0) and not R[I].SetFont) then Continue;
    FindEntry(F, Family, Stretch, Collection, FamilyName);
    Range.StartPosition := R[I].Start;
    Range.Length := R[I].Len;
    Layout.SetFontCollection(Collection, Range);
    Layout.SetFontFamilyName(PWideChar(FamilyName), Range);
    Layout.SetFontStretch(Stretch, Range);
  end;
end;

var
  GPdfDWCheckMatcher: TPdfDWriteMatcher = nil;

function PdfDWCheckFamily(const Name: string): Boolean;
begin
  Result := (GPdfDWCheckMatcher <> nil) and
    GPdfDWCheckMatcher.HasFamily(Name);
end;

// The families of a font as TPixieD2DCanvas.CreatePresentationFamilies
// makes them
function TPdfDWriteMatcher.FamilyList(const Families, Name: string;
  Weight: Integer; Italic: Boolean): TPdfDWFamilies;
var
  Key: string;
  Names: TPixieStringArray;
  I, Level: Integer;
begin
  Key := LowerCase(Families) + #1 + LowerCase(Name) + #1 +
    IntToStr(Weight) + #1 + IntToStr(Ord(Italic));
  if FFamilyLists.TryGetValue(Key, Result) then Exit;
  if FDirty then
    UpdateCollection;
  // The colour glyphs the D2D canvas draws (TPixieFontMatcher.ColorGlyphs)
  if FColorFonts then
    Level := 0
  else
    Level := -1;
  Result := TPdfDWFamilies.Create(Self, Weight, Italic, Level);
  Result.Add(Name);
  Names := nil;
  if Families <> '' then
  begin
    GPdfDWCheckMatcher := Self;
    try
      Names := PixieResolveFontFamilies(Families, PdfDWCheckFamily);
    finally
      GPdfDWCheckMatcher := nil;
    end;
  end;
  for I := 0 to High(Names) do
    if not SameText(Names[I], Name) then
      Result.Add(Names[I]);
  Result.AddSystem;
  FFamilyLists.Add(Key, Result);
end;

function TPdfDWriteMatcher.Match(const Name: string; Weight: Integer;
  Italic: Boolean; out M: TPixieFontMatch): Boolean;
var
  Family: IPdfDWFontFamily;
  Font: IPdfDWFont;
  Collection: IPdfDWFontCollection;
  FamilyName: UnicodeString;
  Stretch: Integer;
begin
  Result := False;
  M.Path := '';
  M.FaceIndex := 0;
  M.MemoryFont := 0;
  M.SimulatedBold := False;
  M.SimulatedOblique := False;
  M.Variation := '';
  M.RuleSimulations := False;
  M.Ascent := 0;
  if not FindFamily(Name, Family, Stretch, Collection, FamilyName) then Exit;
  if Failed(Family.GetFirstMatchingFont(DWWeight(Weight), Stretch,
    DWStyle(Italic), Font)) or (Font = nil) then Exit;
  Result := FontToMatch(Font, M);
end;

// The UTF-16 text of a code point
function PdfUtf16(Codepoint: UInt32): UnicodeString;
begin
  if Codepoint >= $10000 then
    Result := WideChar($D800 + ((Codepoint - $10000) shr 10)) +
      WideChar($DC00 + ((Codepoint - $10000) and $3FF))
  else
    Result := WideChar(Codepoint);
end;

// The font the system font fallback of DirectWrite maps the character to,
// for text of the family, weight and style (as in the text layouts of the
// D2D canvas). The variation selector after the character is mapped with
// it, as in the text of the layout: U+FE0F asks for the emoji
// presentation, which chooses the font.
function TPdfDWriteMatcher.MatchFallback(const Name: string; Weight: Integer;
  Italic: Boolean; Codepoint, Selector: UInt32; out M: TPixieFontMatch;
  out Scale: Single; const Families: string): Boolean;
var
  Family: IPdfDWFontFamily;
  Font: IPdfDWFont;
  Collection: IPdfDWFontCollection;
  FamilyName, Text: UnicodeString;
  Stretch, I: Integer;
  Mapped: Cardinal;
  Source: IPdfDWTextAnalysisSource;
  Runs: TPixieFamilyRuns;
  List: TPdfDWFamilies;
begin
  Result := False;
  Scale := 1;
  M.Path := '';
  M.FaceIndex := 0;
  M.MemoryFont := 0;
  M.SimulatedBold := False;
  M.SimulatedOblique := False;
  M.Variation := '';
  M.RuleSimulations := False;
  M.Ascent := 0;
  // A character is drawn in the family of the CSS list the D2D canvas
  // gives it (TPixieD2DFamilies), whatever font the fallback would take
  if Families <> '' then
  begin
    Text := PdfUtf16(Codepoint);
    if Selector <> 0 then
      Text := Text + PdfUtf16(Selector);
    List := FamilyList(Families, Name, Weight, Italic);
    Runs := List.Runs(Text);
    if (Length(Runs) > 0) and (Runs[0].Start = 0) then
    begin
      I := Runs[0].Family;
      if (I > 0) or ((I = 0) and Runs[0].SetFont) then
        Exit(FontToMatch(List.FFonts[I], M));
    end;
  end;
  if FFallback = nil then Exit;
  FindFamily(Name, Family, Stretch, Collection, FamilyName);
  Text := PdfUtf16(Codepoint);
  if Selector <> 0 then
    Text := Text + PdfUtf16(Selector);
  Source := TPdfAnalysisSource.Create(Text);
  if Failed(FFallback.MapCharacters(Source, 0, Length(Text), Collection,
    PWideChar(FamilyName), DWWeight(Weight), DWStyle(Italic), Stretch,
    Mapped, Font, Scale)) or (Font = nil) then Exit;
  Result := FontToMatch(Font, M);
end;

// The glyph runs of a text layout of the text made as the D2D canvas makes
// it (text format of the family, weight, style, stretch and size, no
// locale, no wrapping): the face of each run, its glyphs and their
// positions from the start of the text on the baseline
function TPdfDWriteMatcher.Shape(const Name: string; Weight: Integer;
  Italic: Boolean; Size: Single; const Text: string;
  out R: TPixieShapedText; const Families: string): Boolean;
var
  Family: IPdfDWFontFamily;
  Collection: IPdfDWFontCollection;
  FamilyName, W: UnicodeString;
  Stretch, I, J, N: Integer;
  Format: IPdfDWTextFormat;
  Layout: IPdfDWTextLayout;
  Collector: TPdfDWRunCollector;
  Renderer: IPdfDWTextRenderer;
  TM: TPdfDWTextMetrics;
  M: TPixieFontMatch;
  Pen, Baseline: Single;
begin
  Result := False;
  R.Found := False;
  R.Glyphs := nil;
  R.Width := 0;
  if (FFactory = nil) or (Text = '') or (Size <= 0) then Exit;
  FindFamily(Name, Family, Stretch, Collection, FamilyName);
  if Failed(FFactory.CreateTextFormat(PWideChar(FamilyName), Collection,
    DWWeight(Weight), DWStyle(Italic), Stretch, Size, @PdfEmptyLocale[0],
    Format)) or (Format = nil) then Exit;
  Format.SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
  W := UnicodeString(Text);
  if Failed(FFactory.CreateTextLayout(PWideChar(W), Length(W), Format,
    100000, 100000, Layout)) or (Layout = nil) then Exit;
  if Families <> '' then
    FamilyList(Families, Name, Weight, Italic).Apply(W, Layout);
  Collector := TPdfDWRunCollector.Create;
  Renderer := Collector;
  if Failed(Layout.Draw(nil, Renderer, 0, 0)) or
     Failed(Layout.GetMetrics(TM)) or (Length(Collector.Runs) = 0) then Exit;
  // One line: all runs on the baseline of the first
  Baseline := Collector.Runs[0].Y;
  N := 0;
  for I := 0 to High(Collector.Runs) do
    with Collector.Runs[I] do
    begin
      if Bad or not FaceToMatch(Face, Face.GetSimulations, M) then Exit;
      SetLength(R.Glyphs, N + Length(Glyphs));
      Pen := X;
      for J := 0 to High(Glyphs) do
      begin
        R.Glyphs[N].M := M;
        R.Glyphs[N].Scale := EmSize / Size;
        R.Glyphs[N].Glyph := Glyphs[J];
        R.Glyphs[N].X := Pen + Offsets[J].AdvanceOffset;
        R.Glyphs[N].Y := (Y - Baseline) - Offsets[J].AscenderOffset;
        Pen := Pen + Advances[J];
        Inc(N);
      end;
    end;
  R.Width := TM.WidthIncludingTrailingWhitespace;
  R.Found := N > 0;
  Result := R.Found;
end;

// The baseline of the line of the text layout the D2D canvas draws the
// text with (DrawText: a layout of the text format of the font, default
// line spacing: the line takes the ascent of every face of its text), from
// its top
function TPdfDWriteMatcher.TextBaseline(const Name: string; Weight: Integer;
  Italic: Boolean; Size: Single; const Text: string; out B: Single;
  const Families: string): Boolean;
var
  Family: IPdfDWFontFamily;
  Collection: IPdfDWFontCollection;
  FamilyName, W: UnicodeString;
  Stretch: Integer;
  Format: IPdfDWTextFormat;
  Layout: IPdfDWTextLayout;
  LM: TPdfDWLineMetrics;
  Count: Cardinal;
begin
  Result := False;
  B := 0;
  if (FFactory = nil) or (Text = '') or (Size <= 0) then Exit;
  FindFamily(Name, Family, Stretch, Collection, FamilyName);
  if Failed(FFactory.CreateTextFormat(PWideChar(FamilyName), Collection,
    DWWeight(Weight), DWStyle(Italic), Stretch, Size, @PdfEmptyLocale[0],
    Format)) or (Format = nil) then Exit;
  Format.SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
  W := UnicodeString(Text);
  if Failed(FFactory.CreateTextLayout(PWideChar(W), Length(W), Format,
    100000, 100000, Layout)) or (Layout = nil) then Exit;
  if Families <> '' then
    FamilyList(Families, Name, Weight, Italic).Apply(W, Layout);
  // One line (no wrapping)
  Count := 0;
  if Failed(Layout.GetLineMetrics(@LM, 1, Count)) or (Count < 1) then Exit;
  B := LM.Baseline;
  Result := B > 0;
end;

// The metrics the D2D canvas gives a font (its CreateFont): the design
// metrics of the DirectWrite font of the family, weight and style, the
// line with the line gap of the font
function TPdfDWriteMatcher.ViewMetrics(const Name: string; Weight: Integer;
  Italic: Boolean; Size: Single; out VM: TPixieViewMetrics): Boolean;
var
  Family: IPdfDWFontFamily;
  Font: IPdfDWFont;
  Collection: IPdfDWFontCollection;
  FamilyName: UnicodeString;
  Stretch: Integer;
  FM: TPdfDWFontMetrics;
  Scale: Single;
begin
  Result := False;
  FillChar(VM, SizeOf(VM), 0);
  if (Size <= 0) or
     not FindFamily(Name, Family, Stretch, Collection, FamilyName) then Exit;
  if Failed(Family.GetFirstMatchingFont(DWWeight(Weight), Stretch,
    DWStyle(Italic), Font)) or (Font = nil) then Exit;
  FillChar(FM, SizeOf(FM), 0);
  Font.GetMetrics(@FM);
  if FM.DesignUnitsPerEm = 0 then Exit;
  Scale := Size / FM.DesignUnitsPerEm;
  VM.Ascent := FM.Ascent * Scale;
  VM.Descent := FM.Descent * Scale;
  VM.Height := (Integer(FM.Ascent) + FM.Descent + FM.LineGap) * Scale;
  VM.XHeight := FM.XHeight * Scale;
  VM.ChWidth := Size * 0.6;
  Result := True;
end;
{$ENDIF}

{$IFDEF PIXIE_PDF_FONTCONFIG}
// ---------------------------------------------------------------------------
// GTK: fontconfig and Pango, as the Cairo canvas uses them
// ---------------------------------------------------------------------------
// The view sets the family, weight and style of a Pango font description.
// Pango makes a fontconfig pattern of it (weight FcWeightFromOpenTypeDouble,
// slant, variable fonts allowed), substitutes it and takes the best match,
// with the simulations of the configuration (embolden and the oblique
// matrix of 90-synthetic.conf). FcFontMatch with the same pattern gives the
// same face (checked against Pango 1.57 for system fonts, variable fonts and
// application fonts). A character the face has not comes from the font
// Pango's itemization takes for it: the font set of the family for the
// language of the run (the language of the script; emoji have their own),
// first font with the character. That is asked from Pango itself.
// Both are asked in a fontconfig configuration and Pango font map of the
// matcher, made from the same font files. Fonts installed from memory
// (@font-face) are added to it as application fonts, as the Cairo canvas
// adds them to the configuration of the view, which is not changed here.

{$PACKRECORDS C}

const
  FcMatchPattern = 0;
  FcResultMatch = 0;
  FcDontCare = 2;
  FC_SLANT_ROMAN = 0;
  FC_SLANT_ITALIC = 100;
  PANGO_STYLE_NORMAL = 0;
  PANGO_STYLE_ITALIC = 2;
  PANGO_SCALE = 1024;
  PANGO_GLYPH_EMPTY = $0FFFFFFF;
  PANGO_GLYPH_UNKNOWN_FLAG = $10000000;

type
  PFcPattern = Pointer;
  PFcConfig = Pointer;
  TPdfFcMatrix = record
    XX, XY, YX, YY: Double;
  end;
  PPdfFcMatrix = ^TPdfFcMatrix;

  TPdfPangoAnalysis = record
    ShapeEngine, LangEngine, Font: Pointer;
    Level, Gravity, Flags, Script: Byte;
    Language, ExtraAttrs: Pointer;
  end;
  PPdfPangoItem = ^TPdfPangoItem;
  TPdfPangoItem = record
    Offset, Length, NumChars: LongInt;
    Analysis: TPdfPangoAnalysis;
  end;
  PPdfPangoGlyphInfo = ^TPdfPangoGlyphInfo;
  TPdfPangoGlyphInfo = record
    Glyph: LongWord;
    Width, XOffset, YOffset: LongInt;
    Attr: LongWord;
  end;
  PPdfPangoGlyphString = ^TPdfPangoGlyphString;
  TPdfPangoGlyphString = record
    NumGlyphs: LongInt;
    Glyphs: PPdfPangoGlyphInfo;
    LogClusters: PLongInt;
    Space: LongInt;
  end;
  PPdfGList = ^TPdfGList;
  TPdfGList = record
    Data: Pointer;
    Next, Prev: PPdfGList;
  end;
  PPdfPangoAttribute = ^TPdfPangoAttribute;
  TPdfPangoAttribute = record
    Klass: Pointer;
    StartIndex, EndIndex: LongWord;
  end;

var
  GFcTried: Boolean = False;
  GFcOk: Boolean = False;
  GPangoTried: Boolean = False;
  GPangoOk: Boolean = False;
  GPdfFcLib, GPdfPangoLib, GPdfPangoFcLib, GPdfPangoCairoLib, GPdfGLib,
    GPdfGObjectLib, GPdfCairoLib: TLibHandle;

  FcInitLoadConfigAndFonts: function: PFcConfig; cdecl;
  FcConfigDestroy: procedure(Config: PFcConfig); cdecl;
  FcConfigAppFontAddFile: function(Config: PFcConfig;
    FileName: PAnsiChar): LongInt; cdecl;
  FcPatternCreate: function: PFcPattern; cdecl;
  FcPatternDestroy: procedure(P: PFcPattern); cdecl;
  FcPatternAddString: function(P: PFcPattern; Obj,
    S: PAnsiChar): LongInt; cdecl;
  FcPatternAddInteger: function(P: PFcPattern; Obj: PAnsiChar;
    I: LongInt): LongInt; cdecl;
  FcPatternAddDouble: function(P: PFcPattern; Obj: PAnsiChar;
    D: Double): LongInt; cdecl;
  FcPatternAddBool: function(P: PFcPattern; Obj: PAnsiChar;
    B: LongInt): LongInt; cdecl;
  FcPatternGetString: function(P: PFcPattern; Obj: PAnsiChar; N: LongInt;
    out S: PAnsiChar): LongInt; cdecl;
  FcPatternGetInteger: function(P: PFcPattern; Obj: PAnsiChar; N: LongInt;
    out I: LongInt): LongInt; cdecl;
  FcPatternGetBool: function(P: PFcPattern; Obj: PAnsiChar; N: LongInt;
    out B: LongInt): LongInt; cdecl;
  FcPatternGetMatrix: function(P: PFcPattern; Obj: PAnsiChar; N: LongInt;
    out M: PPdfFcMatrix): LongInt; cdecl;
  FcConfigSubstitute: function(Config: PFcConfig; P: PFcPattern;
    Kind: LongInt): LongInt; cdecl;
  FcDefaultSubstitute: procedure(P: PFcPattern); cdecl;
  FcFontMatch: function(Config: PFcConfig; P: PFcPattern;
    out Res: LongInt): PFcPattern; cdecl;
  FcWeightFromOpenTypeDouble: function(W: Double): Double; cdecl;
  FcWeightFromOpenType: function(W: LongInt): LongInt; cdecl;

  pango_cairo_font_map_new: function: Pointer; cdecl;
  pango_fc_font_map_set_config: procedure(FontMap: Pointer;
    Config: PFcConfig); cdecl;
  pango_fc_font_get_pattern: function(Font: Pointer): PFcPattern; cdecl;
  pango_font_map_create_context: function(FontMap: Pointer): Pointer; cdecl;
  pango_font_description_new: function: Pointer; cdecl;
  pango_font_description_free: procedure(Desc: Pointer); cdecl;
  pango_font_description_set_family: procedure(Desc: Pointer;
    Family: PAnsiChar); cdecl;
  pango_font_description_set_weight: procedure(Desc: Pointer;
    Weight: LongInt); cdecl;
  pango_font_description_set_style: procedure(Desc: Pointer;
    Style: LongInt); cdecl;
  pango_font_description_set_absolute_size: procedure(Desc: Pointer;
    Size: Double); cdecl;
  pango_context_set_font_description: procedure(Context,
    Desc: Pointer); cdecl;
  pango_attr_list_new: function: Pointer; cdecl;
  pango_attr_list_unref: procedure(List: Pointer); cdecl;
  pango_itemize: function(Context: Pointer; Text: PAnsiChar;
    StartIndex, Length: LongInt; Attrs, CachedIter: Pointer): PPdfGList;
    cdecl;
  pango_item_free: procedure(Item: PPdfPangoItem); cdecl;
  pango_glyph_string_new: function: PPdfPangoGlyphString; cdecl;
  pango_glyph_string_free: procedure(S: PPdfPangoGlyphString); cdecl;
  pango_shape_full: procedure(ItemText: PAnsiChar; ItemLength: LongInt;
    ParagraphText: PAnsiChar; ParagraphLength: LongInt;
    Analysis: Pointer; Glyphs: PPdfPangoGlyphString); cdecl;
  // Pango 1.44 and later (optional)
  pango_shape_with_flags: procedure(ItemText: PAnsiChar;
    ItemLength: LongInt; ParagraphText: PAnsiChar;
    ParagraphLength: LongInt; Analysis: Pointer;
    Glyphs: PPdfPangoGlyphString; Flags: LongInt); cdecl;
  pango_attr_family_new: function(Family: PAnsiChar): PPdfPangoAttribute;
    cdecl;
  pango_attr_list_insert: procedure(List: Pointer;
    Attr: PPdfPangoAttribute); cdecl;

  g_list_free: procedure(List: PPdfGList); cdecl;
  g_object_unref: procedure(Obj: Pointer); cdecl;
  pango_font_map_load_font: function(FontMap, Context,
    Desc: Pointer): Pointer; cdecl;
  pango_font_get_metrics: function(Font, Language: Pointer): Pointer; cdecl;
  pango_font_get_glyph_extents: procedure(Font: Pointer; Glyph: UInt32;
    InkRect, LogicalRect: Pointer); cdecl;
  pango_context_get_metrics: function(Context, Desc,
    Language: Pointer): Pointer; cdecl;
  pango_font_metrics_get_ascent: function(Metrics: Pointer): LongInt; cdecl;
  pango_font_metrics_get_descent: function(Metrics: Pointer): LongInt;
    cdecl;
  pango_font_metrics_unref: procedure(Metrics: Pointer); cdecl;
  pango_cairo_context_set_font_options: procedure(Context,
    Options: Pointer); cdecl;
  cairo_font_options_create: function: Pointer; cdecl;
  cairo_font_options_set_hint_metrics: procedure(Options: Pointer;
    HintMetrics: LongInt); cdecl;
  cairo_font_options_destroy: procedure(Options: Pointer); cdecl;
  cairo_version: function: LongInt; cdecl;
  // Not in older versions of Pango (optional)
  pango_font_metrics_get_height: function(Metrics: Pointer): LongInt; cdecl;
  pango_context_set_round_glyph_positions: procedure(Context: Pointer;
    Round: LongInt); cdecl;

function PdfLoadFontconfig: Boolean;

  function Get(const Name: string): Pointer;
  begin
    Result := GetProcedureAddress(GPdfFcLib, Name);
    if Result = nil then
      GFcOk := False;
  end;

begin
  if not GFcTried then
  begin
    GFcTried := True;
    GPdfFcLib := LoadLibrary('libfontconfig.so.1');
    GFcOk := GPdfFcLib <> NilHandle;
    if GFcOk then
    begin
      @FcInitLoadConfigAndFonts := Get('FcInitLoadConfigAndFonts');
      @FcConfigDestroy := Get('FcConfigDestroy');
      @FcConfigAppFontAddFile := Get('FcConfigAppFontAddFile');
      @FcPatternCreate := Get('FcPatternCreate');
      @FcPatternDestroy := Get('FcPatternDestroy');
      @FcPatternAddString := Get('FcPatternAddString');
      @FcPatternAddInteger := Get('FcPatternAddInteger');
      @FcPatternAddDouble := Get('FcPatternAddDouble');
      @FcPatternAddBool := Get('FcPatternAddBool');
      @FcPatternGetString := Get('FcPatternGetString');
      @FcPatternGetInteger := Get('FcPatternGetInteger');
      @FcPatternGetBool := Get('FcPatternGetBool');
      @FcPatternGetMatrix := Get('FcPatternGetMatrix');
      @FcConfigSubstitute := Get('FcConfigSubstitute');
      @FcDefaultSubstitute := Get('FcDefaultSubstitute');
      @FcFontMatch := Get('FcFontMatch');
      // fontconfig 2.12.92+ (as Pango 1.44+), else the integer one
      @FcWeightFromOpenTypeDouble := GetProcedureAddress(GPdfFcLib,
        'FcWeightFromOpenTypeDouble');
      @FcWeightFromOpenType := GetProcedureAddress(GPdfFcLib,
        'FcWeightFromOpenType');
      if (@FcWeightFromOpenTypeDouble = nil) and
         (@FcWeightFromOpenType = nil) then
        GFcOk := False;
    end;
  end;
  Result := GFcOk;
end;

// Pango, for the font fallback only (Match needs fontconfig alone)
function PdfLoadPango: Boolean;

  function Get(Lib: TLibHandle; const Name: string): Pointer;
  begin
    Result := nil;
    if Lib <> NilHandle then
      Result := GetProcedureAddress(Lib, Name);
    if Result = nil then
      GPangoOk := False;
  end;

begin
  if not GPangoTried then
  begin
    GPangoTried := True;
    GPdfPangoLib := LoadLibrary('libpango-1.0.so.0');
    GPdfPangoFcLib := LoadLibrary('libpangoft2-1.0.so.0');
    GPdfPangoCairoLib := LoadLibrary('libpangocairo-1.0.so.0');
    GPdfGLib := LoadLibrary('libglib-2.0.so.0');
    GPdfGObjectLib := LoadLibrary('libgobject-2.0.so.0');
    GPangoOk := True;
    @pango_cairo_font_map_new := Get(GPdfPangoCairoLib,
      'pango_cairo_font_map_new');
    @pango_fc_font_map_set_config := Get(GPdfPangoFcLib,
      'pango_fc_font_map_set_config');
    @pango_fc_font_get_pattern := Get(GPdfPangoFcLib,
      'pango_fc_font_get_pattern');
    @pango_font_map_create_context := Get(GPdfPangoLib,
      'pango_font_map_create_context');
    @pango_font_description_new := Get(GPdfPangoLib,
      'pango_font_description_new');
    @pango_font_description_free := Get(GPdfPangoLib,
      'pango_font_description_free');
    @pango_font_description_set_family := Get(GPdfPangoLib,
      'pango_font_description_set_family');
    @pango_font_description_set_weight := Get(GPdfPangoLib,
      'pango_font_description_set_weight');
    @pango_font_description_set_style := Get(GPdfPangoLib,
      'pango_font_description_set_style');
    @pango_font_description_set_absolute_size := Get(GPdfPangoLib,
      'pango_font_description_set_absolute_size');
    @pango_context_set_font_description := Get(GPdfPangoLib,
      'pango_context_set_font_description');
    @pango_attr_list_new := Get(GPdfPangoLib, 'pango_attr_list_new');
    @pango_attr_list_unref := Get(GPdfPangoLib, 'pango_attr_list_unref');
    @pango_itemize := Get(GPdfPangoLib, 'pango_itemize');
    @pango_item_free := Get(GPdfPangoLib, 'pango_item_free');
    @pango_glyph_string_new := Get(GPdfPangoLib, 'pango_glyph_string_new');
    @pango_glyph_string_free := Get(GPdfPangoLib,
      'pango_glyph_string_free');
    @pango_shape_full := Get(GPdfPangoLib, 'pango_shape_full');

    @g_list_free := Get(GPdfGLib, 'g_list_free');
    @g_object_unref := Get(GPdfGObjectLib, 'g_object_unref');
    GPdfCairoLib := LoadLibrary('libcairo.so.2');
    @pango_font_map_load_font := Get(GPdfPangoLib,
      'pango_font_map_load_font');
    @pango_font_get_metrics := Get(GPdfPangoLib, 'pango_font_get_metrics');
    @pango_font_get_glyph_extents := Get(GPdfPangoLib,
      'pango_font_get_glyph_extents');
    @pango_context_get_metrics := Get(GPdfPangoLib,
      'pango_context_get_metrics');
    @pango_font_metrics_get_ascent := Get(GPdfPangoLib,
      'pango_font_metrics_get_ascent');
    @pango_font_metrics_get_descent := Get(GPdfPangoLib,
      'pango_font_metrics_get_descent');
    @pango_font_metrics_unref := Get(GPdfPangoLib,
      'pango_font_metrics_unref');
    @pango_cairo_context_set_font_options := Get(GPdfPangoCairoLib,
      'pango_cairo_context_set_font_options');
    @cairo_font_options_create := Get(GPdfCairoLib,
      'cairo_font_options_create');
    @cairo_font_options_set_hint_metrics := Get(GPdfCairoLib,
      'cairo_font_options_set_hint_metrics');
    @cairo_font_options_destroy := Get(GPdfCairoLib,
      'cairo_font_options_destroy');
    @cairo_version := Get(GPdfCairoLib, 'cairo_version');
    if GPdfPangoLib <> NilHandle then
    begin
      @pango_font_metrics_get_height := GetProcedureAddress(GPdfPangoLib,
        'pango_font_metrics_get_height');
      @pango_context_set_round_glyph_positions :=
        GetProcedureAddress(GPdfPangoLib,
        'pango_context_set_round_glyph_positions');
      @pango_shape_with_flags := GetProcedureAddress(GPdfPangoLib,
        'pango_shape_with_flags');
      @pango_attr_family_new := GetProcedureAddress(GPdfPangoLib,
        'pango_attr_family_new');
      @pango_attr_list_insert := GetProcedureAddress(GPdfPangoLib,
        'pango_attr_list_insert');
    end;
  end;
  Result := GPangoOk;
end;

procedure PdfUnloadFontconfig;
begin
  if GPdfCairoLib <> NilHandle then UnloadLibrary(GPdfCairoLib);
  if GPdfGObjectLib <> NilHandle then UnloadLibrary(GPdfGObjectLib);
  if GPdfGLib <> NilHandle then UnloadLibrary(GPdfGLib);
  if GPdfPangoCairoLib <> NilHandle then UnloadLibrary(GPdfPangoCairoLib);
  if GPdfPangoFcLib <> NilHandle then UnloadLibrary(GPdfPangoFcLib);
  if GPdfPangoLib <> NilHandle then UnloadLibrary(GPdfPangoLib);
  if GPdfFcLib <> NilHandle then UnloadLibrary(GPdfFcLib);
end;

function CodepointToUtf8(C: UInt32): AnsiString;
begin
  if C < $80 then
    Result := AnsiChar(C)
  else if C < $800 then
    Result := AnsiChar($C0 or (C shr 6)) + AnsiChar($80 or (C and $3F))
  else if C < $10000 then
    Result := AnsiChar($E0 or (C shr 12)) +
      AnsiChar($80 or ((C shr 6) and $3F)) + AnsiChar($80 or (C and $3F))
  else
    Result := AnsiChar($F0 or (C shr 18)) +
      AnsiChar($80 or ((C shr 12) and $3F)) +
      AnsiChar($80 or ((C shr 6) and $3F)) + AnsiChar($80 or (C and $3F));
end;

type
  TPdfFcMatcher = class
  private
    FConfig: PFcConfig;
    FFontMap, FContext: Pointer;
    FFiles: TStringList; // temporary files of memory fonts, Objects = key
    FDir: string;
    FNext: Integer;
    FDirty: Boolean;
    // MatchFile of a fallback file: the same for all its characters
    FFileMatches: TDictionary<string, TPixieFallbackMatch>;
    // The families of CSS lists, as the Cairo canvas has them
    FFamilyLists: TObjectDictionary<string, TPixieFcFamilies>;
    procedure FreeConfig;
    function FamilyList(const Families, Name: string; Weight: Integer;
      Italic: Boolean): TPixieFcFamilies;
    function ListFont(List: TPixieFcFamilies; Index, Weight: Integer;
      Italic: Boolean; Size: Single): Pointer;
  public
    // The layers of colour glyphs the view draws in colour (ColorGlyphs)
    ColorLevel: Integer;
  private
    function Update: Boolean;
    function UpdatePango: Boolean;
    function VariationOf(P: PFcPattern; Index: LongInt): string;
    function ViewPattern(const Family: string; Weight: Integer;
      Italic: Boolean; const FileName: AnsiString): PFcPattern;
    function MatchFile(const Family: string; Weight: Integer;
      Italic: Boolean; const FileName: AnsiString;
      out M: TPixieFontMatch): Boolean;
    function FaceOfFont(const Name: string; Weight: Integer;
      Italic: Boolean; Font: Pointer; Size: Single;
      out M: TPixieFontMatch): Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(Key: PtrUInt; Data: Pointer; Size: Integer);
    procedure Remove(Key: PtrUInt);
    function HasFamily(const Name: string): Boolean;
    function Match(const Name: string; Weight: Integer; Italic: Boolean;
      out M: TPixieFontMatch): Boolean;
    function MatchFallback(const Name: string; Weight: Integer;
      Italic: Boolean; Codepoint, Selector: UInt32;
      out M: TPixieFontMatch; const Families: string): Boolean;
    function ViewMetrics(const Name: string; Weight: Integer;
      Italic: Boolean; Size: Single; out VM: TPixieViewMetrics): Boolean;
    function Shape(const Name: string; Weight: Integer; Italic: Boolean;
      Size: Single; const Text: string; out R: TPixieShapedText;
      const Families: string): Boolean;
  end;

// The Pango font description the Cairo canvas makes (size in pixels)
function PdfPangoDescription(const Name: string; Weight: Integer;
  Italic: Boolean; Size: Single): Pointer;
begin
  Result := pango_font_description_new();
  pango_font_description_set_family(Result, PAnsiChar(UTF8Encode(Name)));
  pango_font_description_set_weight(Result, Weight);
  if Italic then
    pango_font_description_set_style(Result, PANGO_STYLE_ITALIC)
  else
    pango_font_description_set_style(Result, PANGO_STYLE_NORMAL);
  pango_font_description_set_absolute_size(Result,
    Round(Size * PANGO_SCALE));
end;

// The ascent of a Pango font, in ems of Size: the top of the logical
// extents of its glyphs, as a layout lays out a run of the font (the
// metrics of a font of colour bitmaps such as Noto Color Emoji are not
// those of its glyphs)
function PdfPangoFontAscent(Font: Pointer; Size: Single): Single;
var
  Metrics: Pointer;
  Logical: record X, Y, Width, Height: LongInt; end;
begin
  Result := 0;
  if Font = nil then Exit;
  Logical.Y := 0;
  Logical.Height := 0;
  pango_font_get_glyph_extents(Font, PANGO_GLYPH_EMPTY, nil, @Logical);
  if (Logical.Y < 0) and (Logical.Height > 0) then
    Exit(-Logical.Y / PANGO_SCALE / Size);
  Metrics := pango_font_get_metrics(Font, nil);
  if Metrics = nil then Exit;
  Result := pango_font_metrics_get_ascent(Metrics) / PANGO_SCALE / Size;
  pango_font_metrics_unref(Metrics);
end;

constructor TPdfFcMatcher.Create;
begin
  inherited Create;
  FFiles := TStringList.Create;
  FFileMatches := TDictionary<string, TPixieFallbackMatch>.Create;
  FFamilyLists := TObjectDictionary<string, TPixieFcFamilies>.Create(
    [doOwnsValues]);
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'pixie-pdffonts-' + IntToStr(GetProcessID) + '-' +
    IntToHex(PtrUInt(Self), 1) + PathDelim;
  FDirty := True;
end;

destructor TPdfFcMatcher.Destroy;
var
  I: Integer;
begin
  FreeConfig;
  FFileMatches.Free;
  FFamilyLists.Free;
  for I := 0 to FFiles.Count - 1 do
    DeleteFile(FFiles[I]);
  if FFiles.Count > 0 then
    RemoveDir(FDir);
  FFiles.Free;
  inherited Destroy;
end;

procedure TPdfFcMatcher.FreeConfig;
begin
  if FFamilyLists <> nil then
    FFamilyLists.Clear;
  if FContext <> nil then
    g_object_unref(FContext);
  if FFontMap <> nil then
    g_object_unref(FFontMap);
  FContext := nil;
  FFontMap := nil;
  if FConfig <> nil then
    FcConfigDestroy(FConfig);
  FConfig := nil;
end;

// The configuration: the system fonts, as the configuration of the view,
// and the memory fonts as application fonts. Made again when they change
// (fontconfig cannot remove an application font).
function TPdfFcMatcher.Update: Boolean;
var
  I: Integer;
begin
  if FDirty then
  begin
    FreeConfig;
    FConfig := FcInitLoadConfigAndFonts();
    if FConfig <> nil then
      for I := 0 to FFiles.Count - 1 do
        FcConfigAppFontAddFile(FConfig, PAnsiChar(AnsiString(FFiles[I])));
    FDirty := False;
  end;
  Result := FConfig <> nil;
end;

function TPdfFcMatcher.UpdatePango: Boolean;
const
  CAIRO_HINT_METRICS_OFF = 1;
var
  Options: Pointer;
begin
  Result := False;
  if not Update or not PdfLoadPango then Exit;
  if FContext = nil then
  begin
    FFontMap := pango_cairo_font_map_new();
    if FFontMap = nil then Exit;
    pango_fc_font_map_set_config(FFontMap, FConfig);
    FContext := pango_font_map_create_context(FFontMap);
    // As the context of the Cairo canvas: unhinted metrics, fractional
    // glyph positions
    if FContext <> nil then
    begin
      Options := cairo_font_options_create();
      cairo_font_options_set_hint_metrics(Options, CAIRO_HINT_METRICS_OFF);
      pango_cairo_context_set_font_options(FContext, Options);
      cairo_font_options_destroy(Options);
      if Assigned(pango_context_set_round_glyph_positions) then
        pango_context_set_round_glyph_positions(FContext, 0);
    end;
  end;
  Result := FContext <> nil;
end;

procedure TPdfFcMatcher.Add(Key: PtrUInt; Data: Pointer; Size: Integer);
var
  FileName: string;
  Stream: TFileStream;
begin
  if (Data = nil) or (Size <= 0) or not ForceDirectories(FDir) then Exit;
  Inc(FNext);
  FileName := FDir + 'font' + IntToStr(FNext) + '.ttf';
  try
    Stream := TFileStream.Create(FileName, fmCreate);
    try
      Stream.WriteBuffer(Data^, Size);
    finally
      Stream.Free;
    end;
  except
    DeleteFile(FileName);
    Exit;
  end;
  FFiles.AddObject(FileName, TObject(Key));
  FDirty := True;
  FFileMatches.Clear;
end;

procedure TPdfFcMatcher.Remove(Key: PtrUInt);
var
  I: Integer;
begin
  I := FFiles.IndexOfObject(TObject(Key));
  if I < 0 then Exit;
  DeleteFile(FFiles[I]);
  FFiles.Delete(I);
  FFileMatches.Clear;
  FDirty := True;
end;

// The instance of a variable font the view draws: the named instance of
// the face index, and the axis values fontconfig gives cairo
// (FC_FONT_VARIATIONS, e.g. 'wght=550,wdth=100' for a weight that is not
// a named instance)
function TPdfFcMatcher.VariationOf(P: PFcPattern; Index: LongInt): string;
var
  S: PAnsiChar;
begin
  Result := '';
  if (Index shr 16) > 0 then
    Result := 'instance=' + IntToStr(Index shr 16);
  if (FcPatternGetString(P, 'fontvariations', 0, S) = FcResultMatch) and
     (S <> nil) and (S^ <> #0) then
  begin
    if Result <> '' then
      Result := Result + ',';
    Result := Result + string(AnsiString(S));
  end;
end;

// The pattern Pango makes for the font description of the view,
// substituted
function TPdfFcMatcher.ViewPattern(const Family: string; Weight: Integer;
  Italic: Boolean; const FileName: AnsiString): PFcPattern;
var
  P: PFcPattern;
begin
  Result := nil;
  P := FcPatternCreate();
  if P = nil then Exit;
  FcPatternAddString(P, 'family', PAnsiChar(UTF8Encode(Family)));
  if @FcWeightFromOpenTypeDouble <> nil then
    FcPatternAddDouble(P, 'weight', FcWeightFromOpenTypeDouble(Weight))
  else
    FcPatternAddInteger(P, 'weight', FcWeightFromOpenType(Weight));
  if Italic then
    FcPatternAddInteger(P, 'slant', FC_SLANT_ITALIC)
  else
    FcPatternAddInteger(P, 'slant', FC_SLANT_ROMAN);
  // Pango allows the faces of variable fonts too
  FcPatternAddBool(P, 'variable', FcDontCare);
  if FileName <> '' then
    FcPatternAddString(P, 'file', PAnsiChar(FileName));
  FcConfigSubstitute(FConfig, P, FcMatchPattern);
  FcDefaultSubstitute(P);
  Result := P;
end;

// The match of the pattern of the view; FileName (not empty) restricts it
// to the faces of a file (FC_FILE is the first thing fontconfig compares),
// for the simulations of a fallback font
function TPdfFcMatcher.MatchFile(const Family: string; Weight: Integer;
  Italic: Boolean; const FileName: AnsiString;
  out M: TPixieFontMatch): Boolean;
var
  P, R: PFcPattern;
  Res, Index, B: LongInt;
  S: PAnsiChar;
  Mat: PPdfFcMatrix;
  I: Integer;
begin
  Result := False;
  if not Update then Exit;
  P := ViewPattern(Family, Weight, Italic, FileName);
  if P = nil then Exit;
  R := FcFontMatch(FConfig, P, Res);
  FcPatternDestroy(P);
  if R = nil then Exit;
  try
    if FcPatternGetString(R, 'file', 0, S) <> FcResultMatch then Exit;
    if (FileName <> '') and (AnsiString(S) <> FileName) then Exit;
    if FcPatternGetInteger(R, 'index', 0, Index) <> FcResultMatch then
      Index := 0;
    M.Path := string(AnsiString(S));
    // The upper 16 bits are a named instance of a variable font
    M.FaceIndex := Index and $FFFF;
    M.Variation := VariationOf(R, Index);
    M.MemoryFont := 0;
    I := FFiles.IndexOf(M.Path);
    if I >= 0 then
    begin
      M.MemoryFont := PtrUInt(FFiles.Objects[I]);
      M.Path := '';
    end;
    M.SimulatedBold := (FcPatternGetBool(R, 'embolden', 0, B) =
      FcResultMatch) and (B <> 0);
    M.SimulatedOblique := (FcPatternGetMatrix(R, 'matrix', 0, Mat) =
      FcResultMatch) and (Mat <> nil) and (Mat^.XY <> 0);
    Result := True;
  finally
    FcPatternDestroy(R);
  end;
end;

// The face of the family, weight and style: the face Pango loads for the
// font description of the view (the best match of fontconfig), and the
// ascent Pango lays it out with
function TPdfFcMatcher.Match(const Name: string; Weight: Integer;
  Italic: Boolean; out M: TPixieFontMatch): Boolean;
var
  Desc, Font: Pointer;
begin
  Result := MatchFile(Name, Weight, Italic, '', M);
  if not Result or not UpdatePango then Exit;
  Desc := PdfPangoDescription(Name, Weight, Italic, 16);
  Font := pango_font_map_load_font(FFontMap, FContext, Desc);
  pango_font_description_free(Desc);
  if Font <> nil then
  begin
    M.Ascent := PdfPangoFontAscent(Font, 16);
    g_object_unref(Font);
  end;
end;

// pango_context_get_metrics, as the Cairo canvas asks for the metrics of a
// font (the metrics of the font of the family that has the language of
// the text); the x-height and the width of a character are those of the
// Cairo canvas
function TPdfFcMatcher.ViewMetrics(const Name: string; Weight: Integer;
  Italic: Boolean; Size: Single; out VM: TPixieViewMetrics): Boolean;
var
  Desc, Metrics: Pointer;
  Asc, Dsc, H: Integer;
begin
  Result := False;
  if not UpdatePango then Exit;
  Desc := PdfPangoDescription(Name, Weight, Italic, Size);
  Metrics := pango_context_get_metrics(FContext, Desc, nil);
  pango_font_description_free(Desc);
  if Metrics = nil then Exit;
  Asc := pango_font_metrics_get_ascent(Metrics);
  Dsc := pango_font_metrics_get_descent(Metrics);
  H := 0;
  if Assigned(pango_font_metrics_get_height) then
    H := pango_font_metrics_get_height(Metrics);
  pango_font_metrics_unref(Metrics);
  if H < Asc + Dsc then
    H := Asc + Dsc;
  VM.Ascent := Asc / PANGO_SCALE;
  VM.Descent := Dsc / PANGO_SCALE;
  VM.Height := H / PANGO_SCALE;
  VM.XHeight := Size * 0.5;
  VM.ChWidth := Size * 0.6;
  Result := True;
end;

// The face of a Pango font of a run of the text, with the simulations by
// the rules of the configuration for the family, weight and style of the
// text; the face of a collection as Pango took it (the language of the
// run can choose it, e.g. Korean of Noto CJK). Size: of the font
// description the font was taken for.
function TPdfFcMatcher.FaceOfFont(const Name: string; Weight: Integer;
  Italic: Boolean; Font: Pointer; Size: Single;
  out M: TPixieFontMatch): Boolean;
var
  P: PFcPattern;
  S: PAnsiChar;
  FileName: AnsiString;
  Index: LongInt;
  Key: string;
  F: TPixieFallbackMatch;
begin
  Result := False;
  if Font = nil then Exit;
  P := pango_fc_font_get_pattern(Font);
  if (P = nil) or (FcPatternGetString(P, 'file', 0, S) <> FcResultMatch) then
    Exit;
  FileName := AnsiString(S);
  if FcPatternGetInteger(P, 'index', 0, Index) <> FcResultMatch then
    Index := 0;
  Key := LowerCase(Name) + ':' + IntToStr(Weight) + ':' +
    IntToStr(Ord(Italic)) + ':' + string(FileName);
  if not FFileMatches.TryGetValue(Key, F) then
  begin
    F.Found := MatchFile(Name, Weight, Italic, FileName, F.M);
    F.Scale := 1;
    FFileMatches.Add(Key, F);
  end;
  if not F.Found then Exit;
  M := F.M;
  M.FaceIndex := Index and $FFFF;
  M.Variation := VariationOf(P, Index);
  M.Ascent := PdfPangoFontAscent(Font, Size);
  Result := True;
end;

// As CheckCairoFont and CheckQtFont: the text system substitutes any name
function PdfFcCheckFamily(const Name: string): Boolean;
begin
  Result := True;
end;

// A family the system or a memory font has, as CheckCairoFont and
// CheckQtFont count it
function TPdfFcMatcher.HasFamily(const Name: string): Boolean;
begin
  Result := not Update or PixieFcHasFamily(FConfig, Name);
end;

// The families of a CSS list as the Cairo canvas has them (Name: the
// family of the font, the first one)
function TPdfFcMatcher.FamilyList(const Families, Name: string;
  Weight: Integer; Italic: Boolean): TPixieFcFamilies;
var
  Key: string;
  Names: TPixieStringArray;
begin
  Result := nil;
  if (Families = '') or not Update then Exit;
  Key := LowerCase(Families) + #1 + LowerCase(Name) + #1 +
    IntToStr(Weight) + #1 + IntToStr(Ord(Italic));
  if FFamilyLists.TryGetValue(Key, Result) then Exit;
  // At least one family (the platform default if none)
  Names := PixieResolveFontFamilies(Families, PdfFcCheckFamily);
  Names[0] := Name;
  Result := TPixieFcFamilies.Create(FConfig, Names, Weight, Italic,
    ColorLevel);
  FFamilyLists.Add(Key, Result);
end;

// The Pango font of family Index of a list (a reference)
function TPdfFcMatcher.ListFont(List: TPixieFcFamilies; Index,
  Weight: Integer; Italic: Boolean; Size: Single): Pointer;
var
  Desc: Pointer;
begin
  Desc := PdfPangoDescription(List.Names[Index], Weight, Italic, Size);
  Result := pango_font_map_load_font(FFontMap, FContext, Desc);
  pango_font_description_free(Desc);
end;

// The families of the runs of a text as the Cairo canvas sets them
function PdfFamilyAttrs(List: TPixieFcFamilies;
  const Runs: TPixieFamilyRuns): Pointer;
var
  Attr: PPdfPangoAttribute;
  I: Integer;
begin
  Result := pango_attr_list_new();
  if not Assigned(pango_attr_family_new) or
     not Assigned(pango_attr_list_insert) then
    Exit;
  for I := 0 to High(Runs) do
  begin
    Attr := pango_attr_family_new(
      PAnsiChar(UTF8Encode(List.Names[Runs[I].Family])));
    Attr^.StartIndex := Runs[I].Start;
    Attr^.EndIndex := Runs[I].Start + Runs[I].Len;
    pango_attr_list_insert(Result, Attr);
  end;
end;

// The run of emoji or text presentation whose font the canvas sets
// (SetFont) an item of a text is in: -1 none
function PdfEmojiRunOf(const Runs: TPixieFamilyRuns;
  Item: PPdfPangoItem): Integer;
var
  I: Integer;
begin
  for I := 0 to High(Runs) do
    if Runs[I].SetFont and (Item^.Offset >= Runs[I].Start) and
       (Item^.Offset + Item^.Length <= Runs[I].Start + Runs[I].Len) then
      Exit(I);
  Result := -1;
end;

// The face of the font fallback of the view for the character (with its
// selector), and through the families of the CSS list (as the Cairo
// canvas: SetLayoutText)
function TPdfFcMatcher.MatchFallback(const Name: string; Weight: Integer;
  Italic: Boolean; Codepoint, Selector: UInt32;
  out M: TPixieFontMatch; const Families: string): Boolean;
var
  Desc, Attrs, Font: Pointer;
  Items, L: PPdfGList;
  Item: PPdfPangoItem;
  Text: AnsiString;
  List: TPixieFcFamilies;
  Runs: TPixieFamilyRuns;
begin
  Result := False;
  if not UpdatePango then Exit;
  // With its variation selector, as the view gives Pango the text: the
  // emoji presentation (U+FE0F) makes an emoji run of another font
  Text := CodepointToUtf8(Codepoint);
  if Selector <> 0 then
    Text := Text + CodepointToUtf8(Selector);
  // A family of the list draws it: the font of that family
  List := FamilyList(Families, Name, Weight, Italic);
  if List <> nil then
  begin
    Runs := List.Runs(string(Text));
    if (Runs <> nil) and (Runs[0].Start = 0) then
    begin
      Font := ListFont(List, Runs[0].Family, Weight, Italic, 16);
      if Font <> nil then
      begin
        Result := FaceOfFont(List.Names[Runs[0].Family], Weight, Italic,
          Font, 16, M);
        g_object_unref(Font);
        Exit;
      end;
    end;
  end;
  Desc := PdfPangoDescription(Name, Weight, Italic, 16);
  pango_context_set_font_description(FContext, Desc);
  pango_font_description_free(Desc);
  Attrs := pango_attr_list_new();
  Items := pango_itemize(FContext, PAnsiChar(Text), 0, Length(Text), Attrs,
    nil);
  pango_attr_list_unref(Attrs);
  if Items = nil then Exit;
  Item := PPdfPangoItem(Items^.Data);
  if Item <> nil then
    Result := FaceOfFont(Name, Weight, Italic, Item^.Analysis.Font, 16, M);
  L := Items;
  while L <> nil do
  begin
    pango_item_free(PPdfPangoItem(L^.Data));
    L := L^.Next;
  end;
  g_list_free(Items);
end;

// The runs Pango makes of the text (pango_itemize: the fonts of the font
// fallback and of the emoji presentation), shaped as a Pango layout of the
// Cairo canvas shapes them (HarfBuzz, positions not rounded)
function TPdfFcMatcher.Shape(const Name: string; Weight: Integer;
  Italic: Boolean; Size: Single; const Text: string;
  out R: TPixieShapedText; const Families: string): Boolean;
var
  Desc, Attrs: Pointer;
  Items, L: PPdfGList;
  Item: PPdfPangoItem;
  Glyphs: PPdfPangoGlyphString;
  Info: PPdfPangoGlyphInfo;
  U: UTF8String;
  M: TPixieFontMatch;
  Pen: Single;
  I, N, E: Integer;
  Ok: Boolean;
  List: TPixieFcFamilies;
  Runs: TPixieFamilyRuns;
  FaceName: string;
begin
  Result := False;
  R.Found := False;
  R.Glyphs := nil;
  R.Width := 0;
  if (Text = '') or not UpdatePango then Exit;
  U := UTF8String(Text);
  Desc := PdfPangoDescription(Name, Weight, Italic, Size);
  pango_context_set_font_description(FContext, Desc);
  pango_font_description_free(Desc);
  // The families of the runs of the list, as the Cairo canvas sets them
  Runs := nil;
  List := FamilyList(Families, Name, Weight, Italic);
  if List <> nil then
    Runs := List.Runs(Text);
  if Runs <> nil then
    Attrs := PdfFamilyAttrs(List, Runs)
  else
    Attrs := pango_attr_list_new();
  Items := pango_itemize(FContext, PAnsiChar(U), 0, Length(U), Attrs, nil);
  pango_attr_list_unref(Attrs);
  if Items = nil then Exit;
  Ok := True;
  Pen := 0;
  N := 0;
  L := Items;
  while L <> nil do
  begin
    Item := PPdfPangoItem(L^.Data);
    FaceName := Name;
    // A run of emoji or text presentation of a family of the list: the
    // font of that family (TPixieCairoCanvas.SetEmojiFonts)
    if Item <> nil then
    begin
      E := PdfEmojiRunOf(Runs, Item);
      if E >= 0 then
      begin
        FaceName := List.Names[Runs[E].Family];
        if Item^.Analysis.Font <> nil then
          g_object_unref(Item^.Analysis.Font);
        Item^.Analysis.Font := ListFont(List, Runs[E].Family, Weight,
          Italic, Size);
      end;
    end;
    // Glyphs of a right-to-left run are in visual order: not handled here
    if (Item = nil) or Odd(Item^.Analysis.Level) or
       not FaceOfFont(FaceName, Weight, Italic, Item^.Analysis.Font, Size,
       M) then
      Ok := False;
    if Ok then
    begin
      Glyphs := pango_glyph_string_new();
      if Assigned(pango_shape_with_flags) then
        pango_shape_with_flags(PAnsiChar(U) + Item^.Offset, Item^.Length,
          PAnsiChar(U), Length(U), @Item^.Analysis, Glyphs, 0)
      else
        pango_shape_full(PAnsiChar(U) + Item^.Offset, Item^.Length,
          PAnsiChar(U), Length(U), @Item^.Analysis, Glyphs);
      Info := Glyphs^.Glyphs;
      for I := 0 to Glyphs^.NumGlyphs - 1 do
      begin
        if Info^.Glyph and PANGO_GLYPH_UNKNOWN_FLAG <> 0 then
          Ok := False
        else if Info^.Glyph <> PANGO_GLYPH_EMPTY then
        begin
          if N >= Length(R.Glyphs) then
            SetLength(R.Glyphs, N * 2 + 4);
          R.Glyphs[N].M := M;
          R.Glyphs[N].Scale := 1;
          R.Glyphs[N].Glyph := Info^.Glyph;
          R.Glyphs[N].X := Pen + Info^.XOffset / PANGO_SCALE;
          R.Glyphs[N].Y := Info^.YOffset / PANGO_SCALE;
          Inc(N);
        end;
        Pen := Pen + Info^.Width / PANGO_SCALE;
        Inc(Info);
      end;
      pango_glyph_string_free(Glyphs);
    end;
    if Item <> nil then
      pango_item_free(Item);
    L := L^.Next;
  end;
  g_list_free(Items);
  SetLength(R.Glyphs, N);
  R.Width := Pen;
  R.Found := Ok and (N > 0);
  Result := R.Found;
end;

// ---------------------------------------------------------------------------
// Qt on Linux: the font database of Qt (fontconfig), as the Qt canvas uses it
// ---------------------------------------------------------------------------
// The view makes a QFont of the family, the pixel size, the weight
// (Qt5: CssWeightToQt5, Qt6: the CSS weight) and italic. The engine Qt takes for it for Latin text
// (QRawFont::fromFont) tells the face, by its family and style name and
// its head table. A character the face has not is drawn in
// the first face of the fallback families Qt asks fontconfig for (family,
// slant, script) that has it: QTextLayout lays the character out as the
// view does and the glyph run tells its face (QRawFont). Qt5 gives a
// character followed by U+FE0F no other font; Qt6 (6.9 and later) takes
// the colour emoji font for the emoji presentation. Emoji sequences are
// laid out the same way: the glyph runs tell the glyphs and their
// positions (QGlyphRun::glyphIndexes, positions). The file of a face is the
// face of that family and style in a fontconfig configuration made of the
// same font files (the system fonts and the fonts installed from memory,
// which are also added to the font database of Qt, as the Qt canvas adds
// them); faces of one family and style in several files are told apart by
// their head table. Qt's FreeType engine decides synthetic bold and oblique
// by the weight asked for, the face and the size; the PDF canvas follows
// these rules (RuleSimulations, PdfSyntheticBold / PdfSyntheticOblique).
// The QGlyphRun and QRawFont methods are not in the Pascal bindings of Qt
// (qt5pas, qt6pas): they are called in libQt5Gui / libQt6Gui with the C++
// ABI of x86 (a class returned through a hidden first argument), so this
// matcher is there on x86-64 and i386 only.
{$IFDEF PIXIE_PDF_QT}

type
  {$IFDEF PIXIE_PDF_QT6}
  // A QString, QByteArray or QList returned by value (Qt6: the header of
  // the data, the first element and the count; the header is nil for
  // static data)
  TPdfQtArray = record
    D: PLongInt;
    Ptr: Pointer;
    Size: PtrInt;
  end;
  {$ELSE}
  // QArrayData of Qt5: the data of a QString, QByteArray or QVector
  PPdfQArrayData = ^TPdfQArrayData;
  TPdfQArrayData = record
    Ref, Size: LongInt;
    Alloc: LongWord;
    Offset: PtrInt;
  end;
  // A QString, QByteArray or QVector returned by value (Qt5: a pointer to
  // its data)
  TPdfQtArray = record
    D: PPdfQArrayData;
  end;
  {$ENDIF}
  TPdfQtSretProc = procedure(Ret, Self: Pointer); cdecl;
  TPdfQtSelfProc = procedure(Self: Pointer); cdecl;
  PPdfFcObjectSet = Pointer;
  PPdfFcFontSet = ^TPdfFcFontSet;
  TPdfFcFontSet = record
    NFont, SFont: LongInt;
    Fonts: ^PFcPattern;
  end;

var
  GQtTried: Boolean = False;
  GQtOk: Boolean = False;
  GPdfQtGuiLib: TLibHandle = NilHandle;
  GPdfQtCoreLib: TLibHandle = NilHandle;
  GPdfCxxLib: TLibHandle = NilHandle;
  QGlyphRun_rawFont: TPdfQtSretProc;
  QGlyphRun_Done: TPdfQtSelfProc;
  QRawFont_fromFont: procedure(Ret: Pointer; Font: Pointer;
    WritingSystem: LongInt); cdecl;
  QRawFont_familyName: TPdfQtSretProc;
  QRawFont_styleName: TPdfQtSretProc;
  QRawFont_fontTable: procedure(Ret, Self: Pointer; Tag: PAnsiChar); cdecl;
  QRawFont_Done: TPdfQtSelfProc;
  QRawFont_pixelSize: function(Self: Pointer): Double; cdecl;
  QRawFont_glyphIndexesForChars: function(Self: Pointer; Chars: PWideChar;
    NumChars: LongInt; Glyphs: PLongWord; var NumGlyphs: LongInt): Byte;
    cdecl;
  QRawFont_advancesForGlyphIndexes: function(Self: Pointer;
    Glyphs: PLongWord; Advances: PDouble; NumGlyphs: LongInt;
    Flags: LongInt): Byte; cdecl;
  QArrayData_deallocate: procedure(D: Pointer;
    ObjectSize, Alignment: PtrInt); cdecl;
  QGlyphRun_glyphIndexes: TPdfQtSretProc;
  QGlyphRun_positions: TPdfQtSretProc;
  qVersion: function: PAnsiChar; cdecl;
  CxxOperatorDelete: TPdfQtSelfProc;
  FcObjectSetCreate: function: PPdfFcObjectSet; cdecl;
  FcObjectSetAdd: function(OS: PPdfFcObjectSet; Obj: PAnsiChar): LongInt;
    cdecl;
  FcObjectSetDestroy: procedure(OS: PPdfFcObjectSet); cdecl;
  FcFontList: function(Config: PFcConfig; P: PFcPattern;
    OS: PPdfFcObjectSet): PPdfFcFontSet; cdecl;
  FcFontSetDestroy: procedure(FS: PPdfFcFontSet); cdecl;

function PdfLoadQt: Boolean;

  function Get(Lib: TLibHandle; const Name: string): Pointer;
  begin
    Result := nil;
    if Lib <> NilHandle then
      Result := GetProcedureAddress(Lib, Name);
    if Result = nil then
      GQtOk := False;
  end;

begin
  if not GQtTried then
  begin
    GQtTried := True;
    GQtOk := PdfLoadFontconfig;
    if GQtOk then
    begin
      // Loaded by the Qt widgetset already
      {$IFDEF PIXIE_PDF_QT6}
      GPdfQtGuiLib := LoadLibrary('libQt6Gui.so.6');
      GPdfQtCoreLib := LoadLibrary('libQt6Core.so.6');
      {$ELSE}
      GPdfQtGuiLib := LoadLibrary('libQt5Gui.so.5');
      GPdfQtCoreLib := LoadLibrary('libQt5Core.so.5');
      {$ENDIF}
      GPdfCxxLib := LoadLibrary('libstdc++.so.6');
      @QGlyphRun_rawFont := Get(GPdfQtGuiLib, '_ZNK9QGlyphRun7rawFontEv');
      @QGlyphRun_Done := Get(GPdfQtGuiLib, '_ZN9QGlyphRunD1Ev');
      @QRawFont_fromFont := Get(GPdfQtGuiLib,
        '_ZN8QRawFont8fromFontERK5QFontN13QFontDatabase13WritingSystemE');
      @QRawFont_familyName := Get(GPdfQtGuiLib,
        '_ZNK8QRawFont10familyNameEv');
      @QRawFont_styleName := Get(GPdfQtGuiLib, '_ZNK8QRawFont9styleNameEv');
      @QRawFont_fontTable := Get(GPdfQtGuiLib,
        '_ZNK8QRawFont9fontTableEPKc');
      @QRawFont_Done := Get(GPdfQtGuiLib, '_ZN8QRawFontD1Ev');
      @QRawFont_pixelSize := Get(GPdfQtGuiLib, '_ZNK8QRawFont9pixelSizeEv');
      @QRawFont_glyphIndexesForChars := Get(GPdfQtGuiLib,
        '_ZNK8QRawFont20glyphIndexesForCharsEPK5QChariPjPi');
      @QRawFont_advancesForGlyphIndexes := Get(GPdfQtGuiLib,
        '_ZNK8QRawFont23advancesForGlyphIndexesEPKjP7QPointFi6QFlagsINS_10LayoutFlagEE');
      @QGlyphRun_glyphIndexes := Get(GPdfQtGuiLib,
        '_ZNK9QGlyphRun12glyphIndexesEv');
      @QGlyphRun_positions := Get(GPdfQtGuiLib,
        '_ZNK9QGlyphRun9positionsEv');
      @qVersion := Get(GPdfQtCoreLib, 'qVersion');
      // QArrayData::deallocate(QArrayData *, size_t, size_t) in Qt5,
      // (QArrayData *, qsizetype, qsizetype) in Qt6
      {$IFDEF PIXIE_PDF_QT6}
      {$IFDEF CPU64}
      @QArrayData_deallocate := Get(GPdfQtCoreLib,
        '_ZN10QArrayData10deallocateEPS_xx');
      {$ELSE}
      @QArrayData_deallocate := Get(GPdfQtCoreLib,
        '_ZN10QArrayData10deallocateEPS_ii');
      {$ENDIF}
      {$ELSE}
      {$IFDEF CPU64}
      @QArrayData_deallocate := Get(GPdfQtCoreLib,
        '_ZN10QArrayData10deallocateEPS_mm');
      {$ELSE}
      @QArrayData_deallocate := Get(GPdfQtCoreLib,
        '_ZN10QArrayData10deallocateEPS_jj');
      {$ENDIF}
      {$ENDIF}
      @CxxOperatorDelete := Get(GPdfCxxLib, '_ZdlPv');
      @FcObjectSetCreate := Get(GPdfFcLib, 'FcObjectSetCreate');
      @FcObjectSetAdd := Get(GPdfFcLib, 'FcObjectSetAdd');
      @FcObjectSetDestroy := Get(GPdfFcLib, 'FcObjectSetDestroy');
      @FcFontList := Get(GPdfFcLib, 'FcFontList');
      @FcFontSetDestroy := Get(GPdfFcLib, 'FcFontSetDestroy');
    end;
  end;
  Result := GQtOk;
end;

procedure PdfUnloadQt;
begin
  if GPdfQtGuiLib <> NilHandle then
    UnloadLibrary(GPdfQtGuiLib);
  if GPdfQtCoreLib <> NilHandle then
    UnloadLibrary(GPdfQtCoreLib);
  if GPdfCxxLib <> NilHandle then
    UnloadLibrary(GPdfCxxLib);
  GPdfQtGuiLib := NilHandle;
  GPdfQtCoreLib := NilHandle;
  GPdfCxxLib := NilHandle;
end;

// The version of the Qt library ($MMNNPP)
function PdfQtVersion: Integer;
var
  S: string;
  P, Part, V: Integer;
begin
  Result := 0;
  if not Assigned(qVersion) then Exit;
  S := string(AnsiString(qVersion())) + '.';
  for Part := 0 to 2 do
  begin
    P := Pos('.', S);
    if P = 0 then Break;
    V := StrToIntDef(Copy(S, 1, P - 1), 0);
    Delete(S, 1, P);
    Result := Result * 256 + V;
  end;
end;

// The elements of a QString, QByteArray or QVector/QList returned by value
function PdfQtArrayData(const A: TPdfQtArray): Pointer;
begin
  {$IFDEF PIXIE_PDF_QT6}
  Result := A.Ptr;
  {$ELSE}
  Result := nil;
  if A.D <> nil then
    Result := PByte(A.D) + A.D^.Offset;
  {$ENDIF}
end;

function PdfQtArraySize(const A: TPdfQtArray): Integer;
begin
  {$IFDEF PIXIE_PDF_QT6}
  Result := A.Size;
  {$ELSE}
  Result := 0;
  if A.D <> nil then
    Result := A.D^.Size;
  {$ENDIF}
end;

// Releases a QString, QByteArray or QVector/QList returned by value (its
// reference; Qt5: -1 static data, 0 not shared; Qt6: no header for static
// data)
procedure PdfQtRelease(var A: TPdfQtArray; ObjectSize: Integer);
begin
  if A.D = nil then Exit;
  {$IFDEF PIXIE_PDF_QT6}
  if InterLockedDecrement(A.D^) = 0 then
    QArrayData_deallocate(A.D, ObjectSize, SizeOf(PtrInt));
  {$ELSE}
  if A.D^.Ref <> -1 then
    if (A.D^.Ref = 0) or (InterLockedDecrement(A.D^.Ref) = 0) then
      QArrayData_deallocate(A.D, ObjectSize, SizeOf(PtrInt));
  {$ENDIF}
  A.D := nil;
end;

function PdfQtString(var A: TPdfQtArray): string;
var
  U: UnicodeString;
begin
  U := '';
  SetLength(U, PdfQtArraySize(A));
  if Length(U) > 0 then
    Move(PdfQtArrayData(A)^, U[1], Length(U) * 2);
  Result := UTF8Encode(U);
  PdfQtRelease(A, 2);
end;

// A table of the font file of a QRawFont
function PdfQtRawTable(Raw: Pointer; const Tag: AnsiString): TBytes;
var
  A: TPdfQtArray;
begin
  FillChar(A, SizeOf(A), 0);
  QRawFont_fontTable(@A, Raw, PAnsiChar(Tag));
  Result := nil;
  SetLength(Result, PdfQtArraySize(A));
  if Length(Result) > 0 then
    Move(PdfQtArrayData(A)^, Result[0], Length(Result));
  PdfQtRelease(A, 1);
end;

// A table of a face of a font file (a collection: face Index)
function PdfFontFileTable(const Path: string; Index: Integer;
  const Tag: AnsiString): TBytes;
var
  Stream: TFileStream;
  B: array[0..15] of Byte;
  Offset: Int64;
  N, I: Integer;

  function U32(P: PByte): LongWord;
  begin
    Result := (LongWord(P[0]) shl 24) or (LongWord(P[1]) shl 16) or
      (LongWord(P[2]) shl 8) or P[3];
  end;

begin
  Result := nil;
  try
    Stream := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
    try
      if Stream.Read(B, 12) <> 12 then Exit;
      Offset := 0;
      if (B[0] = Ord('t')) and (B[1] = Ord('t')) and (B[2] = Ord('c')) and
         (B[3] = Ord('f')) then
      begin
        if (Index < 0) or (Index >= Integer(U32(@B[8]))) then Exit;
        Stream.Position := 12 + 4 * Index;
        if Stream.Read(B, 4) <> 4 then Exit;
        Offset := U32(@B[0]);
        Stream.Position := Offset;
        if Stream.Read(B, 12) <> 12 then Exit;
      end;
      N := (B[4] shl 8) or B[5];
      for I := 0 to N - 1 do
      begin
        Stream.Position := Offset + 12 + 16 * I;
        if Stream.Read(B, 16) <> 16 then Exit;
        if (AnsiChar(B[0]) = Tag[1]) and (AnsiChar(B[1]) = Tag[2]) and
           (AnsiChar(B[2]) = Tag[3]) and (AnsiChar(B[3]) = Tag[4]) then
        begin
          SetLength(Result, U32(@B[12]));
          Stream.Position := U32(@B[8]);
          if (Length(Result) > 0) and
             (Stream.Read(Result[0], Length(Result)) <> Length(Result)) then
            Result := nil;
          Exit;
        end;
      end;
    finally
      Stream.Free;
    end;
  except
    Result := nil;
  end;
end;

function PdfSameBytes(const A, B: TBytes): Boolean;
begin
  Result := (Length(A) = Length(B)) and
    ((Length(A) = 0) or CompareMem(@A[0], @B[0], Length(A)));
end;

// The weight of a QFont of the view: CssWeightToQt5 of the Qt canvas
function PdfQt5Weight(W: Integer): Integer;
const
  CssValues: array[0..8] of Integer = (100, 200, 300, 400, 500, 600, 700,
    800, 900);
  Qt5Values: array[0..8] of Integer = (0, 12, 25, 50, 57, 63, 75, 81, 87);
var
  I: Integer;
begin
  for I := High(CssValues) downto 0 do
    if W >= CssValues[I] then
      Exit(Qt5Values[I]);
  Result := 0;
end;

type
  TPdfQtMatcher = class(TPdfFcMatcher)
  private
    FQtFonts: TDictionary<PtrUInt, Integer>; // key: id in Qt's database
    function NewFont(const Family: string; Weight: Integer;
      Italic: Boolean; PixelSize: Integer): QFontH;
    function FindFace(const AFamily, Style: string; const Head: TBytes;
      out M: TPixieFontMatch): Boolean;
    function RawFace(Raw: Pointer; out M: TPixieFontMatch): Boolean;
    function EmojiFamily: string;
  public
    constructor Create;
    destructor Destroy; override;
    procedure AddFont(Key: PtrUInt; Data: Pointer; Size: Integer);
    procedure RemoveFont(Key: PtrUInt);
    function Match(const Name: string; Weight: Integer; Italic: Boolean;
      PixelSize: Integer; out M: TPixieFontMatch): Boolean;
    function MatchFallback(const Name: string; Weight: Integer;
      Italic: Boolean; PixelSize: Integer; Codepoint, Selector: UInt32;
      out M: TPixieFontMatch; out Scale: Single;
      const Families: string): Boolean;
    function Shape(const Name: string; Weight: Integer; Italic: Boolean;
      PixelSize: Integer; const Text: string;
      out R: TPixieShapedText; const Families: string): Boolean;
    function ViewMetrics(const Name: string; Weight: Integer;
      Italic: Boolean; Size: Single; out VM: TPixieViewMetrics): Boolean;
  end;

constructor TPdfQtMatcher.Create;
begin
  inherited Create;
  FQtFonts := TDictionary<PtrUInt, Integer>.Create;
end;

destructor TPdfQtMatcher.Destroy;
var
  Id: Integer;
begin
  for Id in FQtFonts.Values do
    QFontDatabase_removeApplicationFont(Id);
  FQtFonts.Free;
  inherited Destroy;
end;

// The font is given to fontconfig (the files of the faces) and to Qt
procedure TPdfQtMatcher.AddFont(Key: PtrUInt; Data: Pointer; Size: Integer);
var
  Bytes: QByteArrayH;
  Id: Integer;
begin
  Add(Key, Data, Size);
  if (Data = nil) or (Size <= 0) or FQtFonts.ContainsKey(Key) then Exit;
  Bytes := QByteArray_Create(PAnsiChar(Data), Size);
  try
    Id := QFontDatabase_addApplicationFontFromData(Bytes);
  finally
    QByteArray_Destroy(Bytes);
  end;
  if Id >= 0 then
    FQtFonts.Add(Key, Id);
end;

procedure TPdfQtMatcher.RemoveFont(Key: PtrUInt);
var
  Id: Integer;
begin
  Remove(Key);
  if FQtFonts.TryGetValue(Key, Id) then
  begin
    QFontDatabase_removeApplicationFont(Id);
    FQtFonts.Remove(Key);
  end;
end;

// The QFont of the view (TPixieQtCanvas.CreateFont); the pixel size does
// not choose the face of a scalable font
// The QFont of the Qt canvas (TPixieQtCanvas.DoCreateFont)
function TPdfQtMatcher.NewFont(const Family: string; Weight: Integer;
  Italic: Boolean; PixelSize: Integer): QFontH;
var
  W: WideString;
begin
  W := UTF8Decode(Family);
  Result := QFont_Create(@W);
  if PixelSize <= 0 then
    PixelSize := 16;
  QFont_setPixelSize(Result, PixelSize);
  {$IFDEF PIXIE_PDF_QT6}
  // Qt6 takes the CSS weight
  QFont_setWeight(Result, Weight);
  {$ELSE}
  QFont_setWeight(Result, PdfQt5Weight(Weight));
  {$ENDIF}
  QFont_setItalic(Result, Italic);
end;

// The file and face of a family and style of Qt's database; Head: the
// head table of the face, for faces of the family and style in several
// files. Qt names a family that has faces of several foundries (fontconfig
// foundry, from the vendor of the font) 'Family [Foundry]': the face is
// then told by its head table.
function TPdfQtMatcher.FindFace(const AFamily, Style: string;
  const Head: TBytes; out M: TPixieFontMatch): Boolean;
var
  Family: string;
  P: PFcPattern;
  OS: PPdfFcObjectSet;
  FS: PPdfFcFontSet;
  R, Best: PFcPattern;
  S: PAnsiChar;
  Index, I, Pass: LongInt;
begin
  Result := False;
  Family := AFamily;
  I := Pos(' [', Family);
  if (I > 1) and (Family[Length(Family)] = ']') then
    SetLength(Family, I - 1);
  if (Family = '') or not Update then Exit;
  OS := FcObjectSetCreate();
  if OS = nil then Exit;
  try
    FcObjectSetAdd(OS, 'file');
    FcObjectSetAdd(OS, 'index');
    FcObjectSetAdd(OS, 'fontvariations');
    // The named instances of variable fonts and the static faces (as Qt
    // lists them), else any face
    for Pass := 0 to 1 do
    begin
      P := FcPatternCreate();
      if P = nil then Exit;
      FcPatternAddString(P, 'family', PAnsiChar(UTF8Encode(Family)));
      if Style <> '' then
        FcPatternAddString(P, 'style', PAnsiChar(UTF8Encode(Style)));
      if Pass = 0 then
        FcPatternAddBool(P, 'variable', 0);
      FS := FcFontList(FConfig, P, OS);
      FcPatternDestroy(P);
      if FS = nil then Continue;
      try
        Best := nil;
        for I := 0 to FS^.NFont - 1 do
        begin
          R := PPointer(PByte(FS^.Fonts) + I * SizeOf(Pointer))^;
          if FcPatternGetString(R, 'file', 0, S) <> FcResultMatch then
            Continue;
          if FcPatternGetInteger(R, 'index', 0, Index) <> FcResultMatch then
            Index := 0;
          if Best = nil then
            Best := R;
          if (FS^.NFont = 1) or (Head = nil) then
            Break;
          if PdfSameBytes(PdfFontFileTable(string(AnsiString(S)),
            Index and $FFFF, 'head'), Head) then
          begin
            Best := R;
            Break;
          end;
        end;
        if Best <> nil then
        begin
          FcPatternGetString(Best, 'file', 0, S);
          if FcPatternGetInteger(Best, 'index', 0, Index) <> FcResultMatch then
            Index := 0;
          M.Path := string(AnsiString(S));
          M.FaceIndex := Index and $FFFF;
          M.Variation := VariationOf(Best, Index);
          M.MemoryFont := 0;
          I := FFiles.IndexOf(M.Path);
          if I >= 0 then
          begin
            M.MemoryFont := PtrUInt(FFiles.Objects[I]);
            M.Path := '';
          end;
          M.SimulatedBold := False;
          M.SimulatedOblique := False;
          M.RuleSimulations := True;
          Exit(True);
        end;
      finally
        FcFontSetDestroy(FS);
      end;
    end;
  finally
    FcObjectSetDestroy(OS);
  end;
end;

function TPdfQtMatcher.RawFace(Raw: Pointer;
  out M: TPixieFontMatch): Boolean;
var
  A: TPdfQtArray;
  Family, Style: string;
begin
  FillChar(A, SizeOf(A), 0);
  QRawFont_familyName(@A, Raw);
  Family := PdfQtString(A);
  FillChar(A, SizeOf(A), 0);
  QRawFont_styleName(@A, Raw);
  Style := PdfQtString(A);
  Result := FindFace(Family, Style, PdfQtRawTable(Raw, 'head'), M);
end;

// The scale of the font size Qt draws a face of the font fallback with:
// the advance of the character in Qt (design metrics) to its advance in
// the font (hmtx). 1 for outline fonts; Qt draws a face of bitmaps only
// (colour emoji: CBDT) with the bitmaps scaled to the pixel size by the
// height of the strike, not by its ppem.
function PdfQtRawScale(Raw: Pointer; Glyph: LongWord): Single;
const
  QRawFontUseDesignMetrics = 2;
var
  N, Count, Index: LongInt;
  Adv: array[0..1] of Double;
  Head, Hhea, Hmtx: TBytes;
  Units, Expected: Double;
begin
  Result := 1;
  // Qt draws the glyphs of a face of outlines at the size of the text
  // (its advances differ from the font units by rounding); only colour
  // bitmaps are scaled, by the height of their strike
  if (Glyph = 0) or ((Length(PdfQtRawTable(Raw, 'CBLC')) = 0) and
     (Length(PdfQtRawTable(Raw, 'sbix')) = 0)) then
    Exit;
  Adv[0] := 0;
  Adv[1] := 0;
  if QRawFont_advancesForGlyphIndexes(Raw, @Glyph, @Adv[0], 1,
     QRawFontUseDesignMetrics) = 0 then Exit;
  Hhea := PdfQtRawTable(Raw, 'hhea');
  Hmtx := PdfQtRawTable(Raw, 'hmtx');
  if Length(Hhea) < 36 then Exit;
  Count := (Hhea[34] shl 8) or Hhea[35];
  if Count < 1 then Exit;
  Index := Glyph;
  if Index >= Count then
    Index := Count - 1;
  if Length(Hmtx) < Index * 4 + 2 then Exit;
  // The units of the font file (QRawFont::unitsPerEm gives the ppem of
  // the strike for a face of bitmaps)
  Head := PdfQtRawTable(Raw, 'head');
  if Length(Head) < 20 then Exit;
  Units := (Head[18] shl 8) or Head[19];
  if Units <= 0 then Exit;
  N := (Hmtx[Index * 4] shl 8) or Hmtx[Index * 4 + 1];
  Expected := N * QRawFont_pixelSize(Raw) / Units;
  if (Expected <= 0) or (Adv[0] <= 0) then Exit;
  Result := Adv[0] / Expected;
  if Abs(Result - 1) < 0.002 then
    Result := 1;
end;

// A text of a character and its variation selector (UTF-16)
function PdfQtText(Codepoint, Selector: UInt32): WideString;
begin
  if Codepoint > $FFFF then
    Result := WideChar($D800 + ((Codepoint - $10000) shr 10)) +
      WideChar($DC00 + ((Codepoint - $10000) and $3FF))
  else
    Result := WideChar(Codepoint);
  if Selector <> 0 then
    Result := Result + WideChar(Selector);
end;

type
  // A QPointF of QGlyphRun::positions
  TPdfQtPointF = record
    X, Y: Double;
  end;
  PPdfQtPointF = ^TPdfQtPointF;

// The Qt canvas draws text of emoji presentation with the font of the
// generic family "emoji" where Qt does not choose the emoji font itself
// (Qt5, Qt6 before 6.9; see QtEmojiRuns of the Qt canvas)
function PdfQtEmojiRuns: Boolean;
begin
  {$IFDEF PIXIE_PDF_QT6}
  Result := PdfQtVersion < $060900;
  {$ELSE}
  Result := True;
  {$ENDIF}
end;

// Text is one cluster of emoji presentation (Pixie.Utf8)
function PdfIsEmojiText(const Text: string): Boolean;
var
  Emoji: Boolean;
begin
  Result := (Text <> '') and
    (EmojiClusterEnd(Text, 1, Emoji) = Length(Text) + 1) and Emoji;
end;

// The glyph runs of a text laid out by QTextLayout in the QFont of the
// view, as QPainter::drawText lays it out (the copies of the runs made by
// the binding: freed with PdfQtFreeRuns); Ascent and Width: of the line
type
  TPdfQtRuns = record
    Runs: TPtrIntArray;
    Ascent, Width: Double;
  end;

// Own: a run in the font of a family of the list, laid out as the Qt
// canvas does (from Qt 6.9 without the emoji parsing of Qt: QtOwnOption)
procedure PdfQtLayout(F: QFontH; const Text: WideString; out R: TPdfQtRuns;
  Own: Boolean = False);
var
  L: QTextLayoutH;
  Line: QTextLineH;
  {$IFDEF PIXIE_PDF_QT6}
  Opt: QTextOptionH;
  {$ENDIF}
begin
  R.Runs := nil;
  R.Ascent := 0;
  R.Width := 0;
  L := QTextLayout_Create(@Text, F, nil);
  try
    {$IFDEF PIXIE_PDF_QT6}
    if Own then
    begin
      Opt := QTextOption_Create();
      QTextOption_setFlags(Opt, $40); // QTextOption::DisableEmojiParsing
      QTextLayout_setTextOption(L, Opt);
      QTextOption_Destroy(Opt);
    end;
    {$ENDIF}
    QTextLayout_beginLayout(L);
    Line := QTextLine_Create();
    try
      QTextLayout_createLine(L, Line);
      QTextLine_setLineWidth(Line, 100000);
      QTextLayout_endLayout(L);
      R.Ascent := QTextLine_ascent(Line);
      R.Width := QTextLine_naturalTextWidth(Line);
    finally
      QTextLine_Destroy(Line);
    end;
    QTextLayout_glyphRuns(L, @R.Runs, -1, -1);
  finally
    QTextLayout_Destroy(L);
  end;
end;

procedure PdfQtFreeRuns(var R: TPdfQtRuns);
var
  I: Integer;
begin
  for I := 0 to High(R.Runs) do
  begin
    QGlyphRun_Done(Pointer(R.Runs[I]));
    CxxOperatorDelete(Pointer(R.Runs[I]));
  end;
  R.Runs := nil;
end;

// The face Qt draws Latin text in: the first engine for the Latin script
// (QFontInfo tells the engine for the common script, which can be another
// face: for a script, Qt passes over faces that fontconfig does not give
// its languages)
function TPdfQtMatcher.Match(const Name: string; Weight: Integer;
  Italic: Boolean; PixelSize: Integer; out M: TPixieFontMatch): Boolean;
const
  QFontDatabaseLatin = 1;
var
  F: QFontH;
  Raw: Pointer;
begin
  Result := False;
  if not Update then Exit;
  F := NewFont(Name, Weight, Italic, PixelSize);
  try
    Raw := nil;
    QRawFont_fromFont(@Raw, Pointer(F), QFontDatabaseLatin);
    try
      Result := RawFace(@Raw, M);
    finally
      QRawFont_Done(@Raw);
    end;
  finally
    QFont_Destroy(F);
  end;
end;

// The face Qt draws a character in when the face of the text has not got
// it: the face of the glyph run of the character laid out as the view lays
// out text. Qt6 (6.9 and later) takes the colour emoji font for the emoji
// presentation; before, the Qt canvas draws a character of emoji
// presentation with the font of the generic family "emoji" (EmojiFamily).
function TPdfQtMatcher.MatchFallback(const Name: string; Weight: Integer;
  Italic: Boolean; PixelSize: Integer; Codepoint, Selector: UInt32;
  out M: TPixieFontMatch; out Scale: Single;
  const Families: string): Boolean;
var
  F: QFontH;
  R: TPdfQtRuns;
  Raw: Pointer;
  G, P: TPdfQtArray;
  Glyph: LongWord;
  U: string;
  I, First: Integer;
  X, FirstX: Double;
  List: TPixieFcFamilies;
  Runs: TPixieFamilyRuns;
  Own: Boolean;
begin
  Result := False;
  Scale := 1;
  Own := False;
  if not Update then Exit;
  U := '';
  AppendUtf8Char(U, Codepoint);
  if Selector <> 0 then
    AppendUtf8Char(U, Selector);
  Runs := nil;
  List := FamilyList(Families, Name, Weight, Italic);
  if List <> nil then
    Runs := List.Runs(U);
  if (Runs <> nil) and (Runs[0].Start = 0) then
  begin
    // A run of a family of the list, in the font of that family as the
    // Qt canvas draws it (QtSegments; a run of emoji presentation without
    // U+FE0F)
    F := NewFont(List.FontFamily(Runs[0].Family), Weight, Italic, PixelSize);
    Own := True;
    if Runs[0].Emoji or PdfQtEmojiRuns then
      if Selector = $FE0F then
        Selector := 0;
    if Runs[0].SetFont and (Selector = $FE0E) then
      Selector := 0;
  end
  else if PdfQtEmojiRuns and PdfIsEmojiText(U) then
  begin
    // A run of emoji presentation of the Qt canvas, without U+FE0F as the
    // canvas gives it to Qt
    F := NewFont(EmojiFamily, Weight, Italic, PixelSize);
    if Selector = $FE0F then
      Selector := 0;
  end
  else
  begin
    F := NewFont(Name, Weight, Italic, PixelSize);
    // Qt5 does not choose fonts by the variation selector
    if PdfQtEmojiRuns then
      Selector := 0;
  end;
  try
    PdfQtLayout(F, PdfQtText(Codepoint, Selector), R, Own);
  finally
    QFont_Destroy(F);
  end;
  try
    // The run of the leftmost glyph: the face Qt draws the character in
    // (a selector after it may be in another run; Qt5 gives the runs in no
    // fixed order)
    First := -1;
    FirstX := 0;
    for I := 0 to High(R.Runs) do
    begin
      FillChar(P, SizeOf(P), 0);
      QGlyphRun_positions(@P, Pointer(R.Runs[I]));
      if PdfQtArraySize(P) > 0 then
      begin
        X := PPdfQtPointF(PdfQtArrayData(P))^.X;
        if (First < 0) or (X < FirstX) then
        begin
          First := I;
          FirstX := X;
        end;
      end;
      PdfQtRelease(P, SizeOf(TPdfQtPointF));
    end;
    if First >= 0 then
    begin
      Raw := nil;
      QGlyphRun_rawFont(@Raw, Pointer(R.Runs[First]));
      try
        Result := RawFace(@Raw, M);
        if Result then
        begin
          FillChar(G, SizeOf(G), 0);
          QGlyphRun_glyphIndexes(@G, Pointer(R.Runs[First]));
          Glyph := 0;
          if PdfQtArraySize(G) > 0 then
            Glyph := PLongWord(PdfQtArrayData(G))^;
          PdfQtRelease(G, SizeOf(LongWord));
          Scale := PdfQtRawScale(@Raw, Glyph);
        end;
      finally
        QRawFont_Done(@Raw);
      end;
    end;
  finally
    PdfQtFreeRuns(R);
  end;
end;

// The family of the generic family "emoji" in the configuration of the
// matcher, as the Qt canvas asks fontconfig for it (QtEmojiRuns)
function TPdfQtMatcher.EmojiFamily: string;
var
  P, R: PFcPattern;
  Res: LongInt;
  S: PAnsiChar;
begin
  Result := 'emoji';
  if not Update then Exit;
  P := FcPatternCreate();
  if P = nil then Exit;
  FcPatternAddString(P, 'family', 'emoji');
  FcConfigSubstitute(FConfig, P, FcMatchPattern);
  FcDefaultSubstitute(P);
  R := FcFontMatch(FConfig, P, Res);
  FcPatternDestroy(P);
  if R = nil then Exit;
  if FcPatternGetString(R, 'family', 0, S) = FcResultMatch then
    Result := UTF8Encode(UTF8Decode(UTF8String(S)));
  FcPatternDestroy(R);
end;

// The glyph runs of the text as the view lays it out: the face of each
// run, its glyphs and their positions (QGlyphRun, relative to the top of
// the line)
function TPdfQtMatcher.Shape(const Name: string; Weight: Integer;
  Italic: Boolean; PixelSize: Integer; const Text: string;
  out R: TPixieShapedText; const Families: string): Boolean;
var
  F: QFontH;
  W: WideString;
  Runs: TPdfQtRuns;
  Raw: Pointer;
  G, P: TPdfQtArray;
  M: TPixieFontMatch;
  I, J, N, Count: Integer;
  Glyph: LongWord;
  Pos: PPdfQtPointF;
  Ok: Boolean;
  List: TPixieFcFamilies;
  FRuns: TPixieFamilyRuns;
  Own: Boolean;
begin
  Result := False;
  Own := False;
  R.Found := False;
  R.Glyphs := nil;
  R.Width := 0;
  if (Text = '') or not Update then Exit;
  FRuns := nil;
  List := FamilyList(Families, Name, Weight, Italic);
  if List <> nil then
    FRuns := List.Runs(Text);
  if (FRuns <> nil) and (FRuns[0].Start = 0) and
     (FRuns[0].Len = Length(Text)) then
  begin
    // A run of a family of the list (QtSegments)
    F := NewFont(List.FontFamily(FRuns[0].Family), Weight, Italic, PixelSize);
    Own := True;
    if FRuns[0].Emoji then
      W := UTF8Decode(StringReplace(Text, #$EF#$B8#$8F, '',
        [rfReplaceAll]))
    else if FRuns[0].SetFont then
      W := UTF8Decode(StringReplace(Text, #$EF#$B8#$8E, '',
        [rfReplaceAll]))
    else
      W := UTF8Decode(Text);
  end
  else if PdfQtEmojiRuns and PdfIsEmojiText(Text) then
  begin
    // A run of emoji presentation of the Qt canvas, without U+FE0F as the
    // canvas gives it to Qt
    F := NewFont(EmojiFamily, Weight, Italic, PixelSize);
    W := UTF8Decode(StringReplace(Text, #$EF#$B8#$8F, '', [rfReplaceAll]));
  end
  else
  begin
    F := NewFont(Name, Weight, Italic, PixelSize);
    W := UTF8Decode(Text);
  end;
  try
    PdfQtLayout(F, W, Runs, Own);
  finally
    QFont_Destroy(F);
  end;
  Ok := Length(Runs.Runs) > 0;
  N := 0;
  try
    for I := 0 to High(Runs.Runs) do
    begin
      if not Ok then Break;
      Raw := nil;
      QGlyphRun_rawFont(@Raw, Pointer(Runs.Runs[I]));
      try
        if not RawFace(@Raw, M) then
        begin
          Ok := False;
          Break;
        end;
        FillChar(G, SizeOf(G), 0);
        FillChar(P, SizeOf(P), 0);
        QGlyphRun_glyphIndexes(@G, Pointer(Runs.Runs[I]));
        QGlyphRun_positions(@P, Pointer(Runs.Runs[I]));
        try
          Count := PdfQtArraySize(G);
          if PdfQtArraySize(P) <> Count then
          begin
            Ok := False;
            Break;
          end;
          SetLength(R.Glyphs, N + Count);
          Pos := PdfQtArrayData(P);
          for J := 0 to Count - 1 do
          begin
            Glyph := PLongWord(PdfQtArrayData(G))[J];
            R.Glyphs[N].M := M;
            R.Glyphs[N].Scale := PdfQtRawScale(@Raw, Glyph);
            R.Glyphs[N].Glyph := Glyph;
            R.Glyphs[N].X := Pos^.X;
            R.Glyphs[N].Y := Pos^.Y - Runs.Ascent;
            Inc(Pos);
            Inc(N);
          end;
        finally
          PdfQtRelease(G, SizeOf(LongWord));
          PdfQtRelease(P, SizeOf(TPdfQtPointF));
        end;
      finally
        QRawFont_Done(@Raw);
      end;
    end;
  finally
    PdfQtFreeRuns(Runs);
  end;
  SetLength(R.Glyphs, N);
  R.Width := Runs.Width;
  R.Found := Ok and (N > 0);
  Result := R.Found;
end;

// QFontMetrics of the QFont of the Qt canvas, as the Qt canvas takes the
// metrics of a font (integer pixels)
function TPdfQtMatcher.ViewMetrics(const Name: string; Weight: Integer;
  Italic: Boolean; Size: Single; out VM: TPixieViewMetrics): Boolean;
var
  F: QFontH;
  FM: QFontMetricsH;
begin
  Result := False;
  if not Update then Exit;
  F := NewFont(Name, Weight, Italic, Round(Size));
  FM := QFontMetrics_Create(F);
  try
    VM.Ascent := QFontMetrics_ascent(FM);
    VM.Descent := QFontMetrics_descent(FM);
    VM.Height := QFontMetrics_height(FM);
    VM.XHeight := QFontMetrics_xHeight(FM);
    if VM.XHeight = 0 then
      VM.XHeight := Size * 0.5;
    VM.ChWidth := QFontMetrics_averageCharWidth(FM);
    if VM.ChWidth = 0 then
      VM.ChWidth := Size * 0.6;
  finally
    QFontMetrics_Destroy(FM);
    QFont_Destroy(F);
  end;
  Result := True;
end;

{$ENDIF}

{$PACKRECORDS DEFAULT}
{$ENDIF}

{$IFDEF PIXIE_PDF_CORETEXT}
// ---------------------------------------------------------------------------
// macOS: Core Text, as the Core Graphics canvas (Pixie.Canvas.CG) asks it
// ---------------------------------------------------------------------------

type
  // A font installed from memory, as the Core Graphics canvas keeps it: by
  // the family of its name table (PixieGetTtfFamilyName), with the weight
  // and the italic bit of its OS/2 table
  TPdfCTMemFont = class
    Key: PtrUInt;
    Family: string;
    Weight: Integer;
    Italic: Boolean;
    Font: CGFontRef;
    destructor Destroy; override;
  end;

  TPdfCTFaceNames = TArray<string>;

  TPdfCTMatcher = class
  private
    FMemFonts: TObjectList<TPdfCTMemFont>;
    // PostScript names of the faces of collection files (.ttc), by path
    FFaceNames: TDictionary<string, TPdfCTFaceNames>;
    // The families of CSS lists, by list, family, weight, style and size
    FFamilyLists: TObjectDictionary<string, TPixieCTFamilies>;
    function FindMem(const Family: string; Weight: Integer;
      Italic: Boolean): TPdfCTMemFont;
    function FamilyList(const Families, Name: string; Weight: Integer;
      Italic: Boolean; Size: Single): TPixieCTFamilies;
    function ViewFont(const Family: string; Weight: Integer;
      Italic: Boolean; Size: Single; out Mem: TPdfCTMemFont;
      out Bold: Boolean): CTFontRef;
    function FaceIndexOf(const Path, PsName: string): Integer;
    function FontToMatch(Font: CTFontRef; out M: TPixieFontMatch): Boolean;
    function RunFontToMatch(Font: CTFontRef; out M: TPixieFontMatch): Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(Key: PtrUInt; Data: Pointer; Size: Integer);
    procedure Remove(Key: PtrUInt);
    function HasFamily(const Name: string): Boolean;
    function Match(const Name: string; Weight: Integer; Italic: Boolean;
      Size: Single; out M: TPixieFontMatch): Boolean;
    function MatchFallback(const Name: string; Weight: Integer;
      Italic: Boolean; Size: Single; Codepoint, Selector: UInt32;
      out M: TPixieFontMatch; const Families: string): Boolean;
    function ViewMetrics(const Name: string; Weight: Integer;
      Italic: Boolean; Size: Single; out VM: TPixieViewMetrics): Boolean;
    function Shape(const Name: string; Weight: Integer; Italic: Boolean;
      Size: Single; const Text: string; out R: TPixieShapedText;
      const Families: string): Boolean;
  end;

var
  // The matcher PdfCTCheckFamily asks
  GPdfCTMatcher: TPdfCTMatcher = nil;

destructor TPdfCTMemFont.Destroy;
begin
  if Font <> nil then
    CGFontRelease(Font);
  inherited Destroy;
end;

// usWeightClass and the italic bit of fsSelection of the OS/2 table, as
// ReadTtfStyle of the Core Graphics canvas reads them
procedure PdfCTReadStyle(Data: PByte; Size: Integer; out Weight: Integer;
  out Italic: Boolean);
var
  I, NumTables: Integer;
  Rec: PByte;
  Off: Int64;
begin
  Weight := 400;
  Italic := False;
  if Size < 12 then Exit;
  NumTables := (Data[4] shl 8) or Data[5];
  for I := 0 to NumTables - 1 do
  begin
    if 12 + (I + 1) * 16 > Size then Exit;
    Rec := Data + 12 + I * 16;
    if (Rec[0] = Ord('O')) and (Rec[1] = Ord('S')) and
       (Rec[2] = Ord('/')) and (Rec[3] = Ord('2')) then
    begin
      Off := (Int64(Rec[8]) shl 24) or (Rec[9] shl 16) or
             (Rec[10] shl 8) or Rec[11];
      if Off + 64 > Size then Exit;
      Weight := (Data[Off + 4] shl 8) or Data[Off + 5];
      if (Weight < 1) or (Weight > 1000) then
        Weight := 400;
      Italic := (Data[Off + 63] and 1) <> 0;
      Exit;
    end;
  end;
end;

function PdfCFString(const S: string): CFStringRef;
begin
  Result := CFStringCreateWithCString(nil, PAnsiChar(UTF8Encode(S)),
    kCFStringEncodingUTF8);
end;

function PdfCFToString(S: CFStringRef): string;
var
  Buf: array[0..1023] of AnsiChar;
begin
  Result := '';
  if (S <> nil) and CFStringGetCString(S, @Buf[0], Length(Buf),
    kCFStringEncodingUTF8) then
    Result := string(UTF8String(PAnsiChar(@Buf[0])));
end;

// The PostScript names (name ID 6) of the faces of a font collection file,
// nil for a file of one face
function PdfCTReadFaceNames(const Path: string): TPdfCTFaceNames;
var
  F: TFileStream;
  B: array[0..11] of Byte;

  function U16(P: PByte): Cardinal;
  begin
    Result := (P[0] shl 8) or P[1];
  end;

  function U32(P: PByte): Cardinal;
  begin
    Result := (Cardinal(P[0]) shl 24) or (P[1] shl 16) or (P[2] shl 8) or
      P[3];
  end;

  // Name ID 6 of the face whose table directory is at Dir
  function FaceName(Dir: Cardinal): string;
  var
    Hdr: array[0..11] of Byte;
    Rec: array[0..15] of Byte;
    NameRec: array[0..11] of Byte;
    Tables: TBytes;
    I, Count, NumTables: Integer;
    NameOff, StrOff, Platform, NameId, Len, Off: Cardinal;
    S: AnsiString;
    W: UnicodeString;
    J: Integer;
  begin
    Result := '';
    F.Position := Dir;
    if F.Read(Hdr, 12) <> 12 then Exit;
    NumTables := U16(@Hdr[4]);
    NameOff := 0;
    for I := 0 to NumTables - 1 do
    begin
      if F.Read(Rec, 16) <> 16 then Exit;
      if (Rec[0] = Ord('n')) and (Rec[1] = Ord('a')) and
         (Rec[2] = Ord('m')) and (Rec[3] = Ord('e')) then
      begin
        NameOff := U32(@Rec[8]);
        Break;
      end;
    end;
    if NameOff = 0 then Exit;
    F.Position := NameOff;
    if F.Read(Hdr, 6) <> 6 then Exit;
    Count := U16(@Hdr[2]);
    StrOff := NameOff + U16(@Hdr[4]);
    SetLength(Tables, 0);
    for I := 0 to Count - 1 do
    begin
      F.Position := NameOff + 6 + Cardinal(I) * 12;
      if F.Read(NameRec, 12) <> 12 then Exit;
      Platform := U16(@NameRec[0]);
      NameId := U16(@NameRec[6]);
      Len := U16(@NameRec[8]);
      Off := U16(@NameRec[10]);
      if (NameId <> 6) or (Len = 0) or not (Platform in [0, 1, 3]) then
        Continue;
      SetLength(S, Len);
      F.Position := StrOff + Off;
      if F.Read(S[1], Len) <> Integer(Len) then Exit;
      if Platform = 1 then
        Exit(string(S));
      // UTF-16BE
      SetLength(W, Len div 2);
      for J := 1 to Len div 2 do
        W[J] := System.WideChar(Word((Ord(S[2 * J - 1]) shl 8) or Ord(S[2 * J])));
      Exit(string(W));
    end;
  end;

var
  I, Count: Integer;
  Offs: array of Cardinal;
  O: array[0..3] of Byte;
begin
  Result := nil;
  try
    F := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
  except
    Exit;
  end;
  try
    if F.Read(B, 12) <> 12 then Exit;
    if not ((B[0] = Ord('t')) and (B[1] = Ord('t')) and (B[2] = Ord('c')) and
       (B[3] = Ord('f'))) then Exit;
    Count := U32(@B[8]);
    if (Count <= 0) or (Count > 1000) then Exit;
    SetLength(Offs, Count);
    for I := 0 to Count - 1 do
    begin
      if F.Read(O, 4) <> 4 then Exit;
      Offs[I] := U32(@O[0]);
    end;
    SetLength(Result, Count);
    for I := 0 to Count - 1 do
      Result[I] := FaceName(Offs[I]);
  finally
    F.Free;
  end;
end;

// The instance of a variable font Core Text uses ('' if none): its axis
// values, as TPixieTrueTypeFont.SetVariation takes them ('wght=700,...')
function PdfCTVariation(Font: CTFontRef): string;
var
  Dict: CFDictionaryRef;
  Count, I: Integer;
  Keys, Values: array of Pointer;
  Tag: SInt32;
  V: Double;
  Items: TStringList;
  FS: TFormatSettings;
begin
  Result := '';
  Dict := CTFontCopyVariation(Font);
  if Dict = nil then Exit;
  Items := TStringList.Create;
  try
    Count := CFDictionaryGetCount(Dict);
    if Count > 0 then
    begin
      SetLength(Keys, Count);
      SetLength(Values, Count);
      CFDictionaryGetKeysAndValues(Dict, @Keys[0], @Values[0]);
      FS := DefaultFormatSettings;
      FS.DecimalSeparator := '.';
      for I := 0 to Count - 1 do
      begin
        if (Keys[I] = nil) or (Values[I] = nil) or
           (CFGetTypeID(Keys[I]) <> CFNumberGetTypeID) or
           (CFGetTypeID(Values[I]) <> CFNumberGetTypeID) then Continue;
        Tag := 0;
        V := 0;
        if not CFNumberGetValue(CFNumberRef(Keys[I]), kCFNumberSInt32Type,
          @Tag) or not CFNumberGetValue(CFNumberRef(Values[I]),
          kCFNumberDoubleType, @V) then Continue;
        Items.Add(Chr((Tag shr 24) and $FF) + Chr((Tag shr 16) and $FF) +
          Chr((Tag shr 8) and $FF) + Chr(Tag and $FF) + '=' +
          FormatFloat('0.###', V, FS));
      end;
    end;
    Items.Sort;
    Items.Delimiter := ',';
    Items.StrictDelimiter := True;
    Result := Items.DelimitedText;
  finally
    Items.Free;
    CFRelease(Dict);
  end;
end;

constructor TPdfCTMatcher.Create;
begin
  inherited Create;
  FMemFonts := TObjectList<TPdfCTMemFont>.Create(True);
  FFaceNames := TDictionary<string, TPdfCTFaceNames>.Create;
  FFamilyLists := TObjectDictionary<string, TPixieCTFamilies>.Create(
    [doOwnsValues]);
end;

destructor TPdfCTMatcher.Destroy;
begin
  FFamilyLists.Free;
  FFaceNames.Free;
  FMemFonts.Free;
  inherited Destroy;
end;

procedure TPdfCTMatcher.Add(Key: PtrUInt; Data: Pointer; Size: Integer);
var
  CFData: CFDataRef;
  Provider: CGDataProviderRef;
  Font: CGFontRef;
  Family: string;
  Entry: TPdfCTMemFont;
begin
  // As TPixieCGCanvas.InstallFontFromMemory
  if (Data = nil) or (Size <= 0) then Exit;
  Family := PixieGetTtfFamilyName(Data, Size);
  if Family = '' then Exit;
  CFData := CFDataCreate(nil, Data, Size);
  if CFData = nil then Exit;
  Provider := CGDataProviderCreateWithCFData(CFData);
  CFRelease(CFData);
  if Provider = nil then Exit;
  Font := CGFontCreateWithDataProvider(Provider);
  CGDataProviderRelease(Provider);
  if Font = nil then Exit;
  Entry := TPdfCTMemFont.Create;
  Entry.Key := Key;
  Entry.Family := Family;
  Entry.Font := Font;
  PdfCTReadStyle(Data, Size, Entry.Weight, Entry.Italic);
  FMemFonts.Add(Entry);
end;

procedure TPdfCTMatcher.Remove(Key: PtrUInt);
var
  I: Integer;
begin
  // The lists may hold fonts of it
  FFamilyLists.Clear;
  for I := FMemFonts.Count - 1 downto 0 do
    if FMemFonts[I].Key = Key then
      FMemFonts.Delete(I);
end;

// As FindMemFont of the Core Graphics canvas: the nearest weight, 1000 more
// for the other style
function TPdfCTMatcher.FindMem(const Family: string; Weight: Integer;
  Italic: Boolean): TPdfCTMemFont;
var
  I, Dist, BestDist: Integer;
  F: TPdfCTMemFont;
begin
  Result := nil;
  if Family = '' then Exit;
  BestDist := MaxInt;
  for I := 0 to FMemFonts.Count - 1 do
  begin
    F := FMemFonts[I];
    if not SameText(F.Family, Family) then Continue;
    Dist := Abs(F.Weight - Weight);
    if F.Italic <> Italic then
      Inc(Dist, 1000);
    if Dist < BestDist then
    begin
      BestDist := Dist;
      Result := F;
    end;
  end;
end;

// As CheckCGFont
function TPdfCTMatcher.HasFamily(const Name: string): Boolean;
begin
  Result := (FindMem(Name, 400, False) <> nil) or
    PixieCTSystemHasFamily(Name);
end;

function PdfCTCheckFamily(const Name: string): Boolean;
begin
  Result := (GPdfCTMatcher <> nil) and GPdfCTMatcher.HasFamily(Name);
end;

// The families of a CSS list as TPixieCGCanvas.CreateFont makes them (Name:
// the family of the font, the first one); nil without a list
function TPdfCTMatcher.FamilyList(const Families, Name: string;
  Weight: Integer; Italic: Boolean; Size: Single): TPixieCTFamilies;
var
  Key: string;
  Names: TPixieStringArray;
  Fonts: array of Pointer;
  Mem: TPdfCTMemFont;
  Bold: Boolean;
  I: Integer;
begin
  Result := nil;
  if Families = '' then Exit;
  if Size <= 0 then
    Size := 12;
  Key := LowerCase(Families) + #1 + LowerCase(Name) + #1 +
    IntToStr(Weight) + #1 + IntToStr(Ord(Italic)) + #1 + FloatToStr(Size);
  if FFamilyLists.TryGetValue(Key, Result) then Exit;
  GPdfCTMatcher := Self;
  Names := PixieResolveFontFamilies(Families, PdfCTCheckFamily);
  Names[0] := Name;
  SetLength(Fonts, Length(Names));
  for I := 0 to High(Names) do
    Fonts[I] := ViewFont(Names[I], Weight, Italic, Size, Mem, Bold);
  if Fonts[0] <> nil then
    Result := TPixieCTFamilies.Create(Names, Fonts);
  for I := 0 to High(Fonts) do
    if Fonts[I] <> nil then
      CFRelease(Fonts[I]);
  FFamilyLists.Add(Key, Result);
end;

// The Core Text font TPixieCGCanvas.CreateFont makes (the caller releases
// it), and whether the canvas emboldens it (Bold); Mem: the font installed
// from memory it is made of, nil for a system font
function TPdfCTMatcher.ViewFont(const Family: string; Weight: Integer;
  Italic: Boolean; Size: Single; out Mem: TPdfCTMemFont;
  out Bold: Boolean): CTFontRef;
var
  CFName: CFStringRef;
  Styled: CTFontRef;
  TraitValue, TraitMask: CTFontSymbolicTraits;
begin
  Bold := False;
  if Size <= 0 then
    Size := 12;
  Mem := FindMem(Family, Weight, Italic);
  if Mem <> nil then
  begin
    Result := CTFontCreateWithGraphicsFont(Mem.Font, Size, nil, nil);
    Bold := Weight > Mem.Weight + 200;
    Exit;
  end;
  if Family <> '' then
    CFName := PdfCFString(Family)
  else
    CFName := PdfCFString('Helvetica');
  Result := CTFontCreateWithName(CFName, Size, nil);
  CFRelease(CFName);
  if Result = nil then Exit;
  // Bold from 700 only, so 500 and 600 give the regular face and 800 and
  // 900 the bold one of 700
  TraitValue := 0;
  TraitMask := 0;
  if Weight >= 700 then
  begin
    TraitValue := TraitValue or kCTFontTraitBold;
    TraitMask := TraitMask or kCTFontTraitBold;
  end;
  if Italic then
  begin
    TraitValue := TraitValue or kCTFontTraitItalic;
    TraitMask := TraitMask or kCTFontTraitItalic;
  end;
  if TraitMask <> 0 then
  begin
    Styled := CTFontCreateCopyWithSymbolicTraits(Result, 0, nil, TraitValue,
      TraitMask);
    if Styled <> nil then
    begin
      CFRelease(Result);
      Result := Styled;
    end;
  end;
  Bold := (Weight > 600) and
    (CTFontGetSymbolicTraits(Result) and kCTFontTraitBold = 0);
end;

// The face of a collection file with the PostScript name, 0 for a file of
// one face, -1 if not found
function TPdfCTMatcher.FaceIndexOf(const Path, PsName: string): Integer;
var
  Names: TPdfCTFaceNames;
  I: Integer;
begin
  if not FFaceNames.TryGetValue(Path, Names) then
  begin
    Names := PdfCTReadFaceNames(Path);
    FFaceNames.Add(Path, Names);
  end;
  if Length(Names) = 0 then
    Exit(0);
  for I := 0 to High(Names) do
    if Names[I] = PsName then
      Exit(I);
  Result := -1;
end;

// The file, face and instance of a Core Text font of the system
function TPdfCTMatcher.FontToMatch(Font: CTFontRef;
  out M: TPixieFontMatch): Boolean;
var
  Url: CFURLRef;
  Ps: CFStringRef;
  Buf: array[0..4095] of AnsiChar;
  Index: Integer;
begin
  Result := False;
  M.Path := '';
  M.FaceIndex := 0;
  M.MemoryFont := 0;
  M.SimulatedBold := False;
  M.SimulatedOblique := False;
  M.Variation := '';
  M.RuleSimulations := False;
  M.Ascent := 0;
  if Font = nil then Exit;
  Url := CFURLRef(CTFontCopyAttribute(Font, kCTFontURLAttribute));
  if Url = nil then Exit;
  try
    if not CFURLGetFileSystemRepresentation(Url, True, @Buf[0],
      Length(Buf)) then Exit;
    M.Path := string(UTF8String(PAnsiChar(@Buf[0])));
  finally
    CFRelease(Url);
  end;
  Ps := CTFontCopyPostScriptName(Font);
  try
    Index := FaceIndexOf(M.Path, PdfCFToString(Ps));
  finally
    if Ps <> nil then
      CFRelease(Ps);
  end;
  if Index < 0 then Exit;
  M.FaceIndex := Index;
  M.Variation := PdfCTVariation(Font);
  Result := M.Path <> '';
end;

// The face of a font Core Text lays text out with: a font installed from
// memory (the same graphics font) or a file of the system
function TPdfCTMatcher.RunFontToMatch(Font: CTFontRef;
  out M: TPixieFontMatch): Boolean;
var
  G: CGFontRef;
  I: Integer;
begin
  G := CTFontCopyGraphicsFont(Font, nil);
  if G <> nil then
  try
    for I := 0 to FMemFonts.Count - 1 do
      if CFEqual(G, FMemFonts[I].Font) then
      begin
        FillChar(M, SizeOf(M), 0);
        M.Path := '';
        M.MemoryFont := FMemFonts[I].Key;
        M.Variation := PdfCTVariation(Font);
        Exit(True);
      end;
  finally
    CGFontRelease(G);
  end;
  Result := FontToMatch(Font, M);
end;

// The face the Core Graphics canvas draws the family with. Synthetic bold
// as the canvas strokes the glyphs; it never slants them.
function TPdfCTMatcher.Match(const Name: string; Weight: Integer;
  Italic: Boolean; Size: Single; out M: TPixieFontMatch): Boolean;
var
  Font: CTFontRef;
  Mem: TPdfCTMemFont;
  Bold: Boolean;
begin
  Result := False;
  FillChar(M, SizeOf(M), 0);
  M.Path := '';
  M.Variation := '';
  Font := ViewFont(Name, Weight, Italic, Size, Mem, Bold);
  if Font = nil then Exit;
  try
    if Mem <> nil then
    begin
      M.MemoryFont := Mem.Key;
      M.Variation := PdfCTVariation(Font);
      Result := True;
    end
    else
      Result := FontToMatch(Font, M);
    M.SimulatedBold := Bold;
  finally
    CFRelease(Font);
  end;
end;

// The font of the family of the CSS list that draws the character with
// the variation selector after it (TPixieCTFamilies), else the font Core
// Text takes for it in text of the family (the cascade list of the font,
// as a CTLine of the canvas lays it out). The canvas strokes all glyphs of the
// line when it emboldens the font, those of other fonts too.
function TPdfCTMatcher.MatchFallback(const Name: string; Weight: Integer;
  Italic: Boolean; Size: Single; Codepoint, Selector: UInt32;
  out M: TPixieFontMatch; const Families: string): Boolean;
var
  Font, Fb: CTFontRef;
  Mem: TPdfCTMemFont;
  Bold: Boolean;
  Text: UnicodeString;
  Str: CFStringRef;
  List: TPixieCTFamilies;
  Runs: TPixieFamilyRuns;
begin
  Result := False;
  FillChar(M, SizeOf(M), 0);
  M.Path := '';
  M.Variation := '';
  Font := ViewFont(Name, Weight, Italic, Size, Mem, Bold);
  if Font = nil then Exit;
  try
    if Codepoint >= $10000 then
      Text := System.WideChar(Word($D800 + ((Codepoint - $10000) shr 10))) +
        System.WideChar(Word($DC00 + ((Codepoint - $10000) and $3FF)))
    else
      Text := System.WideChar(Word(Codepoint));
    if Selector <> 0 then
      Text := Text + System.WideChar(Word(Selector));
    // A family of the list draws it (as the canvas sets the fonts of the
    // runs): the font of that family
    List := FamilyList(Families, Name, Weight, Italic, Size);
    if List <> nil then
    begin
      Runs := List.Runs(string(UTF8Encode(Text)));
      if (Runs <> nil) and (Runs[0].Start = 0) and
         (List.Font(Runs[0].Family) <> nil) then
      begin
        Result := RunFontToMatch(CTFontRef(List.Font(Runs[0].Family)), M);
        M.SimulatedBold := Bold;
        Exit;
      end;
    end;
    Str := CFStringCreateWithCharacters(nil, UniCharPtr(PUnicodeChar(Text)),
      Length(Text));
    if Str = nil then Exit;
    try
      Fb := CTFontCreateForString(Font, Str, CFRangeMake(0, Length(Text)));
    finally
      CFRelease(Str);
    end;
    if Fb = nil then Exit;
    try
      Result := RunFontToMatch(Fb, M);
      M.SimulatedBold := Bold;
    finally
      CFRelease(Fb);
    end;
  finally
    CFRelease(Font);
  end;
end;

// The metrics TPixieCGCanvas.CreateFont gives the font
function TPdfCTMatcher.ViewMetrics(const Name: string; Weight: Integer;
  Italic: Boolean; Size: Single; out VM: TPixieViewMetrics): Boolean;
var
  Font: CTFontRef;
  Mem: TPdfCTMemFont;
  Bold: Boolean;
begin
  Result := False;
  FillChar(VM, SizeOf(VM), 0);
  if Size <= 0 then Exit;
  Font := ViewFont(Name, Weight, Italic, Size, Mem, Bold);
  if Font = nil then Exit;
  try
    VM.Ascent := CTFontGetAscent(Font);
    VM.Descent := CTFontGetDescent(Font);
    VM.Height := VM.Ascent + VM.Descent + CTFontGetLeading(Font);
    VM.XHeight := CTFontGetXHeight(Font);
    VM.ChWidth := Size * 0.6;
  finally
    CFRelease(Font);
  end;
  Result := True;
end;
// The glyphs of a text as the Core Graphics canvas draws it: a CTLine of
// the text in the font of TPixieCGCanvas.CreateFont, with the fonts of the
// runs of the families of the list, its glyph runs with the fonts Core
// Text takes from the cascade list. The canvas strokes all
// glyphs of the line when it emboldens the font.
function TPdfCTMatcher.Shape(const Name: string; Weight: Integer;
  Italic: Boolean; Size: Single; const Text: string;
  out R: TPixieShapedText; const Families: string): Boolean;
var
  Font, RunFont: CTFontRef;
  Mem: TPdfCTMemFont;
  Bold, Ok: Boolean;
  CFText: CFStringRef;
  Attrs: CFMutableDictionaryRef;
  AttrStr: CFAttributedStringRef;
  Line: CTLineRef;
  Runs: CFArrayRef;
  Run: CTRunRef;
  I, J, N, Count: Integer;
  Glyphs: array of CGGlyph;
  Pos: array of CGPoint;
  M: TPixieFontMatch;
  Scale: Single;
begin
  Result := False;
  R.Found := False;
  R.Glyphs := nil;
  R.Width := 0;
  if (Text = '') or (Size <= 0) then Exit;
  Font := ViewFont(Name, Weight, Italic, Size, Mem, Bold);
  if Font = nil then Exit;
  Line := nil;
  CFText := CFStringCreateWithCString(nil, PAnsiChar(UTF8String(Text)),
    kCFStringEncodingUTF8);
  try
    if CFText = nil then Exit;
    Attrs := CFDictionaryCreateMutable(nil, 1, @kCFTypeDictionaryKeyCallBacks,
      @kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(Attrs, kCTFontAttributeName, Font);
    AttrStr := CFAttributedStringCreate(nil, CFText, Attrs);
    CFRelease(Attrs);
    // The fonts of the runs of the families of the list, as the canvas
    AttrStr := PixieCTApplyFamilies(AttrStr, Text,
      FamilyList(Families, Name, Weight, Italic, Size));
    if AttrStr = nil then Exit;
    Line := CTLineCreateWithAttributedString(AttrStr);
    CFRelease(AttrStr);
    if Line = nil then Exit;
    Ok := True;
    N := 0;
    Runs := CTLineGetGlyphRuns(Line);
    for I := 0 to CFArrayGetCount(Runs) - 1 do
    begin
      Run := CTRunRef(CFArrayGetValueAtIndex(Runs, I));
      Count := CTRunGetGlyphCount(Run);
      if Count <= 0 then Continue;
      // Glyphs of a right-to-left run are in visual order: not handled here
      RunFont := CTFontRef(CFDictionaryGetValue(CTRunGetAttributes(Run),
        kCTFontAttributeName));
      if (CTRunGetStatus(Run) and kCTRunStatusRightToLeft <> 0) or
         (RunFont = nil) or not RunFontToMatch(RunFont, M) then
      begin
        Ok := False;
        Break;
      end;
      M.SimulatedBold := Bold;
      Scale := CTFontGetSize(RunFont) / Size;
      SetLength(Glyphs, Count);
      SetLength(Pos, Count);
      CTRunGetGlyphs(Run, CFRangeMake(0, 0), @Glyphs[0]);
      CTRunGetPositions(Run, CFRangeMake(0, 0), @Pos[0]);
      for J := 0 to Count - 1 do
      begin
        // kCGFontIndexInvalid: a character the layout removed (a joiner)
        if Glyphs[J] = $FFFF then Continue;
        if Glyphs[J] = 0 then
        begin
          Ok := False;
          Break;
        end;
        if N >= Length(R.Glyphs) then
          SetLength(R.Glyphs, N * 2 + 4);
        R.Glyphs[N].M := M;
        R.Glyphs[N].Scale := Scale;
        R.Glyphs[N].Glyph := Glyphs[J];
        // the positions are from the origin of the line, Y up
        R.Glyphs[N].X := Pos[J].x;
        R.Glyphs[N].Y := -Pos[J].y;
        Inc(N);
      end;
      if not Ok then Break;
    end;
    SetLength(R.Glyphs, N);
    R.Width := CTLineGetTypographicBounds(Line, nil, nil, nil);
    R.Found := Ok and (N > 0);
    Result := R.Found;
  finally
    if Line <> nil then
      CFRelease(Line);
    if CFText <> nil then
      CFRelease(CFText);
    CFRelease(Font);
  end;
end;
{$ENDIF}

{ TPixieFontMatcher }

constructor TPixieFontMatcher.Create;
begin
  inherited Create;
  FCache := TDictionary<string, TPixieFontMatch>.Create;
  FFamilies := TDictionary<string, Boolean>.Create;
  FFallbacks := TDictionary<string, TPixieFallbackMatch>.Create;
  FMetrics := TDictionary<string, TPixieViewMetrics>.Create;
  FShapes := TDictionary<string, TPixieShapedText>.Create;
  FBaselines := TDictionary<string, Single>.Create;
  {$IFDEF MSWINDOWS}
  FImpl := TPdfDWriteMatcher.Create;
  if TPdfDWriteMatcher(FImpl).FFactory = nil then
    FreeAndNil(FImpl);
  {$ENDIF}
  {$IF DEFINED(PIXIE_PDF_QT)}
  if PdfLoadQt then
    FImpl := TPdfQtMatcher.Create;
  {$ELSEIF DEFINED(PIXIE_PDF_FONTCONFIG)}
  if PdfLoadFontconfig then
    FImpl := TPdfFcMatcher.Create;
  {$ENDIF}
  {$IFDEF PIXIE_PDF_CORETEXT}
  FImpl := TPdfCTMatcher.Create;
  {$ENDIF}
  {$IFDEF PIXIE_PDF_FONTCONFIG}
  // The families of CSS lists take colour fonts the view draws in colour
  if FImpl <> nil then
    TPdfFcMatcher(FImpl).ColorLevel := ColorGlyphs;
  {$ENDIF}
end;

destructor TPixieFontMatcher.Destroy;
begin
  FImpl.Free;
  FShapes.Free;
  FBaselines.Free;
  FMetrics.Free;
  FFallbacks.Free;
  FFamilies.Free;
  FCache.Free;
  inherited Destroy;
end;

function TPixieFontMatcher.Available: Boolean;
begin
  Result := FImpl <> nil;
end;

procedure TPixieFontMatcher.AddMemoryFont(Key: PtrUInt; Data: Pointer;
  Size: Integer);
begin
  if FImpl = nil then Exit;
  {$IFDEF MSWINDOWS}
  TPdfDWriteMatcher(FImpl).Add(Key, Data, Size);
  {$ENDIF}
  {$IF DEFINED(PIXIE_PDF_QT)}
  TPdfQtMatcher(FImpl).AddFont(Key, Data, Size);
  {$ELSEIF DEFINED(PIXIE_PDF_FONTCONFIG)}
  TPdfFcMatcher(FImpl).Add(Key, Data, Size);
  {$ENDIF}
  {$IFDEF PIXIE_PDF_CORETEXT}
  TPdfCTMatcher(FImpl).Add(Key, Data, Size);
  {$ENDIF}
  FCache.Clear;
  FFamilies.Clear;
  FFallbacks.Clear;
  FMetrics.Clear;
  FShapes.Clear;
  FBaselines.Clear;
end;

procedure TPixieFontMatcher.RemoveMemoryFont(Key: PtrUInt);
begin
  if FImpl = nil then Exit;
  {$IFDEF MSWINDOWS}
  TPdfDWriteMatcher(FImpl).Remove(Key);
  {$ENDIF}
  {$IF DEFINED(PIXIE_PDF_QT)}
  TPdfQtMatcher(FImpl).RemoveFont(Key);
  {$ELSEIF DEFINED(PIXIE_PDF_FONTCONFIG)}
  TPdfFcMatcher(FImpl).Remove(Key);
  {$ENDIF}
  {$IFDEF PIXIE_PDF_CORETEXT}
  TPdfCTMatcher(FImpl).Remove(Key);
  {$ENDIF}
  FCache.Clear;
  FFamilies.Clear;
  FFallbacks.Clear;
  FMetrics.Clear;
  FShapes.Clear;
  FBaselines.Clear;
end;

function TPixieFontMatcher.HasFamily(const Family: string): Boolean;
var
  Key: string;
begin
  Result := False;
  if FImpl = nil then Exit;
  Key := LowerCase(Family);
  if FFamilies.TryGetValue(Key, Result) then Exit;
  {$IFDEF MSWINDOWS}
  Result := TPdfDWriteMatcher(FImpl).HasFamily(Family);
  {$ENDIF}
  {$IFDEF PIXIE_PDF_FONTCONFIG}
  // As CheckCairoFont and CheckQtFont
  Result := TPdfFcMatcher(FImpl).HasFamily(Family);
  {$ENDIF}
  {$IFDEF PIXIE_PDF_CORETEXT}
  // As CheckCGFont
  Result := TPdfCTMatcher(FImpl).HasFamily(Family);
  {$ENDIF}
  FFamilies.Add(Key, Result);
end;

function TPixieFontMatcher.Match(const Family: string; Weight: Integer;
  Italic: Boolean; out M: TPixieFontMatch; Size: Single): Boolean;
var
  Key: string;
begin
  Result := False;
  M.Path := '';
  M.FaceIndex := 0;
  M.MemoryFont := 0;
  M.SimulatedBold := False;
  M.SimulatedOblique := False;
  M.Variation := '';
  M.RuleSimulations := False;
  M.Ascent := 0;
  if FImpl = nil then Exit;
  Key := LowerCase(Family) + ':' + IntToStr(Weight) + ':' +
    IntToStr(Ord(Italic));
  {$IFDEF PIXIE_PDF_QT}
  Key := Key + ':' + IntToStr(Round(Size));
  {$ENDIF}
  {$IFDEF PIXIE_PDF_CORETEXT}
  // Core Text takes the optical size of a variable font from the size
  Key := Key + ':' + FloatToStr(Size);
  {$ENDIF}
  if FCache.TryGetValue(Key, M) then
    Exit(True);
  {$IFDEF MSWINDOWS}
  Result := TPdfDWriteMatcher(FImpl).Match(Family, Weight, Italic, M);
  {$ENDIF}
  {$IF DEFINED(PIXIE_PDF_QT)}
  Result := TPdfQtMatcher(FImpl).Match(Family, Weight, Italic, Round(Size),
    M);
  {$ELSEIF DEFINED(PIXIE_PDF_FONTCONFIG)}
  Result := TPdfFcMatcher(FImpl).Match(Family, Weight, Italic, M);
  {$ENDIF}
  {$IFDEF PIXIE_PDF_CORETEXT}
  Result := TPdfCTMatcher(FImpl).Match(Family, Weight, Italic, Size, M);
  {$ENDIF}
  if Result then
    FCache.Add(Key, M);
end;

function TPixieFontMatcher.MatchFallback(const Family: string;
  Weight: Integer; Italic: Boolean; Codepoint: UInt32;
  out M: TPixieFontMatch; out Scale: Single; Selector: UInt32;
  Size: Single; const Families: string): Boolean;
var
  Key: string;
  F: TPixieFallbackMatch;
begin
  Result := False;
  Scale := 1;
  M.Path := '';
  M.FaceIndex := 0;
  M.MemoryFont := 0;
  M.SimulatedBold := False;
  M.SimulatedOblique := False;
  M.Variation := '';
  M.RuleSimulations := False;
  M.Ascent := 0;
  if FImpl = nil then Exit;
  // Each character of a text the font has not asks again: the answer is
  // kept (also "none")
  Key := LowerCase(Family) + ':' + IntToStr(Weight) + ':' +
    IntToStr(Ord(Italic)) + ':' + IntToStr(Codepoint) + ':' +
    IntToStr(Selector);
  {$IFDEF PIXIE_PDF_QT}
  Key := Key + ':' + IntToStr(Round(Size));
  {$ENDIF}
  {$IFDEF PIXIE_PDF_CORETEXT}
  Key := Key + ':' + FloatToStr(Size);
  {$ENDIF}
  Key := Key + ':' + LowerCase(Families);
  if FFallbacks.TryGetValue(Key, F) then
  begin
    M := F.M;
    Scale := F.Scale;
    Exit(F.Found);
  end;
  {$IFDEF MSWINDOWS}
  Result := TPdfDWriteMatcher(FImpl).MatchFallback(Family, Weight, Italic,
    Codepoint, Selector, M, Scale, Families);
  {$ENDIF}
  {$IF DEFINED(PIXIE_PDF_QT)}
  Result := TPdfQtMatcher(FImpl).MatchFallback(Family, Weight, Italic,
    Round(Size), Codepoint, Selector, M, Scale, Families);
  {$ELSEIF DEFINED(PIXIE_PDF_FONTCONFIG)}
  Result := TPdfFcMatcher(FImpl).MatchFallback(Family, Weight, Italic,
    Codepoint, Selector, M, Families);
  {$ENDIF}
  {$IFDEF PIXIE_PDF_CORETEXT}
  Result := TPdfCTMatcher(FImpl).MatchFallback(Family, Weight, Italic, Size,
    Codepoint, Selector, M, Families);
  {$ENDIF}
  F.Found := Result;
  F.M := M;
  F.Scale := Scale;
  FFallbacks.Add(Key, F);
end;

function TPixieFontMatcher.LineMetrics(const Family: string;
  Weight: Integer; Italic: Boolean; Size: Single;
  out Ascent, Descent, Height: Double): Boolean;
begin
  Result := False;
  Ascent := 0;
  Descent := 0;
  Height := 0;
  {$IF DEFINED(PIXIE_PDF_QT) OR DEFINED(PIXIE_PDF_FONTCONFIG)}
  if (FImpl <> nil) and TPdfFcMatcher(FImpl).Update then
    Result := PixieFcLineMetrics(TPdfFcMatcher(FImpl).FConfig, Family,
      Weight, Italic, Size, Ascent, Descent, Height);
  {$ENDIF}
end;

function TPixieFontMatcher.ViewMetrics(const Family: string;
  Weight: Integer; Italic: Boolean; Size: Single;
  out VM: TPixieViewMetrics): Boolean;
var
  Key: string;
begin
  Result := False;
  FillChar(VM, SizeOf(VM), 0);
  if FImpl = nil then Exit;
  Key := LowerCase(Family) + ':' + IntToStr(Weight) + ':' +
    IntToStr(Ord(Italic)) + ':' + FloatToStr(Size);
  if FMetrics.TryGetValue(Key, VM) then
    Exit(True);
  {$IF DEFINED(PIXIE_PDF_QT)}
  Result := TPdfQtMatcher(FImpl).ViewMetrics(Family, Weight, Italic, Size,
    VM);
  {$ELSEIF DEFINED(PIXIE_PDF_FONTCONFIG)}
  Result := TPdfFcMatcher(FImpl).ViewMetrics(Family, Weight, Italic, Size,
    VM);
  {$ENDIF}
  {$IFDEF PIXIE_PDF_CORETEXT}
  Result := TPdfCTMatcher(FImpl).ViewMetrics(Family, Weight, Italic, Size,
    VM);
  {$ENDIF}
  {$IFDEF MSWINDOWS}
  Result := TPdfDWriteMatcher(FImpl).ViewMetrics(Family, Weight, Italic,
    Size, VM);
  {$ENDIF}
  if Result then
    FMetrics.Add(Key, VM);
end;

function TPixieFontMatcher.Shape(const Family: string; Weight: Integer;
  Italic: Boolean; Size: Single; const Text: string;
  out R: TPixieShapedText; const Families: string): Boolean;
var
  Key: string;
begin
  Result := False;
  R.Found := False;
  R.Glyphs := nil;
  R.Width := 0;
  if FImpl = nil then Exit;
  Key := LowerCase(Family) + ':' + IntToStr(Weight) + ':' +
    IntToStr(Ord(Italic)) + ':' + FloatToStr(Size) + ':' + Text;
  Key := Key + #1 + LowerCase(Families);
  if FShapes.TryGetValue(Key, R) then
    Exit(R.Found);
  {$IFDEF MSWINDOWS}
  TPdfDWriteMatcher(FImpl).Shape(Family, Weight, Italic, Size, Text, R,
    Families);
  {$ENDIF}
  {$IF DEFINED(PIXIE_PDF_QT)}
  TPdfQtMatcher(FImpl).Shape(Family, Weight, Italic, Round(Size), Text, R,
    Families);
  {$ELSEIF DEFINED(PIXIE_PDF_FONTCONFIG)}
  TPdfFcMatcher(FImpl).Shape(Family, Weight, Italic, Size, Text, R,
    Families);
  {$ENDIF}
  {$IFDEF PIXIE_PDF_CORETEXT}
  TPdfCTMatcher(FImpl).Shape(Family, Weight, Italic, Size, Text, R,
    Families);
  {$ENDIF}
  FShapes.Add(Key, R);
  Result := R.Found;
end;

function TPixieFontMatcher.TextBaseline(const Family: string;
  Weight: Integer; Italic: Boolean; Size: Single; const Text: string;
  out B: Single; const Families: string): Boolean;
var
  Key: string;
begin
  Result := False;
  B := 0;
  if FImpl = nil then Exit;
  Key := LowerCase(Family) + ':' + IntToStr(Weight) + ':' +
    IntToStr(Ord(Italic)) + ':' + FloatToStr(Size) + ':' + Text + #1 +
    LowerCase(Families);
  if not FBaselines.TryGetValue(Key, B) then
  begin
    B := 0;
    {$IFDEF MSWINDOWS}
    if not TPdfDWriteMatcher(FImpl).TextBaseline(Family, Weight, Italic,
      Size, Text, B, Families) then
      B := 0;
    {$ENDIF}
    FBaselines.Add(Key, B);
  end;
  Result := B > 0;
end;

// GTK: cairo draws the layers of COLR glyphs (version 0 also through
// FreeType), version 1 since cairo 1.18; Qt 5 draws the outlines of the
// glyphs; the D2D canvas asks Direct2D for colour glyphs (Windows 8.1 and
// later), which draws the layers of version 0 in its text layouts
function TPixieFontMatcher.ColorGlyphs: Integer;
begin
  Result := -1;
  if FImpl = nil then Exit;
  {$IFDEF MSWINDOWS}
  // The D2D canvas draws text with D2D1_DRAW_TEXT_OPTIONS_ENABLE_COLOR_FONT
  // (Windows 8.1 and later): the layers of version 0 in colour
  if TPdfDWriteMatcher(FImpl).FColorFonts then
    Result := 0;
  {$ENDIF}
  {$IF DEFINED(PIXIE_PDF_FONTCONFIG) AND NOT DEFINED(PIXIE_PDF_QT)}
  Result := 0;
  if PdfLoadPango and (cairo_version() >= 11800) then
    Result := 1;
  {$ENDIF}
  {$IFDEF PIXIE_PDF_QT6}
  // The FreeType engine of Qt6 draws COLR glyphs (versions 0 and 1) in
  // colour since Qt 6.9 (also in a later patch release of 6.8, not told
  // apart here)
  if PdfQtVersion >= $060900 then
    Result := 1;
  {$ENDIF}
  {$IFDEF PIXIE_PDF_CORETEXT}
  // Core Text draws the layers of version 0 (not measured on a Mac)
  Result := PixieCTColorLevel;
  {$ENDIF}
end;

function TPixieFontMatcher.Baseline: TPixieViewBaseline;
begin
  Result := pvbFont;
  if FImpl = nil then Exit;
  {$IFDEF MSWINDOWS}
  // The D2D canvas draws a text as a DirectWrite text layout
  Result := pvbLayout;
  {$ENDIF}
  {$IF DEFINED(PIXIE_PDF_QT)}
  Result := pvbMetrics;
  {$ELSEIF DEFINED(PIXIE_PDF_FONTCONFIG)}
  Result := pvbLine;
  {$ENDIF}
  {$IFDEF PIXIE_PDF_CORETEXT}
  // The Core Graphics canvas draws a line of text at the ascent of the
  // font (CTFontGetAscent)
  Result := pvbMetrics;
  {$ENDIF}
end;

{$IFDEF PIXIE_PDF_FONTCONFIG}
finalization
  {$IFDEF PIXIE_PDF_QT}
  PdfUnloadQt;
  {$ENDIF}
  PdfUnloadFontconfig;
{$ENDIF}
end.
