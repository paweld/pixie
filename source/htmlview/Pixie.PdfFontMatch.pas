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
  end;

  TPixieFontMatcher = class
  private
    FImpl: TObject;
    FCache: TDictionary<string, TPixieFontMatch>;
    FFamilies: TDictionary<string, Boolean>;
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
    // The face the view uses for the family, weight and style
    function Match(const Family: string; Weight: Integer; Italic: Boolean;
      out M: TPixieFontMatch): Boolean;
    // The face the view uses for a character the face of the family has
    // not (font fallback); Scale: of the font size, as the view scales it
    function MatchFallback(const Family: string; Weight: Integer;
      Italic: Boolean; Codepoint: UInt32; out M: TPixieFontMatch;
      out Scale: Single): Boolean;
  end;

implementation

{$IFDEF MSWINDOWS}
uses
  {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF};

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

  TPdfDWriteMatcher = class
  private
    FFactory: IPdfDWFactory;
    FSystem: IPdfDWFontCollection;
    FLoader: TPdfMemFontLoader;
    FLoaderRef: IUnknown;  // keeps FLoader alive
    FRegistered: Boolean;
    FCollection: IPdfDWFontCollection;
    FCollectionKey: Integer;
    FDirty: Boolean;
    FAliases: array of TPdfFontAlias;
    FFallback: IPdfDWFontFallback;
    procedure UpdateCollection;
    function FindFamily(const Name: string; out Family: IPdfDWFontFamily;
      out Stretch: Integer; out Collection: IPdfDWFontCollection;
      out FamilyName: UnicodeString): Boolean;
    function FontToMatch(const Font: IPdfDWFont;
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
      Italic: Boolean; Codepoint: UInt32; out M: TPixieFontMatch;
      out Scale: Single): Boolean;
  end;

const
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
  // An isolated factory: the loader registered below is not seen by the
  // view and goes away with the factory
  if LoadDWrite and Succeeded(GDWriteCreateFactory(
    DWRITE_FACTORY_TYPE_ISOLATED, IPdfDWFactory, FFactory)) and
    (FFactory <> nil) then
  begin
    if Failed(FFactory.GetSystemFontCollection(FSystem, False)) then
      FSystem := nil;
    // The system font fallback of the text layouts (Windows 8.1 and later)
    if not Supports(FFactory, IPdfDWFactory2, Factory2) or
       Failed(Factory2.GetSystemFontFallback(FFallback)) then
      FFallback := nil;
  end;
  FLoader := TPdfMemFontLoader.Create;
  FLoaderRef := FLoader as IUnknown;
end;

destructor TPdfDWriteMatcher.Destroy;
begin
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
  SetLength(F.Data, Size);
  Move(Data^, F.Data[0], Size);
  FLoader.Fonts.Add(F);
  FDirty := True;
end;

procedure TPdfDWriteMatcher.Remove(Key: PtrUInt);
var
  I: Integer;
begin
  I := FLoader.IndexOf(Key);
  if I < 0 then Exit;
  FLoader.Fonts.Delete(I);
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

// The file and face of a DirectWrite font and its simulations
function TPdfDWriteMatcher.FontToMatch(const Font: IPdfDWFont;
  out M: TPixieFontMatch): Boolean;
var
  Face: IPdfDWFontFace;
  Files: array[0..7] of IPdfDWFontFile;
  FileCount, Len: Cardinal;
  Loader: IPdfDWFontFileLoader;
  Local: IPdfDWLocalFontFileLoader;
  Mem: IPixiePdfMemFontLoader;
  Key: Pointer;
  KeySize: Cardinal;
  Sims: Integer;
  Path: UnicodeString;
begin
  Result := False;
  M.Path := '';
  M.FaceIndex := 0;
  M.MemoryFont := 0;
  M.SimulatedBold := False;
  M.SimulatedOblique := False;
  if Font = nil then Exit;
  Sims := Font.GetSimulations;
  M.SimulatedBold := (Sims and DWRITE_FONT_SIMULATIONS_BOLD) <> 0;
  M.SimulatedOblique := (Sims and DWRITE_FONT_SIMULATIONS_OBLIQUE) <> 0;
  if Failed(Font.CreateFontFace(Face)) or (Face = nil) then Exit;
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
  if not FindFamily(Name, Family, Stretch, Collection, FamilyName) then Exit;
  if Failed(Family.GetFirstMatchingFont(DWWeight(Weight), Stretch,
    DWStyle(Italic), Font)) or (Font = nil) then Exit;
  Result := FontToMatch(Font, M);
end;

// The font the system font fallback of DirectWrite maps the character to,
// for text of the family, weight and style (as in the text layouts of the
// D2D canvas)
function TPdfDWriteMatcher.MatchFallback(const Name: string; Weight: Integer;
  Italic: Boolean; Codepoint: UInt32; out M: TPixieFontMatch;
  out Scale: Single): Boolean;
var
  Family: IPdfDWFontFamily;
  Font: IPdfDWFont;
  Collection: IPdfDWFontCollection;
  FamilyName, Text: UnicodeString;
  Stretch: Integer;
  Mapped: Cardinal;
  Source: IPdfDWTextAnalysisSource;
begin
  Result := False;
  Scale := 1;
  M.Path := '';
  M.FaceIndex := 0;
  M.MemoryFont := 0;
  M.SimulatedBold := False;
  M.SimulatedOblique := False;
  if FFallback = nil then Exit;
  FindFamily(Name, Family, Stretch, Collection, FamilyName);
  if Codepoint >= $10000 then
    Text := WideChar($D800 + ((Codepoint - $10000) shr 10)) +
      WideChar($DC00 + ((Codepoint - $10000) and $3FF))
  else
    Text := WideChar(Codepoint);
  Source := TPdfAnalysisSource.Create(Text);
  if Failed(FFallback.MapCharacters(Source, 0, Length(Text), Collection,
    PWideChar(FamilyName), DWWeight(Weight), DWStyle(Italic), Stretch,
    Mapped, Font, Scale)) or (Font = nil) then Exit;
  Result := FontToMatch(Font, M);
end;
{$ENDIF}

{ TPixieFontMatcher }

constructor TPixieFontMatcher.Create;
begin
  inherited Create;
  FCache := TDictionary<string, TPixieFontMatch>.Create;
  FFamilies := TDictionary<string, Boolean>.Create;
  {$IFDEF MSWINDOWS}
  FImpl := TPdfDWriteMatcher.Create;
  if TPdfDWriteMatcher(FImpl).FFactory = nil then
    FreeAndNil(FImpl);
  {$ENDIF}
end;

destructor TPixieFontMatcher.Destroy;
begin
  FImpl.Free;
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
  FCache.Clear;
  FFamilies.Clear;
end;

procedure TPixieFontMatcher.RemoveMemoryFont(Key: PtrUInt);
begin
  if FImpl = nil then Exit;
  {$IFDEF MSWINDOWS}
  TPdfDWriteMatcher(FImpl).Remove(Key);
  {$ENDIF}
  FCache.Clear;
  FFamilies.Clear;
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
  FFamilies.Add(Key, Result);
end;

function TPixieFontMatcher.Match(const Family: string; Weight: Integer;
  Italic: Boolean; out M: TPixieFontMatch): Boolean;
var
  Key: string;
begin
  Result := False;
  M.Path := '';
  M.FaceIndex := 0;
  M.MemoryFont := 0;
  M.SimulatedBold := False;
  M.SimulatedOblique := False;
  if FImpl = nil then Exit;
  Key := LowerCase(Family) + ':' + IntToStr(Weight) + ':' +
    IntToStr(Ord(Italic));
  if FCache.TryGetValue(Key, M) then
    Exit(True);
  {$IFDEF MSWINDOWS}
  Result := TPdfDWriteMatcher(FImpl).Match(Family, Weight, Italic, M);
  {$ENDIF}
  if Result then
    FCache.Add(Key, M);
end;

function TPixieFontMatcher.MatchFallback(const Family: string;
  Weight: Integer; Italic: Boolean; Codepoint: UInt32;
  out M: TPixieFontMatch; out Scale: Single): Boolean;
begin
  Result := False;
  Scale := 1;
  M.Path := '';
  M.FaceIndex := 0;
  M.MemoryFont := 0;
  M.SimulatedBold := False;
  M.SimulatedOblique := False;
  if FImpl = nil then Exit;
  {$IFDEF MSWINDOWS}
  Result := TPdfDWriteMatcher(FImpl).MatchFallback(Family, Weight, Italic,
    Codepoint, M, Scale);
  {$ENDIF}
end;

end.
