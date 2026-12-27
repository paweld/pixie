unit Pixie.RenderTable;

// Table layout — the table render item owns a table grid and implements
// the CSS table layout algorithm: column width distribution, row height
// calculation, cell placement, captions, and border collapse/separate.

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

interface

uses
  Math,
  Pixie.Types, Pixie.CssLength, Pixie.CssProperties, Pixie.Borders,
  Pixie.Element, Pixie.FormattingContext,
  Pixie.Container, Pixie.RenderItem, Pixie.Table;

type
  TPixieBorderArray = array of TPixieBorder;

  { TPixieRenderTable }
  TPixieRenderTable = class(TPixieRenderItem)
  protected
    FGrid: TPixieTableGrid;
    FBorderSpacingX: TPixiePixel;
    FBorderSpacingY: TPixiePixel;
    // border-collapse: borders of the grid line segments, painted by the
    // table; (ColsCount + 1) vertical ones per row, ColsCount horizontal
    // ones per line
    FVertBorders: TPixieBorderArray;
    FHorzBorders: TPixieBorderArray;
    procedure DrawCollapsedBorders(Hdc: PtrUInt; X, Y: TPixiePixel;
      Clip: PPixiePosition);
    function _Render(X, Y: TPixiePixel;
      const CbContext: TPixieContainingBlockContext;
      FmtCtx: TPixieFormattingContext;
      SecondPass: Boolean): TPixiePixel; override;
  public
    constructor Create(ASrcEl: TPixieElement); override;
    destructor Destroy; override;
    function Clone: TPixieRenderItem; override;
    function Init: TPixieRenderItem; override;
    procedure DrawChildren(Hdc: PtrUInt; X, Y: TPixiePixel;
      Clip: PPixiePosition; Flag: TPixieDrawFlag;
      ZIndex: Integer); override;
    function GetChildByPoint(X, Y, ClientX, ClientY: TPixiePixel;
      Flag: TPixieDrawFlag; ZIndex: Integer;
      Check: TPixieRenderItemCheckFunc): TPixieElement; override;
    function GetTextByPoint(X, Y: TPixiePixel): TPixieElement; override;
    function GetNearestTextByPoint(X, Y: TPixiePixel): TPixieElement; override;
    function GetDrawVerticalOffset: TPixiePixel; override;
    function GetDrawBottomOffset: TPixiePixel; override;
  end;

  { TPixieRenderTablePart — thead/tbody/tfoot }
  TPixieRenderTablePart = class(TPixieRenderItem)
  public
    constructor Create(ASrcEl: TPixieElement); override;
    function Clone: TPixieRenderItem; override;
  end;

  { TPixieRenderTableRow — tr }
  TPixieRenderTableRow = class(TPixieRenderItem)
  public
    constructor Create(ASrcEl: TPixieElement); override;
    function Clone: TPixieRenderItem; override;
    procedure GetInlineBoxes(Boxes: TPixiePositionVector); override;
  end;

implementation

uses
  SysUtils,
  Pixie.StringId, Pixie.Utils,
  Pixie.Document;

// Border conflict resolution (CSS 2.1, 17.6.2.1): True when A wins over B.
// Hidden wins, then the wider border, then the style; A wins other ties
function BorderWins(const A, B: TPixieBorder): Boolean;
const
  // none, hidden, dotted, dashed, solid, double, groove, ridge, inset, outset
  StyleRank: array[TPixieBorderStyle] of Integer = (0, 0, 5, 6, 7, 8, 2, 4, 1, 3);
begin
  if A.Style = bsHidden then Exit(True);
  if B.Style = bsHidden then Exit(False);
  Result := (A.Width > B.Width) or ((A.Width = B.Width) and
    (StyleRank[A.Style] >= StyleRank[B.Style]));
end;

function CollapsedBorder(const A, B: TPixieBorder): TPixieBorder;
begin
  if BorderWins(A, B) then
    Result := A
  else
    Result := B;
end;

function UsedBorderWidth(const B: TPixieBorder): TPixiePixel;
begin
  if B.Style in [bsNone, bsHidden] then
    Result := 0
  else
    Result := B.Width;
end;

type
  TPixieBordersArray = array of TPixieBorders;

// Borders of the columns on the edges of their cells: the borders of a <col>
// on all its sides, of a <colgroup> on the outer sides of its columns
procedure GetColumnBorders(TableEl: TPixieElement; ColsCount: Integer;
  var Cols: TPixieBordersArray);
var
  I, J, K, ColIdx, First, Span: Integer;
  Child, ColEl: TPixieElement;
  B: TPixieBorders;
  HasCols: Boolean;
begin
  SetLength(Cols, ColsCount);
  for K := 0 to ColsCount - 1 do
    Cols[K].Init;
  ColIdx := 0;
  for I := 0 to TableEl.Children.Count - 1 do
  begin
    Child := TableEl.Children[I];
    if Child.GetTag <> Ord(psid_colgroup) then
      Continue;

    First := ColIdx;
    HasCols := False;
    for J := 0 to Child.Children.Count - 1 do
    begin
      ColEl := Child.Children[J];
      if ColEl.GetTag <> Ord(psid_col) then
        Continue;
      HasCols := True;
      Span := StrToIntDef(ColEl.GetAttr('span', '1'), 1);
      if Span < 1 then
        Span := 1;
      B.Init;
      B.InitFromCss(ColEl.Css.CssBorders);
      for K := ColIdx to Min(ColIdx + Span, ColsCount) - 1 do
        Cols[K] := B;
      ColIdx := ColIdx + Span;
    end;
    if not HasCols then
    begin
      Span := StrToIntDef(Child.GetAttr('span', '1'), 1);
      if Span < 1 then
        Span := 1;
      ColIdx := ColIdx + Span;
    end;

    B.Init;
    B.InitFromCss(Child.Css.CssBorders);
    for K := First to Min(ColIdx, ColsCount) - 1 do
    begin
      if K = First then
        Cols[K].Left := CollapsedBorder(Cols[K].Left, B.Left);
      if K = ColIdx - 1 then
        Cols[K].Right := CollapsedBorder(Cols[K].Right, B.Right);
      Cols[K].Top := CollapsedBorder(Cols[K].Top, B.Top);
      Cols[K].Bottom := CollapsedBorder(Cols[K].Bottom, B.Bottom);
    end;
  end;
end;

// Borders of the rows on the edges of their cells: the borders of a <tr> on
// all its sides, of a row group on the outer sides of its rows
procedure GetRowBorders(Grid: TPixieTableGrid; var Rows: TPixieBordersArray);
var
  R: Integer;
  RowEl, Group: TPixieElement;
  B: TPixieBorders;

  function GroupOf(Idx: Integer): TPixieElement;
  begin
    Result := nil;
    if (Idx < 0) or (Idx >= Grid.RowsCount) or
       (Grid.GetRow(Idx).ElRow = nil) then
      Exit;
    Result := TPixieRenderItem(Grid.GetRow(Idx).ElRow).SrcEl.Parent;
    if (Result <> nil) and not (Result.Css.Display in [displayTableRowGroup,
       displayTableHeaderGroup, displayTableFooterGroup]) then
      Result := nil;
  end;

begin
  SetLength(Rows, Grid.RowsCount);
  for R := 0 to Grid.RowsCount - 1 do
  begin
    Rows[R].Init;
    if Grid.GetRow(R).ElRow = nil then
      Continue;
    RowEl := TPixieRenderItem(Grid.GetRow(R).ElRow).SrcEl;
    Rows[R].InitFromCss(RowEl.Css.CssBorders);

    Group := GroupOf(R);
    if Group = nil then
      Continue;
    B.Init;
    B.InitFromCss(Group.Css.CssBorders);
    Rows[R].Left := CollapsedBorder(Rows[R].Left, B.Left);
    Rows[R].Right := CollapsedBorder(Rows[R].Right, B.Right);
    if GroupOf(R - 1) <> Group then
      Rows[R].Top := CollapsedBorder(Rows[R].Top, B.Top);
    if GroupOf(R + 1) <> Group then
      Rows[R].Bottom := CollapsedBorder(Rows[R].Bottom, B.Bottom);
  end;
end;

// border-collapse (CSS 2.1, 17.6.2): the borders of the cells, rows, row
// groups, columns, column groups and the table conflict on each segment of
// the grid lines, a segment being one row or one column long. The winning
// border is painted once, centered on the line, by the table
// (DrawCollapsedBorders). On ties a cell wins over a row, a row over a
// column, a column over the table, and the left or upper element over the
// other. A cell's box holds half of the widest segment on each of its sides,
// the table's box half of the widest segment along each of its edges
procedure ResolveCollapsedBorders(Table: TPixieRenderTable;
  Grid: TPixieTableGrid);
var
  ColsCount, RowsCount, C, R, I, J, Last, LastRow, A, B: Integer;
  PC: PPixieTableCell;
  Cell: TPixieRenderItem;
  Rows, Cols, Cells: TPixieBordersArray;
  Owner: array of Integer;
  Tb, None: TPixieBorders;
  Bdr: TPixieBorder;
  CellHalf, Half: TPixieMargins;
begin
  ColsCount := Grid.ColsCount;
  RowsCount := Grid.RowsCount;
  if (ColsCount = 0) or (RowsCount = 0) then Exit;
  GetRowBorders(Grid, Rows);
  GetColumnBorders(Table.SrcEl, ColsCount, Cols);
  Tb.Init;
  Tb.InitFromCss(Table.Css.CssBorders);
  None.Init;

  // Owner: the slot where the cell covering a slot starts, -1 if none
  SetLength(Owner, ColsCount * RowsCount);
  SetLength(Cells, ColsCount * RowsCount);
  for I := 0 to High(Owner) do
    Owner[I] := -1;
  for R := 0 to RowsCount - 1 do
    for C := 0 to ColsCount - 1 do
    begin
      PC := Grid.GetCell(C, R);
      if PC^.El = nil then Continue;
      Cells[R * ColsCount + C].Init;
      Cells[R * ColsCount + C].InitFromCss(
        TPixieRenderItem(PC^.El).Css.CssBorders);
      for J := R to Min(R + PC^.Rowspan, RowsCount) - 1 do
        for I := C to Min(C + PC^.Colspan, ColsCount) - 1 do
          Owner[J * ColsCount + I] := R * ColsCount + C;
    end;

  // Vertical segments: line I, row R; A is the cell on the left, B the one
  // on the right
  SetLength(Table.FVertBorders, (ColsCount + 1) * RowsCount);
  for R := 0 to RowsCount - 1 do
    for I := 0 to ColsCount do
    begin
      A := -1;
      B := -1;
      if I > 0 then A := Owner[R * ColsCount + I - 1];
      if I < ColsCount then B := Owner[R * ColsCount + I];
      Bdr.Init;
      if A <> B then
      begin
        if A >= 0 then Bdr := CollapsedBorder(Bdr, Cells[A].Right);
        if B >= 0 then Bdr := CollapsedBorder(Bdr, Cells[B].Left);
        if I = 0 then Bdr := CollapsedBorder(Bdr, Rows[R].Left);
        if I = ColsCount then Bdr := CollapsedBorder(Bdr, Rows[R].Right);
        if I > 0 then Bdr := CollapsedBorder(Bdr, Cols[I - 1].Right);
        if I < ColsCount then Bdr := CollapsedBorder(Bdr, Cols[I].Left);
        if I = 0 then Bdr := CollapsedBorder(Bdr, Tb.Left);
        if I = ColsCount then Bdr := CollapsedBorder(Bdr, Tb.Right);
      end;
      Table.FVertBorders[R * (ColsCount + 1) + I] := Bdr;
    end;

  // Horizontal segments: line J, column C; A is the cell above, B the one
  // below
  SetLength(Table.FHorzBorders, ColsCount * (RowsCount + 1));
  for J := 0 to RowsCount do
    for C := 0 to ColsCount - 1 do
    begin
      A := -1;
      B := -1;
      if J > 0 then A := Owner[(J - 1) * ColsCount + C];
      if J < RowsCount then B := Owner[J * ColsCount + C];
      Bdr.Init;
      if A <> B then
      begin
        if A >= 0 then Bdr := CollapsedBorder(Bdr, Cells[A].Bottom);
        if B >= 0 then Bdr := CollapsedBorder(Bdr, Cells[B].Top);
        if J > 0 then Bdr := CollapsedBorder(Bdr, Rows[J - 1].Bottom);
        if J < RowsCount then Bdr := CollapsedBorder(Bdr, Rows[J].Top);
        if J = 0 then Bdr := CollapsedBorder(Bdr, Cols[C].Top);
        if J = RowsCount then Bdr := CollapsedBorder(Bdr, Cols[C].Bottom);
        if J = 0 then Bdr := CollapsedBorder(Bdr, Tb.Top);
        if J = RowsCount then Bdr := CollapsedBorder(Bdr, Tb.Bottom);
      end;
      Table.FHorzBorders[J * ColsCount + C] := Bdr;
    end;

  for R := 0 to RowsCount - 1 do
    for C := 0 to ColsCount - 1 do
    begin
      PC := Grid.GetCell(C, R);
      if PC^.El = nil then Continue;
      Cell := TPixieRenderItem(PC^.El);
      Last := Min(C + PC^.Colspan, ColsCount) - 1;
      LastRow := Min(R + PC^.Rowspan, RowsCount) - 1;
      CellHalf.Init;
      for J := R to LastRow do
      begin
        CellHalf.Left := Max(CellHalf.Left, UsedBorderWidth(
          Table.FVertBorders[J * (ColsCount + 1) + C]) / 2);
        CellHalf.Right := Max(CellHalf.Right, UsedBorderWidth(
          Table.FVertBorders[J * (ColsCount + 1) + Last + 1]) / 2);
      end;
      for I := C to Last do
      begin
        CellHalf.Top := Max(CellHalf.Top, UsedBorderWidth(
          Table.FHorzBorders[R * ColsCount + I]) / 2);
        CellHalf.Bottom := Max(CellHalf.Bottom, UsedBorderWidth(
          Table.FHorzBorders[(LastRow + 1) * ColsCount + I]) / 2);
      end;
      if Cell.FHalfBorders = nil then
        New(Cell.FHalfBorders);
      Cell.FHalfBorders^ := CellHalf;
      Cell.FBorders := CellHalf;
      if Cell.FCollapsedBorders = nil then
        New(Cell.FCollapsedBorders);
      Cell.FCollapsedBorders^ := None;
    end;

  Half.Init;
  for R := 0 to RowsCount - 1 do
  begin
    Half.Left := Max(Half.Left,
      UsedBorderWidth(Table.FVertBorders[R * (ColsCount + 1)]) / 2);
    Half.Right := Max(Half.Right, UsedBorderWidth(
      Table.FVertBorders[R * (ColsCount + 1) + ColsCount]) / 2);
  end;
  for C := 0 to ColsCount - 1 do
  begin
    Half.Top := Max(Half.Top, UsedBorderWidth(Table.FHorzBorders[C]) / 2);
    Half.Bottom := Max(Half.Bottom, UsedBorderWidth(
      Table.FHorzBorders[RowsCount * ColsCount + C]) / 2);
  end;
  if Table.FCollapsedBorders = nil then
    New(Table.FCollapsedBorders);
  Table.FCollapsedBorders^ := None;
  if Table.FHalfBorders = nil then
    New(Table.FHalfBorders);
  Table.FHalfBorders^ := Half;
  Table.FBorders := Half;
end;

// Width added to a CSS width of a cell to get its box width
function CellWidthOffset(Cell: PPixieTableCell): TPixiePixel;
begin
  if TPixieRenderItem(Cell^.El).Css.BoxSizing <> bxBorderBox then
    Result := TPixieRenderItem(Cell^.El).ContentOffsetWidth
  else
    Result := 0;
end;

// min-width/max-width of a cell (lengths only) limit its min and max widths;
// max-width first, so min-width wins a conflict (CSS 2.1, 10.4)
procedure ApplyCellMinMaxWidth(Cell: PPixieTableCell; CbWidth: TPixiePixel);
var
  El: TPixieRenderItem;
  Offset, W: TPixiePixel;
begin
  El := TPixieRenderItem(Cell^.El);
  Offset := CellWidthOffset(Cell);
  if (not El.Css.CssMaxWidth.IsPredefined) and
     (El.Css.CssMaxWidth.Units <> cssUnitsPercentage) then
  begin
    W := El.Css.CssMaxWidth.CalcPercent(CbWidth) + Offset;
    Cell^.MinWidth := Min(Cell^.MinWidth, W);
    Cell^.MaxWidth := Min(Cell^.MaxWidth, W);
  end;
  if (not El.Css.CssMinWidth.IsPredefined) and
     (El.Css.CssMinWidth.Units <> cssUnitsPercentage) then
  begin
    W := El.Css.CssMinWidth.CalcPercent(CbWidth) + Offset;
    Cell^.MinWidth := Max(Cell^.MinWidth, W);
    Cell^.MaxWidth := Max(Cell^.MaxWidth, W);
  end;
end;

// Padding and borders added to a column width in fixed layout: a spanning
// cell's are divided over its columns, none for its percentage width
function FixedWidthOffset(Grid: TPixieTableGrid; Col: Integer): TPixiePixel;
var
  Cell: PPixieTableCell;
begin
  Result := 0;
  Cell := Grid.GetColumn(Col).FixedCell;
  // a <col> width is the border-box width of the column's cells
  if Cell = nil then
    Exit;
  if Cell^.Colspan <= 1 then
    Result := CellWidthOffset(Cell)
  else if Cell^.CssWidth.Units <> cssUnitsPercentage then
    Result := CellWidthOffset(Cell) / Cell^.Colspan;
end;

// Width of a <col> or <colgroup>: its CSS width, else its width attribute
function ColElWidth(El: TPixieElement): TPixieCssLength;
var
  Code: Integer;
  WidthStr, Trimmed: string;
  X: Single;
  IsPct: Boolean;
begin
  Result := El.Css.CssWidth;
  if not Result.IsPredefined then
    Exit;
  WidthStr := El.GetAttr('width');
  if WidthStr = '' then
    Exit;
  Trimmed := PixieTrim(WidthStr);
  IsPct := False;
  if (Trimmed <> '') and (Trimmed[Length(Trimmed)] = '%') then
  begin
    IsPct := True;
    Trimmed := Copy(Trimmed, 1, Length(Trimmed) - 1);
  end;
  Trimmed := PixieExtractFloat(Trimmed);
  System.Val(Trimmed, X, Code);
  if Code = 0 then
  begin
    if IsPct then
      Result := TPixieCssLength.Create(X, cssUnitsPercentage)
    else
      Result := TPixieCssLength.Create(X, cssUnitsPx);
  end;
end;

procedure ApplyColWidths(TableEl: TPixieElement; Grid: TPixieTableGrid);
var
  I, J, K, ColIdx, Span: Integer;
  Child, ColEl: TPixieElement;
  GroupLen: TPixieCssLength;
  HasCols: Boolean;

  procedure SetWidth(const Len: TPixieCssLength);
  var
    K: Integer;
    ColP: PPixieTableColumn;
  begin
    if Len.IsPredefined then
      Exit;
    for K := ColIdx to ColIdx + Span - 1 do
      if K < Grid.ColsCount then
      begin
        ColP := Grid.GetColumnPtr(K);
        ColP^.ColCssWidth := Len;
        if ColP^.CssWidth.IsPredefined then
        begin
          ColP^.CssWidth := Len;
          ColP^.CssWidthOfCol := True;
        end;
        // a column width wins over cells in fixed layout
        ColP^.FixedCssWidth := Len;
        ColP^.FixedCell := nil;
      end;
  end;

begin
  ColIdx := 0;
  for I := 0 to TableEl.Children.Count - 1 do
  begin
    Child := TableEl.Children[I];
    if Child.GetTag <> Ord(psid_colgroup) then
      Continue;

    // a <colgroup> width applies to each of its columns
    GroupLen := ColElWidth(Child);
    HasCols := False;
    for J := 0 to Child.Children.Count - 1 do
    begin
      ColEl := Child.Children[J];
      if ColEl.GetTag <> Ord(psid_col) then
        Continue;
      HasCols := True;

      Span := StrToIntDef(ColEl.GetAttr('span', '1'), 1);
      if Span < 1 then
        Span := 1;

      if not ColElWidth(ColEl).IsPredefined then
        SetWidth(ColElWidth(ColEl))
      else
        SetWidth(GroupLen);
      for K := ColIdx to Min(ColIdx + Span, Grid.ColsCount) - 1 do
        Grid.GetColumnPtr(K)^.ColCssMinWidth := ColEl.Css.CssMinWidth;

      ColIdx := ColIdx + Span;
    end;

    // a <colgroup> without <col> children spans its own columns
    if not HasCols then
    begin
      Span := StrToIntDef(Child.GetAttr('span', '1'), 1);
      if Span < 1 then
        Span := 1;
      SetWidth(GroupLen);
      ColIdx := ColIdx + Span;
    end;
  end;
end;

{ TPixieRenderTable }

constructor TPixieRenderTable.Create(ASrcEl: TPixieElement);
begin
  inherited Create(ASrcEl);
  FGrid := nil;
  FBorderSpacingX := 0;
  FBorderSpacingY := 0;
end;

destructor TPixieRenderTable.Destroy;
begin
  FGrid.Free;
  inherited;
end;

function TPixieRenderTable.Clone: TPixieRenderItem;
begin
  Result := TPixieRenderTable.Create(FElement);
end;

function TPixieRenderTable.Init: TPixieRenderItem;
var
  I: Integer;
  El, NewChild: TPixieRenderItem;
  Fm: TPixieFontMetrics;
  Doc: TPixieDocument;

  procedure ProcessCell(Row: TPixieRenderItem; CellIdx: Integer);
  var
    C, NC: TPixieRenderItem;
    Cs, Rs: Integer;
  begin
    C := Row.FChildren[CellIdx];
    NC := C.Init;
    if NC <> C then
    begin
      Row.FChildren.OwnsObjects := False;
      Row.FChildren[CellIdx] := NC;
      Row.FChildren.OwnsObjects := True;
      C.Free;
      C := NC;
    end;
    Cs := StrToIntDef(C.SrcEl.GetAttr('colspan', '1'), 1);
    Rs := StrToIntDef(C.SrcEl.GetAttr('rowspan', '1'), 1);
    FGrid.AddCell(C, Cs, Rs, C.SrcEl.Css.CssWidth, C.SrcEl.Css.CssHeight);
  end;

  procedure ProcessRow(Row: TPixieRenderItem);
  var
    Idx: Integer;
  begin
    FGrid.BeginRow(Row, Row.SrcEl.Css.CssHeight);
    for Idx := 0 to Row.FChildren.Count - 1 do
    begin
      if Row.FChildren[Idx].SrcEl.Css.Display = displayTableCell then
        ProcessCell(Row, Idx);
    end;
  end;

  procedure ProcessSection(Section: TPixieRenderItem);
  var
    Idx: Integer;
  begin
    for Idx := 0 to Section.FChildren.Count - 1 do
    begin
      if Section.FChildren[Idx].SrcEl.Css.Display = displayTableRow then
        ProcessRow(Section.FChildren[Idx]);
    end;
  end;

begin
  FGrid := TPixieTableGrid.Create;

  // Pass 1: thead sections
  for I := 0 to FChildren.Count - 1 do
    if FChildren[I].SrcEl.Css.Display = displayTableHeaderGroup then
      ProcessSection(FChildren[I]);

  // Pass 2: tbody sections, bare rows, and captions
  for I := 0 to FChildren.Count - 1 do
  begin
    El := FChildren[I];
    if El.SrcEl.Css.Display = displayTableRowGroup then
      ProcessSection(El)
    else if El.SrcEl.Css.Display = displayTableRow then
      ProcessRow(El)
    else if El.SrcEl.Css.Display = displayTableCaption then
    begin
      NewChild := El.Init;
      if NewChild <> El then
      begin
        FChildren.OwnsObjects := False;
        FChildren[I] := NewChild;
        FChildren.OwnsObjects := True;
        El.Free;
      end;
      FGrid.GetCaptions.Add(NewChild);
    end;
  end;

  // Pass 3: tfoot sections
  for I := 0 to FChildren.Count - 1 do
    if FChildren[I].SrcEl.Css.Display = displayTableFooterGroup then
      ProcessSection(FChildren[I]);

  FGrid.Finish;

  // Apply <col> width attributes to grid columns
  ApplyColWidths(SrcEl, FGrid);

  // Compute border spacing
  if SrcEl.Css.BorderCollapse = bcSeparate then
  begin
    Fm := Css.FontMetrics;
    Assert(SrcEl.GetDocument is TPixieDocument);
    Doc := TPixieDocument(SrcEl.GetDocument);
    FBorderSpacingX := Doc.ToPixels(SrcEl.Css.CssBorderSpacingX, Fm, 0);
    FBorderSpacingY := Doc.ToPixels(SrcEl.Css.CssBorderSpacingY, Fm, 0);
    FVertBorders := nil;
    FHorzBorders := nil;
  end
  else
  begin
    FBorderSpacingX := 0;
    FBorderSpacingY := 0;
    ResolveCollapsedBorders(Self, FGrid);
  end;

  SrcEl.AddRender(Self);
  Result := Self;
end;

// --- _Render ---

function TPixieRenderTable._Render(X, Y: TPixiePixel;
  const CbContext: TPixieContainingBlockContext;
  FmtCtx: TPixieFormattingContext;
  SecondPass: Boolean): TPixiePixel;
var
  SelfSize: TPixieContainingBlockContext;
  TableWidthSpacing: TPixiePixel;
  Col, Row: Integer;
  Cell: PPixieTableCell;
  CellWidth: TPixiePixel;
  CellCssWidth, ColCssWidth, ColMinWidth: TPixieCssLength;
  SpanCol, SpanRow: Integer;
  MinTotalWidth, MaxTotalWidth, Gap: TPixiePixel;
  TableWidth, MinTableWidth, MaxTableWidth: TPixiePixel;
  RowSpanFound, FixedLayout: Boolean;
  H: TPixiePixel;
  TableHeightSpacing: TPixiePixel;
  BlockHeight, MinHeight, MinimumTableHeight: TPixiePixel;
  TableHeight: TPixiePixel;
  TopCaptions, BottomCaptions: TPixiePixel;
  I: Integer;
  Caption: TPixieRenderItem;
  ColRec: TPixieTableColumn;
  RowRec: TPixieTableRow;
  RowTopY, RowWidth, CellMinH: TPixiePixel;
  J: Integer;
  Part, FirstTr, LastTr: TPixieRenderItem;
begin
  if FGrid = nil then
    Exit(0);

  SelfSize := CalculateContainingBlockContext(CbContext);
  // a table with an auto width uses the auto layout
  FixedLayout := (SrcEl.Css.TableLayout = tlFixed) and
    (SelfSize.Width.ValueType <> cbcAuto);
  // shares of percentages of spanning cells are calculated again below
  FGrid.ClearSpanPercents;

  // Calculate table horizontal spacing
  TableWidthSpacing := 0;
  if SrcEl.Css.BorderCollapse = bcSeparate then
    TableWidthSpacing := FBorderSpacingX * (FGrid.ColsCount + 1);

  // Calculate min/max cell widths
  if (FGrid.ColsCount = 1) and (SelfSize.Width.ValueType <> cbcAuto) then
  begin
    for Row := 0 to FGrid.RowsCount - 1 do
    begin
      Cell := FGrid.GetCell(0, Row);
      if (Cell <> nil) and (Cell^.El <> nil) then
      begin
        Assert(TObject(Cell^.El) is TPixieRenderItem);
        Cell^.MinWidth := TPixieRenderItem(Cell^.El).Render(0, 0,
          SelfSize.NewWidth(SelfSize.RenderWidth.Value - TableWidthSpacing), FmtCtx);
        Cell^.MaxWidth := Cell^.MinWidth;
        TPixieRenderItem(Cell^.El).FPos.Width :=
          Cell^.MinWidth - TPixieRenderItem(Cell^.El).ContentOffsetLeft -
          TPixieRenderItem(Cell^.El).ContentOffsetRight;
      end;
    end;
  end
  else
  begin
    for Row := 0 to FGrid.RowsCount - 1 do
    begin
      for Col := 0 to FGrid.ColsCount - 1 do
      begin
        Cell := FGrid.GetCell(Col, Row);
        if (Cell <> nil) and (Cell^.El <> nil) then
        begin
          // a spanning cell has its own width, not the column's; the
          // width of a <col> is a border-box width of the column's cells
          ColCssWidth.SetPredef(0);
          if Cell^.Colspan > 1 then
            CellCssWidth := Cell^.CssWidth
          else
          begin
            CellCssWidth := FGrid.GetColumn(Col).CssWidth;
            ColCssWidth := FGrid.GetColumn(Col).ColCssWidth;
            if ColCssWidth.Units = cssUnitsPercentage then
              ColCssWidth.SetPredef(0);
            if FGrid.GetColumn(Col).CssWidthOfCol then
              CellCssWidth.SetPredef(0);
          end;
          if CellCssWidth.Units = cssUnitsPercentage then
            CellCssWidth.SetPredef(0);
          if (not CellCssWidth.IsPredefined) or
             (not ColCssWidth.IsPredefined) then
          begin
            if not CellCssWidth.IsPredefined then
              CellWidth := CellCssWidth.CalcPercent(SelfSize.Width.Value)
            else
              CellWidth := ColCssWidth.Val;
            H := TPixieRenderItem(Cell^.El).Render(0, 0,
              SelfSize.NewWidth(CellWidth), FmtCtx);
            // CSS width is the content width (CSS 2.1, 17.5.2)
            if not CellCssWidth.IsPredefined then
              CellWidth := CellWidth + CellWidthOffset(Cell)
            else
              CellWidth := 0;
            if not ColCssWidth.IsPredefined then
              CellWidth := Max(CellWidth, ColCssWidth.Val);
            Cell^.MinWidth := Max(CellWidth, H);
            Cell^.MaxWidth := Cell^.MinWidth;
            TPixieRenderItem(Cell^.El).FPos.Width :=
              Cell^.MinWidth - TPixieRenderItem(Cell^.El).ContentOffsetLeft -
              TPixieRenderItem(Cell^.El).ContentOffsetRight;
          end
          else
          begin
            // Min content width
            Cell^.MinWidth := TPixieRenderItem(Cell^.El).Render(0, 0,
              SelfSize.NewWidth(TPixieRenderItem(Cell^.El).ContentOffsetWidth,
                SizeModeContent), FmtCtx);
            // Max content width
            Cell^.MaxWidth := TPixieRenderItem(Cell^.El).Render(0, 0,
              SelfSize.NewWidth(SelfSize.RenderWidth.Value - TableWidthSpacing,
                SizeModeContent), FmtCtx);
          end;
          ApplyCellMinMaxWidth(Cell, SelfSize.Width.Value);
          // min-width of a <col> is a border-box min width of its cells
          ColMinWidth := FGrid.GetColumn(Col).ColCssMinWidth;
          if (Cell^.Colspan <= 1) and (not ColMinWidth.IsPredefined) and
             (ColMinWidth.Units <> cssUnitsPercentage) then
          begin
            Cell^.MinWidth := Max(Cell^.MinWidth, ColMinWidth.Val);
            Cell^.MaxWidth := Max(Cell^.MaxWidth, ColMinWidth.Val);
          end;
        end;
      end;
    end;
  end;

  // Per-column min/max from single-span cells
  for Col := 0 to FGrid.ColsCount - 1 do
  begin
    ColRec := FGrid.GetColumn(Col);
    ColRec.MaxWidth := 0;
    ColRec.MinWidth := 0;
    ColRec.CssWidthOffset := 0;
    for Row := 0 to FGrid.RowsCount - 1 do
    begin
      Cell := FGrid.GetCell(Col, Row);
      if (Cell <> nil) and (Cell^.El <> nil) and (Cell^.Colspan <= 1) then
      begin
        ColRec.MaxWidth := Max(ColRec.MaxWidth, Cell^.MaxWidth);
        ColRec.MinWidth := Max(ColRec.MinWidth, Cell^.MinWidth);
        if TPixieRenderItem(Cell^.El).Css.BoxSizing <> bxBorderBox then
          ColRec.CssWidthOffset := Max(ColRec.CssWidthOffset,
            TPixieRenderItem(Cell^.El).ContentOffsetWidth);
      end;
    end;
    if FixedLayout then
      ColRec.CssWidthOffset := FixedWidthOffset(FGrid, Col);
    FGrid.SetColumn(Col, ColRec);
  end;

  // Colspan distribution
  for Col := 0 to FGrid.ColsCount - 1 do
  begin
    for Row := 0 to FGrid.RowsCount - 1 do
    begin
      Cell := FGrid.GetCell(Col, Row);
      if (Cell <> nil) and (Cell^.El <> nil) and (Cell^.Colspan > 1) then
      begin
        if (not Cell^.CssWidth.IsPredefined) and
           (Cell^.CssWidth.Units = cssUnitsPercentage) then
          FGrid.DistributePercent(Cell^.CssWidth.Val, Col,
            Min(Col + Cell^.Colspan, FGrid.ColsCount) - 1);
        MaxTotalWidth := FGrid.GetColumn(Col).MaxWidth;
        MinTotalWidth := FGrid.GetColumn(Col).MinWidth;
        for I := Col + 1 to Col + Cell^.Colspan - 1 do
        begin
          if I < FGrid.ColsCount then
          begin
            // spacing between the spanned columns is in the cell width
            Gap := FBorderSpacingX;
            MaxTotalWidth := MaxTotalWidth + FGrid.GetColumn(I).MaxWidth + Gap;
            MinTotalWidth := MinTotalWidth + FGrid.GetColumn(I).MinWidth + Gap;
          end;
        end;
        if MinTotalWidth < Cell^.MinWidth then
          FGrid.DistributeMinWidth(Cell^.MinWidth - MinTotalWidth,
            Col, Col + Cell^.Colspan - 1);
        if MaxTotalWidth < Cell^.MaxWidth then
          FGrid.DistributeMaxWidth(Cell^.MaxWidth - MaxTotalWidth,
            Col, Col + Cell^.Colspan - 1);
      end;
    end;
  end;

  // Calculate table width
  TableWidth := 0;
  MinTableWidth := 0;
  MaxTableWidth := 0;

  if SelfSize.Width.ValueType = cbcAbsolute then
    TableWidth := FGrid.CalcTableWidth(
      SelfSize.RenderWidth.Value - TableWidthSpacing, False, FixedLayout,
      MinTableWidth, MaxTableWidth)
  else
    TableWidth := FGrid.CalcTableWidth(
      SelfSize.RenderWidth.Value - TableWidthSpacing,
      SelfSize.Width.ValueType = cbcAuto, FixedLayout,
      MinTableWidth, MaxTableWidth);

  MinTableWidth := MinTableWidth + TableWidthSpacing;
  MaxTableWidth := MaxTableWidth + TableWidthSpacing;
  TableWidth := TableWidth + TableWidthSpacing;
  TableWidth := FGrid.CalcHorizontalPositions(FBorderSpacingX, TableWidth);

  RowSpanFound := False;

  // Render cells with computed width
  for Row := 0 to FGrid.RowsCount - 1 do
  begin
    RowRec := FGrid.GetRow(Row);
    RowRec.Height := 0;
    FGrid.SetRow(Row, RowRec);

    for Col := 0 to FGrid.ColsCount - 1 do
    begin
      Cell := FGrid.GetCell(Col, Row);
      if (Cell <> nil) and (Cell^.El <> nil) then
      begin
        SpanCol := Col + Cell^.Colspan - 1;
        if SpanCol >= FGrid.ColsCount then
          SpanCol := FGrid.ColsCount - 1;
        CellWidth := FGrid.GetColumn(SpanCol).Right - FGrid.GetColumn(Col).Left;

        TPixieRenderItem(Cell^.El).Render(FGrid.GetColumn(Col).Left, 0,
          SelfSize.NewWidth(CellWidth), FmtCtx, True);
        TPixieRenderItem(Cell^.El).FPos.Width :=
          CellWidth - TPixieRenderItem(Cell^.El).ContentOffsetLeft -
          TPixieRenderItem(Cell^.El).ContentOffsetRight;

        // Apply cell CSS height as minimum (border-box equivalent,
        // because cell placement subtracts ContentOffset from Row.Height)
        CellMinH := 0;
        if (not Cell^.CssHeight.IsPredefined) and
           (Cell^.CssHeight.Units <> cssUnitsPercentage) then
        begin
          CellMinH := Cell^.CssHeight.Val;
          // In quirks mode, height on table cells acts as border-box
          // (includes padding); in standards mode, add padding+border
          if (TPixieDocument(SrcEl.GetDocument).Mode <> dmQuirks) and
             (TPixieRenderItem(Cell^.El).Css.BoxSizing <> bxBorderBox) then
            CellMinH := CellMinH +
              TPixieRenderItem(Cell^.El).ContentOffsetHeight;
        end;

        if Cell^.Rowspan <= 1 then
        begin
          RowRec := FGrid.GetRow(Row);
          RowRec.Height := Max(RowRec.Height,
            Max(TPixieRenderItem(Cell^.El).Height, CellMinH));
          FGrid.SetRow(Row, RowRec);
        end
        else
          RowSpanFound := True;
      end;
    end;
  end;

  // Handle rowspan heights
  if RowSpanFound then
  begin
    for Col := 0 to FGrid.ColsCount - 1 do
    begin
      for Row := 0 to FGrid.RowsCount - 1 do
      begin
        Cell := FGrid.GetCell(Col, Row);
        if (Cell <> nil) and (Cell^.El <> nil) then
        begin
          SpanRow := Row + Cell^.Rowspan - 1;
          if SpanRow >= FGrid.RowsCount then
            SpanRow := FGrid.RowsCount - 1;
          if SpanRow <> Row then
          begin
            H := 0;
            for I := Row to SpanRow do
              H := H + FGrid.GetRow(I).Height;
            if H < TPixieRenderItem(Cell^.El).Height then
            begin
              RowRec := FGrid.GetRow(SpanRow);
              RowRec.Height := RowRec.Height +
                TPixieRenderItem(Cell^.El).Height - H;
              FGrid.SetRow(SpanRow, RowRec);
            end;
          end;
        end;
      end;
    end;
  end;

  // Vertical spacing
  TableHeightSpacing := 0;
  if SrcEl.Css.BorderCollapse = bcSeparate then
    TableHeightSpacing := FBorderSpacingY * (FGrid.RowsCount + 1);

  // Calculate block height
  BlockHeight := 0;
  if (SelfSize.Height.ValueType <> cbcAuto) and (SelfSize.Height.Value > 0) then
    BlockHeight := SelfSize.Height.Value - (FPadding.Height + FBorders.Height);

  // Calculate minimum height
  MinHeight := 0;
  if (not SrcEl.Css.CssMinHeight.IsPredefined) and
     (SrcEl.Css.CssMinHeight.Units = cssUnitsPercentage) then
    MinHeight := SrcEl.Css.CssMinHeight.CalcPercent(CbContext.Height.Value)
  else
    MinHeight := SrcEl.Css.CssMinHeight.Val;

  MinimumTableHeight := Max(BlockHeight, MinHeight);

  FGrid.CalcRowsHeight(MinimumTableHeight - TableHeightSpacing, FBorderSpacingY);
  FGrid.CalcVerticalPositions(FBorderSpacingY);

  TableHeight := 0;

  // Place cells vertically
  for Col := 0 to FGrid.ColsCount - 1 do
  begin
    for Row := 0 to FGrid.RowsCount - 1 do
    begin
      Cell := FGrid.GetCell(Col, Row);
      if (Cell <> nil) and (Cell^.El <> nil) then
      begin
        SpanRow := Row + Cell^.Rowspan - 1;
        if SpanRow >= FGrid.RowsCount then
          SpanRow := FGrid.RowsCount - 1;
        TPixieRenderItem(Cell^.El).FPos.Y :=
          FGrid.GetRow(Row).Top + TPixieRenderItem(Cell^.El).ContentOffsetTop;
        TPixieRenderItem(Cell^.El).FPos.Height :=
          FGrid.GetRow(SpanRow).Bottom - FGrid.GetRow(Row).Top -
          TPixieRenderItem(Cell^.El).ContentOffsetTop -
          TPixieRenderItem(Cell^.El).ContentOffsetBottom;
        TableHeight := Max(TableHeight, FGrid.GetRow(SpanRow).Bottom);
        TPixieRenderItem(Cell^.El).ApplyVerticalAlign;
      end;
    end;
  end;

  if SrcEl.Css.BorderCollapse = bcSeparate then
    TableHeight := TableHeight + FBorderSpacingY;

  // Render captions
  TopCaptions := -BorderTop;
  for I := 0 to FGrid.GetCaptions.Count - 1 do
  begin
    Assert(TObject(FGrid.GetCaptions[I]) is TPixieRenderItem);
    Caption := TPixieRenderItem(FGrid.GetCaptions[I]);
    if Caption.Css.CaptionSide = csTop then
    begin
      Caption.Render(-BorderLeft, TopCaptions,
        SelfSize.NewWidth(TableWidth + BorderLeft + BorderRight), FmtCtx);
      TopCaptions := TopCaptions + Caption.Height;
    end;
  end;

  if TopCaptions <> 0 then
  begin
    TopCaptions := TopCaptions + BorderTop;
    FGrid.TopCaptionsHeight := TopCaptions;

    // Move cells down
    for Row := 0 to FGrid.RowsCount - 1 do
    begin
      RowRec := FGrid.GetRow(Row);
      if RowRec.ElRow <> nil then
      begin
        Assert(TObject(RowRec.ElRow) is TPixieRenderItem);
        TPixieRenderItem(RowRec.ElRow).FPos.Y :=
          TPixieRenderItem(RowRec.ElRow).FPos.Y + TopCaptions;
      end;
      for Col := 0 to FGrid.ColsCount - 1 do
      begin
        Cell := FGrid.GetCell(Col, Row);
        if (Cell <> nil) and (Cell^.El <> nil) then
          TPixieRenderItem(Cell^.El).FPos.Y :=
            TPixieRenderItem(Cell^.El).FPos.Y + TopCaptions;
      end;
    end;
  end;

  BottomCaptions := 0;
  for I := 0 to FGrid.GetCaptions.Count - 1 do
  begin
    Caption := TPixieRenderItem(FGrid.GetCaptions[I]);
    if Caption.Css.CaptionSide = csBottom then
    begin
      Caption.Render(-BorderLeft,
        TableHeight + TopCaptions + BottomCaptions,
        SelfSize.NewWidth(TableWidth + BorderLeft + BorderRight), FmtCtx);
      BottomCaptions := BottomCaptions + Caption.Height;
    end;
  end;
  FGrid.BottomCaptionsHeight := BottomCaptions;

  // Position tr render items (FPos relative to table content area)
  if (FGrid.ColsCount > 0) and (FGrid.RowsCount > 0) then
  begin
    if SrcEl.Css.BorderCollapse = bcSeparate then
    begin
      // In separate mode, rows are inset by border-spacing from the table edge.
      // Use grid positions which already account for border-spacing.
      RowWidth := FGrid.GetColumn(FGrid.ColsCount - 1).Right -
        FGrid.GetColumn(0).Left;
      for Row := 0 to FGrid.RowsCount - 1 do
      begin
        RowRec := FGrid.GetRow(Row);
        if RowRec.ElRow <> nil then
        begin
          TPixieRenderItem(RowRec.ElRow).FPos.X := FBorderSpacingX;
          TPixieRenderItem(RowRec.ElRow).FPos.Y := TopCaptions + RowRec.Top;
          TPixieRenderItem(RowRec.ElRow).FPos.Width := RowWidth;
          TPixieRenderItem(RowRec.ElRow).FPos.Height := RowRec.Height;
        end;
      end;
    end
    else
    begin
      // Collapsed mode: sum of column widths, stacked from top
      RowWidth := 0;
      for Col := 0 to FGrid.ColsCount - 1 do
        RowWidth := RowWidth + FGrid.GetColumn(Col).Width;
      RowTopY := TopCaptions;
      for Row := 0 to FGrid.RowsCount - 1 do
      begin
        RowRec := FGrid.GetRow(Row);
        if RowRec.ElRow <> nil then
        begin
          TPixieRenderItem(RowRec.ElRow).FPos.X := 0;
          TPixieRenderItem(RowRec.ElRow).FPos.Y := RowTopY;
          TPixieRenderItem(RowRec.ElRow).FPos.Width := RowWidth;
          TPixieRenderItem(RowRec.ElRow).FPos.Height := RowRec.Height;
        end;
        RowTopY := RowTopY + RowRec.Height;
      end;
    end;
  end;

  // Position tbody/thead/tfoot render items from their child tr rows
  for I := 0 to FChildren.Count - 1 do
  begin
    Part := FChildren[I];
    if Part.SrcEl.Css.Display in [displayTableRowGroup,
       displayTableHeaderGroup, displayTableFooterGroup] then
    begin
      // Find first and last tr children (skip non-row children like text nodes)
      FirstTr := nil;
      LastTr := nil;
      for J := 0 to Part.GetChildren.Count - 1 do
      begin
        if Part.GetChildren[J].SrcEl.Css.Display = displayTableRow then
        begin
          if FirstTr = nil then
            FirstTr := Part.GetChildren[J];
          LastTr := Part.GetChildren[J];
        end;
      end;
      if FirstTr <> nil then
      begin
        Part.FPos.X := FirstTr.FPos.X;
        Part.FPos.Y := FirstTr.FPos.Y;
        Part.FPos.Width := FirstTr.FPos.Width;
        Part.FPos.Height := (LastTr.FPos.Y + LastTr.FPos.Height) - FirstTr.FPos.Y;
      end;
    end;
  end;

  FPos.MoveTo(X + ContentOffsetLeft, Y + ContentOffsetTop);
  FPos.Width := TableWidth;
  FPos.Height := TableHeight + TopCaptions + BottomCaptions;

  if SelfSize.Width.ValueType <> cbcAbsolute then
  begin
    if FGrid.HasPercentColumns then
      Result := TableWidth + ContentOffsetWidth
    else
      Result := Min(TableWidth, MaxTableWidth) + ContentOffsetWidth;
  end
  else
    Result := TableWidth + ContentOffsetWidth;
end;

// --- DrawChildren ---

procedure TPixieRenderTable.DrawChildren(Hdc: PtrUInt; X, Y: TPixiePixel;
  Clip: PPixiePosition; Flag: TPixieDrawFlag;
  ZIndex: Integer);
var
  P: TPixiePosition;
  Row, Col, I: Integer;
  Cell: PPixieTableCell;
  Caption: TPixieRenderItem;
  RowRec: TPixieTableRow;
begin
  if FGrid = nil then
    Exit;

  P := FPos;
  P.X := P.X + X;
  P.Y := P.Y + Y;

  // Draw captions
  for I := 0 to FGrid.GetCaptions.Count - 1 do
  begin
    Assert(TObject(FGrid.GetCaptions[I]) is TPixieRenderItem);
    Caption := TPixieRenderItem(FGrid.GetCaptions[I]);
    if Flag = dfBlock then
      Caption.SrcEl.Draw(Hdc, P.X, P.Y, Clip, Caption);
    Caption.DrawChildren(Hdc, P.X, P.Y, Clip, Flag, ZIndex);
  end;

  // Draw row backgrounds, then cells
  for Row := 0 to FGrid.RowsCount - 1 do
  begin
    RowRec := FGrid.GetRow(Row);
    if Flag = dfBlock then
    begin
      if RowRec.ElRow <> nil then
      begin
        Assert(TObject(RowRec.ElRow) is TPixieRenderItem);
        TPixieRenderItem(RowRec.ElRow).SrcEl.DrawBackground(
          Hdc, P.X, P.Y, Clip, TPixieRenderItem(RowRec.ElRow));
      end;
    end;
    for Col := 0 to FGrid.ColsCount - 1 do
    begin
      Cell := FGrid.GetCell(Col, Row);
      if (Cell <> nil) and (Cell^.El <> nil) then
      begin
        Assert(TObject(Cell^.El) is TPixieRenderItem);
        if Flag = dfBlock then
          TPixieRenderItem(Cell^.El).SrcEl.Draw(
            Hdc, P.X, P.Y, Clip, TPixieRenderItem(Cell^.El));
        TPixieRenderItem(Cell^.El).DrawChildren(
          Hdc, P.X, P.Y, Clip, Flag, ZIndex);
      end;
    end;
  end;

  if (Flag = dfBlock) and (FVertBorders <> nil) then
    DrawCollapsedBorders(Hdc, P.X, P.Y, Clip);
end;

// --- DrawCollapsedBorders ---
// Paints the borders of the grid line segments, weaker borders first, so
// that the stronger border is on top where segments meet. A segment reaches
// over a joint at its end by half of the widest segment crossing there

procedure TPixieRenderTable.DrawCollapsedBorders(Hdc: PtrUInt;
  X, Y: TPixiePixel; Clip: PPixiePosition);
var
  ColsCount, RowsCount, I, J, K, N: Integer;
  LineX, LineY: array of TPixiePixel;
  Ranks: TPixieBorderArray;
  Bdr: TPixieBorder;
  Borders: TPixieBorders;
  Box: TPixiePosition;
  E1, E2: TPixiePixel;
  Cont: TPixieContainer;

  function SameRank(const A, B: TPixieBorder): Boolean;
  begin
    Result := BorderWins(A, B) and BorderWins(B, A);
  end;

  function VertWidth(Line, Row: Integer): TPixiePixel;
  begin
    if (Row < 0) or (Row >= RowsCount) then
      Result := 0
    else
      Result := UsedBorderWidth(FVertBorders[Row * (ColsCount + 1) + Line]);
  end;

  function HorzWidth(Line, Col: Integer): TPixiePixel;
  begin
    if (Col < 0) or (Col >= ColsCount) then
      Result := 0
    else
      Result := UsedBorderWidth(FHorzBorders[Line * ColsCount + Col]);
  end;

  procedure AddRank(const B: TPixieBorder);
  var
    P, Q: Integer;
  begin
    if UsedBorderWidth(B) <= 0 then Exit;
    P := 0;
    while (P < Length(Ranks)) and not BorderWins(Ranks[P], B) do
      Inc(P);
    if (P < Length(Ranks)) and SameRank(Ranks[P], B) then Exit;
    SetLength(Ranks, Length(Ranks) + 1);
    for Q := High(Ranks) downto P + 1 do
      Ranks[Q] := Ranks[Q - 1];
    Ranks[P] := B;
  end;

  // Solid borders are snapped to device pixels by the canvas, so segments
  // meeting at a line end on the same pixel. Styles the canvas strokes are
  // rounded to whole pixels as other borders are (DoRound), halves up
  procedure DrawSegment(const B: TPixieBorder; Vertical: Boolean);
  var
    R, Bt: TPixiePixel;
    Side: TPixieBorder;
  begin
    if B.Style in [bsDotted, bsDashed, bsDouble] then
    begin
      R := Floor(Box.X + Box.Width + 0.5);
      Bt := Floor(Box.Y + Box.Height + 0.5);
      Box.X := Floor(Box.X + 0.5);
      Box.Y := Floor(Box.Y + 0.5);
      Box.Width := R - Box.X;
      Box.Height := Bt - Box.Y;
    end;
    // Between collapsed cells inset is drawn as ridge and outset as groove
    // (CSS 2.1, 17.6.2), as browsers do: the two halves of a line come in the
    // same order whatever side of a cell it is
    Side := B;
    if Side.Style = bsInset then
      Side.Style := bsRidge
    else if Side.Style = bsOutset then
      Side.Style := bsGroove;
    Borders.Init;
    if Vertical then
      Borders.Left := Side
    else
      Borders.Top := Side;
    if (Clip = nil) or Box.DoesIntersect(Clip^) then
      Cont.DrawBorders(Hdc, Borders, Box, False);
  end;

begin
  ColsCount := FGrid.ColsCount;
  RowsCount := FGrid.RowsCount;
  if (ColsCount = 0) or (RowsCount = 0) then Exit;
  Assert(SrcEl.GetDocument is TPixieDocument);
  Cont := TPixieDocument(SrcEl.GetDocument).Container;

  SetLength(LineX, ColsCount + 1);
  for I := 0 to ColsCount - 1 do
    LineX[I] := X + FGrid.GetColumn(I).Left;
  LineX[ColsCount] := X + FGrid.GetColumn(ColsCount - 1).Right;
  SetLength(LineY, RowsCount + 1);
  for J := 0 to RowsCount - 1 do
    LineY[J] := Y + FGrid.TopCaptionsHeight + FGrid.GetRow(J).Top;
  LineY[RowsCount] := Y + FGrid.TopCaptionsHeight +
    FGrid.GetRow(RowsCount - 1).Bottom;

  for I := 0 to High(FVertBorders) do
    AddRank(FVertBorders[I]);
  for I := 0 to High(FHorzBorders) do
    AddRank(FHorzBorders[I]);

  for K := 0 to High(Ranks) do
  begin
    for J := 0 to RowsCount - 1 do
      for I := 0 to ColsCount do
      begin
        Bdr := FVertBorders[J * (ColsCount + 1) + I];
        if (UsedBorderWidth(Bdr) <= 0) or not SameRank(Bdr, Ranks[K]) then
          Continue;
        E1 := Max(HorzWidth(J, I - 1), HorzWidth(J, I)) / 2;
        E2 := Max(HorzWidth(J + 1, I - 1), HorzWidth(J + 1, I)) / 2;
        Box := TPixiePosition.Create(LineX[I] - Bdr.Width / 2,
          LineY[J] - E1, Bdr.Width, LineY[J + 1] - LineY[J] + E1 + E2);
        DrawSegment(Bdr, True);
      end;
    for J := 0 to RowsCount do
      for N := 0 to ColsCount - 1 do
      begin
        Bdr := FHorzBorders[J * ColsCount + N];
        if (UsedBorderWidth(Bdr) <= 0) or not SameRank(Bdr, Ranks[K]) then
          Continue;
        E1 := Max(VertWidth(N, J - 1), VertWidth(N, J)) / 2;
        E2 := Max(VertWidth(N + 1, J - 1), VertWidth(N + 1, J)) / 2;
        Box := TPixiePosition.Create(LineX[N] - E1,
          LineY[J] - Bdr.Width / 2, LineX[N + 1] - LineX[N] + E1 + E2,
          Bdr.Width);
        DrawSegment(Bdr, False);
      end;
  end;
end;

// --- GetChildByPoint ---
// Same grid-iteration approach as DrawChildren: iterate cells and captions
// directly, bypassing the tbody/tr hierarchy, because cell FPos is relative
// to the table content area.

function TPixieRenderTable.GetChildByPoint(X, Y, ClientX, ClientY: TPixiePixel;
  Flag: TPixieDrawFlag; ZIndex: Integer;
  Check: TPixieRenderItemCheckFunc): TPixieElement;
var
  LocalX, LocalY, ChildX, ChildY: TPixiePixel;
  Row, Col, I: Integer;
  Cell: PPixieTableCell;
  Caption: TPixieRenderItem;
  CellRi: TPixieRenderItem;
  Ret: TPixieElement;
begin
  Result := nil;
  if FGrid = nil then Exit;

  if FElement.Css.Overflow > ovVisible then
    if not FPos.IsPointInside(X, Y) then
      Exit;

  // Transform to table content area coordinates
  LocalX := X - FPos.X + GetScrollLeft;
  LocalY := Y - FPos.Y + GetScrollTop;

  // Check captions (reverse order — top-most first)
  for I := FGrid.GetCaptions.Count - 1 downto 0 do
  begin
    Caption := TPixieRenderItem(FGrid.GetCaptions[I]);
    ChildX := LocalX;
    ChildY := LocalY;
    if Caption.SrcEl.Css.HasTransform then
      Caption.MapPointInverse(ChildX, ChildY);
    Ret := Caption.GetElementByPoint(ChildX, ChildY,
      ClientX, ClientY, Check);
    if Ret <> nil then Exit(Ret);
  end;

  // Check cells directly (bypassing tbody/tr hierarchy)
  for Row := FGrid.RowsCount - 1 downto 0 do
  begin
    for Col := FGrid.ColsCount - 1 downto 0 do
    begin
      Cell := FGrid.GetCell(Col, Row);
      if (Cell <> nil) and (Cell^.El <> nil) then
      begin
        CellRi := TPixieRenderItem(Cell^.El);
        ChildX := LocalX;
        ChildY := LocalY;
        if CellRi.SrcEl.Css.HasTransform then
          CellRi.MapPointInverse(ChildX, ChildY);
        Ret := CellRi.GetElementByPoint(ChildX, ChildY,
          ClientX, ClientY, Check);
        if Ret <> nil then Exit(Ret);
        if CellRi.IsPointInside(ChildX, ChildY) then
        begin
          if (not Assigned(Check)) or Check(CellRi) then
            Exit(CellRi.SrcEl);
        end;
      end;
    end;
  end;
end;

// --- GetTextByPoint ---
// Iterate cells directly from the grid (like DrawChildren) because cell
// FPos is relative to the table content area, not to the parent tr/tbody.
// The generic implementation walks tbody -> tr -> td and over-subtracts
// coordinates at each level, returning wrong text nodes.

function TPixieRenderTable.GetTextByPoint(X, Y: TPixiePixel): TPixieElement;
var
  LocalX, LocalY, ChildX, ChildY: TPixiePixel;
  Row, Col, I: Integer;
  Cell: PPixieTableCell;
  Caption, CellRi: TPixieRenderItem;
  Ret: TPixieElement;
begin
  Result := nil;
  if not IsVisible then Exit;
  if FGrid = nil then Exit;

  if FElement.Css.Overflow > ovVisible then
    if not FPos.IsPointInside(X, Y) then
      Exit;

  // Transform to table content area coordinates
  LocalX := X - FPos.X + GetScrollLeft;
  LocalY := Y - FPos.Y + GetScrollTop;

  // Check captions
  for I := FGrid.GetCaptions.Count - 1 downto 0 do
  begin
    Caption := TPixieRenderItem(FGrid.GetCaptions[I]);
    ChildX := LocalX;
    ChildY := LocalY;
    if Caption.SrcEl.Css.HasTransform then
      Caption.MapPointInverse(ChildX, ChildY);
    Ret := Caption.GetTextByPoint(ChildX, ChildY);
    if Ret <> nil then
      Exit(Ret);
  end;

  // Check cells directly (bypassing tbody/tr hierarchy)
  for Row := FGrid.RowsCount - 1 downto 0 do
  begin
    for Col := FGrid.ColsCount - 1 downto 0 do
    begin
      Cell := FGrid.GetCell(Col, Row);
      if (Cell <> nil) and (Cell^.El <> nil) then
      begin
        CellRi := TPixieRenderItem(Cell^.El);
        ChildX := LocalX;
        ChildY := LocalY;
        if CellRi.SrcEl.Css.HasTransform then
          CellRi.MapPointInverse(ChildX, ChildY);
        Ret := CellRi.GetTextByPoint(ChildX, ChildY);
        if Ret <> nil then
          Exit(Ret);
      end;
    end;
  end;
end;

// --- GetNearestTextByPoint ---
// Same approach: iterate cells from the grid directly with a recursive
// search, computing distances in table-local coordinates.

function TPixieRenderTable.GetNearestTextByPoint(
  X, Y: TPixiePixel): TPixieElement;
var
  Best: TPixieElement;
  BestDist: TPixiePixel;

  procedure Search(Ri: TPixieRenderItem; PX, PY: TPixiePixel);
  var
    LocalX, LocalY, ChildX, ChildY, DX, DY, Dist: TPixiePixel;
    I: Integer;
    El: TPixieRenderItem;
    P: TPixiePosition;
  begin
    if not Ri.IsVisible then Exit;

    if Ri.FElement.Css.Overflow > ovVisible then
      if not Ri.FPos.IsPointInside(PX, PY) then
        Exit;

    LocalX := PX - Ri.FPos.X + Ri.GetScrollLeft;
    LocalY := PY - Ri.FPos.Y + Ri.GetScrollTop;

    for I := 0 to Ri.FChildren.Count - 1 do
    begin
      El := Ri.FChildren[I];
      if not El.IsVisible then Continue;

      ChildX := LocalX;
      ChildY := LocalY;
      if El.SrcEl.Css.HasTransform then
        El.MapPointInverse(ChildX, ChildY);

      if El.SrcEl.Css.Display = displayInlineText then
      begin
        P := El.FPos;
        if ChildX < P.X then DX := P.X - ChildX
        else if ChildX > P.X + P.Width then DX := ChildX - (P.X + P.Width)
        else DX := 0;
        if ChildY < P.Y then DY := P.Y - ChildY
        else if ChildY > P.Y + P.Height then DY := ChildY - (P.Y + P.Height)
        else DY := 0;
        Dist := DY * 10000 + DX;
        if (Best = nil) or (Dist < BestDist) then
        begin
          Best := El.SrcEl;
          BestDist := Dist;
        end;
      end
      else
        Search(El, ChildX, ChildY);
    end;
  end;

var
  LocalX, LocalY, ChildX, ChildY: TPixiePixel;
  Row, Col, I: Integer;
  Cell: PPixieTableCell;
  Caption, CellRi: TPixieRenderItem;
begin
  Result := nil;
  if not IsVisible then Exit;
  if FGrid = nil then Exit;

  if FElement.Css.Overflow > ovVisible then
    if not FPos.IsPointInside(X, Y) then
      Exit;

  LocalX := X - FPos.X + GetScrollLeft;
  LocalY := Y - FPos.Y + GetScrollTop;

  Best := nil;
  BestDist := 0;

  // Search captions
  for I := 0 to FGrid.GetCaptions.Count - 1 do
  begin
    Caption := TPixieRenderItem(FGrid.GetCaptions[I]);
    ChildX := LocalX;
    ChildY := LocalY;
    if Caption.SrcEl.Css.HasTransform then
      Caption.MapPointInverse(ChildX, ChildY);
    Search(Caption, ChildX, ChildY);
  end;

  // Search cells directly (bypassing tbody/tr hierarchy)
  for Row := 0 to FGrid.RowsCount - 1 do
  begin
    for Col := 0 to FGrid.ColsCount - 1 do
    begin
      Cell := FGrid.GetCell(Col, Row);
      if (Cell <> nil) and (Cell^.El <> nil) then
      begin
        CellRi := TPixieRenderItem(Cell^.El);
        ChildX := LocalX;
        ChildY := LocalY;
        if CellRi.SrcEl.Css.HasTransform then
          CellRi.MapPointInverse(ChildX, ChildY);
        Search(CellRi, ChildX, ChildY);
      end;
    end;
  end;

  Result := Best;
end;

// --- GetDrawVerticalOffset ---

function TPixieRenderTable.GetDrawVerticalOffset: TPixiePixel;
begin
  if FGrid <> nil then
    Result := FGrid.TopCaptionsHeight
  else
    Result := 0;
end;

function TPixieRenderTable.GetDrawBottomOffset: TPixiePixel;
begin
  if FGrid <> nil then
    Result := FGrid.BottomCaptionsHeight
  else
    Result := 0;
end;

{ TPixieRenderTablePart }

constructor TPixieRenderTablePart.Create(ASrcEl: TPixieElement);
begin
  inherited Create(ASrcEl);
end;

function TPixieRenderTablePart.Clone: TPixieRenderItem;
begin
  Result := TPixieRenderTablePart.Create(FElement);
end;

{ TPixieRenderTableRow }

constructor TPixieRenderTableRow.Create(ASrcEl: TPixieElement);
begin
  inherited Create(ASrcEl);
end;

function TPixieRenderTableRow.Clone: TPixieRenderItem;
begin
  Result := TPixieRenderTableRow.Create(FElement);
end;

procedure TPixieRenderTableRow.GetInlineBoxes(Boxes: TPixiePositionVector);
var
  I: Integer;
  El: TPixieRenderItem;
  P: TPixiePosition;
begin
  for I := 0 to FChildren.Count - 1 do
  begin
    El := FChildren[I];
    if El.SrcEl.Css.Display = displayTableCell then
    begin
      P.X := El.Left + El.MarginLeft;
      P.Y := El.Top - FPadding.Top - FBorders.Top;
      P.Width := El.Right - P.X - El.MarginRight - El.MarginLeft;
      P.Height := El.Height + FPadding.Top + FPadding.Bottom +
        FBorders.Top + FBorders.Bottom;
      Boxes.Add(P);
    end;
  end;
end;

end.
