unit Pixie.ElAnchor;

// Anchor element (<a>).

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

interface

uses
  SysUtils,
  Pixie.Types,
  Pixie.Stylesheet,
  Pixie.Element, Pixie.HtmlTag;

type
  { TPixieElAnchor }

  TPixieElAnchor = class(TPixieHtmlTag)
  public
    constructor Create(ADoc: TObject);
    procedure OnClick; override;
    // Draws the element and, for a canvas that keeps hyperlinks (PDF),
    // reports the areas of the link: one per line box of an inline link
    procedure Draw(Hdc: PtrUInt; X, Y: TPixiePixel;
      Clip: PPixiePosition; Ri: Pointer); override;
    procedure ApplyStylesheet(
      Stylesheet: TPixieStylesheet); override;
  end;

implementation

uses
  Pixie.StringId, Pixie.Container, Pixie.RenderItem;

{ TPixieElAnchor }

constructor TPixieElAnchor.Create(ADoc: TObject);
begin
  inherited Create(ADoc);
end;

procedure TPixieElAnchor.OnClick;
var
  Href: string;
  Cont: TPixieContainer;
begin
  Href := GetAttr('href');
  if Href <> '' then
  begin
    Cont := GetDocContainer;
    if Cont <> nil then
      Cont.OnAnchorClick(Href, Self);
  end;
  inherited OnClick;
end;

procedure TPixieElAnchor.Draw(Hdc: PtrUInt; X, Y: TPixiePixel;
  Clip: PPixiePosition; Ri: Pointer);
var
  Href: string;
  Cont: TPixieContainer;
  RiObj: TPixieRenderItem;
  Boxes: TPixiePositionVector;
  Box: TPixiePosition;
  I: Integer;

  procedure AddArea(R: TPixiePosition);
  begin
    if Clip <> nil then
      R := R.Intersect(Clip^);
    if (R.Width > 0) and (R.Height > 0) then
      Cont.AddLinkArea(Href, R);
  end;

begin
  inherited Draw(Hdc, X, Y, Clip, Ri);

  Cont := GetDocContainer;
  if (Cont = nil) or (Ri = nil) or not Cont.CollectsLinks then
    Exit;

  // <a name="..."> is a link target like an id (reported by inherited Draw)
  Href := GetAttr('name');
  if (Href <> '') and (Href <> GetAttr('id')) then
    AddLinkTarget(Href, X, Y, Clip, Ri);

  Href := GetAttr('href');
  if Href = '' then
    Exit;

  RiObj := TPixieRenderItem(Ri);
  if FCss.Display = displayInline then
  begin
    // Inline boxes include margins for layout: shrink to the border box
    Boxes := TPixiePositionVector.Create;
    try
      RiObj.GetInlineBoxes(Boxes);
      for I := 0 to Boxes.Count - 1 do
      begin
        Box := Boxes[I];
        Box.X := Box.X + X;
        Box.Y := Box.Y + Y;
        Box.SubMargins(RiObj.GetMargins);
        AddArea(Box);
      end;
    finally
      Boxes.Free;
    end;
  end
  else
  begin
    Box := RiObj.Pos;
    Box.X := Box.X + X;
    Box.Y := Box.Y + Y;
    Box.AddMargins(RiObj.GetPaddings);
    Box.AddMargins(RiObj.GetBorders);
    AddArea(Box);
  end;
end;

procedure TPixieElAnchor.ApplyStylesheet(Stylesheet: TPixieStylesheet);
var
  Href: string;
begin
  Href := GetAttr('href');
  if Href <> '' then
  begin
    if FPseudoClasses.IndexOf(Ord(psid_link)) < 0 then
      FPseudoClasses.Add(Ord(psid_link));
  end;
  inherited ApplyStylesheet(Stylesheet);
end;

end.
