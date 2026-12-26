unit Pixie.PdfExport;

// Public API for exporting HTML content to PDF files.
// Works with both Delphi and Free Pascal; no external dependencies
// beyond zlib (ships with both compilers).

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

interface

uses
  SysUtils, Classes, Math, Generics.Collections,
  Pixie.Types, Pixie.Html, Pixie.Utils, Pixie.NativeContainer, Pixie.TrueType, Pixie.PdfWriter,
  Pixie.Canvas.Pdf;

type
  TPixiePdfPageSize = (ppsA4, ppsA3, ppsLetter, ppsLegal, ppsCustom);

  { TPixiePdfMargins }

  TPixiePdfMargins = record
    Left: Single;   // points (1 pt = 1/72 inch)
    Top: Single;
    Right: Single;
    Bottom: Single;
    class function Create(ALeft, ATop, ARight, ABottom: Single): TPixiePdfMargins; static;
  end;

  { TPixiePdfExport }

  TPixiePdfExport = class
  private
    FPageSize: TPixiePdfPageSize;
    FMargins: TPixiePdfMargins;
    FCustomWidth: Single;
    FCustomHeight: Single;
    FTitle: string;
    FAuthor: string;
    FUserCss: string;
    FBaseUrl: string;
    FOnFetchUrl: TPixieFetchUrlEvent;
    FFontEmbedding: TPixiePdfFontEmbedding;
    FCreateLinks: Boolean;
    procedure GetPageDimensions(out W, H: Single);
  public
    constructor Create;
    destructor Destroy; override;

    procedure SaveToFile(const Html: string; const FileName: string);
    procedure SaveToStream(const Html: string; Stream: TStream);

    property PageSize: TPixiePdfPageSize read FPageSize write FPageSize;
    property Margins: TPixiePdfMargins read FMargins write FMargins;
    property CustomWidth: Single read FCustomWidth write FCustomWidth;
    property CustomHeight: Single read FCustomHeight write FCustomHeight;
    property Title: string read FTitle write FTitle;
    property Author: string read FAuthor write FAuthor;
    property UserCss: string read FUserCss write FUserCss;
    property BaseUrl: string read FBaseUrl write FBaseUrl;
    property OnFetchUrl: TPixieFetchUrlEvent read FOnFetchUrl write FOnFetchUrl;
    // pfeSubset (default): embed only the glyphs used in the document;
    // pfeFullFont: embed the whole font files; pfeNone: embed no fonts
    property FontEmbedding: TPixiePdfFontEmbedding read FFontEmbedding
      write FFontEmbedding;
    // Clickable links (<a href>) in the PDF; True by default
    property CreateLinks: Boolean read FCreateLinks write FCreateLinks;
  end;

implementation

uses
  Pixie.Borders,
  Pixie.MasterCss, Pixie.Document,
  Pixie.RenderItem, Pixie.SvgToPdf,
  // These units register their class variables in initialization sections;
  // without them block/inline layout and grid layout don't work.
  Pixie.RenderBlockContext, Pixie.RenderInlineContext, Pixie.RenderGrid;

type
  TPixiePageBreakList = TList<Single>;

// ---------------------------------------------------------------------------
// TPixiePdfMargins
// ---------------------------------------------------------------------------

class function TPixiePdfMargins.Create(
  ALeft, ATop, ARight, ABottom: Single): TPixiePdfMargins;
begin
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Right := ARight;
  Result.Bottom := ABottom;
end;

// ---------------------------------------------------------------------------
// Page break computation
// ---------------------------------------------------------------------------

const
  // Maximum recursion depth for collecting break candidates in the render
  // tree. Deeper nesting (e.g. body > .document > .container > .section)
  // needs deeper recursion; too deep risks splitting leaf-level content.
  MaxBreakDepth = 3;

// Collect break candidates from direct children of a render item.
// Each candidate is a child's margin-box Top or Bottom — breaking at Top
// puts the child entirely on the next page with its full decoration intact.
// Uses margin-box boundaries so breaks never split border/padding from content.
// Does NOT recurse into children that have borders or padding, since
// splitting inside a decorated container would separate the decoration
// from its content.
// The border boxes of the items it does not walk into (text, images,
// decorated or deep blocks) go to LeafTops/LeafBottoms: a break inside one
// of them would cut it, as when a line taller than its block reaches into
// the next block and its bottom is a candidate.
procedure CollectBreakCandidates(Ri: TPixieRenderItem;
  Candidates, LeafTops, LeafBottoms: TPixiePageBreakList; Depth: Integer;
  OffsetY: Single);
var
  I: Integer;
  Children: TPixieRenderItemList;
  Child: TPixieRenderItem;
  HasDecoration, Walked: Boolean;
begin
  Children := Ri.GetChildren;
  for I := 0 to Children.Count - 1 do
  begin
    Child := Children[I];
    if Child.GetSkip then Continue;
    if Child.Pos.Height > 0 then
    begin
      // Use margin-box boundaries so breaks don't split an element's
      // decoration (border/padding/margin) from its content
      Candidates.Add(OffsetY + Child.Top);
      Candidates.Add(OffsetY + Child.Bottom);
    end;
    // Recurse into nested blocks for finer break granularity, but
    // skip containers with visible borders or padding — breaking
    // inside those would split the decoration from the content
    Walked := False;
    if (Depth < MaxBreakDepth) and (Child.GetChildren.Count > 0) then
    begin
      HasDecoration := (Child.BorderTop > 0) or (Child.BorderBottom > 0) or
                       (Child.PaddingTop > 0) or (Child.PaddingBottom > 0);
      if not HasDecoration then
      begin
        CollectBreakCandidates(Child, Candidates, LeafTops, LeafBottoms,
          Depth + 1, OffsetY + Child.Pos.Y);
        Walked := True;
      end;
    end;
    if not Walked and (Child.Pos.Height > 0) then
    begin
      LeafTops.Add(OffsetY + Child.Top + Child.MarginTop);
      LeafBottoms.Add(OffsetY + Child.Bottom - Child.MarginBottom);
    end;
  end;
end;

// Whether a break at Y would cut one of the leaf boxes that fit on a page
// (a taller one is cut wherever the page ends)
function CutsLeaf(Y: Single; LeafTops, LeafBottoms: TPixiePageBreakList;
  PageHeight: Single): Boolean;
const
  // Edges that meet within this are not cut
  Eps = 0.01;
var
  I: Integer;
begin
  for I := 0 to LeafTops.Count - 1 do
    if (LeafTops[I] + Eps < Y) and (Y < LeafBottoms[I] - Eps) and
       (LeafBottoms[I] - LeafTops[I] <= PageHeight) then
      Exit(True);
  Result := False;
end;

// Bottom of the lowest border box with content, walking the render tree
// like CollectBreakCandidates. A container it walks into counts only by
// its children, so the bottom margins of the last blocks, of the body and
// of the root are not content: below this line a page would be empty.
function ContentBottom(Ri: TPixieRenderItem; Depth: Integer;
  OffsetY: Single): Single;
var
  I: Integer;
  Children: TPixieRenderItemList;
  Child: TPixieRenderItem;
  HasDecoration: Boolean;
  B: Single;
begin
  Result := 0;
  Children := Ri.GetChildren;
  for I := 0 to Children.Count - 1 do
  begin
    Child := Children[I];
    if Child.GetSkip then Continue;
    HasDecoration := (Child.BorderTop > 0) or (Child.BorderBottom > 0) or
                     (Child.PaddingTop > 0) or (Child.PaddingBottom > 0);
    if (Depth < MaxBreakDepth) and (Child.GetChildren.Count > 0) and
       not HasDecoration then
      B := ContentBottom(Child, Depth + 1, OffsetY + Child.Pos.Y)
    else if Child.Pos.Height > 0 then
      B := OffsetY + Child.Bottom - Child.MarginBottom
    else
      B := 0;
    if B > Result then
      Result := B;
  end;
end;

procedure SortFloatList(List: TPixiePageBreakList);
var
  I, J: Integer;
  Tmp: Single;
begin
  // Simple insertion sort — lists are typically a few hundred items max
  for I := 1 to List.Count - 1 do
  begin
    Tmp := List[I];
    J := I - 1;
    while (J >= 0) and (List[J] > Tmp) do
    begin
      List[J + 1] := List[J];
      Dec(J);
    end;
    List[J + 1] := Tmp;
  end;
end;

// Given a deduplicated sorted list of break candidates and a nominal
// page height, compute the Y offset where each page should start.
// Break candidates are tops and bottoms of block elements; the largest
// candidate <= IdealBreak is chosen so content is not split.
procedure ComputePageBreaks(Candidates, LeafTops,
  LeafBottoms: TPixiePageBreakList; ContentHeightPx, TotalHeightPx: Single;
  PageStarts: TPixiePageBreakList);
var
  I: Integer;
  PageStart, IdealBreak, SafeBreak, FirstBreak: Single;
begin
  // First page always starts at 0
  PageStart := 0;
  PageStarts.Add(0);

  while PageStart + ContentHeightPx < TotalHeightPx do
  begin
    IdealBreak := PageStart + ContentHeightPx;

    // Find the largest candidate <= IdealBreak that cuts no leaf box.
    // When every candidate on the page cuts one, the largest one, as there
    // is no better place.
    SafeBreak := IdealBreak;
    FirstBreak := -1;
    for I := Candidates.Count - 1 downto 0 do
    begin
      if Candidates[I] <= PageStart then
        Break;
      if Candidates[I] <= IdealBreak then
      begin
        if FirstBreak < 0 then
          FirstBreak := Candidates[I];
        if not CutsLeaf(Candidates[I], LeafTops, LeafBottoms,
           ContentHeightPx) then
        begin
          SafeBreak := Candidates[I];
          Break;
        end;
      end;
    end;
    if (SafeBreak = IdealBreak) and (FirstBreak >= 0) then
      SafeBreak := FirstBreak;

    // Guard: if no safe break found (single item taller than page),
    // fall back to the ideal break to avoid infinite loop
    if SafeBreak <= PageStart then
      SafeBreak := IdealBreak;

    // A whole CSS pixel, as the view draws the document from 0: elements
    // round their edges where they are drawn (TPixiePosition.DoRound), so
    // a page offset with a fraction would round them otherwise than the
    // view does, a pixel up or down
    if Round(SafeBreak) > PageStart then
      SafeBreak := Round(SafeBreak);

    PageStart := SafeBreak;
    PageStarts.Add(PageStart);
  end;
end;

// ---------------------------------------------------------------------------
// TPixiePdfExport
// ---------------------------------------------------------------------------

constructor TPixiePdfExport.Create;
begin
  inherited Create;
  FPageSize := ppsA4;
  FMargins := TPixiePdfMargins.Create(72, 72, 72, 72); // 1 inch all sides
  FFontEmbedding := pfeSubset;
  FCreateLinks := True;
end;

destructor TPixiePdfExport.Destroy;
begin
  inherited;
end;

procedure TPixiePdfExport.GetPageDimensions(out W, H: Single);
begin
  case FPageSize of
    ppsA4:
    begin
      W := 595.28; // 210mm
      H := 841.89; // 297mm
    end;
    ppsA3:
    begin
      W := 841.89; // 297mm
      H := 1190.55; // 420mm
    end;
    ppsLetter:
    begin
      W := 612;   // 8.5 inch
      H := 792;   // 11 inch
    end;
    ppsLegal:
    begin
      W := 612;   // 8.5 inch
      H := 1008;  // 14 inch
    end;
    ppsCustom:
    begin
      W := FCustomWidth;
      H := FCustomHeight;
    end;
  end;
end;

procedure TPixiePdfExport.SaveToStream(const Html: string; Stream: TStream);
var
  Writer: TPixiePdfWriter;
  FontCache: TPixieTrueTypeFontCache;
  Canvas: TPixiePdfCanvas;
  Container: TPixieNativeContainer;
  Doc: TPixieDocument;
  PageW, PageH: Single;
  ContentWidthPt, ContentHeightPt: Single;
  ContentWidthPx, ContentHeightPx: Single;
  TotalHeightPx, ContentEndPx: Single;
  PageIdx: Integer;
  ClipPos: TPixiePosition;
  ClipRadius: TPixieBorderRadiuses;
  MarginXPx, MarginYPx: Single;
  PageStart, PageClipH, OriginX, OriginY: Single;
  Bottoms, PageStarts, LeafTops, LeafBottoms: TPixiePageBreakList;
  RootRi: TPixieRenderItem;

  procedure SaveSvgToStream;
  var
    SvgUtf8: UTF8String;
    SvgFontCache: TPixieTrueTypeFontCache;
    SvgWriter: TPixiePdfWriter;
    SvgRenderer: TPixieSvgRenderer;
    SvgW, SvgH, Scale, ImgW, ImgH, ImgX, ImgY: Single;
    ObjId: Integer;
    PageObj, ContentObj: TPixiePdfObject;
    ContentBuf: AnsiString;
    ContentBytes: TBytes;
  begin
    SvgUtf8 := UTF8Encode(Html);
    SvgFontCache := TPixieTrueTypeFontCache.Create([doOwnsValues]);
    SvgWriter := TPixiePdfWriter.Create;
    try
      SvgWriter.Title := FTitle;
      SvgWriter.Author := FAuthor;

      SvgRenderer := TPixieSvgRenderer.Create(SvgWriter, SvgFontCache);
      try
        ObjId := SvgRenderer.RenderToFormXObject(
          @SvgUtf8[1], Length(SvgUtf8), SvgW, SvgH);
      finally
        SvgRenderer.Free;
      end;

      if (ObjId <> 0) and (SvgW > 0) and (SvgH > 0) then
      begin
        ContentWidthPt := PageW - FMargins.Left - FMargins.Right;
        ContentHeightPt := PageH - FMargins.Top - FMargins.Bottom;

        // Fit SVG into content area preserving aspect ratio
        Scale := Min(ContentWidthPt / SvgW, ContentHeightPt / SvgH);
        ImgW := SvgW * Scale;
        ImgH := SvgH * Scale;
        // Centre on page
        ImgX := FMargins.Left + (ContentWidthPt - ImgW) / 2;
        ImgY := FMargins.Top + (ContentHeightPt - ImgH) / 2;

        PageObj := SvgWriter.AllocPage(PageW, PageH);

        // Build content stream: draw Form XObject scaled to fit
        ContentBuf :=
          'q' + #10 +
          PdfFloat(ImgW) + ' 0 0 ' + PdfFloat(ImgH) + ' ' +
          PdfFloat(ImgX) + ' ' + PdfFloat(PageH - ImgY - ImgH) +
          ' cm' + #10 +
          '/Im1 Do' + #10 +
          'Q' + #10;
        SetLength(ContentBytes, Length(ContentBuf));
        Move(ContentBuf[1], ContentBytes[0], Length(ContentBuf));

        ContentObj := SvgWriter.AllocObject;
        ContentObj.SetStream(ContentBytes, True);
        PageObj.AddEntry('Contents', PdfRef(ContentObj.Id));
        PageObj.AddEntry('Resources',
          '<< /XObject << /Im1 ' + PdfRef(ObjId) + ' >> >>');
      end;

      SvgWriter.Write(Stream);
    finally
      SvgWriter.Free;
      SvgFontCache.Free;
    end;
  end;

begin
  GetPageDimensions(PageW, PageH);

  // Standalone SVG — render directly via SVG-to-PDF
  if PixieIsLikelySvg(Html) then
  begin
    SaveSvgToStream;
    Exit;
  end;

  ContentWidthPt := PageW - FMargins.Left - FMargins.Right;
  ContentHeightPt := PageH - FMargins.Top - FMargins.Bottom;

  // Convert to CSS pixels (96 dpi)
  ContentWidthPx := ContentWidthPt * 96.0 / 72.0;
  ContentHeightPx := ContentHeightPt * 96.0 / 72.0;
  MarginXPx := FMargins.Left * 96.0 / 72.0;
  MarginYPx := FMargins.Top * 96.0 / 72.0;
  // The document is drawn from whole CSS pixels, like the view, so that its
  // elements round where the view rounds them
  OriginX := Round(MarginXPx);
  OriginY := Round(MarginYPx);

  FontCache := TPixieTrueTypeFontCache.Create([doOwnsValues]);
  Writer := TPixiePdfWriter.Create;
  try
    Writer.Title := FTitle;
    Writer.Author := FAuthor;

    Canvas := TPixiePdfCanvas.Create(Writer, FontCache);
    try
      Canvas.FontEmbedding := FFontEmbedding;
      Canvas.CreateLinks := FCreateLinks;
      Container := TPixieNativeContainer.Create(Canvas);
      try
        Container.DefaultFontSize := 16;
        Container.MediaType := mtPrint;
        Container.ViewportWidth := ContentWidthPx;
        Container.ViewportHeight := ContentHeightPx;
        Container.BaseUrl := FBaseUrl;
        Container.OnFetchUrlEvent := FOnFetchUrl;

        // Create and render the document
        Doc := TPixieDocument.CreateFromString(Html, Container,
          PixieMasterCss, FUserCss);
        try
          Canvas.BeginPaint(0);

          // Layout at content width
          Doc.Render(ContentWidthPx);
          TotalHeightPx := Doc.Height;
          if TotalHeightPx <= 0 then
            TotalHeightPx := 1;

          // Compute smart page breaks
          Bottoms := TPixiePageBreakList.Create;
          PageStarts := TPixiePageBreakList.Create;
          LeafTops := TPixiePageBreakList.Create;
          LeafBottoms := TPixiePageBreakList.Create;
          try
            // Pages are needed only down to the last content: below it
            // there are only bottom margins, and a page that starts there
            // would be empty
            RootRi := TPixieRenderItem(Doc.RootRender);
            ContentEndPx := TotalHeightPx;
            if RootRi <> nil then
            begin
              ContentEndPx := ContentBottom(RootRi, 0, 0);
              if (ContentEndPx <= 0) or (ContentEndPx > TotalHeightPx) then
                ContentEndPx := TotalHeightPx;
            end;

            if ContentEndPx > ContentHeightPx then
            begin
              // Walk render tree to find safe break points
              if RootRi <> nil then
                CollectBreakCandidates(RootRi, Bottoms, LeafTops,
                  LeafBottoms, 0, 0);

              SortFloatList(Bottoms);
              ComputePageBreaks(Bottoms, LeafTops, LeafBottoms,
                ContentHeightPx, ContentEndPx, PageStarts);
            end
            else
              PageStarts.Add(0);

            // Render each page
            ClipRadius.Init;
            for PageIdx := 0 to PageStarts.Count - 1 do
            begin
              Canvas.BeginPage(PageW, PageH);
              PageStart := PageStarts[PageIdx];

              // Clip height: distance to next page start, or remaining content
              // Up to the next page: with whole-pixel page starts this may
              // be up to half a pixel more than the content height
              if PageIdx + 1 < PageStarts.Count then
                PageClipH := PageStarts[PageIdx + 1] - PageStart
              else
                PageClipH := Min(ContentHeightPx,
                  TotalHeightPx - PageStart);

              Canvas.SaveState;

              // Clip to content area
              ClipPos := TPixiePosition.Create(
                OriginX, OriginY,
                ContentWidthPx, PageClipH);
              Canvas.SetClipRect(ClipPos, ClipRadius);

              // Text that only touches the page is clipped away: kept out
              // of the text, it is not found twice, on two pages
              Canvas.SetTextBand(OriginY, OriginY + PageClipH);

              // Draw with offset: margin + page scroll
              Doc.Draw(0, OriginX, OriginY - PageStart, @ClipPos);

              Canvas.RestoreState;
              Canvas.EndPage;
            end;
          finally
            LeafBottoms.Free;
            LeafTops.Free;
            PageStarts.Free;
            Bottoms.Free;
          end;

          Canvas.EndPaint;
        finally
          Doc.Free;
        end;
      finally
        Container.Free;
      end;
    finally
      Canvas.Free;
    end;

    Writer.Write(Stream);
  finally
    Writer.Free;
    FontCache.Free;
  end;
end;

procedure TPixiePdfExport.SaveToFile(const Html: string;
  const FileName: string);
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(FileName, fmCreate);
  try
    SaveToStream(Html, Stream);
  finally
    Stream.Free;
  end;
end;

end.
