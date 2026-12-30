unit BarutAliDiag.JsonView;

{ Backend ayrintisinin agac gorunumu. Ustte metod, adres ve durum karti sabit
  durur; altinda istek ve yanit, acilip kapanan satirlar olarak cizilir.
  Kaydirma cubugu da burada cizilir; ayri bir pencere denetimi yoktur. }

interface

uses
  System.Types, System.UITypes, System.Classes, System.Generics.Collections,
  System.Skia, Winapi.Windows, Winapi.Messages, Vcl.Controls, Vcl.Menus, BarutAliDiag.Graph,
  BarutAliDiag.Json;

type
  TJsonRowKind = (rkSection, rkObject, rkArray, rkString, rkNumber, rkBool,
    rkNull, rkText, rkNote);

  { Karsilastirmada satirin durumu }
  TJsonRowMark = (rmNone, rmChanged, rmAdded, rmRemoved);

  TJsonRow = class
  public
    Parent: TJsonRow;
    Level: Integer;
    Kind: TJsonRowKind;
    Key: string;
    Value: string;      // deger; nesnede, kapaliyken gosterilen ilk alanlar
    Raw: string;        // JSON degerinin kaynak metindeki hali
    Match: Boolean;     // aranan metin bu satirda
    Mark: TJsonRowMark;
    Value2: string;     // rmChanged: yeni deger; Value eskisidir
    Count: Integer;     // nesne ve dizide eleman sayisi
    IsIndex: Boolean;   // Key bir dizi sirasi: [0]
    Expanded: Boolean;
    Items: TObjectList<TJsonRow>;
    constructor Create;
    destructor Destroy; override;
    procedure ExpandAll;
  end;

  TDiagJsonView = class(TDiagCanvasControl)
  strict private
    FRoots: TObjectList<TJsonRow>;
    FRows: TList<TJsonRow>;   // gorunen satirlar, yukaridan asagi
    FAll: TList<TJsonRow>;    // kapali olanlarla birlikte butun satirlar
    FSearch: string;
    FMatchCount: Integer;
    FMenu: TPopupMenu;
    FMono: ISkTypeface;
    FHasHeader: Boolean;
    FMethod, FUrl, FStatusText, FError: string;
    FStatus: Integer;
    FChips: TArray<string>;
    FEmptyText: string;
    FScroll: Integer;         // kaydirilan yukseklik
    FHover: Integer;          // FRows sirasi; -1: fare satirda degil
    FSelected: TJsonRow;
    FDragging: Boolean;       // kaydirma cubugu surukleniyor
    FDragOffset: Single;
    FUpdating: Integer;
    function NewRow(AParent: TJsonRow; AKind: TJsonRowKind; const AKey: string): TJsonRow;
    procedure Rebuild;
    function MonoFont(ASize: Single): ISkFont;
    function HeaderHeight: Integer;
    function ViewHeight: Integer;
    function MaxScroll: Integer;
    procedure SetScroll(AValue: Integer);
    function ThumbRect: TRectF;
    function RowAt(Y: Single): Integer;
    function RowText(ARow: TJsonRow): string;
    procedure Select(AIndex: Integer);
    procedure Toggle(ARow: TJsonRow);
    procedure Reveal(ARow: TJsonRow);
    procedure SetSearch(const AValue: string);
    function RowJson(ARow: TJsonRow; ADepth: Integer): string;
    function IsJsonRow(ARow: TJsonRow): Boolean;
    procedure MenuClick(Sender: TObject);
    procedure DrawHeader(const C: ISkCanvas; const ADest: TRectF);
    procedure DrawRow(const C: ISkCanvas; ARow: TJsonRow; AIndex: Integer; const R: TRectF);
    procedure CMMouseLeave(var AMessage: TMessage); message CM_MOUSELEAVE;
    procedure WMMouseWheel(var AMessage: TWMMouseWheel); message WM_MOUSEWHEEL;
    procedure WMGetDlgCode(var AMessage: TWMGetDlgCode); message WM_GETDLGCODE;
  strict protected
    procedure Draw(const ACanvas: ISkCanvas; const ADest: TRectF;
      const AOpacity: Single); override;
  protected
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure BeginUpdate;
    procedure EndUpdate;
    procedure Clear;
    { AChips: durumun yaninda yazilan kisa bilgiler (sure, boyut) }
    procedure SetHeader(const AMethod, AUrl: string; AStatus: Integer;
      const AStatusText: string; const AChips: TArray<string>; const AError: string);
    function AddSection(AParent: TJsonRow; const ATitle: string): TJsonRow;
    { Alt dugumleriyle birlikte ekler }
    function AddJson(AParent: TJsonRow; const AKey: string; AJson: TJsonNode;
      AIsIndex: Boolean = False): TJsonRow;
    function AddText(AParent: TJsonRow; const AKey, AValue: string): TJsonRow;
    function AddNote(AParent: TJsonRow; const AText: string): TJsonRow;
    { Sag tik menusunun yazilari: satir, deger, JSON, tumunu ac, tumunu kapat }
    procedure SetMenuCaptions(const ACaptions: array of string);
    procedure CopyRow;
    procedure CopyValue;
    { Secili dugumu alt dugumleriyle JSON olarak kopyalar; JSON olmayan
      bolumde satirlari metin olarak verir }
    procedure CopyJson;
    procedure ExpandAll;
    procedure CollapseAll;
    { Sonraki ya da onceki eslesmeyi secer; kapali dugumun icindeyse acar.
      ACurrent: secili satir eslesiyorsa onda kalir. }
    function FindNext(AForward: Boolean; ACurrent: Boolean = False): Boolean;
    { Secili satirin eslesmeler icindeki sirasi; eslesme degilse 0 }
    function MatchIndex: Integer;
    property MatchCount: Integer read FMatchCount;
    { Bos degilse gecen satirlar isaretlenir; buyuk kucuk harf ayirmaz }
    property SearchText: string read FSearch write SetSearch;
    { Hic kayit yokken ortada yazan metin }
    property EmptyText: string read FEmptyText write FEmptyText;
  end;

implementation

uses
  System.SysUtils, System.Math, System.StrUtils, Vcl.Clipbrd;

const
  ROW_H = 22;
  INDENT = 16;
  MARGIN = 8;
  CARD_H = 54;
  ERROR_H = 18;
  BAR_W = 10;        // kaydirma cubugunun yeri
  PREVIEW_LEN = 160;
  ARROW = '  →  ';
  ACCENT = TAlphaColor($FF3E9BF0);
  // raporla ayni renkler; acik ve koyu temada okunur
  STRING_COLOR = TAlphaColor($FF2FA860);
  NUMBER_COLOR = TAlphaColor($FF3E8FD8);
  BOOL_COLOR = TAlphaColor($FF8A6FE8);

{ TJsonRow }

constructor TJsonRow.Create;
begin
  inherited;
  Items := TObjectList<TJsonRow>.Create;
end;

destructor TJsonRow.Destroy;
begin
  Items.Free;
  inherited;
end;

procedure TJsonRow.ExpandAll;
var
  Row: TJsonRow;
begin
  Expanded := True;
  for Row in Items do
    Row.ExpandAll;
end;

{ TDiagJsonView }

constructor TDiagJsonView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FRoots := TObjectList<TJsonRow>.Create;
  FRows := TList<TJsonRow>.Create;
  FAll := TList<TJsonRow>.Create;
  FMenu := TPopupMenu.Create(Self);
  SetMenuCaptions(['Copy row', 'Copy value', 'Copy as JSON', 'Expand all', 'Collapse all']);
  FMono := TSkTypeface.MakeFromName('Consolas', TSkFontStyle.Normal);
  FHover := -1;
  TabStop := True;
end;

destructor TDiagJsonView.Destroy;
begin
  FRows.Free;
  FAll.Free;
  FRoots.Free;
  inherited;
end;

function TDiagJsonView.MonoFont(ASize: Single): ISkFont;
begin
  Result := TSkFont.Create(FMono, ASize);
  Result.Edging := TSkFontEdging.AntiAlias;
  Result.Subpixel := True;
end;

procedure TDiagJsonView.BeginUpdate;
begin
  Inc(FUpdating);
end;

procedure TDiagJsonView.EndUpdate;
begin
  Dec(FUpdating);
  if FUpdating = 0 then
    Rebuild;
end;

procedure TDiagJsonView.Clear;
begin
  FRoots.Clear;
  FSelected := nil;
  FHasHeader := False;
  FScroll := 0;
  FHover := -1;
  if FUpdating = 0 then
    Rebuild;
end;

procedure TDiagJsonView.SetHeader(const AMethod, AUrl: string; AStatus: Integer;
  const AStatusText: string; const AChips: TArray<string>; const AError: string);
begin
  FHasHeader := True;
  FMethod := AMethod;
  FUrl := AUrl;
  FStatus := AStatus;
  FStatusText := AStatusText;
  FChips := AChips;
  FError := AError;
  if FUpdating = 0 then
    Redraw;
end;

function TDiagJsonView.NewRow(AParent: TJsonRow; AKind: TJsonRowKind;
  const AKey: string): TJsonRow;
begin
  Result := TJsonRow.Create;
  Result.Kind := AKind;
  Result.Key := AKey;
  Result.Parent := AParent;
  if AParent = nil then
    FRoots.Add(Result)
  else
  begin
    Result.Level := AParent.Level + 1;
    AParent.Items.Add(Result);
  end;
  if FUpdating = 0 then
    Rebuild;
end;

function TDiagJsonView.AddSection(AParent: TJsonRow; const ATitle: string): TJsonRow;
begin
  Result := NewRow(AParent, rkSection, ATitle);
  Result.Expanded := True;
end;

function TDiagJsonView.AddText(AParent: TJsonRow; const AKey, AValue: string): TJsonRow;
begin
  Result := NewRow(AParent, rkText, AKey);
  Result.Value := AValue;
end;

function TDiagJsonView.AddNote(AParent: TJsonRow; const AText: string): TJsonRow;
begin
  Result := NewRow(AParent, rkNote, '');
  Result.Value := AText;
end;

function TDiagJsonView.AddJson(AParent: TJsonRow; const AKey: string;
  AJson: TJsonNode; AIsIndex: Boolean): TJsonRow;
var
  Child: TJsonNode;
  i: Integer;
begin
  BeginUpdate;
  try
    case AJson.Kind of
      jkObject:
        Result := NewRow(AParent, rkObject, AKey);
      jkArray:
        Result := NewRow(AParent, rkArray, AKey);
    else
      if AJson.Text.StartsWith('"') then
        Result := NewRow(AParent, rkString, AKey)
      else if MatchStr(AJson.Text, ['true', 'false']) then
        Result := NewRow(AParent, rkBool, AKey)
      else if AJson.Text = 'null' then
        Result := NewRow(AParent, rkNull, AKey)
      else
        Result := NewRow(AParent, rkNumber, AKey);
      Result.Value := AJson.Text;
    end;
    Result.Raw := AJson.Raw;
    Result.IsIndex := AIsIndex;
    Result.Count := AJson.Items.Count;
    for i := 0 to AJson.Items.Count - 1 do
    begin
      Child := AJson.Items[i];
      if AJson.Kind = jkArray then
        AddJson(Result, Format('[%d]', [i]), Child, True)
      else
        AddJson(Result, Child.Key, Child);
      // kaydi acmadan taniyabilmek icin nesnenin ilk alanlari
      if (AJson.Kind = jkObject) and (Child.Kind = jkValue) and
         (Length(Result.Value) < PREVIEW_LEN) then
        Result.Value := Result.Value + IfThen(Result.Value <> '', ', ') + Child.Key +
          ': ' + Child.Text;
    end;
  finally
    EndUpdate;
  end;
end;

procedure TDiagJsonView.Rebuild;

  procedure Add(ARow: TJsonRow; AVisible: Boolean);
  var
    Child: TJsonRow;
  begin
    FAll.Add(ARow);
    ARow.Match := (FSearch <> '') and
      ((not ARow.IsIndex and ContainsText(ARow.Key, FSearch)) or
       (not (ARow.Kind in [rkObject, rkArray]) and
        (ContainsText(ARow.Value, FSearch) or ContainsText(ARow.Value2, FSearch))));
    if ARow.Match then
      Inc(FMatchCount);
    if AVisible then
      FRows.Add(ARow);
    for Child in ARow.Items do
      Add(Child, AVisible and ARow.Expanded);
  end;

var
  Row: TJsonRow;
begin
  FRows.Clear;
  FAll.Clear;
  FMatchCount := 0;
  for Row in FRoots do
    Add(Row, True);
  FHover := -1;
  FScroll := EnsureRange(FScroll, 0, MaxScroll);
  Redraw;
end;

procedure TDiagJsonView.SetSearch(const AValue: string);
begin
  if AValue = FSearch then
    Exit;
  FSearch := AValue;
  Rebuild;
end;

{ Ust dugumlerini acar, satiri secer }
procedure TDiagJsonView.Reveal(ARow: TJsonRow);
var
  Row: TJsonRow;
begin
  Row := ARow.Parent;
  while Row <> nil do
  begin
    Row.Expanded := True;
    Row := Row.Parent;
  end;
  Rebuild;
  Select(FRows.IndexOf(ARow));
end;

function TDiagJsonView.FindNext(AForward, ACurrent: Boolean): Boolean;
var
  Start, i, k, N: Integer;
begin
  Result := False;
  N := FAll.Count;
  if FMatchCount = 0 then
    Exit;
  Start := FAll.IndexOf(FSelected);
  if (Start < 0) and not AForward then
    Start := 0;
  for k := 1 - Ord(ACurrent and (Start >= 0)) to N do
  begin
    if AForward then
      i := (Start + k) mod N
    else
      i := ((Start - k) mod N + N) mod N;
    if FAll[i].Match then
    begin
      Reveal(FAll[i]);
      Exit(True);
    end;
  end;
end;

function TDiagJsonView.MatchIndex: Integer;
var
  Row: TJsonRow;
begin
  Result := 0;
  if (FSelected = nil) or not FSelected.Match then
    Exit;
  for Row in FAll do
    if Row.Match then
    begin
      Inc(Result);
      if Row = FSelected then
        Exit;
    end;
end;

procedure TDiagJsonView.ExpandAll;
var
  Row: TJsonRow;
begin
  for Row in FRoots do
    Row.ExpandAll;
  Rebuild;
end;

procedure TDiagJsonView.CollapseAll;
var
  Row: TJsonRow;
begin
  // bolum basliklari acik kalir, yoksa gorunum bos gibi durur
  for Row in FAll do
    Row.Expanded := (Row.Kind = rkSection) and (Row.Parent = nil);
  if FRoots.IndexOf(FSelected) < 0 then
    FSelected := nil;
  FScroll := 0;
  Rebuild;
end;

function TDiagJsonView.IsJsonRow(ARow: TJsonRow): Boolean;
begin
  Result := ARow.Kind in [rkObject, rkArray, rkString, rkNumber, rkBool, rkNull];
end;

function TDiagJsonView.RowJson(ARow: TJsonRow; ADepth: Integer): string;

  function Quoted(const S: string): string;
  begin
    Result := '"' + S.Replace('\', '\\').Replace('"', '\"') + '"';
  end;

var
  SB: TStringBuilder;
  Child: TJsonRow;
  First: Boolean;
begin
  if not (ARow.Kind in [rkObject, rkArray]) then
    Exit(ARow.Raw);
  SB := TStringBuilder.Create;
  try
    SB.Append(IfThen(ARow.Kind = rkArray, '[', '{'));
    First := True;
    for Child in ARow.Items do
    begin
      if not IsJsonRow(Child) then
        Continue; // kirpildi notu
      if not First then
        SB.Append(',');
      First := False;
      SB.AppendLine.Append(' ', (ADepth + 1) * 2);
      if ARow.Kind = rkObject then
        SB.Append(Quoted(Child.Key)).Append(': ');
      SB.Append(RowJson(Child, ADepth + 1));
    end;
    if not First then
      SB.AppendLine.Append(' ', ADepth * 2);
    SB.Append(IfThen(ARow.Kind = rkArray, ']', '}'));
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

procedure TDiagJsonView.CopyRow;
begin
  if FSelected <> nil then
    Clipboard.AsText := RowText(FSelected);
end;

procedure TDiagJsonView.CopyValue;
begin
  if FSelected = nil then
    Exit;
  if FSelected.Kind in [rkObject, rkArray] then
    Clipboard.AsText := RowJson(FSelected, 0)
  else if FSelected.Kind = rkString then
    Clipboard.AsText := Copy(FSelected.Value, 2, Length(FSelected.Value) - 2)
  else
    Clipboard.AsText := FSelected.Value;
end;

procedure TDiagJsonView.CopyJson;

  procedure AddLines(ASB: TStringBuilder; ARow: TJsonRow; ADepth: Integer);
  var
    Child: TJsonRow;
  begin
    ASB.Append(' ', ADepth * 2);
    if IsJsonRow(ARow) then
    begin
      if ARow.Key <> '' then
        ASB.Append(ARow.Key).Append(': ');
      ASB.AppendLine(RowJson(ARow, ADepth));
      Exit;
    end;
    ASB.AppendLine(RowText(ARow));
    for Child in ARow.Items do
      AddLines(ASB, Child, ADepth + 1);
  end;

var
  SB: TStringBuilder;
begin
  if FSelected = nil then
    Exit;
  if IsJsonRow(FSelected) then
  begin
    Clipboard.AsText := RowJson(FSelected, 0);
    Exit;
  end;
  SB := TStringBuilder.Create;
  try
    AddLines(SB, FSelected, 0);
    Clipboard.AsText := SB.ToString.TrimRight;
  finally
    SB.Free;
  end;
end;

procedure TDiagJsonView.SetMenuCaptions(const ACaptions: array of string);
var
  Item: TMenuItem;
  i: Integer;
begin
  FMenu.Items.Clear;
  for i := 0 to High(ACaptions) do
  begin
    if i = 3 then
    begin
      Item := TMenuItem.Create(FMenu);
      Item.Caption := '-';
      FMenu.Items.Add(Item);
    end;
    Item := TMenuItem.Create(FMenu);
    Item.Caption := ACaptions[i];
    Item.Tag := i;
    Item.OnClick := MenuClick;
    FMenu.Items.Add(Item);
  end;
end;

procedure TDiagJsonView.MenuClick(Sender: TObject);
begin
  case TComponent(Sender).Tag of
    0: CopyRow;
    1: CopyValue;
    2: CopyJson;
    3: ExpandAll;
    4: CollapseAll;
  end;
end;

function TDiagJsonView.HeaderHeight: Integer;
begin
  Result := 0;
  if not FHasHeader then
    Exit;
  Result := MARGIN + CARD_H + 4;
  if FError <> '' then
    Inc(Result, ERROR_H);
end;

function TDiagJsonView.ViewHeight: Integer;
begin
  Result := Max(1, Trunc(Height / ScaleFactor) - HeaderHeight);
end;

function TDiagJsonView.MaxScroll: Integer;
begin
  Result := Max(0, FRows.Count * ROW_H + MARGIN - ViewHeight);
end;

procedure TDiagJsonView.SetScroll(AValue: Integer);
var
  P: TPoint;
begin
  AValue := EnsureRange(AValue, 0, MaxScroll);
  if AValue = FScroll then
    Exit;
  FScroll := AValue;
  // icerik kaydi; farenin altindaki satir degisti
  P := ScreenToClient(Mouse.CursorPos);
  FHover := -1;
  if not FDragging and ClientRect.Contains(P) then
    FHover := RowAt(P.Y / ScaleFactor);
  Redraw;
end;

{ Kaydirma cubugunun tutamaci; icerik sigiyorsa bos }
function TDiagJsonView.ThumbRect: TRectF;
var
  View, H: Single;
begin
  Result := TRectF.Empty;
  if MaxScroll = 0 then
    Exit;
  View := ViewHeight;
  H := Max(24, View * View / (View + MaxScroll));
  Result.Top := HeaderHeight + (View - H) * FScroll / MaxScroll;
  Result.Bottom := Result.Top + H;
  Result.Right := Width / ScaleFactor - 3;
  Result.Left := Result.Right - 5;
end;

function TDiagJsonView.RowAt(Y: Single): Integer;
begin
  Result := -1;
  if Y < HeaderHeight then
    Exit;
  Result := Trunc((Y - HeaderHeight + FScroll) / ROW_H);
  if Result >= FRows.Count then
    Result := -1;
end;

function TDiagJsonView.RowText(ARow: TJsonRow): string;
begin
  Result := ARow.Key;
  if ARow.Value = '' then
    Exit;
  case ARow.Kind of
    rkObject, rkArray:
      Result := Result + '  ' + ARow.Value;
  else
    if Result <> '' then
      Result := Result + ': ';
    Result := Result + ARow.Value;
  end;
  if ARow.Value2 <> '' then
    Result := Result + ARROW + ARow.Value2;
end;

{ Satiri secer ve gorunur yere kaydirir }
procedure TDiagJsonView.Select(AIndex: Integer);
begin
  if FRows.Count = 0 then
    Exit;
  AIndex := EnsureRange(AIndex, 0, FRows.Count - 1);
  FSelected := FRows[AIndex];
  if AIndex * ROW_H < FScroll then
    FScroll := AIndex * ROW_H
  else if (AIndex + 1) * ROW_H > FScroll + ViewHeight then
    FScroll := Min(MaxScroll, (AIndex + 1) * ROW_H - ViewHeight);
  Redraw;
end;

procedure TDiagJsonView.Toggle(ARow: TJsonRow);
begin
  if ARow.Items.Count = 0 then
    Exit;
  ARow.Expanded := not ARow.Expanded;
  Rebuild;
end;

procedure TDiagJsonView.Resize;
begin
  inherited;
  FScroll := EnsureRange(FScroll, 0, MaxScroll);
end;

procedure TDiagJsonView.WMGetDlgCode(var AMessage: TWMGetDlgCode);
begin
  AMessage.Result := DLGC_WANTARROWS;
end;

procedure TDiagJsonView.WMMouseWheel(var AMessage: TWMMouseWheel);
begin
  AMessage.Result := 1;
  SetScroll(FScroll - AMessage.WheelDelta * 3 * ROW_H div WHEEL_DELTA);
end;

procedure TDiagJsonView.CMMouseLeave(var AMessage: TMessage);
begin
  inherited;
  if FHover >= 0 then
  begin
    FHover := -1;
    Redraw;
  end;
end;

procedure TDiagJsonView.MouseDown(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
var
  P: TPointF;
  Thumb: TRectF;
  Index: Integer;
begin
  inherited;
  if CanFocus then
    SetFocus;
  P := PointF(X / ScaleFactor, Y / ScaleFactor);
  if Button = mbRight then
  begin
    // menu, altindaki satir icin acilir
    Index := RowAt(P.Y);
    if (Index >= 0) and (P.X < Width / ScaleFactor - BAR_W) then
    begin
      FSelected := FRows[Index];
      Redraw;
    end;
    Exit;
  end;
  if Button <> mbLeft then
    Exit;
  Thumb := ThumbRect;
  if not Thumb.IsEmpty and (P.X >= Width / ScaleFactor - BAR_W) and (P.Y >= HeaderHeight) then
  begin
    if (P.Y >= Thumb.Top) and (P.Y <= Thumb.Bottom) then
    begin
      FDragging := True;
      FDragOffset := P.Y - Thumb.Top;
      MouseCapture := True;
    end
    else if P.Y < Thumb.Top then
      SetScroll(FScroll - ViewHeight)
    else
      SetScroll(FScroll + ViewHeight);
    Exit;
  end;
  Index := RowAt(P.Y);
  if Index < 0 then
    Exit;
  FSelected := FRows[Index];
  // cift tiklamanin ikinci tiklamasi satiri yeniden kapatmasin
  if ssDouble in Shift then
    Redraw
  else if FSelected.Items.Count > 0 then
    Toggle(FSelected)
  else
    Redraw;
end;

procedure TDiagJsonView.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  P: TPointF;
  Thumb: TRectF;
  Index: Integer;
begin
  inherited;
  P := PointF(X / ScaleFactor, Y / ScaleFactor);
  if FDragging then
  begin
    Thumb := ThumbRect;
    if ViewHeight > Thumb.Height then
      SetScroll(Round((P.Y - HeaderHeight - FDragOffset) * MaxScroll /
        (ViewHeight - Thumb.Height)));
    Exit;
  end;
  Index := RowAt(P.Y);
  if Index <> FHover then
  begin
    FHover := Index;
    Redraw;
  end;
end;

procedure TDiagJsonView.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
var
  i: Integer;
begin
  inherited;
  if (Button = mbRight) and (FRows.Count > 0) then
  begin
    for i := 0 to 2 do
      FMenu.Items[i].Enabled := FSelected <> nil;
    with ClientToScreen(Point(X, Y)) do
      FMenu.Popup(X, Y);
  end;
  if FDragging then
  begin
    FDragging := False;
    MouseCapture := False;
    Redraw;
  end;
end;

procedure TDiagJsonView.KeyDown(var Key: Word; Shift: TShiftState);
var
  Index, Page: Integer;
begin
  inherited;
  if FRows.Count = 0 then
    Exit;
  Index := FRows.IndexOf(FSelected);
  Page := Max(1, ViewHeight div ROW_H - 1);
  case Key of
    VK_UP:
      Select(Max(0, Index - 1));
    VK_DOWN:
      Select(Index + 1);
    VK_PRIOR:
      Select(Max(0, Index - Page));
    VK_NEXT:
      Select(Index + Page);
    VK_HOME:
      Select(0);
    VK_END:
      Select(FRows.Count - 1);
    VK_LEFT:
      if Index >= 0 then
        if FSelected.Expanded and (FSelected.Items.Count > 0) then
          Toggle(FSelected)
        else if FSelected.Parent <> nil then
          Select(FRows.IndexOf(FSelected.Parent));
    VK_RIGHT:
      if Index >= 0 then
        if not FSelected.Expanded and (FSelected.Items.Count > 0) then
          Toggle(FSelected)
        else
          Select(Index + 1);
    VK_RETURN, VK_SPACE:
      if Index >= 0 then
        Toggle(FSelected);
    Ord('C'):
      if (Shift = [ssCtrl]) and (Index >= 0) then
        CopyRow
      else if (Shift = [ssCtrl, ssShift]) and (Index >= 0) then
        CopyJson
      else
        Exit;
    VK_F3:
      FindNext(not (ssShift in Shift));
  else
    Exit;
  end;
  Key := 0;
end;

procedure TDiagJsonView.Draw(const ACanvas: ISkCanvas; const ADest: TRectF;
  const AOpacity: Single);
var
  i: Integer;
  Top: Single;
  Thumb: TRectF;
begin
  inherited;
  if not FHasHeader and (FRoots.Count = 0) then
  begin
    TextOut(ACanvas, FEmptyText, ADest.CenterPoint.X, ADest.CenterPoint.Y,
      MakeFont(11), FPalette.Dim, taCenter);
    Exit;
  end;
  if ADest.Width < 120 then
    Exit;
  if FHasHeader then
    DrawHeader(ACanvas, ADest);

  Top := ADest.Top + HeaderHeight;
  ACanvas.Save;
  try
    ACanvas.ClipRect(RectF(ADest.Left, Top, ADest.Right, ADest.Bottom));
    for i := FScroll div ROW_H to Min(FRows.Count - 1, (FScroll + ViewHeight) div ROW_H) do
      DrawRow(ACanvas, FRows[i], i, RectF(ADest.Left, Top + i * ROW_H - FScroll,
        ADest.Right - BAR_W, Top + (i + 1) * ROW_H - FScroll));
  finally
    ACanvas.Restore;
  end;

  Thumb := ThumbRect;
  if not Thumb.IsEmpty then
  begin
    Thumb.Offset(ADest.Left, ADest.Top);
    ACanvas.DrawRoundRect(Thumb, 2.5, 2.5, FillPaint(Fade(FPalette.Text,
      IfThen(FDragging, 130, 70))));
  end;
end;

procedure TDiagJsonView.DrawHeader(const C: ISkCanvas; const ADest: TRectF);
const
  SEPARATOR = '  ·  ';
var
  Card, Pill: TRectF;
  Bold, Title, Small: ISkFont;
  Color: TAlphaColor;
  X: Single;
  Txt: string;
  i: Integer;
begin
  Card := RectF(ADest.Left + MARGIN, ADest.Top + MARGIN, ADest.Right - MARGIN,
    ADest.Top + MARGIN + CARD_H);
  if FError <> '' then
    Card.Bottom := Card.Bottom + ERROR_H;
  DrawCard(C, Card);
  Bold := MakeFont(10.5, True);
  Small := MakeFont(11);

  // metod
  case IndexText(FMethod, ['GET', 'POST', 'PUT', 'PATCH', 'DELETE']) of
    0: Color := STRING_COLOR;
    1: Color := ACCENT;
    2, 3: Color := GROW_COLOR;
    4: Color := WARN_COLOR;
  else
    Color := FPalette.Dim;
  end;
  Pill := RectF(Card.Left + 10, Card.Top + 8, Card.Left + 24 + Bold.MeasureText(FMethod),
    Card.Top + 26);
  C.DrawRoundRect(Pill, 9, 9, FillPaint(Color));
  TextOut(C, FMethod, Pill.CenterPoint.X, Pill.Top + 13, Bold, TAlphaColors.White, taCenter);
  Title := MakeFont(12, True);
  X := Pill.Right + 8;
  // adreste son parcalar ayirt edicidir, bas kesilir
  TextOut(C, Fit(FUrl, Title, Card.Right - 10 - X, True), X, Card.Top + 21.5, Title,
    FPalette.Text);

  // durum
  case FStatus of
    200..299: Color := STRING_COLOR;
    300..399: Color := ACCENT;
    400..499: Color := GROW_COLOR;
  else
    Color := WARN_COLOR;
  end;
  Pill := RectF(Card.Left + 10, Card.Top + 31, Card.Left + 24 + Bold.MeasureText(FStatusText),
    Card.Top + 47);
  C.DrawRoundRect(Pill, 8, 8, FillPaint(Fade(Color, 46)));
  TextOut(C, FStatusText, Pill.CenterPoint.X, Pill.Top + 12, Bold, Color, taCenter);
  Txt := '';
  for i := 0 to High(FChips) do
    Txt := Txt + IfThen(i > 0, SEPARATOR) + FChips[i];
  X := Pill.Right + 10;
  TextOut(C, Fit(Txt, Small, Card.Right - 10 - X, False), X, Card.Top + 43, Small, FPalette.Dim);

  if FError <> '' then
    TextOut(C, Fit(FError, Small, Card.Width - 20, False), Card.Left + 10, Card.Top + 62,
      Small, WARN_COLOR);
end;

procedure TDiagJsonView.DrawRow(const C: ISkCanvas; ARow: TJsonRow; AIndex: Integer;
  const R: TRectF);
var
  F, Small: ISkFont;
  Line: ISkPaint;
  Badge: TRectF;
  Color: TAlphaColor;
  X, Y, Base, Right, Half, Limit: Single;
  Txt: string;
  i: Integer;
begin
  if ARow = FSelected then
  begin
    C.DrawRoundRect(RectF(R.Left + 4, R.Top + 1, R.Right, R.Bottom - 1), 5, 5,
      FillPaint(Fade(ACCENT, 44)));
    C.DrawRoundRect(RectF(R.Left + 4, R.Top + 5, R.Left + 7, R.Bottom - 5), 1.5, 1.5,
      FillPaint(ACCENT));
  end
  else if AIndex = FHover then
    C.DrawRoundRect(RectF(R.Left + 4, R.Top + 1, R.Right, R.Bottom - 1), 5, 5,
      FillPaint(Fade(FPalette.Text, 16)));
  if ARow.Mark <> rmNone then
  begin
    // karsilastirma: eklenen yesil, silinen kirmizi, degisen turuncu
    case ARow.Mark of
      rmAdded: Color := STRING_COLOR;
      rmRemoved: Color := WARN_COLOR;
    else
      Color := GROW_COLOR;
    end;
    if ARow <> FSelected then
      C.DrawRoundRect(RectF(R.Left + 4, R.Top + 1, R.Right, R.Bottom - 1), 5, 5,
        FillPaint(Fade(Color, 30)));
    C.DrawRoundRect(RectF(R.Left, R.Top + 4, R.Left + 3, R.Bottom - 4), 1.5, 1.5,
      FillPaint(Color));
  end;
  if ARow.Match then
  begin
    // aranan metnin gectigi satir
    C.DrawRoundRect(RectF(R.Left + 4, R.Top + 1, R.Right, R.Bottom - 1), 5, 5,
      FillPaint(Fade(GROW_COLOR, IfThen(ARow = FSelected, 70, 40))));
    C.DrawRoundRect(RectF(R.Right - 3, R.Top + 5, R.Right, R.Bottom - 5), 1.5, 1.5,
      FillPaint(GROW_COLOR));
  end;

  // ust duzeylerin kilavuz cizgileri
  Line := LinePaint(FPalette.Grid, 1);
  for i := 1 to ARow.Level do
  begin
    X := R.Left + MARGIN + (i - 1) * INDENT + 7.5;
    C.DrawLine(X, R.Top, X, R.Bottom, Line);
  end;

  X := R.Left + MARGIN + ARow.Level * INDENT;
  Y := R.CenterPoint.Y;
  Base := R.Top + 15;
  Right := R.Right - 8;
  if ARow.Items.Count > 0 then
  begin
    Line := LinePaint(FPalette.Dim, 1.5);
    if ARow.Expanded then
    begin
      C.DrawLine(X + 3.5, Y - 2, X + 7.5, Y + 2, Line);
      C.DrawLine(X + 7.5, Y + 2, X + 11.5, Y - 2, Line);
    end
    else
    begin
      C.DrawLine(X + 5.5, Y - 4, X + 9.5, Y, Line);
      C.DrawLine(X + 9.5, Y, X + 5.5, Y + 4, Line);
    end;
  end;
  X := X + INDENT + 2;

  if ARow.Level = 0 then
    F := MakeFont(12, True)
  else
    F := MonoFont(12);
  if ARow.Key <> '' then
  begin
    Color := FPalette.Text;
    if ARow.IsIndex then
      Color := FPalette.Dim;
    Txt := Fit(ARow.Key, F, Right - X, False);
    TextOut(C, Txt, X, Base, F, Color);
    X := X + F.MeasureText(Txt);
  end;
  F := MonoFont(12);

  case ARow.Kind of
    rkSection:
      Exit;
    rkObject, rkArray:
      begin
        // eleman sayisi
        Small := MonoFont(10.5);
        if ARow.Kind = rkArray then
          Txt := Format('[%d]', [ARow.Count])
        else
          Txt := '{' + IntToStr(ARow.Count) + '}';
        Badge := RectF(X + 7, R.Top + 4, X + 17 + Small.MeasureText(Txt), R.Bottom - 4);
        if Badge.Right > Right then
          Exit;
        C.DrawRoundRect(Badge, 7, 7, FillPaint(Fade(FPalette.Text, 24)));
        TextOut(C, Txt, Badge.CenterPoint.X, R.Top + 14.5, Small, FPalette.Dim, taCenter);
        X := Badge.Right + 8;
        if not ARow.Expanded and (ARow.Value <> '') and (Right - X > 40) then
          TextOut(C, Fit(ARow.Value, F, Right - X, False), X, Base, F, Fade(FPalette.Dim, 190));
        Exit;
      end;
    rkString:
      Color := STRING_COLOR;
    rkNumber:
      Color := NUMBER_COLOR;
    rkBool:
      Color := BOOL_COLOR;
    rkNote:
      Color := GROW_COLOR;
    rkNull:
      Color := FPalette.Dim;
  else
    Color := FPalette.Text;
  end;
  if ARow.Key <> '' then
  begin
    TextOut(C, ':', X, Base, F, FPalette.Dim);
    X := X + F.MeasureText(': ');
  end;
  if (ARow.Value2 <> '') and (Right - X > 60) then
  begin
    // eski deger, ok, yeni deger; sigmiyorsa yer ikisi arasinda bolunur
    Half := (Right - X - F.MeasureText(ARROW)) / 2;
    Limit := F.MeasureText(ARow.Value);
    if Limit + F.MeasureText(ARow.Value2) > 2 * Half then
      if F.MeasureText(ARow.Value2) < Half then
        Limit := 2 * Half - F.MeasureText(ARow.Value2)
      else
        Limit := Min(Limit, Half);
    Txt := Fit(ARow.Value, F, Limit + 1, False);
    TextOut(C, Txt, X, Base, F, WARN_COLOR);
    X := X + F.MeasureText(Txt);
    TextOut(C, ARROW, X, Base, F, FPalette.Dim);
    X := X + F.MeasureText(ARROW);
    TextOut(C, Fit(ARow.Value2, F, Right - X, False), X, Base, F, STRING_COLOR);
  end
  else if Right - X > 12 then
    TextOut(C, Fit(ARow.Value, F, Right - X, False), X, Base, F, Color);
end;

end.
