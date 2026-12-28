unit BarutAliDiag.Report;

{ Tek dosyalik HTML rapor: baska dosyaya veya internete ihtiyac duymaz, tarayicinin
  acik/koyu temasina uyar. Gorunusu report\report.css, davranisi report\report.js;
  ikisi de pakete gomulur. Verilen metinler HTML'e cevrilerek yazilir. }

interface

uses
  System.SysUtils, BarutAliDiag.Graph, BarutAliDiag.Timeline;

type
  TRowStyle = (rsNormal, rsGood, rsWarning, rsError);

  { Ilk on ikisi bolumlerin menu ikonu ve rengi, digerleri kart ve etiketlerde }
  TReportIcon = (riSummary, riCompare, riMeasure, riCpu, riFreeze, riError, riCounter,
    riHeap, riTimeline, riHttp, riSql, riEvent, riComputer, riWindows, riChip, riRam,
    riGpu, riDrive, riDate, riClock, riObjects, riRank, riCode, riMoon, riSun, riDelphi);

  THtmlReport = class
  private
    FBody: TStringBuilder;
    FTitle: string;
    FNav: string;
    FChips: string;
    FSections: Integer;
    FBarMax: Integer;
    FColumns: Integer;
    FNumeric: TArray<Boolean>;
    FBars: TArray<Boolean>;
  public
    { ATitle: izlenen program }
    constructor Create(const ATitle: string);
    destructor Destroy; override;
    { Baslikta programin altindaki kucuk bilgi }
    procedure Chip(AIcon: TReportIcon; const AText: string);
    { Menude rozet: AErrors varsa kirmizi, yoksa ACount; ikisi de 0 ise rozet yok }
    procedure Heading(const AText: string; AIcon: TReportIcon; ACount: Integer = 0;
      AErrors: Integer = 0);
    procedure SubHeading(const AText: string);
    procedure Paragraph(const AText: string);
    { Basligi '#' ile baslayan sutun sayidir, saga yaslanir. '=' ile baslayan
      sayinin altinda, ABarMax'a gore uzayan cubuk da olur }
    procedure BeginTable(const AHeaders: array of string; ABarMax: Integer = 0);
    { AIndent: ilk metin sutununun girintisi }
    procedure Row(const ACells: array of string; AStyle: TRowStyle = rsNormal;
      AIndent: Integer = 0);
    procedure EndTable;
    procedure Chart(const ATitle, AUnit: string; const ASamples: TArray<TDiagSample>;
      const AColor: string; AFromZero: Boolean = True);
    { Grafiklerdeki isaretlerin anlami }
    procedure ChartLegend;
    { Bilgi kartlari; APercent verilirse doluluk cubugu, 90 ve ustu turuncu }
    procedure BeginCards;
    procedure Card(AIcon: TReportIcon; const AColor, ALabel, AValue, ANote: string;
      APercent: Integer = -1);
    procedure EndCards;
    { Buyuk yazili sayi kutulari }
    procedure BeginStats;
    procedure Stat(AIcon: TReportIcon; const AColor, AValue, ALabel: string);
    procedure EndStats;
    { Tek donma: suresi, ne yaptigi ve o sirada olanlar. ACpu: 0-100, < 0 bilinmiyor }
    procedure BeginFreeze(const ATime, ADuration, AState: string; ACpu: Integer);
    procedure Fact(AIcon: TReportIcon; const ALabel, AText: string);
    procedure EndFreeze;
    { Aradaki grafikler genis ekranda yan yana durur }
    procedure BeginPair;
    procedure EndPair;
    { Birlikte giden isteklerin zaman cizelgesi }
    procedure Timeline(const AGroup: TDiagRequestGroup);
    procedure SaveTo(const AFileName: string);
  end;

implementation

uses
  Winapi.Windows, System.Classes, System.Math, System.StrUtils, System.DateUtils, System.NetEncoding, BarutAliDiag.Lang;

const
  SECTION_COLORS: array[riSummary..riComputer] of string = ('#3e8fd8', '#8a6fe8', '#2fa860',
    '#2fa860', '#e0504a', '#e0504a', '#d98a35', '#b07cf2', '#3e8fd8', '#2fa8a8', '#e0689f',
    '#d98a35', '#3e8fd8');
  ICONS: array[riSummary..riSun] of string = (
    '<rect x="3" y="3" width="7" height="9" rx="1.5"/><rect x="14" y="3" width="7" height="5" rx="1.5"/>' +
    '<rect x="14" y="12" width="7" height="9" rx="1.5"/><rect x="3" y="16" width="7" height="5" rx="1.5"/>',
    '<path d="M4 8h15M15 4l4 4-4 4M20 16H5M9 12l-4 4 4 4"/>',
    '<circle cx="12" cy="13.5" r="7.5"/><path d="M12 13.5V9.5M9.5 2.5h5M12 2.5V6"/>',
    '<path d="M2.5 12.5H7l3-8 4.5 15 2.5-7h4.5"/>',
    '<path d="M12 2.5v19M3.8 7.2l16.4 9.6M20.2 7.2L3.8 16.8M9.5 4L12 6.2 14.5 4M9.5 20l2.5-2.2 2.5 2.2"/>',
    '<path d="M12 3.5L2.5 20h19zM12 10v4.5M12 17.2v.1"/>',
    '<path d="M4 17.5a8.7 8.7 0 1 1 16 0M12 15l4-5"/><circle cx="12" cy="15" r="1.2"/>',
    '<path d="M12 2.5l8.5 4.7v9.6L12 21.5l-8.5-4.7V7.2zM3.5 7.2L12 12l8.5-4.8M12 12v9.5"/>',
    '<path d="M3 3v18h18M7 7h7M10 12h8M14 17h5" />',
    '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c5.4 5.4 5.4 12.6 0 18M12 3c-5.4 5.4-5.4 12.6 0 18"/>',
    '<ellipse cx="12" cy="5.5" rx="8" ry="3"/><path d="M4 5.5v13c0 4 16 4 16 0v-13M4 12c0 4 16 4 16 0"/>',
    '<path d="M9 5.5h12M9 12h12M9 18.5h12M4 5.5v.1M4 12v.1M4 18.5v.1"/>',
    '<rect x="3" y="4" width="18" height="12.5" rx="2"/><path d="M8.5 20.5h7M12 16.5v4"/>',
    '<path d="M3.5 5.8l7-1v6.7h-7zM13 4.4l7.5-1.1v8.2H13zM3.5 13.5h7v6.7l-7-1zM13 13.5h7.5v8.2L13 ' +
    '20.6z"/>',
    '<rect x="6" y="6" width="12" height="12" rx="2"/><path d="M10 10h4v4h-4zM9 2.5V6M15 2.5V6M9 ' +
    '18v3.5M15 18v3.5M2.5 9H6M2.5 15H6M18 9h3.5M18 15h3.5"/>',
    '<path d="M2.5 7h19v9.5h-19zM6 16.5V19M10 16.5V19M14 16.5V19M18 16.5V19M6.5 10v3.5M11 10v3.5M15.5 ' +
    '10v3.5"/>',
    '<rect x="2.5" y="6" width="19" height="11" rx="2"/><circle cx="8.5" cy="11.5" r="2.6"/><circle ' +
    'cx="15.5" cy="11.5" r="2.6"/><path d="M6 17v3M10 17v3"/>',
    '<rect x="3" y="4" width="18" height="16" rx="2.5"/><path d="M3 14.5h18M7 17.3h.1M10.5 17.3h6.5"/>',
    '<rect x="3.5" y="5" width="17" height="15.5" rx="2.5"/><path d="M3.5 10h17M8 2.8v4M16 2.8v4"/>',
    '<circle cx="12" cy="12" r="9"/><path d="M12 7v5.2l3.4 2"/>',
    '<path d="M12 3l4.5 2.5v5L12 13l-4.5-2.5v-5zM7 12.5l4.5 2.5v4L7 21.5 2.5 19v-4zM17 12.5l4.5 2.5v4L17 ' +
    '21.5 12.5 19v-4z"/>',
    '<path d="M4 20V11M10 20V4M16 20v-7M21 20H2.5"/>',
    '<path d="M8 7l-5 5 5 5M16 7l5 5-5 5M13.5 5l-3 14"/>',
    '<path d="M20.5 14.2A8.7 8.7 0 0 1 9.8 3.5a8.7 8.7 0 1 0 10.7 10.7z"/>',
    '<circle cx="12" cy="12" r="4.2"/><path d="M12 2.5v2.2M12 19.3v2.2M2.5 12h2.2M19.3 12h2.2M5.3 ' +
    '5.3l1.5 1.5M17.2 17.2l1.5 1.5M18.7 5.3l-1.5 1.5M6.8 17.2l-1.5 1.5"/>');
  { Grafigin olculeri report.js'teki initCharts ile aynidir }
  CHART_W = 1100;
  CHART_H = 200;
  CHART_LEFT = 60;
  CHART_RIGHT = 12;
  CHART_TOP = 28;
  CHART_BOTTOM = 24;

function LoadBytes(const AName: string): TBytes;
var
  R: TResourceStream;
begin
  R := TResourceStream.Create(HInstance, AName, RT_RCDATA);
  try
    SetLength(Result, R.Size);
    R.ReadBuffer(Result, Length(Result));
  finally
    R.Free;
  end;
end;

function LoadText(const AName: string): string;
begin
  Result := TEncoding.UTF8.GetString(LoadBytes(AName));
end;

function IconSvg(AIcon: TReportIcon; const AClass: string = 'i'): string;
begin
  if AIcon = riDelphi then
    Result := '<img alt="" src="data:image/png;base64,' +
      TNetEncoding.Base64String.EncodeBytesToString(LoadBytes('REPORT_DELPHI')) + '">'
  else
    Result := '<svg class="' + AClass + '" viewBox="0 0 24 24" aria-hidden="true">' +
      ICONS[AIcon] + '</svg>';
end;

function Esc(const AText: string): string;
begin
  Result := TNetEncoding.HTML.Encode(AText);
end;

{ SVG'de ondalik ayirici her dilde noktadir }
function Num(AValue: Double): string;
begin
  Result := FormatFloat('0.#', AValue, TFormatSettings.Invariant);
end;

constructor THtmlReport.Create(const ATitle: string);
begin
  inherited Create;
  FBody := TStringBuilder.Create;
  FTitle := ATitle;
end;

destructor THtmlReport.Destroy;
begin
  FBody.Free;
  inherited;
end;

procedure THtmlReport.Chip(AIcon: TReportIcon; const AText: string);
begin
  FChips := FChips + '<span>' + IconSvg(AIcon) + Esc(AText) + '</span>';
end;

procedure THtmlReport.Heading(const AText: string; AIcon: TReportIcon; ACount, AErrors: Integer);
var
  Attr, Badge: string;
begin
  Inc(FSections);
  Attr := Format('style="--c:%s"', [SECTION_COLORS[AIcon]]);
  Badge := '';
  if AErrors > 0 then
    Badge := Format('<b class="bad" title="%s">%s</b>', [Esc(Format(Tx('%d failed'), [AErrors])),
      IfThen(AErrors > 999, '999+', IntToStr(AErrors))])
  else if ACount > 0 then
    Badge := Format('<b title="%s">%s</b>', [Esc(Format(Tx('%d entries'), [ACount])),
      IfThen(ACount > 999, '999+', IntToStr(ACount))]);
  FNav := FNav + Format('<a href="#b%d" %s>', [FSections, Attr]) + IconSvg(AIcon) +
    Esc(AText) + Badge + '</a>';
  FBody.Append(Format('<h2 id="b%d" %s>', [FSections, Attr])).Append(IconSvg(AIcon))
    .Append(Esc(AText)).AppendLine('</h2>');
end;

procedure THtmlReport.SubHeading(const AText: string);
begin
  FBody.Append('<h3>').Append(Esc(AText)).AppendLine('</h3>');
end;

procedure THtmlReport.Paragraph(const AText: string);
begin
  FBody.Append('<p>').Append(Esc(AText)).AppendLine('</p>');
end;

procedure THtmlReport.BeginTable(const AHeaders: array of string; ABarMax: Integer);
var
  i: Integer;
  Name: string;
begin
  FColumns := Length(AHeaders);
  FBarMax := Max(1, ABarMax);
  SetLength(FNumeric, FColumns);
  SetLength(FBars, FColumns);
  FBody.Append('<div class="box"><table><thead><tr>');
  for i := 0 to High(AHeaders) do
  begin
    Name := AHeaders[i];
    FBars[i] := Name.StartsWith('=');
    FNumeric[i] := FBars[i] or Name.StartsWith('#');
    if FBars[i] then
      FBody.Append('<th class="n sz">').Append(Esc(Name.Substring(1)))
    else if FNumeric[i] then
      FBody.Append('<th class="n">').Append(Esc(Name.Substring(1)))
    else
      FBody.Append('<th>').Append(Esc(Name));
    FBody.Append('</th>');
  end;
  FBody.AppendLine('</tr></thead><tbody>');
end;

procedure THtmlReport.Row(const ACells: array of string; AStyle: TRowStyle;
  AIndent: Integer);
const
  CLASSES: array[TRowStyle] of string = ('', ' class="good"', ' class="warn"',
    ' class="bad"');
var
  i: Integer;
begin
  FBody.Append('<tr').Append(CLASSES[AStyle]).Append('>');
  for i := 0 to FColumns - 1 do
  begin
    if FBars[i] then
      FBody.AppendFormat('<td class="n sz"><u style="width:%d%%"></u>',
        [EnsureRange(MulDiv(StrToIntDef(ACells[i], 0), 100, FBarMax), 1, 100)])
    else if FNumeric[i] then
      FBody.Append('<td class="n">')
    else if AIndent > 0 then
    begin
      FBody.Append('<td style="padding-left:').Append(10 + AIndent * 16).Append('px">');
      AIndent := 0;
    end
    else
      FBody.Append('<td>');
    if i <= High(ACells) then
      FBody.Append(Esc(ACells[i]));
    FBody.Append('</td>');
  end;
  FBody.AppendLine('</tr>');
end;

procedure THtmlReport.EndTable;
begin
  FBody.AppendLine('</tbody></table></div>');
end;

procedure THtmlReport.Chart(const ATitle, AUnit: string;
  const ASamples: TArray<TDiagSample>; const AColor: string; AFromZero: Boolean);
const
  W = CHART_W;
  H = CHART_H;
  LEFT = CHART_LEFT;
  TOP = CHART_TOP;
  BOTTOM = CHART_BOTTOM;
var
  i, N, First, Sec, Prev: Integer;
  Times, Values, Flags, Flag: string;
  MinValue, MaxValue, Step, Sum: Double;

  function X(AIndex: Double): string;
  begin
    Result := Num(LEFT + AIndex * (W - LEFT - CHART_RIGHT) / Max(1, N - 1));
  end;

  function YPos(AValue: Double): Double;
  begin
    Result := H - BOTTOM - (AValue - MinValue) / (MaxValue - MinValue) * (H - TOP - BOTTOM);
  end;

  procedure Text(const AX, AAnchor, AText: string; AY: Double);
  begin
    FBody.AppendFormat('<text x="%s" y="%s" text-anchor="%s">%s</text>',
      [AX, Num(AY), AAnchor, Esc(AText)]);
  end;

begin
  N := Length(ASamples);
  if N < 2 then
    Exit;
  MaxValue := 0;
  MinValue := MaxInt;
  Sum := 0;
  for i := 0 to N - 1 do
  begin
    MaxValue := Max(MaxValue, ASamples[i].Value);
    MinValue := Min(MinValue, ASamples[i].Value);
    Sum := Sum + ASamples[i].Value;
  end;
  if AFromZero then
  begin
    MinValue := 0;
    // eksen 1, 2 veya 5'in katina yuvarlanir
    Step := Power(10, Floor(Log10(Max(MaxValue, 1))));
    if MaxValue <= Step then
      MaxValue := Step
    else if MaxValue <= 2 * Step then
      MaxValue := 2 * Step
    else if MaxValue <= 5 * Step then
      MaxValue := 5 * Step
    else
      MaxValue := 10 * Step;
  end
  else
  begin
    // artis gorunsun diye eksen en kucuk degerden baslar; ortasi da tam sayidir
    MinValue := Max(0, Floor(MinValue) - 1);
    MaxValue := MinValue + Max(10, Ceil((MaxValue - MinValue + 1) / 2) * 2);
  end;

  { Baloncugun verisi: ilk saat gunun saniyesi, sonrakiler oncekine fark; isaretler
    'sira:harfler' (e hata, w yavas, f donma). Kaydin metni sorgu degeri ve adres
    parametresi icerebilir, yazilmaz. }
  Times := '';
  Values := '';
  Flags := '';
  Prev := 0;
  for i := 0 to N - 1 do
  begin
    Sec := Round(ASamples[i].Time * SecsPerDay - Trunc(ASamples[0].Time) * Double(SecsPerDay));
    Times := Times + ' ' + IntToStr(Sec - Prev);
    Prev := Sec;
    Values := Values + ' ' + Num(ASamples[i].Value);
    Flag := IfThen(ASamples[i].Issue = diError, 'e') + IfThen(ASamples[i].Issue = diWarning,
      'w') + IfThen(ASamples[i].Freeze, 'f');
    if Flag <> '' then
      Flags := Flags + Format(' %d:%s', [i, Flag]);
  end;
  FBody.AppendFormat('<div class="box"><svg class="ch" viewBox="0 0 %d %d" role="img" ' +
    'aria-label="%s" data-u="%s" data-t="', [W, H, Esc(ATitle), Esc(AUnit)]);
  FBody.Append(Times.Substring(1)).Append('" data-v="').Append(Values.Substring(1))
    .Append('" data-f="').Append(Flags.Substring(1)).Append('">');
  if AFromZero then
    Text(IntToStr(LEFT), 'start', Format(Tx('%s, average %.1f %s'), [ATitle, Sum / N,
      AUnit]), 16)
  else
    Text(IntToStr(LEFT), 'start', ATitle, 16);
  for i := 0 to 2 do
  begin
    FBody.AppendFormat('<line class="g" x1="%d" x2="%d" y1="%s" y2="%2:s"/>',
      [LEFT, W - CHART_RIGHT, Num(YPos(MinValue + (MaxValue - MinValue) * i / 2))]);
    Text(IntToStr(LEFT - 8), 'end', FormatFloat('0.##', MinValue + (MaxValue - MinValue) * i / 2),
      YPos(MinValue + (MaxValue - MinValue) * i / 2) + 4);
  end;
  // donma seritleri
  First := -1;
  for i := 0 to N do
    if (i < N) and ASamples[i].Freeze then
    begin
      if First < 0 then
        First := i;
    end
    else if First >= 0 then
    begin
      FBody.AppendFormat('<rect x="%s" y="%d" width="%s" height="%d" fill="var(--bad)" ' +
        'opacity=".25"/>', [X(First), TOP,
        Num(Max(1, i - First) * (W - LEFT - CHART_RIGHT) / Max(1, N - 1)), H - TOP - BOTTOM]);
      First := -1;
    end;
  FBody.AppendFormat('<polyline fill="none" stroke="%s" stroke-width="2" points="', [AColor]);
  for i := 0 to N - 1 do
    FBody.Append(X(i)).Append(',').Append(Num(YPos(ASamples[i].Value))).Append(' ');
  FBody.Append('"/>');
  for i := 0 to N - 1 do
  begin
    if ASamples[i].Mark <> 0 then
    begin
      FBody.AppendFormat('<line x1="%s" x2="%0:s" y1="%d" y2="%d" stroke="var(--warn)"%s/>',
        [X(i), TOP, H - BOTTOM, IfThen(ASamples[i].Mark < 0, ' stroke-dasharray="4 4"')]);
      Text(X(i), 'middle', IntToStr(Abs(ASamples[i].Mark)), TOP - 2);
    end;
    if ASamples[i].Issue <> diNone then
      FBody.AppendFormat('<circle cx="%s" cy="%s" r="4" fill="var(--%s)"/>',
        [X(i), Num(YPos(ASamples[i].Value)),
         IfThen(ASamples[i].Issue = diError, 'bad', 'warn')]);
  end;
  Text(IntToStr(LEFT), 'start', FormatDateTime('hh:nn:ss', ASamples[0].Time), H - 6);
  Text(IntToStr(W - CHART_RIGHT), 'end', FormatDateTime('hh:nn:ss', ASamples[N - 1].Time), H - 6);
  FBody.AppendLine('</svg></div>');
end;

procedure THtmlReport.ChartLegend;
const
  LINE = '<path class="ln" d="M1 11l7-3 6 2 11-6"/>';

  procedure Item(const ASvg, AText: string);
  begin
    FBody.Append('<span><svg viewBox="0 0 26 16" aria-hidden="true">').Append(ASvg)
      .Append('</svg>').Append(Esc(AText)).Append('</span>');
  end;

begin
  FBody.Append('<div class="legend">');
  Item(LINE + '<circle cx="14" cy="10" r="3.6" fill="var(--warn)"/>', Tx('Slow / repeated'));
  Item(LINE + '<circle cx="14" cy="10" r="3.6" fill="var(--bad)"/>', Tx('Error'));
  Item('<rect x="7" y="1" width="12" height="14" fill="var(--bad)" opacity=".3"/>' + LINE,
    Tx('Freeze'));
  Item('<path d="M13 1v14" stroke="var(--warn)" stroke-width="2"/>', Tx('Measurement start'));
  Item('<path d="M13 1v14" stroke="var(--warn)" stroke-width="2" ' +
    'stroke-dasharray="3.2 2.2"/>', Tx('Measurement end'));
  FBody.AppendLine('</div>');
end;

procedure THtmlReport.BeginCards;
begin
  FBody.AppendLine('<div class="cards">');
end;

procedure THtmlReport.Card(AIcon: TReportIcon; const AColor, ALabel, AValue, ANote: string;
  APercent: Integer);
begin
  FBody.Append('<div class="card').Append(IfThen(APercent >= 90, ' full'))
    .Append('" style="--c:').Append(AColor).Append('">').Append(IconSvg(AIcon))
    .Append('<div><small>').Append(Esc(ALabel)).Append('</small><strong>')
    .Append(Esc(AValue)).Append('</strong><p>').Append(Esc(ANote)).Append('</p>');
  if APercent >= 0 then
    FBody.AppendFormat('<div class="bar"><u style="width:%d%%"></u></div>', [APercent]);
  FBody.AppendLine('</div></div>');
end;

procedure THtmlReport.EndCards;
begin
  FBody.AppendLine('</div>');
end;

procedure THtmlReport.BeginFreeze(const ATime, ADuration, AState: string; ACpu: Integer);
begin
  FBody.Append('<div class="frz"><div class="dur"><strong>').Append(Esc(ADuration))
    .Append('</strong><small>').Append(Esc(ATime)).Append('</small></div><div class="why"><b>')
    .Append(Esc(AState)).Append('</b>');
  if ACpu >= 0 then
  begin
    ACpu := Min(ACpu, 100);
    FBody.AppendFormat('<div class="mix"><u style="width:%d%%"></u></div><small>' +
      '<i class="run"></i>%s <i></i>%s</small>', [ACpu, Esc(Format(Tx('%d%% busy'), [ACpu])),
      Esc(Format(Tx('%d%% waiting'), [100 - ACpu]))]);
  end;
end;

procedure THtmlReport.Fact(AIcon: TReportIcon; const ALabel, AText: string);
begin
  FBody.Append('<div class="fact" style="--c:').Append(IfThen(AIcon = riHttp, '#2fa8a8',
    IfThen(AIcon = riSql, '#e0689f', '#3e8fd8'))).Append('">').Append(IconSvg(AIcon))
    .Append('<div><small>').Append(Esc(ALabel)).Append('</small>').Append(Esc(AText))
    .Append('</div></div>');
end;

procedure THtmlReport.EndFreeze;
begin
  FBody.AppendLine('</div></div>');
end;

procedure THtmlReport.BeginStats;
begin
  FBody.AppendLine('<div class="stats">');
end;

procedure THtmlReport.Stat(AIcon: TReportIcon; const AColor, AValue, ALabel: string);
begin
  FBody.Append('<div style="--c:').Append(AColor).Append('">').Append(IconSvg(AIcon))
    .Append('<strong>').Append(Esc(AValue)).Append('</strong><small>').Append(Esc(ALabel))
    .AppendLine('</small></div>');
end;

procedure THtmlReport.EndStats;
begin
  FBody.AppendLine('</div>');
end;

procedure THtmlReport.BeginPair;
begin
  FBody.AppendLine('<div class="pair">');
end;

procedure THtmlReport.EndPair;
begin
  FBody.AppendLine('</div>');
end;

procedure THtmlReport.Timeline(const AGroup: TDiagRequestGroup);
const
  W = 1100;
  LEFT = 400;
  RIGHT = W - 60;
  HEAD = 46;
  ROW = 20;
  MAX_CHARS = 56;
  STEPS: array[0..2] of Integer = (1, 2, 5);
  BARS: array[TDiagIssue] of string = ('r', 'w', 'b');
  LABELS: array[TDiagIssue] of string = ('t', 'w', 'b');
var
  i, k, H: Integer;
  Step, V, Pow, Ms: Int64;
  Scale, X1, X2, Y: Double;
  Path: string;

  procedure Text(AX, AY: Double; const AClass, AAnchor, AText: string);
  begin
    FBody.AppendFormat('<text x="%s" y="%s" class="%s" text-anchor="%s">',
      [Num(AX), Num(AY), AClass, AAnchor]).Append(Esc(AText)).Append('</text>');
  end;

begin
  H := HEAD + Length(AGroup.Items) * ROW + 10;
  Scale := (RIGHT - LEFT) / Max(1, AGroup.SpanMs);
  FBody.AppendFormat('<div class="box"><svg viewBox="0 0 %d %d" role="img">', [W, H]);
  Text(12, 18, IfThen(AGroup.IsSerial, 'w', 't'), 'start',
    FormatDateTime('hh:nn:ss', IncMilliSecond(0, AGroup.StartMs)) + '   ' + AGroup.Summary);

  // eksende en cok 6 aralik
  Pow := 1;
  Step := 0;
  while Step = 0 do
  begin
    for k := 0 to High(STEPS) do
      if (Step = 0) and (STEPS[k] * Pow * 6 >= AGroup.SpanMs) then
        Step := STEPS[k] * Pow;
    Pow := Pow * 10;
  end;
  V := 0;
  while V <= AGroup.SpanMs do
  begin
    X1 := LEFT + V * Scale;
    FBody.AppendFormat('<line class="g" x1="%s" x2="%0:s" y1="%d" y2="%d"/>',
      [Num(X1), HEAD - 4, H - 8]);
    Text(X1, HEAD - 8, '', 'middle', IntToStr(V) + IfThen(V > 0, ' ms'));
    Inc(V, Step);
  end;

  for i := 0 to High(AGroup.Items) do
  begin
    Y := HEAD + i * ROW;
    Ms := AGroup.Items[i].EndMs - AGroup.Items[i].StartMs;
    // adresin sonu ayirt edicidir, uzunsa bastan kisalir
    Path := AGroup.Items[i].Path;
    if Length(Path) > MAX_CHARS then
      Path := '...' + Copy(Path, Length(Path) - MAX_CHARS + 4, MAX_CHARS);
    Text(12, Y + 14, LABELS[AGroup.Items[i].Issue], 'start', Path);
    X1 := LEFT + (AGroup.Items[i].StartMs - AGroup.StartMs) * Scale;
    X2 := Max(X1 + 2, LEFT + (AGroup.Items[i].EndMs - AGroup.StartMs) * Scale);
    FBody.AppendFormat('<rect class="%s" x="%s" y="%s" width="%s" height="%d" rx="2"><title>',
      [BARS[AGroup.Items[i].Issue], Num(X1), Num(Y + 4), Num(X2 - X1), ROW - 8]);
    FBody.Append(Esc(Format(Tx('%s: %s, %d ms, start +%d ms'), [AGroup.Items[i].Path,
      AGroup.Items[i].Status, Ms, AGroup.Items[i].StartMs - AGroup.StartMs])));
    FBody.Append('</title></rect>');
    Text(X2 + 5, Y + 14, '', 'start', IntToStr(Ms));
  end;
  FBody.AppendLine('</svg></div>');
end;

procedure THtmlReport.SaveTo(const AFileName: string);
const
  REPORT_NAME = 'Diagnostic report';
var
  L: TStringList;
  Logo: string;
begin
  // ikonun bacaklari yazi renginde, iki temada da gorunur
  Logo := LoadText('REPORT_LOGO').Replace('#F1F3F5', 'currentColor');
  L := TStringList.Create;
  try
    L.Text := '<!DOCTYPE html>'#13#10'<html lang="' + LangCode + '"><head><meta charset="utf-8">' +
      '<meta name="viewport" content="width=device-width,initial-scale=1">' +
      '<title>' + Esc(Tx(REPORT_NAME) + ': ' + FTitle) + '</title>'#13#10 +
      '<style>'#13#10 + LoadText('REPORT_CSS') + '</style>'#13#10 +
      '<script>'#13#10 + LoadText('REPORT_JS') + '</script></head><body>'#13#10 +
      '<header><div class="logo">' + Logo + '</div><div class="head"><small>' +
      Esc(Tx(REPORT_NAME)) + '</small><h1>' + Esc(FTitle) + '</h1><div class="chips">' + FChips +
      '</div></div><button id="theme" type="button" title="' + Esc(Tx('Light / dark theme')) + '" ' +
      'aria-label="' + Esc(Tx('Light / dark theme')) + '">' + IconSvg(riMoon, 'i moon') + IconSvg(riSun, 'i sun') +
      '</button></header>'#13#10'<nav>' + FNav + '</nav>'#13#10 + FBody.ToString +
      '</body></html>';
    L.SaveToFile(AFileName, TEncoding.UTF8);
  finally
    L.Free;
  end;
end;

end.
