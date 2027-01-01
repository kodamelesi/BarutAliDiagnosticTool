unit BarutAliDiag.Graph;

{ Skia ile cizilen tanilama grafikleri:
  - TDiagGraph: kart icinde kayan zaman serisi (CPU, bellek)
  - TDiagTiles: kucuk sayac kartlari (GDI, USER, handle, thread)
  - TDiagStrip: grafikler gizliyken hepsinin tek satirlik ozeti
  Cizim yazilimsaldir (Raster); IDE icinde ekran karti surucusune bagli degildir. }

interface

uses
  System.Types, System.UITypes, System.Classes, System.Skia, Winapi.Messages,
  Vcl.Controls, Vcl.Graphics, Vcl.Skia;

const
  DIAG_GRAPH_CAPACITY = 600; // 1 sn orneklemede 10 dakika
  WARN_COLOR = TAlphaColor($FFE5534B);
  GROW_COLOR = TAlphaColor($FFE0A030);

type
  TDiagPalette = record
    Back: TAlphaColor;    // panel zemini
    Card: TAlphaColor;    // kart zemini
    Border: TAlphaColor;
    Grid: TAlphaColor;
    Text: TAlphaColor;
    Dim: TAlphaColor;     // ikincil yazi
    { IDE temasinin zemin ve yazi renginden acik/koyu uyumlu palet uretir }
    class function Make(ABack, AText: TColor): TDiagPalette; static;
  end;

  TDiagCanvasControl = class(TSkCustomWinControl)
  strict protected
    FPalette: TDiagPalette;
    FFace, FFaceBold: ISkTypeface;
    procedure SetPalette(const AValue: TDiagPalette);
    function MakeFont(ASize: Single; ABold: Boolean = False): ISkFont;
    procedure TextOut(const C: ISkCanvas; const AText: string; X, Y: Single;
      const AFont: ISkFont; AColor: TAlphaColor; AAlign: TAlignment = taLeftJustify);
    procedure DrawCard(const C: ISkCanvas; const R: TRectF);
  public
    constructor Create(AOwner: TComponent); override;
    property Palette: TDiagPalette read FPalette write SetPalette;
  end;

  TDiagIssue = (diNone, diWarning, diError);

  TDiagSample = record
    Value: Single;
    Time: TDateTime;
    Mark: Integer;  // 0: yok, n: olcum baslangici, -n: olcum sonu
    Freeze: Boolean; // program bu sirada yanit vermiyordu
    Issue: TDiagIssue;   // bu saniyede gelen en agir kayit
    IssueCount: Integer;
    IssueText: string;
  end;

  TDiagGraph = class(TDiagCanvasControl)
  strict private
    FSamples: array[0..DIAG_GRAPH_CAPACITY - 1] of TDiagSample;
    FCount: Integer;
    FHead: Integer;          // bir sonraki yazma pozisyonu
    FPendingMark: Integer;
    FMinScale, FMaxScale: Single;
    FLineColor: TAlphaColor;
    FTitle, FUnitText, FDetail: string;
    FHoverX: Single;         // < 0: fare grafikte degil
    function SampleAt(AIndex: Integer): TDiagSample; // 0 = en eski
    function ScaleFor(AFirst: Integer): Single;
    function ValueText(AValue: Single): string;
    procedure CMMouseLeave(var AMessage: TMessage); message CM_MOUSELEAVE;
  strict protected
    procedure Draw(const ACanvas: ISkCanvas; const ADest: TRectF;
      const AOpacity: Single); override;
  protected
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure AddValue(AValue: Single; const ADetail: string);
    { Bir sonraki ornege dikey olcum cizgisi koyar }
    procedure AddMark(AMark: Integer);
    { Bu araliktaki ornekleri kirmizi seritle isaretler }
    { Son ornege yavas/hatali kayit noktasi koyar; ayni saniyedekiler birlesir }
    procedure MarkIssue(AIssue: TDiagIssue; const AText: string);
    procedure MarkFreeze(AStart, AEnd: TDateTime);
    procedure Clear;
    { En eski basta }
    function Samples: TArray<TDiagSample>;
    property Title: string read FTitle write FTitle;
    property UnitText: string read FUnitText write FUnitText;
    { Olcegin ust siniri bu iki deger arasinda kendiliginden secilir;
      MaxScale = 0 ust sinirsiz demektir }
    property MinScale: Single read FMinScale write FMinScale;
    property MaxScale: Single read FMaxScale write FMaxScale;
    property LineColor: TAlphaColor read FLineColor write FLineColor;
  end;

  { Grafiklerdeki isaretlerin anlamini tek satirda gosterir }
  TDiagLegend = class(TDiagCanvasControl)
  strict private
    procedure CMHintShow(var AMessage: TCMHintShow); message CM_HINTSHOW;
  strict protected
    procedure Draw(const ACanvas: ISkCanvas; const ADest: TRectF;
      const AOpacity: Single); override;
  end;

  TDiagTile = record
    Title: string;
    Color: TAlphaColor;
    Limit: Integer;          // 0: sinir yok (GDI/USER: surec basina 10000)
    Base: Integer;           // surece baglanildigindaki deger
    Values: TArray<Integer>; // en yeni sonda
    History: TArray<Integer>; // rapor icin, grafikler kadar geriye
  end;

  TDiagTiles = class(TDiagCanvasControl)
  strict private
    FTiles: TArray<TDiagTile>;
    procedure DrawTile(const C: ISkCanvas; const R: TRectF; const T: TDiagTile);
  strict protected
    procedure Draw(const ACanvas: ISkCanvas; const ADest: TRectF;
      const AOpacity: Single); override;
  public
    procedure AddTile(const ATitle: string; AColor: TAlphaColor; ALimit: Integer = 0);
    procedure AddValues(const AValues: array of Integer);
    procedure Clear;
    property Tiles: TArray<TDiagTile> read FTiles;
  end;

  TDiagStripCell = record
    Title, Text: string;
    Color: TAlphaColor;
    MinSpan: Single;         // kucuk grafigin en dar deger araligi
    Limit: Single;           // 0: sinir yok
    Values: TArray<Single>;  // en yeni sonda
  end;

  { Grafikler gizliyken gosterilen tek satir: her deger icin ad, son deger ve
    son bir dakikanin kucuk grafigi }
  TDiagStrip = class(TDiagCanvasControl)
  strict private
    FCells: TArray<TDiagStripCell>;
  strict protected
    procedure Draw(const ACanvas: ISkCanvas; const ADest: TRectF;
      const AOpacity: Single); override;
  public
    procedure AddCell(const ATitle: string; AColor: TAlphaColor; AMinSpan: Single;
      ALimit: Single = 0);
    procedure AddValues(const AValues: array of Single; const ATexts: array of string);
    procedure Clear;
    property OnClick;
  end;

  { Uzun bir is surerken paneli orten bekleme gostergesi: ilerleme halkasi, ortasinda
    yuzde, altinda baslik ve not. Kendi zamanlayicisiyla canlanir. }
  TDiagBusy = class(TDiagCanvasControl)
  strict private
    FTimer: TComponent;
    FPercent: Integer;
    FShown: Single;     // cizilen yuzde; hedefe yumusak yaklasir
    FTitle, FNote, FPercentFormat: string;
    procedure Tick(Sender: TObject);
    procedure SetPercent(AValue: Integer);
  strict protected
    procedure Draw(const ACanvas: ISkCanvas; const ADest: TRectF;
      const AOpacity: Single); override;
  public
    constructor Create(AOwner: TComponent); override;
    { Gosterge gorunurken True; zamanlayiciyi acar, yuzdeyi sifirdan baslatir }
    procedure SetRunning(AValue: Boolean);
    property Percent: Integer read FPercent write SetPercent;
    property Title: string read FTitle write FTitle;
    property Note: string read FNote write FNote;
    property PercentFormat: string read FPercentFormat write FPercentFormat; // '%d%%'
  end;

function Fade(AColor: TAlphaColor; AAlpha: Byte): TAlphaColor;
{ Sigmayan metni '...' ile kisaltir; ACutStart ise bas taraf kesilir }
function Fit(const AText: string; const AFont: ISkFont; AWidth: Single;
  ACutStart: Boolean): string;
function FillPaint(AColor: TAlphaColor): ISkPaint;
function LinePaint(AColor: TAlphaColor; AWidth: Single): ISkPaint;

implementation

uses
  System.SysUtils, System.Math, Winapi.Windows, Vcl.ExtCtrls, BarutAliDiag.Lang;

const
  SAMPLE_STEP = 3;      // ornek basina en az yatay piksel
  MIN_WINDOW = 60;      // grafik genisligi en az bu kadar saniyeyi gosterir
  TILE_HISTORY = 60;
  ISSUE_COLORS: array[TDiagIssue] of TAlphaColor = (0, GROW_COLOR, WARN_COLOR);

function ToAlpha(AColor: TColor): TAlphaColor;
var
  C: Cardinal;
begin
  C := Cardinal(ColorToRGB(AColor));
  Result := TAlphaColor($FF000000 or ((C and $FF) shl 16) or (C and $FF00) or
    ((C shr 16) and $FF));
end;

function Mix(A, B: TAlphaColor; AAmount: Single): TAlphaColor;
var
  X, Y, R: TAlphaColorRec;
begin
  X.Color := A;
  Y.Color := B;
  R.A := 255;
  R.R := Round(X.R + (Y.R - X.R) * AAmount);
  R.G := Round(X.G + (Y.G - X.G) * AAmount);
  R.B := Round(X.B + (Y.B - X.B) * AAmount);
  Result := R.Color;
end;

function Fade(AColor: TAlphaColor; AAlpha: Byte): TAlphaColor;
begin
  TAlphaColorRec(Result).Color := AColor;
  TAlphaColorRec(Result).A := AAlpha;
end;

function Fit(const AText: string; const AFont: ISkFont; AWidth: Single;
  ACutStart: Boolean): string;
const
  DOTS = '...';
var
  Lo, Hi, Mid: Integer;

  function Part(ALen: Integer): string;
  begin
    if ACutStart then
      Result := DOTS + Copy(AText, Length(AText) - ALen + 1, ALen)
    else
      Result := Copy(AText, 1, ALen) + DOTS;
  end;

begin
  if AFont.MeasureText(AText) <= AWidth then
    Exit(AText);
  // sigan en uzun parca; uzun degerlerde karakter karakter kisaltmak yavastir
  Lo := 0;
  Hi := Length(AText) - 1;
  while Lo < Hi do
  begin
    Mid := (Lo + Hi + 1) div 2;
    if AFont.MeasureText(Part(Mid)) <= AWidth then
      Lo := Mid
    else
      Hi := Mid - 1;
  end;
  if Lo = 0 then
    Exit('');
  Result := Part(Lo);
end;

function FillPaint(AColor: TAlphaColor): ISkPaint;
begin
  Result := TSkPaint.Create;
  Result.AntiAlias := True;
  Result.Color := AColor;
end;

function LinePaint(AColor: TAlphaColor; AWidth: Single): ISkPaint;
begin
  Result := TSkPaint.Create(TSkPaintStyle.Stroke);
  Result.AntiAlias := True;
  Result.Color := AColor;
  Result.StrokeWidth := AWidth;
  Result.StrokeCap := TSkStrokeCap.Round;
  Result.StrokeJoin := TSkStrokeJoin.Round;
end;

{ Ornekleri yumusak ama tasmayan bir egriyle birlestirir: ara noktalar iki
  ornegin arasinda kaldigi icin gercekte olmayan tepe olusmaz. }
function CurvePath(const APoints: TArray<TPointF>; ABottom: Single;
  AClosed: Boolean): ISkPath;
var
  B: ISkPathBuilder;
  i: Integer;
  M: Single;
begin
  B := TSkPathBuilder.Create;
  B.MoveTo(APoints[0]);
  for i := 1 to High(APoints) do
  begin
    M := (APoints[i - 1].X + APoints[i].X) / 2;
    B.CubicTo(M, APoints[i - 1].Y, M, APoints[i].Y, APoints[i].X, APoints[i].Y);
  end;
  if AClosed then
  begin
    B.LineTo(APoints[High(APoints)].X, ABottom);
    B.LineTo(APoints[0].X, ABottom);
    B.Close;
  end;
  Result := B.Detach;
end;

procedure DrawSeries(const C: ISkCanvas; const APoints: TArray<TPointF>;
  ATop, ABottom: Single; AColor: TAlphaColor; AWidth: Single);
var
  P: ISkPaint;
  Line: ISkPath;
begin
  if Length(APoints) < 2 then
    Exit;
  P := FillPaint(TAlphaColors.White);
  P.Shader := TSkShader.MakeGradientLinear(PointF(0, ATop), PointF(0, ABottom),
    Fade(AColor, 120), Fade(AColor, 6));
  C.DrawPath(CurvePath(APoints, ABottom, True), P);
  Line := CurvePath(APoints, ABottom, False);
  C.DrawPath(Line, LinePaint(Fade(AColor, 50), AWidth * 3));
  C.DrawPath(Line, LinePaint(AColor, AWidth));
end;

{ TDiagPalette }

class function TDiagPalette.Make(ABack, AText: TColor): TDiagPalette;
begin
  Result.Back := ToAlpha(ABack);
  Result.Text := ToAlpha(AText);
  Result.Card := Mix(Result.Back, Result.Text, 0.05);
  Result.Border := Mix(Result.Back, Result.Text, 0.14);
  Result.Grid := Mix(Result.Back, Result.Text, 0.13);
  Result.Dim := Mix(Result.Back, Result.Text, 0.62);
end;

{ TDiagCanvasControl }

constructor TDiagCanvasControl.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  BackendRender := TSkControlRenderBackend.Raster;
  FFace := TSkTypeface.MakeFromName('Segoe UI', TSkFontStyle.Normal);
  FFaceBold := TSkTypeface.MakeFromName('Segoe UI Semibold', TSkFontStyle.Normal);
  SetPalette(TDiagPalette.Make(clWindow, clWindowText));
end;

procedure TDiagCanvasControl.SetPalette(const AValue: TDiagPalette);
begin
  FPalette := AValue;
  BackgroundColor := AValue.Back;
  Redraw;
end;

function TDiagCanvasControl.MakeFont(ASize: Single; ABold: Boolean): ISkFont;
begin
  if ABold then
    Result := TSkFont.Create(FFaceBold, ASize)
  else
    Result := TSkFont.Create(FFace, ASize);
  Result.Edging := TSkFontEdging.AntiAlias;
  Result.Subpixel := True;
end;

procedure TDiagCanvasControl.TextOut(const C: ISkCanvas; const AText: string;
  X, Y: Single; const AFont: ISkFont; AColor: TAlphaColor; AAlign: TAlignment);
begin
  case AAlign of
    taRightJustify: X := X - AFont.MeasureText(AText);
    taCenter: X := X - AFont.MeasureText(AText) / 2;
  end;
  C.DrawSimpleText(AText, X, Y, AFont, FillPaint(AColor));
end;

procedure TDiagCanvasControl.DrawCard(const C: ISkCanvas; const R: TRectF);
var
  B: TRectF;
begin
  C.DrawRoundRect(R, 8, 8, FillPaint(FPalette.Card));
  B := R;
  B.Inflate(-0.5, -0.5);
  C.DrawRoundRect(B, 7.5, 7.5, LinePaint(FPalette.Border, 1));
end;

{ TDiagBusy }

constructor TDiagBusy.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FPercentFormat := '%d%%';
  FTimer := TTimer.Create(Self);
  TTimer(FTimer).Enabled := False;
  TTimer(FTimer).Interval := 33;
  TTimer(FTimer).OnTimer := Tick;
end;

procedure TDiagBusy.SetRunning(AValue: Boolean);
begin
  if AValue and not TTimer(FTimer).Enabled then
    FShown := 0;
  TTimer(FTimer).Enabled := AValue;
end;

procedure TDiagBusy.SetPercent(AValue: Integer);
begin
  FPercent := EnsureRange(AValue, 0, 100);
end;

procedure TDiagBusy.Tick(Sender: TObject);
begin
  FShown := FShown + (FPercent - FShown) * 0.18;
  Redraw;
end;

procedure TDiagBusy.Draw(const ACanvas: ISkCanvas; const ADest: TRectF;
  const AOpacity: Single);
const
  C1 = TAlphaColor($FF4C9BF5);
  C2 = TAlphaColor($FF3CC8C8);
  RADIUS = 44;
  WIDTH = 7;
var
  Cx, Cy, Phase, Pulse: Single;
  Oval: TRectF;
  P: ISkPaint;
  Card: TRectF;
  i: Integer;
begin
  Cx := ADest.Left + ADest.Width / 2;
  Cy := ADest.Top + ADest.Height / 2 - 26;
  Phase := (GetTickCount mod 1600) / 1600;             // 0..1, 1,6 sn'de bir tur
  Pulse := 0.5 + 0.5 * Sin((GetTickCount mod 2400) / 2400 * 2 * Pi);

  Card := RectF(Cx - 150, Cy - 84, Cx + 150, Cy + 140);
  if Card.Width > ADest.Width - 16 then
    Card := RectF(ADest.Left + 8, Card.Top, ADest.Right - 8, Card.Bottom);
  DrawCard(ACanvas, Card);

  { Nabiz: halkanin arkasinda buyuyup sonen hale }
  P := TSkPaint.Create(TSkPaintStyle.Fill);
  P.AntiAlias := True;
  P.Shader := TSkShader.MakeGradientRadial(PointF(Cx, Cy), RADIUS + 26,
    [Fade(C1, Round(20 + 50 * Pulse)), Fade(C1, 0)]);
  ACanvas.DrawCircle(PointF(Cx, Cy), RADIUS + 26, P);

  { Iz }
  P := TSkPaint.Create(TSkPaintStyle.Stroke);
  P.AntiAlias := True;
  P.StrokeWidth := WIDTH;
  P.Color := FPalette.Grid;
  ACanvas.DrawCircle(PointF(Cx, Cy), RADIUS, P);

  Oval := RectF(Cx - RADIUS, Cy - RADIUS, Cx + RADIUS, Cy + RADIUS);
  { Ilerleme: tepeden baslar; gecis rengi dikis yerinde ayni renkle kapanir }
  if FShown > 0.3 then
  begin
    ACanvas.Save;
    ACanvas.Rotate(-90, Cx, Cy);
    P := TSkPaint.Create(TSkPaintStyle.Stroke);
    P.AntiAlias := True;
    P.StrokeWidth := WIDTH;
    P.StrokeCap := TSkStrokeCap.Round;
    P.Shader := TSkShader.MakeGradientSweep(PointF(Cx, Cy), [C1, C2, C1]);
    ACanvas.DrawArc(Oval, 0, FShown * 3.6, False, P);
    ACanvas.Restore;
  end;

  { Donen kuyruk: is surdugunu yuzde degismese de gosterir }
  Oval.Inflate(11, 11);
  for i := 0 to 11 do
  begin
    P := TSkPaint.Create(TSkPaintStyle.Stroke);
    P.AntiAlias := True;
    P.StrokeWidth := 2;
    P.StrokeCap := TSkStrokeCap.Round;
    P.Color := Fade(C2, 20 + i * 18);
    ACanvas.DrawArc(Oval, Phase * 360 - 90 + i * 6, 5, False, P);
  end;

  TextOut(ACanvas, Format(FPercentFormat, [Round(FShown)]), Cx, Cy + 8,
    MakeFont(22, True), FPalette.Text, taCenter);
  TextOut(ACanvas, Fit(FTitle, MakeFont(13, True), Card.Width - 24, False), Cx,
    Cy + RADIUS + 46, MakeFont(13, True), FPalette.Text, taCenter);
  TextOut(ACanvas, Fit(FNote, MakeFont(11), Card.Width - 24, False), Cx,
    Cy + RADIUS + 68, MakeFont(11), FPalette.Dim, taCenter);
end;

{ TDiagGraph }

constructor TDiagGraph.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FHoverX := -1;
  FMinScale := 1;
  FLineColor := TAlphaColors.Dodgerblue;
end;

procedure TDiagGraph.AddValue(AValue: Single; const ADetail: string);
begin
  FSamples[FHead].Value := AValue;
  FSamples[FHead].Time := Now;
  FSamples[FHead].Mark := FPendingMark;
  FSamples[FHead].Freeze := False;
  FSamples[FHead].Issue := diNone;
  FSamples[FHead].IssueCount := 0;
  FSamples[FHead].IssueText := '';
  FPendingMark := 0;
  FHead := (FHead + 1) mod DIAG_GRAPH_CAPACITY;
  if FCount < DIAG_GRAPH_CAPACITY then
    Inc(FCount);
  FDetail := ADetail;
  Redraw;
end;

procedure TDiagGraph.AddMark(AMark: Integer);
begin
  FPendingMark := AMark;
end;

procedure TDiagGraph.MarkIssue(AIssue: TDiagIssue; const AText: string);
var
  Idx: Integer;
begin
  if FCount = 0 then
    Exit;
  Idx := (FHead - 1 + DIAG_GRAPH_CAPACITY) mod DIAG_GRAPH_CAPACITY;
  Inc(FSamples[Idx].IssueCount);
  if AIssue > FSamples[Idx].Issue then
  begin
    FSamples[Idx].Issue := AIssue;
    FSamples[Idx].IssueText := AText;
  end;
  Redraw;
end;

procedure TDiagGraph.MarkFreeze(AStart, AEnd: TDateTime);
var
  i, Idx: Integer;
  Found: Boolean;
begin
  if FCount = 0 then
    Exit;
  Found := False;
  for i := 1 to FCount do
  begin
    Idx := (FHead - i + DIAG_GRAPH_CAPACITY) mod DIAG_GRAPH_CAPACITY;
    if FSamples[Idx].Time < AStart then
      Break;
    if FSamples[Idx].Time <= AEnd then
    begin
      FSamples[Idx].Freeze := True;
      Found := True;
    end;
  end;
  if not Found then // iki ornek arasina denk geldi
    FSamples[(FHead - 1 + DIAG_GRAPH_CAPACITY) mod DIAG_GRAPH_CAPACITY].Freeze := True;
  Redraw;
end;

procedure TDiagGraph.Clear;
begin
  FCount := 0;
  FHead := 0;
  FPendingMark := 0;
  FDetail := '';
  Redraw;
end;

function TDiagGraph.SampleAt(AIndex: Integer): TDiagSample;
begin
  Result := FSamples[(FHead - FCount + AIndex + 2 * DIAG_GRAPH_CAPACITY)
    mod DIAG_GRAPH_CAPACITY];
end;

{ Gorunen orneklerin tepesini 1/2/2,5/5 x 10^n basamagina yuvarlar }
function TDiagGraph.Samples: TArray<TDiagSample>;
var
  i: Integer;
begin
  SetLength(Result, FCount);
  for i := 0 to FCount - 1 do
    Result[i] := SampleAt(i);
end;

function TDiagGraph.ScaleFor(AFirst: Integer): Single;
const
  STEPS: array[0..4] of Single = (1, 2, 2.5, 5, 10);
var
  i: Integer;
  V, P: Single;
begin
  V := FMinScale;
  for i := AFirst to FCount - 1 do
    V := Max(V, SampleAt(i).Value * 1.1);
  P := Power(10, Floor(Log10(V)));
  Result := P * 10;
  for i := 0 to High(STEPS) do
    if P * STEPS[i] >= V * 0.9999 then
    begin
      Result := P * STEPS[i];
      Break;
    end;
  if FMaxScale > 0 then
    Result := Min(Result, FMaxScale);
end;

function TDiagGraph.ValueText(AValue: Single): string;
begin
  if AValue < 100 then
    Result := FormatFloat('0.0', AValue)
  else
    Result := FormatFloat('#,##0', AValue);
  Result := Result + ' ' + FUnitText;
end;

procedure TDiagGraph.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  FHoverX := X / ScaleFactor;
  Redraw;
end;

procedure TDiagGraph.CMMouseLeave(var AMessage: TMessage);
begin
  inherited;
  FHoverX := -1;
  Redraw;
end;

procedure TDiagGraph.Draw(const ACanvas: ISkCanvas; const ADest: TRectF;
  const AOpacity: Single);
var
  Card, Plot, Tip: TRectF;
  Small, Bold: ISkFont;
  Dash: ISkPaint;
  Pts: TArray<TPointF>;
  Dot: TPointF;
  S: TDiagSample;
  Scale, Step, X, Y, Hi, Sum, W: Single;
  i, First, N, Hover, Ago: Integer;
  Level: TDiagIssue;
  Txt, Note: string;
begin
  inherited;
  Card := RectF(ADest.Left + 8, ADest.Top + 4, ADest.Right - 8, ADest.Bottom - 4);
  if (Card.Width < 60) or (Card.Height < 40) then
    Exit;
  DrawCard(ACanvas, Card);
  Small := MakeFont(11);
  TextOut(ACanvas, FTitle, Card.Left + 12, Card.Top + 18, MakeFont(12, True), FPalette.Dim);

  Plot := RectF(Card.Left + 1, Card.Top + 48, Card.Right - 1, Card.Bottom - 1);
  N := Min(FCount, Trunc((Plot.Width - 14) / SAMPLE_STEP) + 1);
  First := FCount - N;
  // ilk dakikalarda egri tum genislige yayilir, sonra 3 piksele kadar sikisir
  Step := Max(SAMPLE_STEP, (Plot.Width - 24) / (Max(N, MIN_WINDOW) - 1));

  if FCount = 0 then
  begin
    TextOut(ACanvas, Tx('Fills when you start debugging (F9)'), Card.CenterPoint.X,
      Card.CenterPoint.Y + 10, Small, FPalette.Dim, taCenter);
    Exit;
  end;

  // baslik: guncel deger, gorunen araligin ozeti
  Hi := 0;
  Sum := 0;
  for i := First to FCount - 1 do
  begin
    S := SampleAt(i);
    Hi := Max(Hi, S.Value);
    Sum := Sum + S.Value;
  end;
  Bold := MakeFont(20, True);
  Txt := ValueText(SampleAt(FCount - 1).Value);
  TextOut(ACanvas, Txt, Card.Left + 12, Card.Top + 41, Bold, FLineColor);
  W := Bold.MeasureText(Txt);
  Txt := Format(Tx('avg %s   peak %s'), [ValueText(Sum / N), ValueText(Hi)]);
  if Card.Width > Small.MeasureText(Txt) + 110 then
    TextOut(ACanvas, Txt, Card.Right - 12, Card.Top + 18, Small, FPalette.Dim, taRightJustify);
  if Card.Width > W + Small.MeasureText(FDetail) + 40 then
    TextOut(ACanvas, FDetail, Card.Right - 12, Card.Top + 38, Small, FPalette.Dim, taRightJustify);
  if Plot.Height < 24 then
    Exit;

  Scale := ScaleFor(First);
  ACanvas.Save;
  try
    ACanvas.ClipRoundRect(TSkRoundRect.Create(RectF(Plot.Left, Card.Top + 1,
      Plot.Right, Plot.Bottom), 7, 7), TSkClipOp.Intersect, True);

    Dash := LinePaint(FPalette.Grid, 1);
    Dash.PathEffect := TSkPathEffect.MakeDash([3, 4], 0);
    for i := 0 to 1 do
    begin
      Y := Plot.Top + 8 + (Plot.Height - 8) * i / 2;
      ACanvas.DrawLine(Plot.Left + 12, Y, Plot.Right - 12, Y, Dash);
    end;

    SetLength(Pts, N);
    for i := 0 to N - 1 do
    begin
      S := SampleAt(First + i);
      Pts[i].X := Plot.Right - 12 - (N - 1 - i) * Step;
      Pts[i].Y := Plot.Bottom - 2 -
        (Plot.Height - 10) * EnsureRange(S.Value / Scale, 0, 1);
      // dakika cizgisi
      Ago := N - 1 - i;
      if (Ago > 0) and (Ago mod 60 = 0) then
      begin
        ACanvas.DrawLine(Pts[i].X, Plot.Top + 8, Pts[i].X, Plot.Bottom, Dash);
        TextOut(ACanvas, Format(Tx('-%d min'), [Ago div 60]), Pts[i].X + 4, Plot.Bottom - 6,
          MakeFont(10), FPalette.Dim);
      end;
    end;
    // donma seritleri, egrinin altinda
    for i := 0 to N - 1 do
      if SampleAt(First + i).Freeze then
      begin
        ACanvas.DrawRect(RectF(Pts[i].X - Step / 2, Plot.Top,
          Pts[i].X + Step / 2, Plot.Bottom), FillPaint(Fade(WARN_COLOR, 60)));
        ACanvas.DrawRect(RectF(Pts[i].X - Step / 2, Plot.Top,
          Pts[i].X + Step / 2, Plot.Top + 3), FillPaint(WARN_COLOR));
      end;
    DrawSeries(ACanvas, Pts, Plot.Top, Plot.Bottom, FLineColor, 1.8);

    // olcum baslangic/bitis cizgileri
    for i := 0 to N - 1 do
    begin
      S := SampleAt(First + i);
      if S.Mark = 0 then
        Continue;
      Dash := LinePaint(GROW_COLOR, 1.2);
      if S.Mark < 0 then
        Dash.PathEffect := TSkPathEffect.MakeDash([4, 3], 0);
      ACanvas.DrawLine(Pts[i].X, Plot.Top + 4, Pts[i].X, Plot.Bottom, Dash);
      Tip := RectF(Pts[i].X - 8, Plot.Top - 2, Pts[i].X + 8, Plot.Top + 12);
      ACanvas.DrawRoundRect(Tip, 4, 4, FillPaint(GROW_COLOR));
      TextOut(ACanvas, IntToStr(Abs(S.Mark)), Pts[i].X, Tip.Bottom - 3.5,
        MakeFont(10, True), TAlphaColors.Black, taCenter);
    end;

    // olcek etiketi, egrinin ustunde okunabilsin diye en son
    TextOut(ACanvas, FormatFloat('#,##0.#', Scale) + ' ' + FUnitText, Plot.Left + 12,
      Plot.Top + 19, MakeFont(10), FPalette.Dim);

    // son deger noktasi
    ACanvas.DrawCircle(Pts[N - 1], 6, FillPaint(Fade(FLineColor, 60)));
    ACanvas.DrawCircle(Pts[N - 1], 3, FillPaint(FLineColor));

    // yavas/hatali kayitlar: egrinin uzerinde nokta, hatalar ustte kalir
    for Level := diWarning to diError do
      for i := 0 to N - 1 do
        if SampleAt(First + i).Issue = Level then
        begin
          Dot := PointF(Pts[i].X, Min(Pts[i].Y, Plot.Bottom - 7)); // altta kesilmesin
          ACanvas.DrawCircle(Dot, 5, FillPaint(FPalette.Card));
          ACanvas.DrawCircle(Dot, 3.5, FillPaint(ISSUE_COLORS[Level]));
        end;

    if (FHoverX >= Pts[0].X - Step) and (FHoverX <= Card.Right) then
    begin
      Hover := EnsureRange(Round((FHoverX - Pts[0].X) / Step), 0, N - 1);
      // ornekler birkac piksel arayla; yakindaki noktayi yakala
      if SampleAt(First + Hover).Issue = diNone then
        for i := 1 to Max(1, Trunc(8 / Step)) do
          if (Hover - i >= 0) and (SampleAt(First + Hover - i).Issue <> diNone) then
          begin
            Hover := Hover - i;
            Break;
          end
          else if (Hover + i < N) and (SampleAt(First + Hover + i).Issue <> diNone) then
          begin
            Hover := Hover + i;
            Break;
          end;
      S := SampleAt(First + Hover);
      X := Pts[Hover].X;
      ACanvas.DrawLine(X, Plot.Top, X, Plot.Bottom, LinePaint(Fade(FPalette.Text, 90), 1));
      if S.Issue = diNone then
      begin
        ACanvas.DrawCircle(Pts[Hover], 4.5, FillPaint(FPalette.Card));
        ACanvas.DrawCircle(Pts[Hover], 3, FillPaint(FLineColor));
      end;
      Txt := FormatDateTime('hh:nn:ss', S.Time) + '   ' + ValueText(S.Value);
      if S.Freeze then
        Txt := Txt + Tx('   freeze');
      Note := '';
      if S.Issue <> diNone then
      begin
        Note := S.IssueText;
        if S.IssueCount > 1 then
          Note := Format('%s (+%d)', [Note, S.IssueCount - 1]);
        if Small.MeasureText(Note) > Card.Width - 24 then
        begin
          while (Note <> '') and (Small.MeasureText(Note + '...') > Card.Width - 24) do
            SetLength(Note, Length(Note) - 1);
          Note := Note + '...';
        end;
      end;
      W := Max(Small.MeasureText(Txt), Small.MeasureText(Note)) + 16;
      Tip.Left := EnsureRange(X - W / 2, Card.Left + 4, Max(Card.Left + 4, Card.Right - 4 - W));
      Tip.Right := Tip.Left + W;
      Tip.Top := Plot.Bottom - 28;
      if Note <> '' then
        Tip.Top := Tip.Top - 16;
      Tip.Bottom := Plot.Bottom - 7;
      if S.Issue <> diNone then
        Tip.Offset(0, -9); // noktayi ortmesin
      ACanvas.DrawRoundRect(Tip, 5, 5, FillPaint(Fade(FPalette.Text, 235)));
      TextOut(ACanvas, Txt, Tip.Left + 8, Tip.Top + 15, Small, FPalette.Back);
      if Note <> '' then
        TextOut(ACanvas, Note, Tip.Left + 8, Tip.Top + 31, Small, FPalette.Back);
    end;
  finally
    ACanvas.Restore;
  end;
end;

{ TDiagTiles }

procedure TDiagTiles.AddTile(const ATitle: string; AColor: TAlphaColor; ALimit: Integer);
var
  T: TDiagTile;
begin
  T := Default(TDiagTile);
  T.Title := ATitle;
  T.Color := AColor;
  T.Limit := ALimit;
  FTiles := FTiles + [T];
end;

procedure TDiagTiles.AddValues(const AValues: array of Integer);
var
  i: Integer;
begin
  for i := 0 to Min(High(FTiles), High(AValues)) do
  begin
    if Length(FTiles[i].Values) = 0 then
      FTiles[i].Base := AValues[i];
    if Length(FTiles[i].Values) >= TILE_HISTORY then
      Delete(FTiles[i].Values, 0, 1);
    FTiles[i].Values := FTiles[i].Values + [AValues[i]];
    if Length(FTiles[i].History) >= DIAG_GRAPH_CAPACITY then
      Delete(FTiles[i].History, 0, 1);
    FTiles[i].History := FTiles[i].History + [AValues[i]];
  end;
  Redraw;
end;

procedure TDiagTiles.Clear;
var
  i: Integer;
begin
  for i := 0 to High(FTiles) do
  begin
    FTiles[i].Values := nil;
    FTiles[i].History := nil;
  end;
  Redraw;
end;

procedure TDiagTiles.Draw(const ACanvas: ISkCanvas; const ADest: TRectF;
  const AOpacity: Single);
var
  i: Integer;
  W: Single;
  R: TRectF;
begin
  inherited;
  if Length(FTiles) = 0 then
    Exit;
  W := (ADest.Width - 16 - 8 * High(FTiles)) / Length(FTiles);
  if (W < 30) or (ADest.Height < 30) then
    Exit;
  for i := 0 to High(FTiles) do
  begin
    R.Left := ADest.Left + 8 + i * (W + 8);
    R.Right := R.Left + W;
    R.Top := ADest.Top + 4;
    R.Bottom := ADest.Bottom - 4;
    DrawTile(ACanvas, R, FTiles[i]);
  end;
end;

procedure TDiagTiles.DrawTile(const C: ISkCanvas; const R: TRectF; const T: TDiagTile);
var
  Pts: TArray<TPointF>;
  i, N, Lo, Hi, Diff: Integer;
  Color: TAlphaColor;
  Top, Bottom, W: Single;
  Big, Small: ISkFont;
  Txt: string;
begin
  DrawCard(C, R);
  Small := MakeFont(11);
  TextOut(C, T.Title, R.Left + 10, R.Top + 16, MakeFont(11, True), FPalette.Dim);
  N := Length(T.Values);
  Big := MakeFont(18, True);
  if N = 0 then
  begin
    TextOut(C, #$2013, R.Left + 10, R.Top + 37, Big, FPalette.Dim);
    Exit;
  end;
  Color := T.Color;
  if (T.Limit > 0) and (T.Values[N - 1] >= T.Limit * 0.8) then
    Color := WARN_COLOR;

  if N >= 2 then
  begin
    Lo := MaxInt;
    Hi := 0;
    for i := 0 to N - 1 do
    begin
      Lo := Min(Lo, T.Values[i]);
      Hi := Max(Hi, T.Values[i]);
    end;
    // kucuk oynamalar tum yuksekligi kaplamasin
    if Hi - Lo < 10 then
      Hi := Lo + 10;
    Top := R.Top + 42;
    Bottom := R.Bottom - 1;
    if Bottom - Top >= 8 then
    begin
      SetLength(Pts, N);
      for i := 0 to N - 1 do
        Pts[i] := PointF(R.Right - 1 - (N - 1 - i) * (R.Width - 2) / (TILE_HISTORY - 1),
          Bottom - 3 - (Bottom - Top - 5) * (T.Values[i] - Lo) / (Hi - Lo));
      C.Save;
      try
        C.ClipRoundRect(TSkRoundRect.Create(R, 8, 8), TSkClipOp.Intersect, True);
        DrawSeries(C, Pts, Top, Bottom, Color, 1.4);
      finally
        C.Restore;
      end;
    end;
  end;

  Txt := FormatFloat('#,##0', T.Values[N - 1]);
  TextOut(C, Txt, R.Left + 10, R.Top + 37, Big, Color);
  W := Big.MeasureText(Txt);
  Diff := T.Values[N - 1] - T.Base;
  if Diff <> 0 then
  begin
    Txt := IntToStr(Diff);
    if Diff > 0 then
      Txt := '+' + Txt;
    if R.Width > W + Small.MeasureText(Txt) + 24 then
      if Diff > 0 then
        TextOut(C, Txt, R.Right - 8, R.Top + 36, Small, GROW_COLOR, taRightJustify)
      else
        TextOut(C, Txt, R.Right - 8, R.Top + 36, Small, FPalette.Dim, taRightJustify);
  end;
end;

{ TDiagStrip }

procedure TDiagStrip.AddCell(const ATitle: string; AColor: TAlphaColor;
  AMinSpan, ALimit: Single);
var
  Cell: TDiagStripCell;
begin
  Cell := Default(TDiagStripCell);
  Cell.Title := ATitle;
  Cell.Color := AColor;
  Cell.MinSpan := AMinSpan;
  Cell.Limit := ALimit;
  FCells := FCells + [Cell];
end;

procedure TDiagStrip.AddValues(const AValues: array of Single;
  const ATexts: array of string);
var
  i: Integer;
begin
  for i := 0 to Min(High(FCells), Min(High(AValues), High(ATexts))) do
  begin
    if Length(FCells[i].Values) >= TILE_HISTORY then
      Delete(FCells[i].Values, 0, 1);
    FCells[i].Values := FCells[i].Values + [AValues[i]];
    FCells[i].Text := ATexts[i];
  end;
  if Visible then
    Redraw;
end;

procedure TDiagStrip.Clear;
var
  i: Integer;
begin
  for i := 0 to High(FCells) do
  begin
    FCells[i].Values := nil;
    FCells[i].Text := '';
  end;
  Redraw;
end;

procedure TDiagStrip.Draw(const ACanvas: ISkCanvas; const ADest: TRectF;
  const AOpacity: Single);
var
  Card, R: TRectF;
  Pts: TArray<TPointF>;
  TitleFont, ValueFont: ISkFont;
  Color: TAlphaColor;
  Txt: string;
  i, k, N: Integer;
  W, Lo, Hi, X0, X1, Top, Bottom: Single;
begin
  inherited;
  if FCells = nil then
    Exit;
  Card := RectF(ADest.Left + 8, ADest.Top + 3, ADest.Right - 8, ADest.Bottom - 3);
  if (Card.Width < 60) or (Card.Height < 24) then
    Exit;
  DrawCard(ACanvas, Card);
  W := Card.Width / Length(FCells);
  TitleFont := MakeFont(10.5, True);
  ValueFont := MakeFont(14, True);
  for i := 0 to High(FCells) do
  begin
    R := RectF(Card.Left + i * W, Card.Top, Card.Left + (i + 1) * W, Card.Bottom);
    if i > 0 then
      ACanvas.DrawLine(R.Left, R.Top + 7, R.Left, R.Bottom - 7, LinePaint(FPalette.Border, 1));
    N := Length(FCells[i].Values);
    Color := FCells[i].Color;
    Txt := FCells[i].Text;
    if N = 0 then
    begin
      Color := FPalette.Dim;
      Txt := #$2013;
    end
    else if (FCells[i].Limit > 0) and (FCells[i].Values[N - 1] >= FCells[i].Limit * 0.8) then
      Color := WARN_COLOR;
    ACanvas.Save;
    try
      ACanvas.ClipRect(RectF(R.Left + 1, R.Top + 1, R.Right - 1, R.Bottom - 1));
      // yazinin saginda kalan yere son bir dakika
      X0 := R.Left + 10 + Max(TitleFont.MeasureText(FCells[i].Title),
        ValueFont.MeasureText(Txt)) + 8;
      X1 := R.Right - 7;
      if (N >= 2) and (X1 - X0 >= 24) then
      begin
        Lo := FCells[i].Values[0];
        Hi := Lo;
        for k := 1 to N - 1 do
        begin
          Lo := Min(Lo, FCells[i].Values[k]);
          Hi := Max(Hi, FCells[i].Values[k]);
        end;
        // kucuk oynamalar tum yuksekligi kaplamasin
        if Hi - Lo < FCells[i].MinSpan then
          Hi := Lo + FCells[i].MinSpan;
        if Hi <= Lo then
          Hi := Lo + 1;
        Top := R.Top + 8;
        Bottom := R.Bottom - 6;
        SetLength(Pts, N);
        for k := 0 to N - 1 do
          Pts[k] := PointF(X1 - (N - 1 - k) * (X1 - X0) / (TILE_HISTORY - 1),
            Bottom - 1 - (Bottom - Top - 3) * (FCells[i].Values[k] - Lo) / (Hi - Lo));
        DrawSeries(ACanvas, Pts, Top, Bottom, Color, 1.3);
        ACanvas.DrawCircle(Pts[N - 1].X, Pts[N - 1].Y, 2.2, FillPaint(Color));
      end;
      TextOut(ACanvas, FCells[i].Title, R.Left + 10, R.Top + 15, TitleFont, FPalette.Dim);
      TextOut(ACanvas, Txt, R.Left + 10, R.Top + 32, ValueFont, Color);
    finally
      ACanvas.Restore;
    end;
  end;
end;

{ TDiagLegend }
procedure TDiagLegend.CMHintShow(var AMessage: TCMHintShow);
begin
  inherited;
  AMessage.HintInfo.HideTimeout := 30000; // cok satirli, okunacak kadar kalsin
  AMessage.HintInfo.HintMaxWidth := 2000;
end;

procedure TDiagLegend.Draw(const ACanvas: ISkCanvas; const ADest: TRectF;
  const AOpacity: Single);
const
  TITLES: array[0..3] of string = ('Slow / repeated', 'Error', 'Freeze', 'Measurement');
var
  F: ISkFont;
  X, Y, Gap, Total: Single;
  i: Integer;
begin
  inherited;
  F := MakeFont(11);
  Y := ADest.CenterPoint.Y;
  Total := 0;
  for i := 0 to High(TITLES) do
    Total := Total + 14 + F.MeasureText(Tx(TITLES[i]));
  // dar panelde bosluklar kuculur
  Gap := EnsureRange((ADest.Width - 24 - Total) / High(TITLES), 5, 18);
  X := ADest.Left + 14;
  for i := 0 to High(TITLES) do
  begin
    case i of
      0: ACanvas.DrawCircle(X + 4, Y, 3.5, FillPaint(GROW_COLOR));
      1: ACanvas.DrawCircle(X + 4, Y, 3.5, FillPaint(WARN_COLOR));
      2:
        begin
          ACanvas.DrawRect(RectF(X, Y - 6, X + 9, Y + 6), FillPaint(Fade(WARN_COLOR, 60)));
          ACanvas.DrawRect(RectF(X, Y - 6, X + 9, Y - 3.5), FillPaint(WARN_COLOR));
        end;
      3: ACanvas.DrawLine(X + 4, Y - 6, X + 4, Y + 6, LinePaint(GROW_COLOR, 1.5));
    end;
    TextOut(ACanvas, Tx(TITLES[i]), X + 14, Y + 4, F, FPalette.Dim);
    X := X + 14 + F.MeasureText(Tx(TITLES[i])) + Gap;
  end;
end;

end.
