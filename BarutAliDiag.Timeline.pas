unit BarutAliDiag.Timeline;

{ HTTP isteklerinin zaman cizelgesi. Arka arkaya gelen istekler bir grup olur
  (genelde tek bir kullanici islemi); her grup kendi zaman ekseninde cizilir.
  Yan yana duran cubuklar sirayla, alt alta duranlar ayni anda gitmistir. }

interface

uses
  System.Types, System.UITypes, System.Classes, System.Skia, Winapi.Messages,
  Vcl.Controls, Vcl.StdCtrls, BarutAliDiag.Graph;

type
  TDiagRequest = record
    Id: Pointer;       // paneldeki kayit
    Name: string;      // metod ve adres
    Path: string;      // adresin sunucu ve parametreler disinda kalani
    Status: string;
    StartMs: Int64;    // gun ici degil, surekli artan milisaniye
    EndMs: Int64;
    Issue: TDiagIssue;
  end;

  TDiagRequestGroup = record
    Items: TArray<TDiagRequest>; // baslama sirasiyla
    StartMs, EndMs: Int64;
    Longest: Int64;
    MaxParallel: Integer;
    Waited: Integer;   // baska istek surmezken baslayanlar, ilki haric
    function SpanMs: Int64;
    { Istekler sirayla gittigi icin belirgin zaman harcanmis }
    function IsSerial: Boolean;
    function Summary: string;
  end;

  TDiagTimeline = class(TDiagCanvasControl)
  strict private
    FGroups: TArray<TDiagRequestGroup>; // en yeni basta
    FScrollBar: TScrollBar;
    FHover: TPointF;                    // X < 0: fare cizelgede degil
    FOnOpen: TNotifyEvent;
    function ContentHeight: Integer;
    function TopOffset: Integer;
    procedure UpdateScroll;
    procedure Scrolled(Sender: TObject);
    procedure SetScrollBar(AValue: TScrollBar);
    procedure DrawGroup(const C: ISkCanvas; const G: TDiagRequestGroup;
      const ADest: TRectF; ATop: Single);
    procedure DrawTip(const C: ISkCanvas; const ADest: TRectF);
    function RequestAt(Y: Single; out AGroup, AItem: Integer): Boolean;
    procedure CMMouseLeave(var AMessage: TMessage); message CM_MOUSELEAVE;
    procedure WMMouseWheel(var AMessage: TWMMouseWheel); message WM_MOUSEWHEEL;
  strict protected
    procedure Draw(const ACanvas: ISkCanvas; const ADest: TRectF;
      const AOpacity: Single); override;
  protected
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure DblClick; override;
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetRequests(const AItems: TArray<TDiagRequest>);
    { Farenin altindaki istek; yoksa nil }
    function HoverId: Pointer;
    property Groups: TArray<TDiagRequestGroup> read FGroups;
    property ScrollBar: TScrollBar read FScrollBar write SetScrollBar;
    { Istege cift tiklandi }
    property OnOpen: TNotifyEvent read FOnOpen write FOnOpen;
  end;

{ Istekleri gruplara ayirir; en yeni grup basta }
function GroupRequests(const AItems: TArray<TDiagRequest>): TArray<TDiagRequestGroup>;

implementation

uses
  Winapi.Windows, System.SysUtils, System.Math, System.DateUtils, System.Generics.Collections,
  System.Generics.Defaults, BarutAliDiag.Lang;

const
  GROUP_GAP_MS = 500;    // bu kadar istek gelmezse yeni grup baslar
  SERIAL_LOSS_MS = 200;  // en uzun istegin ustune binen sure bundan kucukse onemsiz
  HEADER_H = 40;
  ROW_H = 18;
  GROUP_SPACE = 12;
  MARGIN = 8;
  BAR_COLOR = TAlphaColor($FF3E9BF0);

{ TDiagRequestGroup }

function TDiagRequestGroup.SpanMs: Int64;
begin
  Result := EndMs - StartMs;
end;

function TDiagRequestGroup.IsSerial: Boolean;
begin
  Result := (Waited > 0) and (SpanMs - Longest >= SERIAL_LOSS_MS);
end;

function TDiagRequestGroup.Summary: string;
begin
  Result := Format(Tx('%d requests, %d ms'), [Length(Items), SpanMs]);
  if Length(Items) = 1 then
    Exit;
  if MaxParallel = 1 then
    Result := Result + Tx(', all one after another')
  else if Waited = 0 then
    Result := Result + Format(Tx(', at most %d at the same time'), [MaxParallel])
  else
    Result := Result + Format(Tx(', in %d steps, at most %d at the same time'), [Waited + 1, MaxParallel]);
  Result := Result + Format(Tx(', longest %d ms'), [Longest]);
end;

function GroupRequests(const AItems: TArray<TDiagRequest>): TArray<TDiagRequestGroup>;
var
  A: TArray<TDiagRequest>;
  G: TDiagRequestGroup;
  i, First: Integer;

  procedure Close(ALast: Integer);
  var
    k, j, N: Integer;
    Reach: Int64;
  begin
    G := Default(TDiagRequestGroup);
    G.Items := Copy(A, First, ALast - First + 1);
    G.StartMs := G.Items[0].StartMs;
    Reach := G.Items[0].EndMs;
    for k := 0 to High(G.Items) do
    begin
      if (k > 0) and (G.Items[k].StartMs >= Reach) then
        Inc(G.Waited);
      Reach := Max(Reach, G.Items[k].EndMs);
      G.Longest := Max(G.Longest, G.Items[k].EndMs - G.Items[k].StartMs);
      N := 1; // bu istek baslarken surmekte olanlar
      for j := 0 to k - 1 do
        if G.Items[j].EndMs > G.Items[k].StartMs then
          Inc(N);
      G.MaxParallel := Max(G.MaxParallel, N);
    end;
    G.EndMs := Reach;
    Result := [G] + Result;
  end;

var
  Reach: Int64;
begin
  Result := nil;
  if AItems = nil then
    Exit;
  A := Copy(AItems);
  TArray.Sort<TDiagRequest>(A, TComparer<TDiagRequest>.Construct(
    function(const L, R: TDiagRequest): Integer
    begin
      Result := CompareValue(L.StartMs, R.StartMs);
      if Result = 0 then
        Result := CompareValue(L.EndMs, R.EndMs);
    end));
  First := 0;
  Reach := A[0].EndMs;
  for i := 1 to High(A) do
  begin
    if A[i].StartMs - Reach > GROUP_GAP_MS then
    begin
      Close(i - 1);
      First := i;
    end;
    Reach := Max(Reach, A[i].EndMs);
  end;
  Close(High(A));
end;

function GroupHeight(const G: TDiagRequestGroup): Integer;
begin
  Result := HEADER_H + Length(G.Items) * ROW_H + GROUP_SPACE;
end;

{ Sigmayan metni kisaltir; adreste son parcalar ayirt edicidir, bas kesilir }
function Fit(const AText: string; const AFont: ISkFont; AWidth: Single;
  ACutStart: Boolean): string;
begin
  Result := AText;
  if AFont.MeasureText(Result) <= AWidth then
    Exit;
  while (Result <> '') and (AFont.MeasureText('...' + Result) > AWidth) do
    if ACutStart then
      Delete(Result, 1, 1)
    else
      SetLength(Result, Length(Result) - 1);
  if Result <> '' then
    if ACutStart then
      Result := '...' + Result
    else
      Result := Result + '...';
end;

{ TDiagTimeline }

constructor TDiagTimeline.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FHover := PointF(-1, -1);
end;

procedure TDiagTimeline.SetScrollBar(AValue: TScrollBar);
begin
  FScrollBar := AValue;
  FScrollBar.OnChange := Scrolled;
  UpdateScroll;
end;

procedure TDiagTimeline.SetRequests(const AItems: TArray<TDiagRequest>);
var
  Old: Integer;
begin
  Old := ContentHeight;
  FGroups := GroupRequests(AItems);
  UpdateScroll;
  // kullanici asagi kaydirdiysa yeni gelenler baktigi yeri kaydirmasin
  if (FScrollBar <> nil) and FScrollBar.Enabled and (FScrollBar.Position > 0) and
     (ContentHeight > Old) then
    FScrollBar.Position := FScrollBar.Position + ContentHeight - Old;
  Redraw;
end;

function TDiagTimeline.ContentHeight: Integer;
var
  i: Integer;
begin
  Result := MARGIN;
  for i := 0 to High(FGroups) do
    Inc(Result, GroupHeight(FGroups[i]));
end;

function TDiagTimeline.TopOffset: Integer;
begin
  if (FScrollBar <> nil) and FScrollBar.Enabled then
    Result := FScrollBar.Position
  else
    Result := 0;
end;

procedure TDiagTimeline.UpdateScroll;
var
  H, View: Integer;
begin
  if FScrollBar = nil then
    Exit;
  H := ContentHeight;
  View := Max(1, Trunc(Height / ScaleFactor));
  FScrollBar.Enabled := H > View;
  if not FScrollBar.Enabled then
    Exit;
  // PageSize Max'tan buyuk olamaz; sirayla genisletilir
  FScrollBar.PageSize := 0;
  FScrollBar.SetParams(Min(FScrollBar.Position, H - View), 0, H);
  FScrollBar.PageSize := View;
  FScrollBar.LargeChange := View;
  FScrollBar.SmallChange := ROW_H;
end;

procedure TDiagTimeline.Scrolled(Sender: TObject);
begin
  Redraw;
end;

procedure TDiagTimeline.Resize;
begin
  inherited;
  UpdateScroll;
end;

{ VCL tekerlegi odaktaki kontrole yollar; cizelge odak almadan da kaymali }
procedure TDiagTimeline.WMMouseWheel(var AMessage: TWMMouseWheel);
begin
  AMessage.Result := 1;
  if (FScrollBar <> nil) and FScrollBar.Enabled then
    FScrollBar.Position := EnsureRange(FScrollBar.Position -
      AMessage.WheelDelta * 3 * ROW_H div WHEEL_DELTA, 0,
      FScrollBar.Max - FScrollBar.PageSize);
end;

procedure TDiagTimeline.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  FHover := PointF(X / ScaleFactor, Y / ScaleFactor);
  Redraw;
end;

procedure TDiagTimeline.CMMouseLeave(var AMessage: TMessage);
begin
  inherited;
  FHover := PointF(-1, -1);
  Redraw;
end;

procedure TDiagTimeline.DblClick;
begin
  inherited;
  if (HoverId <> nil) and Assigned(FOnOpen) then
    FOnOpen(Self);
end;

function TDiagTimeline.RequestAt(Y: Single; out AGroup, AItem: Integer): Boolean;
var
  i: Integer;
  Top: Single;
begin
  Result := False;
  Top := MARGIN - TopOffset;
  for i := 0 to High(FGroups) do
  begin
    if (Y >= Top + HEADER_H) and
       (Y < Top + HEADER_H + Length(FGroups[i].Items) * ROW_H) then
    begin
      AGroup := i;
      AItem := EnsureRange(Trunc((Y - Top - HEADER_H) / ROW_H), 0,
        High(FGroups[i].Items));
      Exit(True);
    end;
    Top := Top + GroupHeight(FGroups[i]);
  end;
end;

function TDiagTimeline.HoverId: Pointer;
var
  G, i: Integer;
begin
  Result := nil;
  if (FHover.X >= 0) and RequestAt(FHover.Y, G, i) then
    Result := FGroups[G].Items[i].Id;
end;

procedure TDiagTimeline.Draw(const ACanvas: ISkCanvas; const ADest: TRectF;
  const AOpacity: Single);
var
  i: Integer;
  Top: Single;
begin
  inherited;
  if ADest.Width < 120 then
    Exit;
  if FGroups = nil then
  begin
    TextOut(ACanvas, Tx('Fills as HTTP requests arrive'), ADest.CenterPoint.X,
      ADest.CenterPoint.Y, MakeFont(11), FPalette.Dim, taCenter);
    Exit;
  end;
  Top := ADest.Top + MARGIN - TopOffset;
  for i := 0 to High(FGroups) do
  begin
    if Top > ADest.Bottom then
      Break;
    if Top + GroupHeight(FGroups[i]) > ADest.Top then
      DrawGroup(ACanvas, FGroups[i], ADest, Top);
    Top := Top + GroupHeight(FGroups[i]);
  end;
  DrawTip(ACanvas, ADest);
end;

procedure TDiagTimeline.DrawGroup(const C: ISkCanvas; const G: TDiagRequestGroup;
  const ADest: TRectF; ATop: Single);
const
  STEPS: array[0..3] of Integer = (1, 2, 5, 10);
  COLORS: array[TDiagIssue] of TAlphaColor = (BAR_COLOR, GROW_COLOR, WARN_COLOR);
var
  Card, Bar: TRectF;
  Small, Tiny: ISkFont;
  Dash: ISkPaint;
  Color: TAlphaColor;
  Left, Right, Scale, X, Y, W, PrevX: Single;
  i, k: Integer;
  Step, V, Pow, Reach: Int64;
  Txt: string;
begin
  Card := RectF(ADest.Left + MARGIN, ATop, ADest.Right - MARGIN,
    ATop + GroupHeight(G) - 6);
  DrawCard(C, Card);
  Small := MakeFont(11);
  Tiny := MakeFont(10);

  Txt := FormatDateTime('hh:nn:ss', IncMilliSecond(0, G.StartMs));
  TextOut(C, Txt, Card.Left + 10, Card.Top + 16, MakeFont(11, True), FPalette.Text);
  X := Card.Left + 20 + MakeFont(11, True).MeasureText(Txt);
  Color := FPalette.Dim;
  if G.IsSerial then
    Color := GROW_COLOR;
  TextOut(C, Fit(G.Summary, Small, Card.Right - 10 - X, False), X, Card.Top + 16,
    Small, Color);

  Left := Card.Left + 10 + Min(240, (Card.Width - 20) * 0.42);
  Right := Card.Right - 10;
  Scale := (Right - Left) / Max(1, G.SpanMs);

  // eksen: 60 pikselden sik olmayan yuvarlak araliklar
  Pow := 1;
  repeat
    for k := 0 to High(STEPS) do
    begin
      Step := STEPS[k] * Pow;
      if Step * Scale >= 60 then
        Break;
    end;
    Pow := Pow * 10;
  until (Step * Scale >= 60) or (Step > G.SpanMs);
  Dash := LinePaint(FPalette.Grid, 1);
  Dash.PathEffect := TSkPathEffect.MakeDash([3, 4], 0);
  V := 0;
  while V <= G.SpanMs do
  begin
    X := Left + V * Scale;
    C.DrawLine(X, Card.Top + HEADER_H - 4, X, Card.Bottom - 4, Dash);
    if V = 0 then
      Txt := '0'
    else if Step >= 1000 then
      Txt := FormatFloat('0.#', V / 1000) + Tx(' s')
    else
      Txt := IntToStr(V) + ' ms';
    W := Tiny.MeasureText(Txt);
    TextOut(C, Txt, EnsureRange(X - W / 2, Left, Right - W), Card.Top + HEADER_H - 8,
      Tiny, FPalette.Dim);
    Inc(V, Step);
  end;

  Reach := G.Items[0].StartMs;
  PrevX := Left;
  for i := 0 to High(G.Items) do
  begin
    Y := Card.Top + HEADER_H + i * ROW_H;
    if (Y + ROW_H >= ADest.Top) and (Y <= ADest.Bottom) then
    begin
      if (FHover.X >= 0) and (FHover.Y >= Y) and (FHover.Y < Y + ROW_H) then
        C.DrawRect(RectF(Card.Left + 1, Y, Card.Right - 1, Y + ROW_H),
          FillPaint(Fade(FPalette.Text, 22)));
      Color := COLORS[G.Items[i].Issue];
      Txt := Fit(G.Items[i].Path, Small, Left - Card.Left - 20, True);
      if G.Items[i].Issue = diNone then
        TextOut(C, Txt, Card.Left + 10, Y + 13, Small, FPalette.Text)
      else
        TextOut(C, Txt, Card.Left + 10, Y + 13, Small, Color);

      Bar.Left := Left + (G.Items[i].StartMs - G.StartMs) * Scale;
      Bar.Right := Max(Bar.Left + 2, Left + (G.Items[i].EndMs - G.StartMs) * Scale);
      Bar.Top := Y + 4;
      Bar.Bottom := Y + ROW_H - 4;
      // onceki bittikten sonra baslayan istek: basamak cizgisi
      if (i > 0) and (G.Items[i].StartMs >= Reach) then
      begin
        Dash := LinePaint(Fade(GROW_COLOR, 170), 1);
        C.DrawLine(PrevX, Y - 4, PrevX, Bar.CenterPoint.Y, Dash);
        C.DrawLine(PrevX, Bar.CenterPoint.Y, Bar.Left, Bar.CenterPoint.Y, Dash);
      end;
      C.DrawRoundRect(Bar, 2, 2, FillPaint(Color));
      Txt := IntToStr(G.Items[i].EndMs - G.Items[i].StartMs);
      W := Tiny.MeasureText(Txt);
      if Bar.Right + W + 6 <= Right then
        TextOut(C, Txt, Bar.Right + 4, Y + 13, Tiny, FPalette.Dim)
      else if Bar.Width > W + 8 then
        TextOut(C, Txt, Bar.Right - 4, Y + 12.5, Tiny, TAlphaColors.Black, taRightJustify)
      else
        TextOut(C, Txt, Bar.Left - 4, Y + 13, Tiny, FPalette.Dim, taRightJustify);
    end;
    if G.Items[i].EndMs >= Reach then
    begin
      Reach := G.Items[i].EndMs;
      PrevX := Left + (Reach - G.StartMs) * Scale;
    end;
  end;
end;

procedure TDiagTimeline.DrawTip(const C: ISkCanvas; const ADest: TRectF);
var
  G, i: Integer;
  R: TDiagRequest;
  Small: ISkFont;
  Tip: TRectF;
  W: Single;
  Line1, Line2: string;
begin
  if (FHover.X < 0) or not RequestAt(FHover.Y, G, i) then
    Exit;
  R := FGroups[G].Items[i];
  Small := MakeFont(11);
  Line1 := Fit(R.Name, Small, ADest.Width - 32, False);
  Line2 := Fit(Format(Tx('%s   %d ms   start %s (+%d ms)'), [R.Status,
    R.EndMs - R.StartMs, FormatDateTime('hh:nn:ss.zzz', IncMilliSecond(0, R.StartMs)),
    R.StartMs - FGroups[G].StartMs]), Small, ADest.Width - 32, False);
  W := Max(Small.MeasureText(Line1), Small.MeasureText(Line2)) + 16;
  Tip.Left := EnsureRange(FHover.X - W / 2, ADest.Left + 8,
    Max(ADest.Left + 8, ADest.Right - 8 - W));
  Tip.Right := Tip.Left + W;
  Tip.Top := FHover.Y + 20;
  if Tip.Top + 38 > ADest.Bottom then
    Tip.Top := FHover.Y - 48;
  Tip.Bottom := Tip.Top + 38;
  C.DrawRoundRect(Tip, 5, 5, FillPaint(Fade(FPalette.Text, 240)));
  TextOut(C, Line1, Tip.Left + 8, Tip.Top + 15, Small, FPalette.Back);
  TextOut(C, Line2, Tip.Left + 8, Tip.Top + 31, Small, FPalette.Back);
end;

end.
