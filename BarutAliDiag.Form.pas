unit BarutAliDiag.Form;

{ Dockable tanilama paneli:
  - Skia ile cizilen canli CPU/bellek grafigi (1 sn orneklama)
  - GDI, USER, handle ve thread sayaclari (kaynak sizintisi takibi)
  - olcum: iki an arasindaki bellek/kaynak/HTTP farki; secilen iki olcum karsilastirilir
  - HTML rapor
  - debugger olay listesi
  - Backend sekmesi: DiagAgent'tan pipe ile gelen HTTP istek/yanit kayitlari
  - SQL sekmesi: UniDAC, FireDAC, ADO ve yerel API ajanindan gelen sorgular; yavas ve art arda
    tekrarlanan sorgular isaretlenir
  - donma: program secilen sureden uzun yanit vermezse olay ve grafik isareti;
    olay secilince o sirada calisan kod satirlari
  - Hatalar sekmesi: debugger'in durdugu exception'lar, kod satiri ve yigin
  - Bellek sekmesi: bellekteki nesnelerin sinif bazinda sayimi; sayimlar arasinda
    surekli artan siniflar isaretlenir }

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes,
  System.Generics.Collections, System.JSON, Vcl.Graphics, Vcl.Controls, Vcl.Forms,
  Vcl.ExtCtrls, Vcl.StdCtrls, Vcl.ComCtrls, Vcl.Dialogs, Vcl.Menus, DockForm, ToolsAPI,
  BarutAliDiag.Sampler, BarutAliDiag.Graph, BarutAliDiag.Timeline, BarutAliDiag.Freeze, BarutAliDiag.Hotspot, BarutAliDiag.Profile,
  BarutAliDiag.Errors, BarutAliDiag.Heap, BarutAliDiag.Alloc, BarutAliDiag.Measure, BarutAliDiag.PipeServer,
  BarutAliDiag.Json, BarutAliDiag.JsonView;

type
  { Donma sirasinda olanlar }
  TFreezeFacts = record
    Cpu: Integer;         // yuzde; < 0: bilinmiyor
    Closed: Boolean;      // yanit vermeden kapandi
    HttpCount, HttpMs: Integer;
    Http: string;         // en uzun istek
    SqlCount, SqlMs: Integer;
    Sql: string;          // en uzun sorgu, degerleri maskeli
    function State: string;
  end;

  TEventEntry = record
    Id: Integer;
    TimeStr: string;
    Event: string;
    Detail: string;
    Ms: Integer;          // donma suresi
    Lines: THotLines;     // donma sirasinda calisan satirlar
    Facts: TFreezeFacts;
  end;

  { Olcum baslangicindaki durum }
  TMeasureStart = record
    Active: Boolean;
    No: Integer;
    Tick: UInt64;
    ExeName: string;
    Sample: TProcSample;
    HttpCount: Integer;
    HttpErrors: Integer;
    HttpMs: Int64;
    SqlCount: Integer;
    SqlErrors: Integer;
    SqlMs: Double;
    FreezeCount: Integer;
    FreezeMs: Int64;
    CpuSum: Double;
    CpuCount: Integer;
    PeakMB: Single;
  end;

  TBackendEntry = class
  public
    Id: Integer;        // sorgu kanalinda kaydi gosterir
    TimeStr: string;
    Tick: UInt64;       // panele ulastigi an
    Arrived: TDateTime;
    Method: string;
    Url: string;
    Status: Integer;
    DurationMs: Integer;
    RequestBody: string;
    ResponseBody: string;
    Error: string;
    function EndMs: Int64;  // TimeStr'den, cizelge icin
    function IsError: Boolean;
    function IsSlow: Boolean;
    function Matches(const AText: string): Boolean;
  end;

  TSqlEntry = class
  public
    Id: Integer;
    TimeStr: string;
    Tick: UInt64;       // panele ulastigi an
    Source: string;
    Sql: string;
    Params: string;
    DurationMs: Double; // < 0: bilinmiyor
    Rows: Integer;      // < 0: bilinmiyor
    RepeatNo: Integer;  // art arda kacinci calisma
    Error: string;
    function IsError: Boolean;
    function IsSlow: Boolean;
    function IsRepeated: Boolean;
    function Matches(const AText: string): Boolean;
  end;

  { Ayni yerden gelen ayni hata tek satirda sayilir }
  TErrorEntry = class
  public
    LastTime: string;
    Count: Integer;
    Error: TCaughtError;
    function Matches(const AText: string): Boolean;
  end;

  { Ayni kaliptaki sorgunun son calismasi }
  TSqlRepeat = record
    Count: Integer;
    LastTick: UInt64;
  end;

  TStall = record
    StartTick: UInt64;
    EndTick: UInt64;
  end;

  { Bir olcumun profili: olcum surerken ana is parcaciginda gecen sure, satir satir }
  { Arayuz disindaki bir is parcaciginin satirlari }
  TThreadLines = record
    ThreadId: Cardinal;
    Name: string;
    BusyMs, CpuMs: Integer;
    Lines: THotLines;
  end;

  TProfileResult = record
    Data: TProfileData; // ornekler (Data.Freeze, Data.Threads) satirlar bulununca bosaltilir
    Pending: Boolean;   // satirlar bulunuyor
    Lines: THotLines;   // ana is parcacigi
    Threads: TArray<TThreadLines>;
  end;

  TDetailSizes = array[Boolean] of Integer; // [yanda]: bolumun son boyutu; 0: varsayilan

  TBarutAliDiagToolForm = class(TDockableForm)
    pnlHeader: TPanel;
    lblStatus: TLabel;
    btnReport: TButton;
    dlgReport: TSaveDialog;
    pnlTools: TPanel;
    btnMark: TButton;
    btnPause: TButton;
    btnClear: TButton;
    pnlGraphs: TPanel;
    btnFold: TButton;
    pnlStrip: TPanel;
    splGraphs: TSplitter;
    pnlFilter: TPanel;
    edFilter: TEdit;
    chkIssues: TCheckBox;
    cbFreeze: TComboBox;
    cbSlow: TComboBox;
    pcTabs: TPageControl;
    tsEvents: TTabSheet;
    lvEvents: TListView;
    splHot: TSplitter;
    lvHot: TListView;
    tsBackend: TTabSheet;
    lvBackend: TListView;
    splDetail: TSplitter;
    pnlDetail: TPanel;
    pnlDetailBar: TPanel;
    chkTree: TCheckBox;
    mmDetail: TMemo;
    edFind: TEdit;
    lblFind: TLabel;
    btnCurl: TButton;
    tsTimeline: TTabSheet;
    sbTimeline: TScrollBar;
    tsSql: TTabSheet;
    lvSql: TListView;
    splSql: TSplitter;
    mmSql: TMemo;
    tsErrors: TTabSheet;
    lvErrors: TListView;
    splErrors: TSplitter;
    mmErrors: TMemo;
    tsHeap: TTabSheet;
    pnlHeap: TPanel;
    btnHeap: TButton;
    btnHeapReset: TButton;
    lblHeap: TLabel;
    lvHeap: TListView;
    btnHolders: TButton;
    splHolders: TSplitter;
    pnlHolders: TPanel;
    lblHolders: TLabel;
    lvHolders: TListView;
    btnCreators: TButton;
    splCreators: TSplitter;
    pnlCreators: TPanel;
    lblCreators: TLabel;
    lvCreators: TListView;
    tsMeasure: TTabSheet;
    lvMeasure: TListView;
    splProfile: TSplitter;
    pnlProfile: TPanel;
    lblProfile: TLabel;
    lvProfile: TListView;
    splCompare: TSplitter;
    lvCompare: TListView;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure lvBackendSelectItem(Sender: TObject; Item: TListItem;
      Selected: Boolean);
    procedure chkTreeClick(Sender: TObject);
    procedure edFindChange(Sender: TObject);
    procedure edFindKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure edFindKeyPress(Sender: TObject; var Key: Char);
    procedure btnCurlClick(Sender: TObject);
    procedure lvBackendCustomDrawItem(Sender: TCustomListView;
      Item: TListItem; State: TCustomDrawState; var DefaultDraw: Boolean);
    procedure lvSqlSelectItem(Sender: TObject; Item: TListItem;
      Selected: Boolean);
    procedure lvSqlCustomDrawItem(Sender: TCustomListView;
      Item: TListItem; State: TCustomDrawState; var DefaultDraw: Boolean);
    procedure lvErrorsSelectItem(Sender: TObject; Item: TListItem;
      Selected: Boolean);
    procedure lvErrorsDblClick(Sender: TObject);
    procedure pnlGraphsResize(Sender: TObject);
    procedure btnFoldClick(Sender: TObject);
    procedure pnlToolsResize(Sender: TObject);
    procedure tsHeapResize(Sender: TObject);
    procedure tsMeasureResize(Sender: TObject);
    procedure lvProfileDblClick(Sender: TObject);
    procedure btnMarkClick(Sender: TObject);
    procedure btnPauseClick(Sender: TObject);
    procedure btnClearClick(Sender: TObject);
    procedure FilterChanged(Sender: TObject);
    procedure pcTabsChange(Sender: TObject);
    procedure cbFreezeChange(Sender: TObject);
    procedure cbSlowChange(Sender: TObject);
    procedure lvEventsSelectItem(Sender: TObject; Item: TListItem;
      Selected: Boolean);
    procedure lvEventsDblClick(Sender: TObject);
    procedure lvHotDblClick(Sender: TObject);
    procedure lvMeasureSelectItem(Sender: TObject; Item: TListItem;
      Selected: Boolean);
    procedure lvCompareCustomDrawItem(Sender: TCustomListView;
      Item: TListItem; State: TCustomDrawState; var DefaultDraw: Boolean);
    procedure btnReportClick(Sender: TObject);
    procedure btnHeapClick(Sender: TObject);
    procedure btnHeapResetClick(Sender: TObject);
    procedure lvHeapColumnClick(Sender: TObject; Column: TListColumn);
    procedure lvHeapCustomDrawItem(Sender: TCustomListView;
      Item: TListItem; State: TCustomDrawState; var DefaultDraw: Boolean);
    procedure lvHeapDblClick(Sender: TObject);
    procedure lvHeapSelectItem(Sender: TObject; Item: TListItem;
      Selected: Boolean);
    procedure btnHoldersClick(Sender: TObject);
    procedure lvHoldersDblClick(Sender: TObject);
    procedure btnCreatorsClick(Sender: TObject);
    procedure lvCreatorsDblClick(Sender: TObject);
  private
    FSampler: TProcessSampler;
    FReportExe: string;         // son izlenen program
    FCpuGraph: TDiagGraph;
    FFolded: Boolean;           // grafikler gizli, yerinde tek satirlik serit var
    FStrip: TDiagStrip;
    FMemGraph: TDiagGraph;
    FTiles: TDiagTiles;
    FLegend: TDiagLegend;
    FTimeline: TDiagTimeline;
    FJsonView: TDiagJsonView;   // Backend ayrintisinin agac gorunumu
    FBackendMenu: TPopupMenu;
    FCurlFlash: Integer;        // dugmede 'Kopyalandi' yazisinin kalacagi saniye
    FEntryId: Integer;
    FTimelineDirty: Boolean;    // yeni istek var, cizelge gorununce yenilenir
    FTimer: TTimer;
    FThemeNotifierIndex: Integer;
    FListBack: TColor;
    FIcons: TComponent;         // TButtonIcons
    FBackend: TObjectList<TBackendEntry>; // en yeni sonda
    FEvents: TList<TEventEntry>;          // en yeni sonda
    FSql: TObjectList<TSqlEntry>;         // en yeni sonda
    FSqlRepeats: TDictionary<string, TSqlRepeat>;
    FPaused: Boolean;
    FLast: TProcSample;
    FHaveLast: Boolean;
    FMeasure: TMeasureStart;
    FMeasureNo: Integer;
    FMeasures: TList<TMeasureResult>;  // en yeni sonda; listede en ustte
    FCompare: TArray<TCompareLine>;
    FHttpCount: Integer;
    FHttpErrors: Integer;
    FHttpMs: Int64;
    FSqlCount: Integer;
    FSqlErrors: Integer;
    FSqlMs: Double;
    FPipeServer: TDiagPipeServer;
    FLastFailedPid: Cardinal;
    FFreeze: TFreezeWatcher;
    FFreezeTimer: TTimer;
    FFreezes: TList<TFreeze>;   // raporlanmayi bekleyenler
    FFreezeCount: Integer;
    FFreezeMs: Int64;
    FFreezeLimit: Integer;
    FHotspots: THotspots;
    FHotJobs: TObjectList<THotJob>; // satirlari aranan donmalar
    FHotEvent: Integer;         // satirlari gosterilen olay; 0: yok
    FEventId: Integer;
    FStalls: TArray<TStall>;    // Delphi'nin kendisinin takildigi son araliklar
    FLastPoll: UInt64;
    FLastStop: UInt64;          // debugger'in programi en son durdurdugu an
    FFreezeShown: Boolean;      // durum satirinda 'yanit vermiyor' yaziyor
    FCatcher: TErrorCatcher;
    FErrors: TObjectList<TErrorEntry>; // son gorulen sonda
    FHeapJob: THeapCounter;     // suren sayim
    FHeapCounts: TArray<THeapCount>;
    FHeapRows: TArray<THeapRow>;
    FHeapSort: Integer;         // tiklanan sutun; -1: surekli artanlar basta
    FHolderJob: THeapHolderScan; // suren "kim tutuyor" aramasi
    FHolders: THeapHolders;      // son aramanin sonucu; Name bos: yok
    FAlloc: TAllocWatch;         // ajanla paylasilan alan; nil: izleme yok
    FAllocVmt: UInt64;           // olusturulmasi izlenen sinif
    FCreators: TCreators;        // Name bos: yok
    FHeapDetailSize: TDetailSizes;
    FProfiler: TProfiler;        // olcum surerken calisir
    FBusyPanel: TDiagBusy;       // profil satirlari bulunurken paneli ortter
    FProfiles: TDictionary<Integer, TProfileResult>; // olcum numarasina gore
    FProfileShown: Integer;      // listede gorunen profilin olcum numarasi; 0: yok
    FProfileOn: Boolean;         // olcumde profil alinir
    FProfileInterval: Integer;   // ornekleme araligi (ms)
    FProfileThreads: Boolean;    // diger is parcaciklari da izlenir
    FMeasureMenu: TPopupMenu;    // olcum dugmesinin acilir menusu: profil ayarlari
    FProfileMode: Integer;       // 0: ana is parcacigi; 1..: Threads dizini + 1; -1: onceki olcumle fark
    FProfileFilling: Boolean;
    FProfileCanDiff: Boolean;    // secimin son secenegi fark
    FProfileView: THotLines;     // listedeki satirlar, ayni sirada
    FProfileDelta: TArray<Integer>; // fark gorunumunde satirin farki; degilse bos
    cbProfileView: TComboBox;    // is parcacigi ya da fark secimi
    lbStack: TListBox;           // secili satirin kendi kodun disindaki cagri zinciri
    FStackFrames: TArray<THotFrame>;
    FProfileSize: TDetailSizes;
    FCreatorRecs: TArray<TAllocRecord>; // satirlari aranan kayitlar
    FCreatorAddrs: TArray<UInt64>;
    FCreatorNext: Integer;
    FCreatorBusy: Boolean;
    procedure CheckHeap;
    procedure StartHolders(AVmt: UInt64);
    procedure CheckHolders;
    procedure ShowHolders;
    procedure SetFolded(AFolded: Boolean);
    procedure ShowHeapDetail(APanel: TPanel; ASplitter: TSplitter; AShow: Boolean);
    procedure LayoutHeapDetail;
    procedure StartCreators(const ARow: THeapRow);
    procedure ReadCreators;
    procedure CheckCreators;
    procedure ShowCreators;
    procedure StopCreators;
    procedure ClearHeap;
    procedure UpdateHeapButton;
    procedure ShowHeap;
    procedure SetHeapText(const AText: string);
    function HeapRowOf(AItem: TListItem; out ARow: THeapRow): Boolean;
    procedure OpenClass(const AUnit, AClass: string);
    procedure AddError(const AError: TCaughtError);
    procedure RebuildErrors;
    procedure MarkIssue(AError: Boolean; const AText: string);
    procedure FreezeTick(Sender: TObject);
    procedure ReportFreezes(AAll: Boolean);
    function FreezeDetail(const AFreeze: TFreeze; out AFacts: TFreezeFacts): string;
    procedure ResolveJobs(AAll: Boolean);
    function ProfileBusy(out APercent: Integer): Boolean;
    procedure UpdateBusy;
    procedure SetEventLines(AEventId: Integer; const ALines: THotLines);
    function StallMs(const AFreeze: TFreeze): Integer;
    procedure SetFreezeLimit(AValue: Integer);
    procedure UpdateLegendHint;
    procedure BuildIcons;
    procedure UpdatePauseButton;
    function Requests(const AFilter: string): TArray<TDiagRequest>;
    function FindEvent(AId: Integer): Integer;
    procedure ShowHotLines(AEventId: Integer);
    procedure OpenSource(const AFileName: string; ALine: Integer);
    procedure StopFreezeWatch;
    procedure ShowWatching;
    procedure lvEventsCustomDrawItem(Sender: TCustomListView; Item: TListItem;
      State: TCustomDrawState; var DefaultDraw: Boolean);
    procedure TimerTick(Sender: TObject);
    procedure ShowChannelNote;
    function HandleQuery(const ALine: string): string;
    procedure RunQuery(const ACmd: string; AQuery, AReply: TJSONObject);
    procedure LoadSlowLimits;
    procedure ShowSlowLimit;
    function SelectedBackend: TBackendEntry;
    procedure BackendMenuPopup(Sender: TObject);
    procedure BackendMenuClick(Sender: TObject);
    procedure FindInDetail(AForward, ACurrent: Boolean);
    function FindInMemo(AForward, ACurrent, AMove: Boolean; out AIndex: Integer): Integer;
    procedure ShowFindCount;
    procedure ShowSelectedBackend;
    procedure ShowBackendDiff(AOld, ANew: TBackendEntry);
    function PreviousSame(AEntry: TBackendEntry): TBackendEntry;
    procedure TryAttachCurrentProcess;
    procedure HandlePipeLine(const ALine: string);
    procedure AddBackendEntry(AEntry: TBackendEntry);
    procedure AddSqlEntry(AEntry: TSqlEntry);
    procedure MarkRow(Sender: TCustomListView; AError, AWarning: Boolean);
    function TakeSample(ADraw: Boolean): Boolean;
    procedure StartMeasure;
    procedure FinishMeasure(AProcessEnded: Boolean);
    procedure UpdateMeasureButton;
    function SelectedMeasures(out ABefore, AAfter: TMeasureResult): Boolean;
    procedure ShowCompare;
    procedure FinishProfile(ANo: Integer; AProcessEnded: Boolean);
    procedure ResolveProfile(ANo: Integer);
    procedure MeasureMenuPopup(Sender: TObject);
    procedure MeasureMenuClick(Sender: TObject);
    procedure ProfileViewChange(Sender: TObject);
    procedure lvProfileSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure lvProfileCustomDraw(Sender: TCustomListView; Item: TListItem;
      State: TCustomDrawState; var DefaultDraw: Boolean);
    procedure lbStackDblClick(Sender: TObject);
    procedure ShowProfileStack;
    procedure ShowProfile;
    procedure LayoutProfile;
    function DetailSide(ASheet: TWinControl): Boolean;
    procedure RememberDetail(APanel: TPanel; var ASizes: TDetailSizes);
    procedure PlaceDetail(APanel: TPanel; ASplitter: TSplitter; ASide: Boolean;
      const ASizes: TDetailSizes; ALimitDiv: Integer);
    function EventVisible(const AEntry: TEventEntry): Boolean;
    function BackendVisible(AEntry: TBackendEntry): Boolean;
    procedure ShowEvent(const AEntry: TEventEntry);
    procedure ShowBackendEntry(AEntry: TBackendEntry);
    procedure ShowBackendDetail(AEntry: TBackendEntry);
    procedure FillDetailTree(AEntry: TBackendEntry; const AInfo: TJsonInfo);
    procedure RefreshTimeline;
    procedure TimelineOpen(Sender: TObject);
    function SqlVisible(AEntry: TSqlEntry): Boolean;
    procedure ShowSqlEntry(AEntry: TSqlEntry);
    procedure RebuildLists;
  protected
    procedure DoClose(var Action: TCloseAction); override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
  public
    { IDE duzen degistirirken alt pencerelere WM_SETREDRAW 0 gonderip geri
      acmayabiliyor; panel bos gorunur. Durum varsa cizimi yeniden acar. }
    procedure RepairDrawing;
    { IDE'nin aktif temasini panele ve grafiklere uygular. }
    procedure ApplyIDETheme;
    procedure AttachProcess(APid: Cardinal);
    procedure DetachProcess(APid: Cardinal);
    { Paneldeki kayitlardan HTML rapor yazar }
    procedure SaveReport(const AFileName: string);
    procedure AddEvent(const AEvent, ADetail: string; AMs: Integer = 0);
    { Program debugger'da duruyorsa ani kaydeder }
    procedure CheckDebuggerStop;
    { Debugger bir exception'da durduysa Hatalar'a yazar }
    procedure CheckError;
  end;

var
  BarutAliDiagToolForm: TBarutAliDiagToolForm = nil;

const
  { Formun Name'i ve IDE pencere duzenlerindeki (.dst) adi }
  DIAG_FORM_NAME = 'BarutAliDiagTool';

{ Paneli olusturur (gerekiyorsa) ve one getirir. }
procedure ShowBarutAliDiagToolForm;

{ F9'da ve surec bitince IDE pencere duzenini degistirir; panel o duzende kayitli
  degilse gizlenir. Kullanici paneli acmis ve kapatmamissa kisa sure sonra geri
  getirir. Tercih IDE yeniden baslasa da hatirlanir. }
procedure KeepPanelOpen;
procedure StopKeepPanelOpen;

{ Surecin PID'i; surec henuz hazir degilse 0. 32 bit IDE, ProcessCreated
  sirasinda OSProcessId icin 'Debug process not initialized' hatasi verir ve
  bu hata disari cikarsa debug yarida kalir. }
function SafeProcessId(const AProcess: IOTAProcess): Cardinal;

implementation

{$R *.dfm}

uses
  System.Win.Registry, Vcl.Clipbrd, System.StrUtils, System.Math, System.UITypes, DeskUtil,
  System.RegularExpressions, System.Generics.Defaults, System.IOUtils, Vcl.Themes, Winapi.ShellAPI, System.DateUtils, BarutAliDiag.Report, BarutAliDiag.Icons,
  BarutAliDiag.PcInfo, BarutAliDiag.Lang;

const
  MAX_ROWS = 500;
  SLOW_REQUEST_MS = 1000;
  SLOW_SQL_MS = 500;
  MAX_HEAP_COUNTS = 20;
  REPEAT_LIMIT = 5;        // ayni sorgu art arda bu kadar calisirsa uyar
  REPEAT_WINDOW_MS = 1000; // iki calisma arasi en cok
  FREEZE_LIMITS: array[0..2] of Integer = (250, 500, FREEZE_MS); // cbFreeze sirasi
  SLOW_LIMITS: array[0..5] of Integer = (100, 250, 500, 1000, 2000, 5000); // cbSlow sirasi
  CPU_COLOR = TAlphaColor($FF35C26B);
  MEM_COLOR = TAlphaColor($FF3E9BF0);

{ Event names, in the active language }
function EVENT_FREEZE: string;
begin
  Result := Tx('Freeze');
end;

function EVENT_ERROR: string;
begin
  Result := Tx('Error');
end;

function EVENT_REPEAT: string;
begin
  Result := Tx('Repeated query');
end;

{ TBackendEntry }

{ Istegin bittigi an. Ajan yalniz saati yollar, gun panele ulastigi andan gelir }
function TBackendEntry.EndMs: Int64;
var
  P: TArray<string>;
  T: TDateTime;
begin
  Result := DateTimeToMilliseconds(Arrived);
  P := TimeStr.Split([':', '.']);
  if (Length(P) <> 4) or not TryEncodeTime(StrToIntDef(P[0], 99),
     StrToIntDef(P[1], 99), StrToIntDef(P[2], 99), StrToIntDef(P[3], 9999), T) then
    Exit;
  T := DateOf(Arrived) + T;
  if T - Arrived > 0.5 then // gece yarisindan once bitti, sonra ulasti
    T := T - 1;
  Result := DateTimeToMilliseconds(T);
end;

function TBackendEntry.IsError: Boolean;
begin
  Result := (Error <> '') or (Status >= 400);
end;

var
  { Yavas sayilma sinirlari; Backend ve SQL sekmelerindeki kutudan degisir }
  GSlowRequestMs: Integer = SLOW_REQUEST_MS;
  GSlowSqlMs: Integer = SLOW_SQL_MS;

function TBackendEntry.IsSlow: Boolean;
begin
  Result := DurationMs >= GSlowRequestMs;
end;

function TBackendEntry.Matches(const AText: string): Boolean;
begin
  Result := (AText = '') or ContainsText(Method + ' ' + Url + ' ' +
    IntToStr(Status), AText) or ContainsText(Error, AText) or
    ContainsText(RequestBody, AText) or ContainsText(ResponseBody, AText);
end;

{ TSqlEntry }

function TSqlEntry.IsError: Boolean;
begin
  Result := Error <> '';
end;

function TSqlEntry.IsSlow: Boolean;
begin
  Result := DurationMs >= GSlowSqlMs;
end;

function TSqlEntry.IsRepeated: Boolean;
begin
  Result := RepeatNo >= REPEAT_LIMIT;
end;

function TSqlEntry.Matches(const AText: string): Boolean;
begin
  Result := (AText = '') or ContainsText(Sql, AText) or
    ContainsText(Params, AText) or ContainsText(Source, AText) or
    ContainsText(Error, AText);
end;

{ TErrorEntry }

function TErrorEntry.Matches(const AText: string): Boolean;
var
  F: TStackFrame;
begin
  Result := (AText = '') or ContainsText(Error.ErrorClass, AText) or
    ContainsText(Error.Message, AText);
  if not Result then
    for F in Error.Frames do
      if ContainsText(F.Name, AText) or
         ContainsText(ExtractFileName(F.FileName), AText) then
        Exit(True);
end;

{ Metindeki adreslerin '?' ve sonrasini atar }
function FreezeText(AMs: Integer): string;
begin
  if AMs < 1000 then
    Result := Format('%d ms', [AMs])
  else
    Result := Format(Tx('%.1f s'), [AMs / 1000]);
end;

function TFreezeFacts.State: string;
begin
  if Closed then
    Result := Tx('closed without responding')
  else if Cpu >= 60 then
    Result := Tx('program was busy')
  else if Cpu >= 25 then
    Result := Tx('both busy and waiting')
  else if Cpu >= 0 then
    Result := Tx('program was waiting')
  else
    Result := '';
end;

function StripUrlQuery(const AText: string): string;
begin
  Result := TRegEx.Replace(AText, '(https?://[^\s?]+)\?\S*', '$1', [roIgnoreCase]);
end;

{ Sorguyu tek satira indirir. ALiterals False ise metin ve sayi sabitleri '?'
  olur; boylece yalniz degeri degisen sorgular ayni sayilir. }
function FlatSql(const ASql: string; ALiterals: Boolean): string;
var
  i, L: Integer;
  SB: TStringBuilder;
  C: Char;

  function LastChar: Char;
  begin
    if SB.Length = 0 then
      Result := #0
    else
      Result := SB.Chars[SB.Length - 1];
  end;

begin
  SB := TStringBuilder.Create(Length(ASql));
  try
    i := 1;
    L := Length(ASql);
    while i <= L do
    begin
      C := ASql[i];
      if C <= ' ' then
      begin
        if (SB.Length > 0) and (LastChar <> ' ') then
          SB.Append(' ');
        Inc(i);
      end
      else if not ALiterals and (C = '''') then
      begin
        Inc(i);
        while (i <= L) and (ASql[i] <> '''') do
          Inc(i);
        Inc(i);
        SB.Append('?');
      end
      else if not ALiterals and CharInSet(C, ['0'..'9']) and
        not CharInSet(LastChar, ['A'..'Z', 'a'..'z', '_', '@', '0'..'9']) then
      begin
        while (i <= L) and CharInSet(ASql[i], ['0'..'9', '.']) do
          Inc(i);
        SB.Append('?');
      end
      else
      begin
        SB.Append(C);
        Inc(i);
      end;
    end;
    Result := Trim(SB.ToString);
  finally
    SB.Free;
  end;
end;

type
  { IDE temasi degistiginde paneli gunceller. }
  TDiagThemeNotifier = class(TNotifierObject, IOTANotifier,
    INTAIDEThemingServicesNotifier)
  public
    procedure ChangingTheme;
    procedure ChangedTheme;
  end;

procedure TDiagThemeNotifier.ChangingTheme;
begin
end;

procedure TDiagThemeNotifier.ChangedTheme;
begin
  if BarutAliDiagToolForm <> nil then
    BarutAliDiagToolForm.ApplyIDETheme;
end;

function SafeProcessId(const AProcess: IOTAProcess): Cardinal;
begin
  Result := 0;
  if AProcess <> nil then
    try
      Result := AProcess.OSProcessId;
    except
      Result := 0; // panelin zamanlayicisi yeniden dener
    end;
end;

type
  TPanelKeeper = class
  private
    FTimer: TTimer;
    FTicksLeft: Integer;
    FForced: Boolean;
    procedure Tick(Sender: TObject);
    procedure EnsureVisible;
  public
    constructor Create;
    destructor Destroy; override;
  end;

var
  GKeeper: TPanelKeeper = nil;

function SettingsKey: string;
begin
  Result := (BorlandIDEServices as IOTAServices).GetBaseRegistryKey +
    '\BarutAliDiagTool';
end;

function PanelWanted: Boolean;
var
  R: TRegistry;
begin
  Result := False;
  R := TRegistry.Create(KEY_READ);
  try
    if R.OpenKeyReadOnly(SettingsKey) and R.ValueExists('Open') then
      Result := R.ReadInteger('Open') <> 0;
  finally
    R.Free;
  end;
end;

procedure SetPanelWanted(AValue: Boolean);
var
  R: TRegistry;
begin
  R := TRegistry.Create;
  try
    if R.OpenKey(SettingsKey, True) then
      R.WriteInteger('Open', Ord(AValue));
  finally
    R.Free;
  end;
end;

function SavedFreezeLimit: Integer;
var
  R: TRegistry;
begin
  Result := FREEZE_MS;
  R := TRegistry.Create(KEY_READ);
  try
    if R.OpenKeyReadOnly(SettingsKey) and R.ValueExists('FreezeMs') then
      Result := R.ReadInteger('FreezeMs');
  finally
    R.Free;
  end;
  if not MatchStr(IntToStr(Result), ['250', '500']) then
    Result := FREEZE_MS;
end;

function SavedFolded: Boolean;
var
  R: TRegistry;
begin
  Result := False;
  R := TRegistry.Create(KEY_READ);
  try
    if R.OpenKeyReadOnly(SettingsKey) and R.ValueExists('GraphsFolded') then
      Result := R.ReadInteger('GraphsFolded') <> 0;
  finally
    R.Free;
  end;
end;

procedure SaveFolded(AValue: Boolean);
var
  R: TRegistry;
begin
  R := TRegistry.Create;
  try
    if R.OpenKey(SettingsKey, True) then
      R.WriteInteger('GraphsFolded', Ord(AValue));
  finally
    R.Free;
  end;
end;

function SavedSlowLimit(const AName: string; ADefault: Integer): Integer;
var
  R: TRegistry;
  i: Integer;
begin
  Result := ADefault;
  R := TRegistry.Create(KEY_READ);
  try
    if R.OpenKeyReadOnly(SettingsKey) and R.ValueExists(AName) then
      Result := R.ReadInteger(AName);
  finally
    R.Free;
  end;
  for i := 0 to High(SLOW_LIMITS) do
    if SLOW_LIMITS[i] = Result then
      Exit;
  Result := ADefault;
end;

function SavedInt(const AName: string; ADefault: Integer): Integer;
var
  R: TRegistry;
begin
  Result := ADefault;
  R := TRegistry.Create(KEY_READ);
  try
    if R.OpenKeyReadOnly(SettingsKey) and R.ValueExists(AName) then
      Result := R.ReadInteger(AName);
  finally
    R.Free;
  end;
end;

procedure SaveSlowLimit(const AName: string; AValue: Integer);
var
  R: TRegistry;
begin
  R := TRegistry.Create;
  try
    if R.OpenKey(SettingsKey, True) then
      R.WriteInteger(AName, AValue);
  finally
    R.Free;
  end;
end;

procedure SaveFreezeLimit(AValue: Integer);
var
  R: TRegistry;
begin
  R := TRegistry.Create;
  try
    if R.OpenKey(SettingsKey, True) then
      R.WriteInteger('FreezeMs', AValue);
  finally
    R.Free;
  end;
end;

{ Backend ayrintisi agac olarak mi gosteriliyor }
procedure AddBackendMenu(AMenu: TPopupMenu; const ACaption: string; ATag: Integer;
  AOnClick: TNotifyEvent);
var
  Item: TMenuItem;
begin
  Item := TMenuItem.Create(AMenu);
  Item.Caption := ACaption;
  Item.Tag := ATag;
  Item.OnClick := AOnClick;
  AMenu.Items.Add(Item);
end;

function SavedDetailTree: Boolean;
var
  R: TRegistry;
begin
  Result := False;
  R := TRegistry.Create(KEY_READ);
  try
    if R.OpenKeyReadOnly(SettingsKey) and R.ValueExists('DetailTree') then
      Result := R.ReadInteger('DetailTree') <> 0;
  finally
    R.Free;
  end;
end;

procedure SaveDetailTree(AValue: Boolean);
var
  R: TRegistry;
begin
  R := TRegistry.Create;
  try
    if R.OpenKey(SettingsKey, True) then
      R.WriteInteger('DetailTree', Ord(AValue));
  finally
    R.Free;
  end;
end;

constructor TPanelKeeper.Create;
begin
  inherited;
  FTimer := TTimer.Create(nil);
  FTimer.Enabled := False;
  FTimer.Interval := 800; // duzen degisimi bitsin
  FTimer.OnTimer := Tick;
end;

destructor TPanelKeeper.Destroy;
begin
  FTimer.Free;
  inherited;
end;

{ Buyuk projede duzen degisimi surec olayindan sonraya kalabilir; bu yuzden
  birkac kez bakilir. Panel en fazla bir kez one getirilir ki kullanicinin
  sectigi sekme elinden alinmasin. }
procedure TPanelKeeper.Tick(Sender: TObject);
begin
  Dec(FTicksLeft);
  if FTicksLeft <= 0 then
    FTimer.Enabled := False;
  EnsureVisible;
  if BarutAliDiagToolForm <> nil then
    BarutAliDiagToolForm.RepairDrawing;
end;

procedure TPanelKeeper.EnsureVisible;
begin
  if FForced or Application.Terminated then
    Exit;
  try
    if not PanelWanted then
      Exit;
    if BarutAliDiagToolForm = nil then
      TBarutAliDiagToolForm.Create(Application);
    if BarutAliDiagToolForm.HandleAllocated and
       IsWindowVisible(BarutAliDiagToolForm.Handle) then
      Exit;
    FForced := True;
    // odak calisan programda kalsin diye FocusWindow cagrilmaz
    if BarutAliDiagToolForm.Floating then
      BarutAliDiagToolForm.Visible := True
    else
      BarutAliDiagToolForm.ForceShow;
  except
    // panel gosterilemezse debug etkilenmemeli
  end;
end;

procedure KeepPanelOpen;
begin
  if GKeeper = nil then
    GKeeper := TPanelKeeper.Create;
  GKeeper.FTicksLeft := 5;
  GKeeper.FForced := False;
  GKeeper.FTimer.Enabled := False;
  GKeeper.FTimer.Enabled := True;
end;

procedure StopKeepPanelOpen;
begin
  FreeAndNil(GKeeper);
end;

{ Kullanici kapatti (X). Duzen degisimi ve IDE kapanisi buraya gelmez. }
procedure TBarutAliDiagToolForm.DoClose(var Action: TCloseAction);
begin
  inherited;
  if (Action <> caNone) and not Application.Terminated then
    SetPanelWanted(False);
end;

procedure ShowBarutAliDiagToolForm;
begin
  SetPanelWanted(True);
  if BarutAliDiagToolForm = nil then
    TBarutAliDiagToolForm.Create(Application);
  if BarutAliDiagToolForm.Floating then
  begin
    BarutAliDiagToolForm.Show;
    BarutAliDiagToolForm.BringToFront;
  end
  else
  begin
    BarutAliDiagToolForm.ForceShow;
    FocusWindow(BarutAliDiagToolForm);
  end;
  BarutAliDiagToolForm.RepairDrawing;
end;

procedure TBarutAliDiagToolForm.RepairDrawing;
var
  I: Integer;
  C: TWinControl;
  Broken: Boolean;
begin
  if not HandleAllocated or not IsWindowVisible(Handle) then
    Exit;
  Broken := False;
  for I := 0 to ControlCount - 1 do
    if Controls[I] is TWinControl then
    begin
      C := TWinControl(Controls[I]);
      if C.Showing and C.HandleAllocated and
         (GetWindowLong(C.Handle, GWL_STYLE) and WS_VISIBLE = 0) then
        Broken := True;
    end;
  if not Broken then
    Exit;
  // sekme kontrolu WS_VISIBLE'i kaybetmez ama cizimi yine kapali kalir: hepsine
  for I := 0 to ControlCount - 1 do
    if Controls[I] is TWinControl then
    begin
      C := TWinControl(Controls[I]);
      while C.IsDrawingLocked do
        C.UnlockDrawing;
      if C.Showing and C.HandleAllocated then
        SendMessage(C.Handle, WM_SETREDRAW, WPARAM(True), 0);
    end;
  RedrawWindow(Handle, nil, 0, RDW_ERASE or RDW_FRAME or RDW_INVALIDATE or
    RDW_ALLCHILDREN);
end;

procedure TBarutAliDiagToolForm.FormCreate(Sender: TObject);
begin
  BarutAliDiagToolForm := Self;
  TranslateComponents(Self);
  DeskSection := Name; // duzen kaydi, alan ve sinif kaydiyla ayni ad olmali
  AutoSave := True;
  SaveStateNecessary := True;

  FSampler := TProcessSampler.Create;
  FBackend := TObjectList<TBackendEntry>.Create(True);
  FEvents := TList<TEventEntry>.Create;
  FSql := TObjectList<TSqlEntry>.Create(True);
  FSqlRepeats := TDictionary<string, TSqlRepeat>.Create;

  FCpuGraph := TDiagGraph.Create(Self);
  FCpuGraph.Parent := pnlGraphs;
  FCpuGraph.Title := 'CPU';
  FCpuGraph.UnitText := '%';
  FCpuGraph.MinScale := 10;
  FCpuGraph.MaxScale := 100;
  FCpuGraph.LineColor := CPU_COLOR;

  FMemGraph := TDiagGraph.Create(Self);
  FMemGraph.Parent := pnlGraphs;
  FMemGraph.Title := Tx('Memory');
  FMemGraph.UnitText := 'MB';
  FMemGraph.MinScale := 5;
  FMemGraph.LineColor := MEM_COLOR;

  FTiles := TDiagTiles.Create(Self);
  FTiles.Parent := pnlGraphs;
  FTiles.AddTile('GDI', TAlphaColor($FFB07CF2), 10000);
  FTiles.AddTile('USER', TAlphaColor($FFF07CB0), 10000);
  FTiles.AddTile('Handle', TAlphaColor($FF3CC8C8));
  FTiles.AddTile('Thread', TAlphaColor($FFF0A050));
  FLegend := TDiagLegend.Create(Self);
  FLegend.Parent := pnlGraphs;
  FLegend.ShowHint := True;
  FTimeline := TDiagTimeline.Create(Self);
  FTimeline.Parent := tsTimeline;
  FTimeline.Align := alClient;
  FTimeline.ScrollBar := sbTimeline;
  FTimeline.OnOpen := TimelineOpen;
  FJsonView := TDiagJsonView.Create(Self);
  FJsonView.Parent := pnlDetail;
  FJsonView.Align := alClient;
  FJsonView.Visible := False;
  FJsonView.EmptyText := Tx('Select a request to see its details');
  FJsonView.SetMenuCaptions([Tx('Copy row'), Tx('Copy value'), Tx('Copy as JSON'), Tx('Expand all'), Tx('Collapse all')]);
  FBackendMenu := TPopupMenu.Create(Self);
  FBackendMenu.OnPopup := BackendMenuPopup;
  AddBackendMenu(FBackendMenu, Tx('Copy as cURL'), 0, BackendMenuClick);
  AddBackendMenu(FBackendMenu, Tx('Copy URL'), 1, BackendMenuClick);
  AddBackendMenu(FBackendMenu, Tx('Copy response'), 2, BackendMenuClick);
  AddBackendMenu(FBackendMenu, '-', -1, nil);
  AddBackendMenu(FBackendMenu, Tx('Compare with previous response'), 3, BackendMenuClick);
  lvBackend.PopupMenu := FBackendMenu;
  chkTree.Checked := SavedDetailTree;
  pnlGraphsResize(nil);
  FStrip := TDiagStrip.Create(Self);
  FStrip.Parent := pnlStrip;
  FStrip.Align := alClient;
  FStrip.Cursor := crHandPoint;
  FStrip.ShowHint := True;
  FStrip.OnClick := btnFoldClick;
  FStrip.AddCell('CPU', CPU_COLOR, 10);
  FStrip.AddCell('RAM', MEM_COLOR, 5);
  FStrip.AddCell('GDI', TAlphaColor($FFB07CF2), 10, 10000);
  FStrip.AddCell('USER', TAlphaColor($FFF07CB0), 10, 10000);
  FStrip.AddCell('Handle', TAlphaColor($FF3CC8C8), 10);
  FStrip.AddCell('Thread', TAlphaColor($FFF0A050), 10);
  SetFolded(SavedFolded);
  FMeasures := TList<TMeasureResult>.Create;
  FProfiles := TDictionary<Integer, TProfileResult>.Create;

  FProfileOn := SavedInt('ProfileOn', 1) <> 0;
  FProfileThreads := SavedInt('ProfileThreads', 1) <> 0;
  FProfileInterval := SavedInt('ProfileMs', PROFILE_INTERVAL_MS);
  if not MatchStr(IntToStr(FProfileInterval), ['2', '5', '10', '20']) then
    FProfileInterval := PROFILE_INTERVAL_MS;
  FMeasureMenu := TPopupMenu.Create(Self);
  FMeasureMenu.OnPopup := MeasureMenuPopup;
  AddBackendMenu(FMeasureMenu, Tx('Profile the measurement'), 100, MeasureMenuClick);
  AddBackendMenu(FMeasureMenu, Tx('Sample the other threads too'), 101, MeasureMenuClick);
  AddBackendMenu(FMeasureMenu, '-', -1, nil);
  AddBackendMenu(FMeasureMenu, Tx('Sampling interval: 2 ms (detailed, slows the program a little)'), 2, MeasureMenuClick);
  AddBackendMenu(FMeasureMenu, Tx('Sampling interval: 5 ms'), 5, MeasureMenuClick);
  AddBackendMenu(FMeasureMenu, Tx('Sampling interval: 10 ms (recommended)'), 10, MeasureMenuClick);
  AddBackendMenu(FMeasureMenu, Tx('Sampling interval: 20 ms (long measurement)'), 20, MeasureMenuClick);
  btnMark.Style := bsSplitButton;
  btnMark.DropDownMenu := FMeasureMenu;

  cbProfileView := TComboBox.Create(Self);
  cbProfileView.Parent := pnlProfile;
  cbProfileView.Style := csDropDownList;
  cbProfileView.Top := lblProfile.Top + lblProfile.Height + 1;
  cbProfileView.Align := alTop;
  cbProfileView.AlignWithMargins := True;
  cbProfileView.Visible := False;
  cbProfileView.OnChange := ProfileViewChange;
  lbStack := TListBox.Create(Self);
  lbStack.Parent := pnlProfile;
  lbStack.Align := alBottom;
  lbStack.Visible := False;
  lbStack.ShowHint := True;
  lbStack.Hint := Tx('The heaviest call chain below the selected row outside your own code (outermost first). Double-click opens the source');
  lbStack.OnDblClick := lbStackDblClick;
  lvProfile.OnSelectItem := lvProfileSelect;
  lvProfile.OnCustomDrawItem := lvProfileCustomDraw;
  ShowCompare;

  FTimer := TTimer.Create(Self);
  FTimer.Interval := 1000;
  FTimer.OnTimer := TimerTick;

  FFreezes := TList<TFreeze>.Create;
  FErrors := TObjectList<TErrorEntry>.Create(True);
  FCatcher := TErrorCatcher.Create;
  FHotspots := THotspots.Create;
  FHotJobs := TObjectList<THotJob>.Create(True);
  FHeapSort := -1;
  ClearHeap;
  LoadSlowLimits;
  SetFreezeLimit(SavedFreezeLimit);
  ShowHotLines(0);
  FFreezeTimer := TTimer.Create(Self);
  FFreezeTimer.Interval := 100;
  FFreezeTimer.OnTimer := FreezeTick;
  lvEvents.OnCustomDrawItem := lvEventsCustomDrawItem;

  lblStatus.Caption := Tx('No process monitored — start debugging.');
  pcTabs.ActivePage := tsEvents;
  pcTabsChange(nil);

  FThemeNotifierIndex := -1;
  FListBack := clWindow;
  FIcons := TButtonIcons.Create(Self);
  BuildIcons;
  TButtonIcons(FIcons).Assign(btnClear, biClear);
  TButtonIcons(FIcons).Assign(btnReport, biReport);
  TButtonIcons(FIcons).Assign(btnHeap, biCount);
  TButtonIcons(FIcons).Assign(btnHeapReset, biReset);
  UpdatePauseButton;
  UpdateMeasureButton;
  ApplyIDETheme;
  begin
    var ThemeSvc: IOTAIDEThemingServices;
    if Supports(BorlandIDEServices, IOTAIDEThemingServices, ThemeSvc) then
      FThemeNotifierIndex := ThemeSvc.AddNotifier(TDiagThemeNotifier.Create);
  end;

  FPipeServer := TDiagPipeServer.Create(
    procedure(ALine: string)
    begin
      HandlePipeLine(ALine);
    end);
  FPipeServer.Serve(
    function(ALine: string): string
    begin
      Result := HandleQuery(ALine);
    end);

  TryAttachCurrentProcess;
end;

procedure TBarutAliDiagToolForm.FormDestroy(Sender: TObject);
var
  ThemeSvc: IOTAIDEThemingServices;
begin
  FreeAndNil(FPipeServer);
  if (FThemeNotifierIndex >= 0) and
     Supports(BorlandIDEServices, IOTAIDEThemingServices, ThemeSvc) then
    ThemeSvc.RemoveNotifier(FThemeNotifierIndex);
  SaveStateNecessary := True;
  FTimer.Enabled := False;
  FFreezeTimer.Enabled := False;
  StopFreezeWatch;
  FreeAndNil(FProfiler);
  StopCreators; // program izleme acik kalmasin
  FreeAndNil(FHeapJob);
  FreeAndNil(FHolderJob);
  FreeAndNil(FFreezes);
  FreeAndNil(FCatcher);
  FreeAndNil(FHotJobs);
  FreeAndNil(FHotspots);
  FreeAndNil(FErrors);
  FreeAndNil(FSampler);
  FreeAndNil(FBackend);
  FreeAndNil(FEvents);
  FreeAndNil(FSql);
  FreeAndNil(FSqlRepeats);
  FreeAndNil(FMeasures);
  FreeAndNil(FProfiles);
  BarutAliDiagToolForm := nil;
end;

{ Formun ve kendi stil adi olan alt kontrollerin stilini degistirir; stil adi
  bos olanlar ustundekinin stilini kullanir. }
procedure UseStyle(AControl: TControl; const AName: string);
var
  I: Integer;
begin
  if (AControl is TCustomForm) or (AControl.StyleName <> '') then
    AControl.StyleName := AName;
  if AControl is TWinControl then
    for I := 0 to TWinControl(AControl).ControlCount - 1 do
      UseStyle(TWinControl(AControl).Controls[I], AName);
end;

procedure TBarutAliDiagToolForm.ApplyIDETheme;
var
  ThemeSvc: IOTAIDEThemingServices;
  Style: TCustomStyleServices;
  Palette: TDiagPalette;
  Restyle: Boolean;
  i: Integer;
begin
  if not Supports(BorlandIDEServices, IOTAIDEThemingServices, ThemeSvc) then
    Exit;
  if not ThemeSvc.IDEThemingEnabled then
    Exit;
  Style := ThemeSvc.StyleServices;
  { ApplyTheme stil adini degistirmez: panel, olusturuldugu temanin stilinde
    kalir ve tema degisince yari koyu yari acik gorunur. }
  Restyle := (Style <> nil) and not SameText(StyleName, Style.Name);
  if Restyle then
    UseStyle(Self, Style.Name);
  ThemeSvc.ApplyTheme(Self);
  { Listeler zemin rengini pencereleri olusurken alir; yeniden cizmek yetmez. }
  if Restyle then
  begin
    RecreateWnd;
    { Gizli sekmedeki liste, penceresi olusana dek Items.Count = 0 dondurur;
      eski kayitlari silen kod buna guvenir. }
    for i := 0 to ComponentCount - 1 do
      if Components[i] is TListView then
        TListView(Components[i]).HandleNeeded;
  end;
  if Style <> nil then
  begin
    FListBack := Style.GetSystemColor(clWindow);
    Palette := TDiagPalette.Make(Style.GetSystemColor(clWindow),
      Style.GetSystemColor(clWindowText));
    FCpuGraph.Palette := Palette;
    FMemGraph.Palette := Palette;
    FTiles.Palette := Palette;
    FStrip.Palette := Palette;
  if FBusyPanel <> nil then
    FBusyPanel.Palette := Palette;
    FLegend.Palette := Palette;
    FTimeline.Palette := Palette;
    FJsonView.Palette := Palette;
    BuildIcons;
  end;
end;

{ Dar panelde Temizle ve Rapor yalniz ikonla durur }
procedure TBarutAliDiagToolForm.pnlToolsResize(Sender: TObject);
var
  Gap: Integer;
  Narrow: Boolean;
begin
  Gap := btnPause.Left - btnMark.Left - btnMark.Width;
  Narrow := pnlTools.ClientWidth < btnClear.Left + ScaleValue(88 + 92 + 8) + Gap;
  btnClear.Caption := IfThen(Narrow, '', Tx('Clear'));
  btnClear.Width := ScaleValue(IfThen(Narrow, 28, 88));
  btnReport.Caption := IfThen(Narrow, '', Tx('Report...'));
  btnReport.Width := ScaleValue(IfThen(Narrow, 28, 92));
  btnReport.Left := btnClear.Left + btnClear.Width + Gap;
end;

procedure TBarutAliDiagToolForm.BuildIcons;
var
  ThemeSvc: IOTAIDEThemingServices;
  Style: TCustomStyleServices;
begin
  Style := nil;
  if Supports(BorlandIDEServices, IOTAIDEThemingServices, ThemeSvc) and
     ThemeSvc.IDEThemingEnabled then
    Style := ThemeSvc.StyleServices;
  TButtonIcons(FIcons).Build(Style, ScaleValue(16));
end;

{ Panel baska olcekli ekrana tasindi }
procedure TBarutAliDiagToolForm.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited;
  if (FIcons <> nil) and (M <> D) then
    BuildIcons;
end;

procedure TBarutAliDiagToolForm.TryAttachCurrentProcess;
var
  DebugSvc: IOTADebuggerServices;
  Proc: IOTAProcess;
begin
  if Supports(BorlandIDEServices, IOTADebuggerServices, DebugSvc) then
  begin
    Proc := DebugSvc.CurrentProcess;
    if Proc <> nil then
      AttachProcess(SafeProcessId(Proc));
  end;
end;

procedure TBarutAliDiagToolForm.ShowWatching;
begin
  lblStatus.Caption := Format(Tx('Monitoring: %s (PID %d)'),
    [FSampler.ExeName, FSampler.Pid]);
end;

procedure TBarutAliDiagToolForm.AttachProcess(APid: Cardinal);
begin
  { PID 0: surec henuz OS tarafinda hazir degil — timer sonraki saniye
    CurrentProcess uzerinden yeniden dener. }
  if APid = 0 then
  begin
    lblStatus.Caption := Tx('Attaching to process...');
    Exit;
  end;
  if FSampler.Pid = APid then
    Exit; // zaten bagli
  if FPipeServer <> nil then
    FPipeServer.Watch(APid); // ajan sampler'dan once baglanabilir

  if FSampler.Attach(APid) then
  begin
    FReportExe := FSampler.ExeName;
    FinishMeasure(True); // onceki surecin olcumu acik kaldiysa
    FLastFailedPid := 0;
    FHaveLast := False;
    FCpuGraph.Clear;
    FMemGraph.Clear;
    FTiles.Clear;
  FStrip.Clear;
    ClearHeap; // sinif adresleri surece ozeldir
    ShowWatching;
    StopFreezeWatch;
    FFreezes.Clear;
    FLastPoll := GetTickCount64;
    FLastStop := FLastPoll;
    FStalls := nil;
    ResolveJobs(True);
    FHotspots.Clear;
    FFreeze := TFreezeWatcher.Create(APid);
    FFreeze.Limit := FFreezeLimit;
    AddEvent(Tx('Process started'), Format('%s (PID %d)', [FSampler.ExeName, APid]));
    TakeSample(False);
    UpdateMeasureButton;
  end
  else if FSampler.Pid = 0 then
  begin
    // yalnizca gercekten bagli degilken durum/uyari goster;
    // bagliyken gelen hatali PID denemeleri paneli kirletmesin
    lblStatus.Caption := Format(Tx('Could not open PID %d — will retry'), [APid]);
    if FLastFailedPid <> APid then
    begin
      FLastFailedPid := APid;
      AddEvent(Tx('Warning'), Format(Tx('OpenProcess failed for PID %d'), [APid]));
    end;
  end;
end;

procedure TBarutAliDiagToolForm.DetachProcess(APid: Cardinal);
begin
  if (FSampler.Pid <> 0) and ((APid = 0) or (APid = FSampler.Pid)) then
  begin
    if FFreeze <> nil then
      FFreeze.Stop; // suren donma varsa kapandi diye biter
    ReportFreezes(True);
    ResolveJobs(True);
    StopFreezeWatch;
    AddEvent(Tx('Process ended'), Format('%s (PID %d)',
      [FSampler.ExeName, FSampler.Pid]));
    lblStatus.Caption := Format(Tx('Ended: %s — graph frozen.'),
      [FSampler.ExeName]);
    FSampler.Detach;
    if FPipeServer <> nil then
      FPipeServer.Watch(0);
    FinishMeasure(True);
    FHaveLast := False;
    UpdateMeasureButton;
  end;
end;

procedure TBarutAliDiagToolForm.AddEvent(const AEvent, ADetail: string;
  AMs: Integer);
var
  E: TEventEntry;
begin
  Inc(FEventId);
  E.Id := FEventId;
  E.TimeStr := FormatDateTime('hh:nn:ss', Now);
  E.Event := AEvent;
  E.Detail := ADetail;
  E.Ms := AMs;
  E.Lines := nil;
  E.Facts := Default(TFreezeFacts);
  FEvents.Add(E);
  if FEvents.Count > MAX_ROWS then
    FEvents.Delete(0);
  if not FPaused and EventVisible(E) then
    ShowEvent(E);
end;

function TBarutAliDiagToolForm.EventVisible(const AEntry: TEventEntry): Boolean;
var
  Txt: string;
begin
  Txt := Trim(edFilter.Text);
  Result := (Txt = '') or ContainsText(AEntry.Event, Txt) or
    ContainsText(AEntry.Detail, Txt);
end;

procedure TBarutAliDiagToolForm.ShowEvent(const AEntry: TEventEntry);
var
  Item: TListItem;
begin
  Item := lvEvents.Items.Insert(0);
  Item.Data := Pointer(NativeInt(AEntry.Id));
  Item.Caption := AEntry.TimeStr;
  Item.SubItems.Add(AEntry.Event);
  Item.SubItems.Add(AEntry.Detail);
  while lvEvents.Items.Count > MAX_ROWS do
    lvEvents.Items.Delete(lvEvents.Items.Count - 1);
end;

function TBarutAliDiagToolForm.BackendVisible(AEntry: TBackendEntry): Boolean;
begin
  Result := (not chkIssues.Checked or AEntry.IsError or AEntry.IsSlow) and
    AEntry.Matches(Trim(edFilter.Text));
end;

function TBarutAliDiagToolForm.SqlVisible(AEntry: TSqlEntry): Boolean;
begin
  Result := (not chkIssues.Checked or AEntry.IsError or AEntry.IsSlow or
    AEntry.IsRepeated) and AEntry.Matches(Trim(edFilter.Text));
end;

{ Filtre degisince veya duraklatma bitince listeleri kayitlardan yeniden kurar }
procedure TBarutAliDiagToolForm.RebuildLists;
var
  i: Integer;
begin
  lvEvents.Items.BeginUpdate;
  lvBackend.Items.BeginUpdate;
  lvSql.Items.BeginUpdate;
  try
    lvEvents.Items.Clear;
    ShowHotLines(0);
    for i := 0 to FEvents.Count - 1 do
      if EventVisible(FEvents[i]) then
        ShowEvent(FEvents[i]);
    lvBackend.Items.Clear;
    for i := 0 to FBackend.Count - 1 do
      if BackendVisible(FBackend[i]) then
        ShowBackendEntry(FBackend[i]);
    lvSql.Items.Clear;
    for i := 0 to FSql.Count - 1 do
      if SqlVisible(FSql[i]) then
        ShowSqlEntry(FSql[i]);
    RebuildErrors;
    ShowHeap;
    RefreshTimeline;
  finally
    lvSql.Items.EndUpdate;
    lvBackend.Items.EndUpdate;
    lvEvents.Items.EndUpdate;
  end;
end;

procedure TBarutAliDiagToolForm.FilterChanged(Sender: TObject);
begin
  RebuildLists;
end;

procedure TBarutAliDiagToolForm.pcTabsChange(Sender: TObject);
begin
  edFilter.Enabled := pcTabs.ActivePage <> tsMeasure;
  chkIssues.Enabled := (pcTabs.ActivePage = tsBackend) or
    (pcTabs.ActivePage = tsSql) or (pcTabs.ActivePage = tsHeap);
  // donma siniri yalniz Olaylar'da, oradaki etkisiz kutunun yerinde durur
  chkIssues.Visible := pcTabs.ActivePage <> tsEvents;
  cbFreeze.Visible := pcTabs.ActivePage = tsEvents;
  cbSlow.Visible := (pcTabs.ActivePage = tsBackend) or (pcTabs.ActivePage = tsSql);
  ShowSlowLimit;
  if pcTabs.ActivePage = tsSql then
    chkIssues.Caption := Tx('Error / slow / repeated')
  else if pcTabs.ActivePage = tsHeap then
    chkIssues.Caption := Tx('Growing only')
  else
    chkIssues.Caption := Tx('Errors / slow only');
  if FTimelineDirty and (pcTabs.ActivePage = tsTimeline) then
    RefreshTimeline;
end;

{ Grafikleri ve sayaclari gizleyip yerine son degerleri gosteren tek satirlik
  seridi koyar; listelere yer acilir }
procedure TBarutAliDiagToolForm.SetFolded(AFolded: Boolean);
begin
  FFolded := AFolded;
  DisableAlign;
  try
    pnlGraphs.Visible := not AFolded;
    splGraphs.Visible := not AFolded;
    pnlStrip.Visible := AFolded;
    // ustten hizalananlarin sirasi: arac cubugu, serit, grafikler, ayirici, suzgec
    pnlStrip.Top := pnlTools.Top + pnlTools.Height;
    pnlGraphs.Top := pnlStrip.Top + pnlStrip.Height;
    splGraphs.Top := pnlGraphs.Top + pnlGraphs.Height;
    pnlFilter.Top := splGraphs.Top + splGraphs.Height;
  finally
    EnableAlign;
  end;
  if AFolded then
  begin
    btnFold.Caption := #$25BC;
    btnFold.Hint := Tx('Show the graphs');
  end
  else
  begin
    btnFold.Caption := #$25B2;
    btnFold.Hint := Tx('Hides the graphs to make room for the lists');
  end;
  FStrip.Hint := Tx('Show the graphs');
  FStrip.Redraw;
end;

procedure TBarutAliDiagToolForm.btnFoldClick(Sender: TObject);
begin
  SetFolded(not FFolded);
  SaveFolded(FFolded);
end;

procedure TBarutAliDiagToolForm.pnlGraphsResize(Sender: TObject);
var
  W, H, TileH, LegendH: Integer;
begin
  if FLegend = nil then
    Exit;
  W := pnlGraphs.ClientWidth;
  LegendH := ScaleValue(20);
  H := pnlGraphs.ClientHeight - LegendH;
  TileH := Min(ScaleValue(78), H div 3);
  FCpuGraph.SetBounds(0, 0, W, (H - TileH) div 2);
  FMemGraph.SetBounds(0, FCpuGraph.Height, W, H - TileH - FCpuGraph.Height);
  FTiles.SetBounds(0, H - TileH, W, TileH);
  FLegend.SetBounds(0, H, W, LegendH);
end;

procedure TBarutAliDiagToolForm.btnPauseClick(Sender: TObject);
begin
  FPaused := not FPaused;
  UpdatePauseButton;
  if not FPaused then
    RebuildLists; // beklerken gelen kayitlar
end;

procedure TBarutAliDiagToolForm.UpdatePauseButton;
begin
  if FPaused then
  begin
    btnPause.Caption := Tx('Resume');
    TButtonIcons(FIcons).Assign(btnPause, biResume);
  end
  else
  begin
    btnPause.Caption := Tx('Pause');
    TButtonIcons(FIcons).Assign(btnPause, biPause);
  end;
end;

procedure TBarutAliDiagToolForm.btnClearClick(Sender: TObject);
begin
  FCpuGraph.Clear;
  FMemGraph.Clear;
  FTiles.Clear;
  FStrip.Clear;
  lvEvents.Items.Clear;
  ShowHotLines(0);
  lvBackend.Items.Clear;  // Item.Data kayitlari gosterir, once liste bosalmali
  lvSql.Items.Clear;
  lvErrors.Items.Clear;
  lvMeasure.Items.Clear;
  FMeasures.Clear;
  FProfiles.Clear;
  ShowCompare;
  FEvents.Clear;
  FBackend.Clear;
  RefreshTimeline;
  FSql.Clear;
  FSqlRepeats.Clear;
  FErrors.Clear;
  ClearHeap;
  { Sayaclar da sifirlanir (diag_status bunlari "son Temizle'den beri" diye verir).
    Suren olcumun baslangic degerleri de sifirlanir ki farki eksiye dusmesin:
    o olcum Temizle'den sonraki istekleri sayar. }
  FHttpCount := 0;
  FHttpErrors := 0;
  FHttpMs := 0;
  FSqlCount := 0;
  FSqlErrors := 0;
  FSqlMs := 0;
  FMeasure.HttpCount := 0;
  FMeasure.HttpErrors := 0;
  FMeasure.HttpMs := 0;
  FMeasure.SqlCount := 0;
  FMeasure.SqlErrors := 0;
  FMeasure.SqlMs := 0;
  mmErrors.Clear;
  mmDetail.Clear;
  FJsonView.Clear;
  btnCurl.Enabled := False;
  ShowFindCount;
  mmSql.Clear;
end;

{ ---- Olcum ---- }

{ Yeni ornek alir; surec kapanmissa False. ADraw: grafiklere de yazilir }
function TBarutAliDiagToolForm.TakeSample(ADraw: Boolean): Boolean;
var
  S: TProcSample;
begin
  Result := FSampler.Sample(S);
  if not Result then
    Exit;
  FLast := S;
  FHaveLast := True;
  if FMeasure.Active then
  begin
    FMeasure.PeakMB := Max(FMeasure.PeakMB, S.PrivateMB);
    if ADraw then
    begin
      FMeasure.CpuSum := FMeasure.CpuSum + S.CpuPercent;
      Inc(FMeasure.CpuCount);
    end;
  end;
  if ADraw and not FPaused then
  begin
    FCpuGraph.AddValue(S.CpuPercent, '');
    FMemGraph.AddValue(S.PrivateMB, Format('WS %.1f MB', [S.WorkingSetMB]));
    FTiles.AddValues([S.GdiObjects, S.UserObjects, S.Handles, S.Threads]);
    FStrip.AddValues([S.CpuPercent, S.PrivateMB, S.GdiObjects, S.UserObjects, S.Handles, S.Threads],
      [Format('%.1f %%', [S.CpuPercent]), Format('%.0n MB', [S.PrivateMB + 0.0]),
       FormatFloat('#,##0', S.GdiObjects), FormatFloat('#,##0', S.UserObjects),
       FormatFloat('#,##0', S.Handles), FormatFloat('#,##0', S.Threads)]);  end;
end;

procedure TBarutAliDiagToolForm.UpdateMeasureButton;
var
  Sec: Integer;
begin
  if FMeasure.Active then
  begin
    Sec := (GetTickCount64 - FMeasure.Tick) div 1000;
    btnMark.Caption := Format(Tx('Stop measuring (%d:%.2d)'), [Sec div 60, Sec mod 60]);
    TButtonIcons(FIcons).Assign(btnMark, biStop);
  end
  else
  begin
    btnMark.Caption := Tx('Start measuring');
    TButtonIcons(FIcons).Assign(btnMark, biStart);
  end;
  btnMark.Enabled := FMeasure.Active or (FSampler.Pid <> 0);
  UpdateHeapButton;
end;

procedure TBarutAliDiagToolForm.btnMarkClick(Sender: TObject);
begin
  if FMeasure.Active then
    FinishMeasure(False)
  else
    StartMeasure;
end;

procedure TBarutAliDiagToolForm.StartMeasure;
var
  Pct: Integer;
begin
  if ProfileBusy(Pct) then
    Exit; // bkz. UpdateBusy
  if not TakeSample(False) then
    Exit;
  Inc(FMeasureNo);
  FMeasure := Default(TMeasureStart);
  FMeasure.Active := True;
  FMeasure.No := FMeasureNo;
  FMeasure.Tick := GetTickCount64;
  FMeasure.ExeName := FSampler.ExeName;
  FMeasure.Sample := FLast;
  FMeasure.PeakMB := FLast.PrivateMB;
  FMeasure.HttpCount := FHttpCount;
  FMeasure.HttpErrors := FHttpErrors;
  FMeasure.HttpMs := FHttpMs;
  FMeasure.SqlCount := FSqlCount;
  FMeasure.SqlErrors := FSqlErrors;
  FMeasure.SqlMs := FSqlMs;
  FMeasure.FreezeCount := FFreezeCount;
  FMeasure.FreezeMs := FFreezeMs;
  FCpuGraph.AddMark(FMeasure.No);
  FMemGraph.AddMark(FMeasure.No);
  FreeAndNil(FProfiler);
  if FProfileOn then
    FProfiler := TProfiler.Create(FSampler.Pid, FProfileInterval, FProfileThreads);
  CheckDebuggerStop; // olcum durmus programda baslatilmis olabilir
  UpdateMeasureButton;
end;

procedure TBarutAliDiagToolForm.FinishMeasure(AProcessEnded: Boolean);
var
  Item: TListItem;
  R: TMeasureResult;
  M: TMetric;
  B: TProcSample;
begin
  if not FMeasure.Active then
    Exit;
  if not AProcessEnded then
    TakeSample(False); // surec kapandiysa son ornek kullanilir
  ReportFreezes(True);
  FMeasure.Active := False;
  B := FMeasure.Sample;
  FCpuGraph.AddMark(-FMeasure.No);
  FMemGraph.AddMark(-FMeasure.No);

  R := Default(TMeasureResult);
  R.No := FMeasure.No;
  R.EndTime := Now;
  R.ExeName := FMeasure.ExeName;
  R.ProcessEnded := AProcessEnded;
  R.Values[mtSeconds] := (GetTickCount64 - FMeasure.Tick) / 1000;
  R.Values[mtMemory] := FLast.PrivateMB - B.PrivateMB;
  R.Values[mtWorkingSet] := FLast.WorkingSetMB - B.WorkingSetMB;
  R.Values[mtHandles] := FLast.Handles - B.Handles;
  R.Values[mtGdi] := FLast.GdiObjects - B.GdiObjects;
  R.Values[mtUser] := FLast.UserObjects - B.UserObjects;
  R.Values[mtThreads] := FLast.Threads - B.Threads;
  R.Values[mtHttp] := FHttpCount - FMeasure.HttpCount;
  R.Values[mtHttpMs] := FHttpMs - FMeasure.HttpMs;
  R.Values[mtSql] := FSqlCount - FMeasure.SqlCount;
  R.Values[mtSqlMs] := FSqlMs - FMeasure.SqlMs;
  R.Values[mtErrors] := FHttpErrors - FMeasure.HttpErrors + FSqlErrors - FMeasure.SqlErrors;
  R.Values[mtFreezes] := FFreezeCount - FMeasure.FreezeCount;
  R.Values[mtFreezeSec] := (FFreezeMs - FMeasure.FreezeMs) / 1000;
  if FMeasure.CpuCount > 0 then
    R.Values[mtCpu] := FMeasure.CpuSum / FMeasure.CpuCount
  else
    R.Values[mtCpu] := NaN;
  R.Values[mtPeakMemory] := FMeasure.PeakMB;
  FinishProfile(R.No, AProcessEnded);
  FMeasures.Add(R);

  lvMeasure.ClearSelection;
  Item := lvMeasure.Items.Insert(0);
  Item.Caption := IntToStr(R.No);
  for M := Low(TMetric) to High(TMetric) do
    Item.SubItems.Add(R.Text(M));
  // yeni olcum bir oncekiyle karsilastirilir; baska ikisi elle secilebilir
  if lvMeasure.Items.Count > 1 then
  begin
    lvMeasure.Items[0].Selected := True;
    lvMeasure.Items[1].Selected := True;
  end;
  ShowCompare;

  if AProcessEnded then
    AddEvent(Tx('Measurement finished'), Format(Tx('#%d ended because the process closed; the last sample was used'),
      [FMeasure.No]))
  else
  begin
    pcTabs.ActivePage := tsMeasure;
    pcTabsChange(nil);
  end;
  UpdateMeasureButton;
end;

{ Tam iki olcum seciliyse; ABefore once yapilandir }
function TBarutAliDiagToolForm.SelectedMeasures(out ABefore,
  AAfter: TMeasureResult): Boolean;
var
  i, N: Integer;
begin
  N := 0;
  for i := 0 to lvMeasure.Items.Count - 1 do
    if lvMeasure.Items[i].Selected and (i < FMeasures.Count) then
    begin
      Inc(N);
      if N = 1 then
        AAfter := FMeasures[FMeasures.Count - 1 - i]
      else
        ABefore := FMeasures[FMeasures.Count - 1 - i];
    end;
  Result := N = 2;
end;

procedure TBarutAliDiagToolForm.ShowCompare;
var
  Before, After: TMeasureResult;
  Show: Boolean;
  L: TCompareLine;
  Item: TListItem;
begin
  Show := SelectedMeasures(Before, After);
  FCompare := nil;
  lvCompare.Items.BeginUpdate;
  try
    lvCompare.Items.Clear;
    if Show then
    begin
      FCompare := CompareMeasures(Before, After);
      lvCompare.Columns[1].Caption := Format('#%d', [Before.No]);
      lvCompare.Columns[2].Caption := Format('#%d', [After.No]);
      for L in FCompare do
      begin
        Item := lvCompare.Items.Add;
        Item.Caption := L.Name;
        Item.SubItems.Add(L.Before);
        Item.SubItems.Add(L.After);
        Item.SubItems.Add(L.Diff);
        Item.SubItems.Add(L.Percent);
      end;
    end;
  finally
    lvCompare.Items.EndUpdate;
  end;
  if lvCompare.Visible <> Show then
  begin
    if Show then // kisa panelde olcum listesini ezmesin
      lvCompare.Height := Min(lvCompare.Height, tsMeasure.ClientHeight * 2 div 3);
    lvCompare.Visible := Show;
    splCompare.Visible := Show;
    if Show then
      splCompare.Top := lvCompare.Top - splCompare.Height;
  end;
  ShowProfile;
end;

{ ---- Profil ---- }

function ProfileNote(ANo: Integer; const AProfile: TProfileResult): string;
begin
  Result := Format(Tx('Profile of measurement %d: %.0n ms busy, %.0n ms idle, CPU %d%%.'), [ANo, AProfile.Data.ActiveMs + 0.0,
    AProfile.Data.IdleMs + 0.0,
    Min(100, AProfile.Data.CpuMs * 100 div Max(1, AProfile.Data.ActiveMs))]);
  if AProfile.Data.DebugMs > 0 then
    Result := Result + Format(Tx(' %.0n ms stopped in the debugger is not counted.'), [AProfile.Data.DebugMs + 0.0]);
  if AProfile.Pending then
    Result := Result + Tx(' Finding the lines…')
  else if AProfile.Lines = nil then
    if AProfile.Data.NoThread then
      Result := Result + Tx(' The main thread could not be read.')
    else if AProfile.Data.ActiveMs < 20 then
      Result := Result + Tx(' The program was idle during the measurement.')
    else
      Result := Result + Tx(' No source line of the program itself was found.');
  if AProfile.Data.Truncated then
    Result := Result + Tx(' The sample limit was reached; the rest was not counted.');
end;

{ Olcum biterken: ornekleyiciyi durdurur, satirlarin bulunmasini siraya koyar.
  Surec bittiyse debugger adres ceviremez; o ana kadar cevrilenlerle yetinilir. }
procedure TBarutAliDiagToolForm.FinishProfile(ANo: Integer; AProcessEnded: Boolean);
var
  P: TProfileResult;
  All: TFreeze;
  T: TThreadProfile;
begin
  if FProfiler = nil then
    Exit;
  P := Default(TProfileResult);
  P.Data := FProfiler.Finish;
  FreeAndNil(FProfiler);
  { Butun is parcaciklarinin adresleri tek iste cevrilir; agaclar sonra ayri kurulur }
  All := P.Data.Freeze;
  for T in P.Data.Threads do
    All.Samples := All.Samples + T.Freeze.Samples;
  P.Pending := (All.Samples <> nil) and not AProcessEnded;
  FProfiles.AddOrSetValue(ANo, P);
  if P.Pending then
    FHotJobs.Add(THotJob.Create(All, -ANo)) // eksi: olay degil olcum
  else
    ResolveProfile(ANo);
  UpdateBusy;
end;

{ Adresler cevrildi (ya da surec bitti): agaclari kurar, ornekleri birakir }
procedure TBarutAliDiagToolForm.ResolveProfile(ANo: Integer);
var
  P: TProfileResult;
  T: TThreadProfile;
  L: TThreadLines;
  Frame: THotFrame;
begin
  if not FProfiles.TryGetValue(ANo, P) then
    Exit;
  P.Lines := FHotspots.Analyze(P.Data.Freeze);
  P.Threads := nil;
  for T in P.Data.Threads do
  begin
    L := Default(TThreadLines);
    L.ThreadId := T.ThreadId;
    L.Name := T.Name;
    L.BusyMs := T.BusyMs;
    L.CpuMs := T.CpuMs;
    L.Lines := FHotspots.Analyze(T.Freeze);
    { Delphi'nin verdigi ad (NameThreadForDebugging) yalniz hata ayiklayiciya gider,
      Windows'tan okunamaz. Ad yoksa is parcacigi, agacinin en ustundeki yordamla
      (cogunlukla Execute'u) ya da kitaplikla anilir. }
    if (L.Name = '') and (L.Lines <> nil) and (L.Lines[0].Routine <> '') then
    begin
      L.Name := L.Lines[0].Routine;
      { Ustteki satir yalniz bir modul adiysa (kaynak satiri yok), zincirde sinifi
        okunabilen ilk halka daha cok sey soyler: 'NORMA.exe [TBirThread]' }
      if L.Lines[0].FileName = '' then
        for Frame in L.Lines[0].Stack do
          if Frame.Text.EndsWith(']') and (Frame.FileName = '') then
          begin
            L.Name := Frame.Text;
            Break;
          end;
    end;
    P.Threads := P.Threads + [L];
  end;
  P.Data.Freeze := Default(TFreeze);
  P.Data.Threads := nil;
  P.Pending := False;
  FProfiles[ANo] := P;
  ShowProfile;
end;

procedure TBarutAliDiagToolForm.MeasureMenuPopup(Sender: TObject);
var
  i: Integer;
  Item: TMenuItem;
begin
  for i := 0 to FMeasureMenu.Items.Count - 1 do
  begin
    Item := FMeasureMenu.Items[i];
    case Item.Tag of
      100: Item.Checked := FProfileOn;
      101:
        begin
          Item.Checked := FProfileThreads;
          Item.Enabled := FProfileOn;
        end;
      2, 5, 10, 20:
        begin
          Item.RadioItem := True;
          Item.Checked := Item.Tag = FProfileInterval;
          Item.Enabled := FProfileOn;
        end;
    end;
  end;
end;

{ Ayar bir sonraki olcumde gecerli olur }
procedure TBarutAliDiagToolForm.MeasureMenuClick(Sender: TObject);
begin
  case TMenuItem(Sender).Tag of
    100: FProfileOn := not FProfileOn;
    101: FProfileThreads := not FProfileThreads;
  else
    FProfileInterval := TMenuItem(Sender).Tag;
  end;
  SaveSlowLimit('ProfileOn', Ord(FProfileOn));
  SaveSlowLimit('ProfileThreads', Ord(FProfileThreads));
  SaveSlowLimit('ProfileMs', FProfileInterval);
end;

type
  TDiffRow = record
    Line: THotLine; // Ms: fark
    Before, After: Integer;
  end;

{ Iki profilin satir satir farki. Agaclar ayni olmayabilir; bu yuzden her kaynak
  satiri, agacin neresinde olursa olsun (cagirdiklariyla birlikte) toplanir.
  Kendi ustunde yeniden gorunen satir (ozyineleme) iki kez sayilmaz. }
function DiffProfiles(const ABefore, AAfter: THotLines): TArray<TDiffRow>;
const
  MIN_DIFF_MS = 10;
  MAX_ROWS = 150;
var
  Index: TDictionary<string, Integer>;
  Rows: TList<TDiffRow>;

  procedure Collect(const ALines: THotLines; AIsAfter: Boolean);
  var
    Keys, Places: TArray<string>;
    L: THotLine;
    Row: TDiffRow;
    Key, Parent, ParentPlace: string;
    j, N: Integer;
    Dup: Boolean;
  begin
    for L in ALines do
    begin
      if Length(Keys) < L.Depth + 1 then
      begin
        SetLength(Keys, L.Depth + 1);
        SetLength(Places, L.Depth + 1);
      end;
      Parent := '';
      ParentPlace := '';
      if L.Depth > 0 then
      begin
        Parent := Keys[L.Depth - 1];
        ParentPlace := Places[L.Depth - 1];
      end;
      if L.FileName <> '' then
        Key := LowerCase(L.FileName) + ':' + IntToStr(L.Line)
      else
        Key := Parent + '|' + L.Routine;
      Keys[L.Depth] := Key;
      Places[L.Depth] := L.Location;
      Dup := False;
      for j := 0 to L.Depth - 1 do
        if Keys[j] = Key then
          Dup := True;
      if Dup then
        Continue;
      if not Index.TryGetValue(Key, N) then
      begin
        Row := Default(TDiffRow);
        Row.Line := L;
        Row.Line.Depth := 0;
        Row.Line.Stack := nil;
        Row.Line.Inside := '';
        if L.FileName = '' then
          Row.Line.Inside := ParentPlace; // hangi satirin altinda
        N := Rows.Add(Row);
        Index.Add(Key, N);
      end;
      Row := Rows[N];
      if AIsAfter then
        Inc(Row.After, L.Ms)
      else
        Inc(Row.Before, L.Ms);
      Rows[N] := Row;
    end;
  end;

var
  Row: TDiffRow;
begin
  Result := nil;
  Index := TDictionary<string, Integer>.Create;
  Rows := TList<TDiffRow>.Create;
  try
    Collect(ABefore, False);
    Collect(AAfter, True);
    for Row in Rows do
      if Abs(Row.After - Row.Before) >= MIN_DIFF_MS then
        Result := Result + [Row];
    TArray.Sort<TDiffRow>(Result, TComparer<TDiffRow>.Construct(
      function(const A, B: TDiffRow): Integer
      begin
        Result := Abs(B.After - B.Before) - Abs(A.After - A.Before);
      end));
    if Length(Result) > MAX_ROWS then
      SetLength(Result, MAX_ROWS);
  finally
    Rows.Free;
    Index.Free;
  end;
end;

{ Secili olcumun (birden coksa en yenisinin) profilini gosterir }
procedure TBarutAliDiagToolForm.ShowProfile;
var
  P, Old: TProfileResult;
  L: THotLine;
  Item: TListItem;
  i, No, Total: Integer;
  Show, CanDiff: Boolean;
  Before, After: TMeasureResult;
  Row: TDiffRow;
  Views: TArray<string>;
  Note: string;
begin
  if FProfiles = nil then
    Exit;
  No := 0;
  for i := 0 to lvMeasure.Items.Count - 1 do
    if lvMeasure.Items[i].Selected and (i < FMeasures.Count) then
    begin
      No := FMeasures[FMeasures.Count - 1 - i].No;
      Break;
    end;
  if (No = 0) and (FMeasures.Count = 1) then
    No := FMeasures[0].No; // tek olcum secilmeden de gorunsun
  Show := (No <> 0) and FProfiles.TryGetValue(No, P);
  FProfileShown := 0;
  FProfileView := nil;
  FProfileDelta := nil;
  { Gorunum secimi: ana is parcacigi, calisan diger is parcaciklari ve (iki olcum
    seciliyse) eski olcumle fark }
  Views := nil;
  CanDiff := False;
  if Show then
  begin
    Views := [Tx('Main thread')];
    for i := 0 to High(P.Threads) do
      Views := Views + [Format(Tx('Thread %d%s — ran for %.0n ms'), [P.Threads[i].ThreadId,
        IfThen(P.Threads[i].Name <> '', ' "' + P.Threads[i].Name + '"'), P.Threads[i].BusyMs + 0.0])];
    CanDiff := SelectedMeasures(Before, After) and (After.No = No) and
      FProfiles.TryGetValue(Before.No, Old) and not Old.Pending and not P.Pending and
      (Old.Lines <> nil) and (P.Lines <> nil);
    if CanDiff then
      Views := Views + [Format(Tx('Difference from measurement %d (main thread)'), [Before.No])];
    if (FProfileMode < 0) and not CanDiff then
      FProfileMode := 0;
    if FProfileMode > Length(P.Threads) then
      FProfileMode := 0;
  end;
  FProfileCanDiff := CanDiff;
  FProfileFilling := True;
  try
    cbProfileView.Items.Clear;
    cbProfileView.Items.AddStrings(Views);
    if FProfileMode < 0 then
      cbProfileView.ItemIndex := High(Views)
    else
      cbProfileView.ItemIndex := FProfileMode;
    cbProfileView.Visible := Length(Views) > 1;
  finally
    FProfileFilling := False;
  end;
  lvProfile.Items.BeginUpdate;
  try
    lvProfile.Items.Clear;
    if Show then
    begin
      FProfileShown := No;
      Note := ProfileNote(No, P);
      if FProfileMode < 0 then
      begin
        lvProfile.Columns[0].Caption := Tx('Diff (ms)');
        lvProfile.Columns[1].Caption := Format('#%d', [Before.No]);
        lvProfile.Columns[2].Caption := Format('#%d', [After.No]);
        Note := Format(Tx('Measurement %d → %d: busy %.0n → %.0n ms. Each row is the time including its callees.'),
          [Before.No, After.No, Old.Data.ActiveMs + 0.0, P.Data.ActiveMs + 0.0]);
        for Row in DiffProfiles(Old.Lines, P.Lines) do
        begin
          L := Row.Line;
          L.Ms := Row.After - Row.Before;
          FProfileView := FProfileView + [L];
          FProfileDelta := FProfileDelta + [L.Ms];
          Item := lvProfile.Items.Add;
          Item.Caption := IfThen(L.Ms > 0, '+') + IntToStr(L.Ms);
          Item.SubItems.Add(IntToStr(Row.Before));
          Item.SubItems.Add(IntToStr(Row.After));
          Item.SubItems.Add(L.Location);
          Item.SubItems.Add(L.Routine);
          Item.SubItems.Add(L.Inside);
        end;
      end
      else
      begin
        lvProfile.Columns[0].Caption := 'ms';
        lvProfile.Columns[1].Caption := '%';
        lvProfile.Columns[2].Caption := 'CPU %';
        Total := P.Data.ActiveMs;
        FProfileView := P.Lines;
        if FProfileMode > 0 then
        begin
          FProfileView := P.Threads[FProfileMode - 1].Lines;
          Total := P.Threads[FProfileMode - 1].BusyMs;
          Note := Format(Tx('Measurement %d, thread %d: seen running for %.0n ms, total processor time %.0n ms. Time it spent waiting is not in the tree.'),
            [No, P.Threads[FProfileMode - 1].ThreadId, Total + 0.0,
             P.Threads[FProfileMode - 1].CpuMs + 0.0]);
        end;
        for L in FProfileView do
        begin
          Item := lvProfile.Items.Add;
          Item.Caption := IntToStr(L.Ms);
          Item.SubItems.Add(Format('%%%d', [Min(100, L.Ms * 100 div Max(1, Total))]));
          Item.SubItems.Add(Format('%%%d', [Min(100, L.CpuMs * 100 div Max(1, L.Ms))]));
          Item.SubItems.Add(StringOfChar(' ', L.Depth * 3) + L.Location);
          Item.SubItems.Add(L.Routine);
          Item.SubItems.Add(L.Inside);
        end;
      end;
      lblProfile.Caption := Note;
      lblProfile.Hint := Note;
    end;
  finally
    lvProfile.Items.EndUpdate;
  end;
  ShowProfileStack;
  if pnlProfile.Visible <> Show then
  begin
    pnlProfile.Visible := Show;
    splProfile.Visible := Show;
  end;
  LayoutProfile;
end;

procedure TBarutAliDiagToolForm.LayoutProfile;
var
  Side: Boolean;
begin
  Side := DetailSide(tsMeasure);
  RememberDetail(pnlProfile, FProfileSize);
  tsMeasure.DisableAlign;
  try
    PlaceDetail(pnlProfile, splProfile, Side, FProfileSize, IfThen(Side, 2, 3));
    // dar sekmede uc liste ust uste gelir: karsilastirma da ucte biri gecmesin
    if not Side and pnlProfile.Visible and lvCompare.Visible then
      lvCompare.Height := Min(lvCompare.Height, Max(60, tsMeasure.ClientHeight div 3));
  finally
    tsMeasure.EnableAlign;
  end;
end;

procedure TBarutAliDiagToolForm.tsMeasureResize(Sender: TObject);
begin
  if FProfiles <> nil then
    LayoutProfile;
end;

procedure TBarutAliDiagToolForm.lvProfileDblClick(Sender: TObject);
var
  N: Integer;
begin
  if lvProfile.Selected = nil then
    Exit;
  N := lvProfile.Selected.Index;
  if (N < Length(FProfileView)) and (FProfileView[N].FileName <> '') then
    OpenSource(FProfileView[N].FileName, FProfileView[N].Line);
end;

procedure TBarutAliDiagToolForm.ProfileViewChange(Sender: TObject);
begin
  if FProfileFilling then
    Exit;
  FProfileMode := cbProfileView.ItemIndex;
  // fark, varsa listenin son secenegidir
  if FProfileCanDiff and (FProfileMode = cbProfileView.Items.Count - 1) then
    FProfileMode := -1;
  ShowProfile;
end;

procedure TBarutAliDiagToolForm.lvProfileSelect(Sender: TObject; Item: TListItem;
  Selected: Boolean);
begin
  if csDestroying in ComponentState then
    Exit;
  ShowProfileStack;
end;

{ Secili satirin kendi kodun disinda gecen suresinin cagri zinciri }
procedure TBarutAliDiagToolForm.ShowProfileStack;
var
  N: Integer;
  F: THotFrame;
begin
  FStackFrames := nil;
  if lvProfile.Selected <> nil then
  begin
    N := lvProfile.Selected.Index;
    if N < Length(FProfileView) then
      FStackFrames := FProfileView[N].Stack;
  end;
  lbStack.Items.BeginUpdate;
  try
    lbStack.Items.Clear;
    for F in FStackFrames do
      lbStack.Items.Add(Format('%s ms   %s', [FormatFloat('#,##0', F.Ms), F.Text]));
  finally
    lbStack.Items.EndUpdate;
  end;
  if FStackFrames <> nil then
    lbStack.Height := Min(Length(FStackFrames), 9) * lbStack.ItemHeight + 6;
  lbStack.Visible := FStackFrames <> nil;
end;

procedure TBarutAliDiagToolForm.lbStackDblClick(Sender: TObject);
var
  N: Integer;
begin
  N := lbStack.ItemIndex;
  if (N >= 0) and (N < Length(FStackFrames)) and (FStackFrames[N].FileName <> '') then
    OpenSource(FStackFrames[N].FileName, FStackFrames[N].Line);
end;

procedure TBarutAliDiagToolForm.lvProfileCustomDraw(Sender: TCustomListView;
  Item: TListItem; State: TCustomDrawState; var DefaultDraw: Boolean);
begin
  DefaultDraw := True;
  if Item.Index > High(FProfileDelta) then
    Exit;
  MarkRow(Sender, False, FProfileDelta[Item.Index] > 0);
  if FProfileDelta[Item.Index] < 0 then
  begin
    Sender.Canvas.Brush.Color := FListBack;
    Sender.Canvas.Font.Color := $0050B040;
  end;
end;

procedure TBarutAliDiagToolForm.lvMeasureSelectItem(Sender: TObject;
  Item: TListItem; Selected: Boolean);
begin
  if FMeasures <> nil then
    ShowCompare;
end;

procedure TBarutAliDiagToolForm.lvCompareCustomDrawItem(Sender: TCustomListView;
  Item: TListItem; State: TCustomDrawState; var DefaultDraw: Boolean);
begin
  DefaultDraw := True;
  if Item.Index > High(FCompare) then
    Exit;
  MarkRow(Sender, False, FCompare[Item.Index].Change = chWorse);
  if FCompare[Item.Index].Change = chBetter then
  begin
    Sender.Canvas.Brush.Color := FListBack;
    Sender.Canvas.Font.Color := $0050B040;
  end;
end;

{ ---- Bellek ---- }

function SignedText(AValue: Int64): string;
begin
  Result := IntToStr(AValue);
  if AValue > 0 then
    Result := '+' + Result
  else if AValue = 0 then
    Result := '';
end;

procedure TBarutAliDiagToolForm.SetHeapText(const AText: string);
begin
  lblHeap.Caption := AText;
  lblHeap.Hint := AText; // dar panelde kesilen yazi
end;

procedure TBarutAliDiagToolForm.UpdateHeapButton;
var
  R: THeapRow;
begin
  btnHeap.Enabled := (FHeapJob = nil) and (FSampler.Pid <> 0);
  btnHeapReset.Enabled := FHeapCounts <> nil;
  if FHeapJob <> nil then
    btnHeap.Caption := Tx('Counting...')
  else
    btnHeap.Caption := Tx('Count objects');
  btnHolders.Enabled := (FHolderJob = nil) and (FSampler.Pid <> 0) and
    HeapRowOf(lvHeap.Selected, R) and R.IsClass;
  if FHolderJob <> nil then
    btnHolders.Caption := Tx('Searching...')
  else
    btnHolders.Caption := Tx('Who holds it?');
  // izlenen sinif (ya da hicbiri) seciliyken ikinci basis sonucu okur
  if FCreatorBusy then
    btnCreators.Caption := Tx('Searching...')
  else if (FAlloc <> nil) and
     (not HeapRowOf(lvHeap.Selected, R) or not R.IsClass or (R.Vmt = FAllocVmt)) then
    btnCreators.Caption := Tx('Show creators')
  else
    btnCreators.Caption := Tx('Who creates it?');
  btnCreators.Enabled := not FCreatorBusy and (FSampler.Pid <> 0) and
    ((FAlloc <> nil) or (HeapRowOf(lvHeap.Selected, R) and R.IsClass));
end;

procedure TBarutAliDiagToolForm.lvHeapSelectItem(Sender: TObject; Item: TListItem;
  Selected: Boolean);
begin
  UpdateHeapButton;
end;

{ Secili sinifin nesnelerini tutanlari arar }
procedure TBarutAliDiagToolForm.btnHoldersClick(Sender: TObject);
var
  R: THeapRow;
begin
  if (FHolderJob <> nil) or (FSampler.Pid = 0) or
     not HeapRowOf(lvHeap.Selected, R) or not R.IsClass then
    Exit;
  StartHolders(R.Vmt);
end;

procedure TBarutAliDiagToolForm.StartHolders(AVmt: UInt64);
begin
  FHolderJob := THeapHolderScan.Create(FSampler.Pid, AVmt);
  UpdateHeapButton;
end;

{ Biten aramayi gosterir }
procedure TBarutAliDiagToolForm.CheckHolders;
begin
  if (FHolderJob = nil) or not FHolderJob.Finished then
    Exit;
  FHolders := FHolderJob.Result;
  FreeAndNil(FHolderJob);
  if FHolders.Name = '' then
    FHolders.Name := '?'; // sonuc var; hatasi yazilir
  ShowHolders;
  UpdateHeapButton;
end;

{ ---- Kim olusturuyor ---- }

procedure TBarutAliDiagToolForm.btnCreatorsClick(Sender: TObject);
var
  R: THeapRow;
begin
  if FCreatorBusy or (FSampler.Pid = 0) then
    Exit;
  if HeapRowOf(lvHeap.Selected, R) and R.IsClass and
     ((FAlloc = nil) or (R.Vmt <> FAllocVmt)) then
    StartCreators(R)
  else if FAlloc <> nil then
    ReadCreators;
end;

{ Sinifin bundan sonra olusturulan nesnelerini izlemeye baslar }
procedure TBarutAliDiagToolForm.StartCreators(const ARow: THeapRow);
var
  Size: Integer;
begin
  StopCreators;
  FCreators := Default(TCreators);
  FCreators.Name := ARow.Name;
  FCreators.UnitName := ARow.UnitName;
  FAlloc := TAllocWatch.Create(FSampler.Pid);
  Size := 0;
  if not FAlloc.Available then
    FCreators.Error := Tx('The program is not built with the DiagAgent.Alloc unit. Add ' +
      'the unit to the uses list of the project and rebuild.')
  else
  begin
    Size := FAlloc.InstanceSizeOf(ARow.Vmt);
    if Size = 0 then
      FCreators.Error := ARow.Name + Tx(': the instance size of the class could not be read.');
  end;
  if FCreators.Error <> '' then
    FreeAndNil(FAlloc)
  else
  begin
    FAllocVmt := ARow.Vmt;
    FAlloc.Start(Size);
    FCreators.Watching := True;
  end;
  ShowCreators;
  UpdateHeapButton;
end;

procedure TBarutAliDiagToolForm.StopCreators;
begin
  if FAlloc <> nil then
    FAlloc.Stop;
  FreeAndNil(FAlloc);
  FAllocVmt := 0;
  FCreatorBusy := False;
  FCreatorRecs := nil;
  FCreatorAddrs := nil;
  FCreators.Watching := False;
end;

{ Yasayan kayitlari okur; satirlari CheckCreators arar }
procedure TBarutAliDiagToolForm.ReadCreators;
begin
  if (FAlloc = nil) or FCreatorBusy then
    Exit;
  if not FAlloc.Available then // program kapanmis
  begin
    StopCreators;
    FCreators.Error := Tx('The program ended; the watch is over.');
    ShowCreators;
    UpdateHeapButton;
    Exit;
  end;
  FCreatorRecs := FAlloc.Snapshot(FAllocVmt);
  FCreators.Dropped := FAlloc.Dropped;
  FCreatorAddrs := CreatorAddresses(FCreatorRecs);
  FCreatorNext := 0;
  FCreatorBusy := True;
  UpdateHeapButton;
end;

{ Adresleri IDE'yi bekletmeden parca parca satira cevirir, bitince gosterir }
procedure TBarutAliDiagToolForm.CheckCreators;
begin
  if not FCreatorBusy then
    Exit;
  if FProfiler <> nil then
    Exit; // bkz. ResolveJobs
  if not FHotspots.ResolveAddresses(FSampler.Pid, FCreatorAddrs, FCreatorNext, 25) then
    Exit;
  FCreatorBusy := False;
  FCreators.Shown := True;
  FCreators.Objects := Length(FCreatorRecs);
  FCreators.Rows := GroupCreators(FCreatorRecs,
    function(AAddress: UInt64; out AFrame: TCreatorFrame): Boolean
    begin
      AFrame := Default(TCreatorFrame);
      // ajan, projenin arama yolundan derlendiyse kendi satirlari da 'programin' sayilir
      Result := FHotspots.OwnPlace(AAddress, AFrame.FileName, AFrame.Line, AFrame.Routine) and
        not SameText(ExtractFileName(AFrame.FileName), 'DiagAgent.Alloc.pas');
    end, FCreators.Unknown);
  FCreatorRecs := nil;
  FCreatorAddrs := nil;
  ShowCreators;
  UpdateHeapButton;
end;

function CreatorsNote(const ACreators: TCreators): string;
begin
  if ACreators.Error <> '' then
    Exit(ACreators.Error);
  if not ACreators.Shown then
    Exit(Format(Tx('Watching %s. Do the operation you suspect in the program, then ' +
      'press "Show creators".'), [ACreators.Name]));
  Result := Format(Tx('%s: %.0n objects created since the watch started are still alive.'),
    [ACreators.Name, ACreators.Objects + 0.0]);
  if ACreators.Unknown > 0 then
    Result := Result + Format(Tx(' %.0n of them have no line of the program in their stack.'),
      [ACreators.Unknown + 0.0]);
  if ACreators.Dropped > 0 then
    Result := Result + Format(Tx(' %.0n allocations could not be recorded (area full).'),
      [ACreators.Dropped + 0.0]);
  if not ACreators.Watching then
    Result := Result + Tx(' The watch is over.');
end;

procedure TBarutAliDiagToolForm.ShowCreators;
const
  MAX_ROWS = 300;
var
  Row: TCreatorRow;
  Item: TListItem;
begin
  ShowHeapDetail(pnlCreators, splCreators, FCreators.Name <> '');
  lblCreators.Caption := CreatorsNote(FCreators);
  lblCreators.Hint := lblCreators.Caption;
  lvCreators.Items.BeginUpdate;
  try
    lvCreators.Items.Clear;
    for Row in FCreators.Rows do
    begin
      if lvCreators.Items.Count >= MAX_ROWS then
        Break;
      Item := lvCreators.Items.Add;
      Item.Caption := Row.Frames[0].Text;
      Item.SubItems.Add(Format('%.0n', [Row.Count + 0.0]));
      Item.SubItems.Add(Row.Callers);
    end;
  finally
    lvCreators.Items.EndUpdate;
  end;
end;

procedure TBarutAliDiagToolForm.lvCreatorsDblClick(Sender: TObject);
var
  i: Integer;
begin
  if lvCreators.Selected = nil then
    Exit;
  i := lvCreators.Selected.Index;
  if i < Length(FCreators.Rows) then
    OpenSource(FCreators.Rows[i].Frames[0].FileName, FCreators.Rows[i].Frames[0].Line);
end;

function HolderViaText(AVia: THolderVia): string;
begin
  case AVia of
    hvField: Result := Tx('field');
    hvInterior: Result := Tx('interface');
  else
    Result := Tx('list / array');
  end;
end;

function HolderHow(const ARow: THolderRow): string;
begin
  Result := HolderViaText(ARow.Via);
  if ARow.Mutual then
    Result := Result + Tx(' (mutual)');
end;

{ Sinif listesinin yanindaki bolumu gosterir ya da gizler. Tutanlar ve
  olusturanlar ayni yeri paylasir: ikisi birden acilirsa dar panelde sinif
  listesine ve dugmelere yer kalmaz. }
procedure TBarutAliDiagToolForm.ShowHeapDetail(APanel: TPanel; ASplitter: TSplitter;
  AShow: Boolean);
var
  Other: TPanel;
  OtherSplitter: TSplitter;
begin
  if APanel = pnlHolders then
  begin
    Other := pnlCreators;
    OtherSplitter := splCreators;
  end
  else
  begin
    Other := pnlHolders;
    OtherSplitter := splHolders;
  end;
  if AShow then
  begin
    Other.Visible := False;
    OtherSplitter.Visible := False;
  end;
  if AShow <> APanel.Visible then
  begin
    APanel.Visible := AShow;
    ASplitter.Visible := AShow;
  end;
  LayoutHeapDetail;
end;

{ Sekme genisse ayrinti bolumu listenin saginda, darsa altinda durur }
function TBarutAliDiagToolForm.DetailSide(ASheet: TWinControl): Boolean;
const
  SIDE_MIN_WIDTH = 900; // 96 dpi
begin
  Result := ASheet.ClientWidth >= MulDiv(SIDE_MIN_WIDTH, Screen.PixelsPerInch, 96);
end;

{ Iki yerlesimin boyutu ayri hatirlanir }
procedure TBarutAliDiagToolForm.RememberDetail(APanel: TPanel; var ASizes: TDetailSizes);
begin
  if not APanel.Visible then
    Exit;
  if APanel.Align = alRight then
    ASizes[True] := APanel.Width
  else
    ASizes[False] := APanel.Height;
end;

{ Bolumu yana ya da alta yerlestirir; sekmenin 1 / ALimitDiv'ini gecmez.
  Cagiran, sekmenin hizalamasini durdurmus olmalidir. }
procedure TBarutAliDiagToolForm.PlaceDetail(APanel: TPanel; ASplitter: TSplitter;
  ASide: Boolean; const ASizes: TDetailSizes; ALimitDiv: Integer);
const
  MIN_SIZE = 60;
var
  Sheet: TWinControl;
  Size, Limit: Integer;
begin
  Sheet := APanel.Parent;
  if ASide <> (APanel.Align = alRight) then
  begin
    Size := ASizes[ASide];
    if ASide then
    begin
      if Size = 0 then
        Size := Sheet.ClientWidth * 45 div 100;
      APanel.Align := alRight;
      APanel.Width := Size;
      ASplitter.Align := alRight;
      ASplitter.Width := 3;
      ASplitter.Cursor := crHSplit;
    end
    else
    begin
      if Size = 0 then
        Size := 150;
      APanel.Align := alBottom;
      APanel.Height := Size;
      ASplitter.Align := alBottom;
      ASplitter.Height := 3;
      ASplitter.Cursor := crVSplit;
    end;
  end;
  if not APanel.Visible then
    Exit;
  if ASide then
  begin
    Limit := Max(MIN_SIZE, Sheet.ClientWidth div ALimitDiv);
    if APanel.Width > Limit then
      APanel.Width := Limit;
    APanel.Left := Sheet.ClientWidth - APanel.Width;
    ASplitter.Left := APanel.Left - ASplitter.Width;
  end
  else
  begin
    Limit := Max(MIN_SIZE, Sheet.ClientHeight div ALimitDiv);
    if APanel.Height > Limit then
      APanel.Height := Limit;
    APanel.Top := Sheet.ClientHeight - APanel.Height;
    ASplitter.Top := APanel.Top - ASplitter.Height;
  end;
end;

procedure TBarutAliDiagToolForm.LayoutHeapDetail;
var
  Side: Boolean;
begin
  Side := DetailSide(tsHeap);
  RememberDetail(pnlHolders, FHeapDetailSize);
  RememberDetail(pnlCreators, FHeapDetailSize);
  tsHeap.DisableAlign;
  try
    PlaceDetail(pnlHolders, splHolders, Side, FHeapDetailSize, 2);
    PlaceDetail(pnlCreators, splCreators, Side, FHeapDetailSize, 2);
  finally
    tsHeap.EnableAlign;
  end;
end;
procedure TBarutAliDiagToolForm.tsHeapResize(Sender: TObject);
begin
  LayoutHeapDetail;
end;
function HoldersNote(const AHolders: THeapHolders): string;
var
  Row: THolderRow;
  Mutual: Integer;
begin
  if AHolders.Error <> '' then
    Exit(AHolders.Error);
  Result := Format(Tx('%s: %.0n objects.'), [AHolders.Name, AHolders.Instances + 0.0]);
  if AHolders.Instances = 0 then
    Result := Result + Tx(' No objects left.')
  else if AHolders.Unheld = 0 then
    Result := Result + Tx(' A holder was found for all of them.')
  else
    Result := Result + Format(Tx(' No holder was found for %.0n objects: leaked, or only in a local variable.'), [AHolders.Unheld + 0.0]);
  Mutual := 0;
  for Row in AHolders.Rows do
    if Row.Mutual then
      Inc(Mutual);
  if Mutual > 0 then
    Result := Result + Format(Tx(' The last %d rows are mutual: the object points to them too; most are its own parts and do not keep it alive.'), [Mutual]);
  if AHolders.Skipped > 0 then
    Result := Result + Tx(' Part of the memory could not be read; the list may be incomplete.');
end;

procedure TBarutAliDiagToolForm.ShowHolders;
var
  Row: THolderRow;
  Item: TListItem;
begin
  ShowHeapDetail(pnlHolders, splHolders, FHolders.Name <> '');
  lblHolders.Caption := HoldersNote(FHolders);
  lblHolders.Hint := lblHolders.Caption;
  lvHolders.Items.BeginUpdate;
  try
    lvHolders.Items.Clear;
    for Row in FHolders.Rows do
    begin
      if lvHolders.Items.Count >= MAX_ROWS then
        Break;
      Item := lvHolders.Items.Add;
      Item.Caption := Row.Name;
      Item.SubItems.Add(HolderHow(Row));
      Item.SubItems.Add(Format('%.0n', [Row.Holders + 0.0]));
      Item.SubItems.Add(Format('%.0n', [Row.Refs + 0.0]));
      Item.SubItems.Add(Row.UnitName);
    end;
  finally
    lvHolders.Items.EndUpdate;
  end;
end;

procedure TBarutAliDiagToolForm.lvHoldersDblClick(Sender: TObject);
var
  i: Integer;
begin
  if lvHolders.Selected = nil then
    Exit;
  i := lvHolders.Selected.Index;
  if (i < Length(FHolders.Rows)) and FHolders.Rows[i].IsClass and
     (FHolders.Rows[i].UnitName <> '') then
    OpenClass(FHolders.Rows[i].UnitName, FHolders.Rows[i].Name);
end;

procedure TBarutAliDiagToolForm.ClearHeap;
begin
  FreeAndNil(FHeapJob);
  FreeAndNil(FHolderJob);
  FHolders := Default(THeapHolders);
  ShowHolders;
  StopCreators;
  FCreators := Default(TCreators);
  ShowCreators;
  FHeapCounts := nil;
  FHeapRows := nil;
  ShowHeap;
  SetHeapText(Tx('Do the suspected action once and count; then repeat the action and count again. A leaking class grows with every count.'));
  UpdateHeapButton;
end;

procedure TBarutAliDiagToolForm.btnHeapResetClick(Sender: TObject);
begin
  ClearHeap;
end;

procedure TBarutAliDiagToolForm.btnHeapClick(Sender: TObject);
begin
  if (FHeapJob <> nil) or (FSampler.Pid = 0) then
    Exit;
  FHeapJob := THeapCounter.Create(FSampler.Pid);
  UpdateHeapButton;
end;

{ Biten sayimi listeye ekler }
procedure TBarutAliDiagToolForm.CheckHeap;
var
  C: THeapCount;
  R: THeapRow;
  Grown, Rising: Integer;
  Txt: string;
begin
  if (FHeapJob = nil) or not FHeapJob.Finished then
    Exit;
  C := FHeapJob.Result;
  FreeAndNil(FHeapJob);
  if C.Error <> '' then
    SetHeapText(C.Error)
  else
  begin
    if Length(FHeapCounts) >= MAX_HEAP_COUNTS then
      Delete(FHeapCounts, 1, 1); // ilk sayim karsilastirma icin kalir
    FHeapCounts := FHeapCounts + [C];
    FHeapRows := CompareCounts(FHeapCounts);
    Txt := Format(Tx('Count %d: %.0n objects, %.1f MB.'), [Length(FHeapCounts),
      C.Objects + 0.0, C.Bytes / 1048576]);
    if Length(FHeapCounts) = 1 then
      Txt := Txt + Tx(' Repeat the action and count again.')
    else
    begin
      Grown := 0;
      Rising := 0;
      for R in FHeapRows do
      begin
        Inc(Grown, Ord(R.TotalDiff > 0));
        Inc(Rising, Ord(R.Rising));
      end;
      Txt := Txt + Format(Tx(' Grown: %d'), [Grown]);
      if Length(FHeapCounts) > 2 then
        Txt := Txt + Format(Tx(', growing in every count: %d.'), [Rising])
      else
        Txt := Txt + Tx('. Repeat once more and count.');
    end;
    if C.Skipped > 0 then
      Txt := Txt + Tx(' Part of the memory could not be read; the count may be incomplete.');
    SetHeapText(Txt);
    ShowHeap;
  end;
  UpdateHeapButton;
end;

{ Tag: FHeapRows sirasi }
procedure TBarutAliDiagToolForm.ShowHeap;
var
  Order: TArray<Integer>;
  Filter: string;
  i, N: Integer;
  Item: TListItem;
begin
  Filter := Trim(edFilter.Text);
  SetLength(Order, Length(FHeapRows));
  N := 0;
  for i := 0 to High(FHeapRows) do
    if (not chkIssues.Checked or (FHeapRows[i].TotalDiff > 0)) and
       ((Filter = '') or ContainsText(FHeapRows[i].Name, Filter) or
       ContainsText(FHeapRows[i].UnitName, Filter)) then
    begin
      Order[N] := i;
      Inc(N);
    end;
  SetLength(Order, N);
  if FHeapSort >= 0 then
    TArray.Sort<Integer>(Order, TComparer<Integer>.Construct(
      function(const L, R: Integer): Integer
      var
        A, B: THeapRow;
      begin
        A := FHeapRows[L];
        B := FHeapRows[R];
        case FHeapSort of
          0: Result := CompareText(A.Name, B.Name);
          1: Result := CompareValue(B.Count, A.Count);
          2: Result := CompareValue(B.LastDiff, A.LastDiff);
          3: Result := CompareValue(B.TotalDiff, A.TotalDiff);
          4: Result := CompareValue(B.Bytes, A.Bytes);
          5: Result := CompareValue(B.Bytes - B.FirstBytes, A.Bytes - A.FirstBytes);
          7: Result := CompareText(A.UnitName, B.UnitName);
        else
          Result := 0;
        end;
        if Result = 0 then
          Result := L - R;
      end));

  lvHeap.Items.BeginUpdate;
  try
    lvHeap.Items.Clear;
    for i := 0 to Min(N, MAX_ROWS) - 1 do
      with FHeapRows[Order[i]] do
      begin
        Item := lvHeap.Items.Add;
        Item.Data := Pointer(NativeInt(Order[i]));
        Item.Caption := Name;
        Item.SubItems.Add(IntToStr(Count));
        Item.SubItems.Add(SignedText(LastDiff));
        Item.SubItems.Add(SignedText(TotalDiff));
        Item.SubItems.Add(IntToStr((Bytes + 1023) div 1024));
        if Length(Counts) > 1 then
          Item.SubItems.Add(SignedText((Bytes - FirstBytes) div 1024))
        else
          Item.SubItems.Add('');
        Item.SubItems.Add(History);
        Item.SubItems.Add(UnitName);
      end;
  finally
    lvHeap.Items.EndUpdate;
  end;
end;

procedure TBarutAliDiagToolForm.lvHeapColumnClick(Sender: TObject;
  Column: TListColumn);
begin
  if (FHeapSort = Column.Index) or (Column.Index = 6) then
    FHeapSort := -1
  else
    FHeapSort := Column.Index;
  ShowHeap;
end;

function TBarutAliDiagToolForm.HeapRowOf(AItem: TListItem;
  out ARow: THeapRow): Boolean;
var
  i: NativeInt;
begin
  Result := AItem <> nil;
  if not Result then
    Exit;
  i := NativeInt(AItem.Data);
  Result := i < Length(FHeapRows);
  if Result then
    ARow := FHeapRows[i];
end;

procedure TBarutAliDiagToolForm.lvHeapCustomDrawItem(Sender: TCustomListView;
  Item: TListItem; State: TCustomDrawState; var DefaultDraw: Boolean);
var
  R: THeapRow;
begin
  DefaultDraw := True;
  if HeapRowOf(Item, R) then
    MarkRow(Sender, False, R.Rising);
end;

procedure TBarutAliDiagToolForm.lvHeapDblClick(Sender: TObject);
var
  R: THeapRow;
begin
  if HeapRowOf(lvHeap.Selected, R) and (R.UnitName <> '') then
    OpenClass(R.UnitName, R.Name);
end;

{ Sinifin tanimini acar; birim acik projede degilse bir sey yapmaz }
procedure TBarutAliDiagToolForm.OpenClass(const AUnit, AClass: string);
var
  Project: IOTAProject;
  FileName, Name: string;
  Lines: TArray<string>;
  i, Line: Integer;
  Find: TRegEx;
begin
  Project := GetActiveProject;
  if Project = nil then
    Exit;
  FileName := '';
  for i := 0 to Project.GetModuleCount - 1 do
    if SameText(TPath.GetFileNameWithoutExtension(Project.GetModule(i).FileName), AUnit) then
    begin
      FileName := Project.GetModule(i).FileName;
      Break;
    end;
  if (FileName = '') and SameText(TPath.GetFileNameWithoutExtension(Project.FileName), AUnit) then
    FileName := TPath.ChangeExtension(Project.FileName, '.dpr');
  if not FileExists(FileName) then
    Exit;
  // TDis.TIc<System.Integer> -> TIc
  Name := TRegEx.Replace(AClass, '<.*>', '');
  Name := Copy(Name, LastDelimiter('.', Name) + 1);
  Line := 1;
  Find := TRegEx.Create('^\s*(type\s+)?' + TRegEx.Escape(Name) + '\s*(<.*>)?\s*=\s*(packed\s+)?class\b',
    [roIgnoreCase]);
  try
    Lines := TFile.ReadAllLines(FileName);
  except
    Lines := nil; // UTF-8 olmayan dosya
  end;
  if Lines = nil then
    Lines := TFile.ReadAllLines(FileName, TEncoding.ANSI);
  for i := 0 to High(Lines) do
    if Find.IsMatch(Lines[i]) and not Lines[i].TrimRight.EndsWith('class;', True) then
    begin
      Line := i + 1;
      Break;
    end;
  OpenSource(FileName, Line);
end;

{ ---- Rapor ---- }

procedure TBarutAliDiagToolForm.btnReportClick(Sender: TObject);
begin
  dlgReport.FileName := Tx('Diagnostics-') + FormatDateTime('yyyy-mm-dd-hhnn', Now) + '.html';
  if not dlgReport.Execute(Handle) then
    Exit;
  SaveReport(dlgReport.FileName);
  ShellExecute(Handle, 'open', PChar(dlgReport.FileName), nil, nil, SW_SHOWNORMAL);
end;

type
  { Ayni istek veya ayni kaliptaki sorgu }
  TReportGroup = record
    Name: string;
    Source: string;
    Count, Errors: Integer;
    Total, Worst: Double;
    Rows: Int64;
    Repeats: Integer;  // art arda en cok
    procedure Add(AMs: Double; AError: Boolean);
  end;

procedure TReportGroup.Add(AMs: Double; AError: Boolean);
begin
  Inc(Count);
  Inc(Errors, Ord(AError));
  Total := Total + Max(0, AMs);
  Worst := Max(Worst, AMs);
end;

{ Rapordaki adres: sunucu disinda parametre ve kayit numarasi icermez }
function MaskUrl(const AUrl: string): string;
begin
  Result := TRegEx.Replace(StripUrlQuery(AUrl).Split(['?'])[0],
    '/(\d+|[0-9a-f]{8}-[0-9a-f-]{27})(?=/|$)', '/{id}', [roIgnoreCase]);
end;

{ Istek ve yanit govdesi, adresteki parametreler ve sorgu degerleri rapora yazilmaz;
  dosya baskasina gonderilebilir. }
procedure TBarutAliDiagToolForm.SaveReport(const AFileName: string);
const
  MAX_GROUPS = 30;
  MAX_CHARTS = 40;  // cizelge grubu
  MAX_SINGLES = 50; // tek tek yazilan yavas kayit
  STYLES: array[TChange] of TRowStyle = (rsNormal, rsGood, rsWarning);
  RISING_STYLE: array[Boolean] of TRowStyle = (rsNormal, rsWarning);
  ISSUE_STYLE: array[Boolean] of TRowStyle = (rsWarning, rsError);
var
  Rep: THtmlReport;
  Pc: TPcInfo;
  Groups: TDictionary<string, TReportGroup>;

  procedure Collect(const AKey, AName, ASource: string; AMs: Double; AError: Boolean;
    ARows: Integer = 0; ARepeat: Integer = 0);
  var
    G: TReportGroup;
  begin
    if not Groups.TryGetValue(AKey, G) then
    begin
      G := Default(TReportGroup);
      G.Name := AName;
      G.Source := ASource;
    end;
    G.Add(AMs, AError);
    Inc(G.Rows, Max(0, ARows));
    G.Repeats := Max(G.Repeats, ARepeat);
    Groups.AddOrSetValue(AKey, G);
  end;

  procedure WriteGroups(const ANameTitle, ASourceTitle: string; ASlowMs: Integer;
    ASql: Boolean);
  var
    A: TArray<TReportGroup>;
    Cells: TArray<string>;
    i: Integer;
    Style: TRowStyle;
  begin
    A := Groups.Values.ToArray;
    TArray.Sort<TReportGroup>(A, TComparer<TReportGroup>.Construct(
      function(const L, R: TReportGroup): Integer
      begin
        Result := CompareValue(R.Total, L.Total);
      end));
    Cells := [ASourceTitle, ANameTitle, Tx('#Count'), Tx('#Total (ms)'), Tx('#Average (ms)'),
      Tx('#Longest (ms)'), Tx('#Errors')];
    if ASql then
      Cells := Cells + [Tx('#Rows'), Tx('#In a row')];
    Rep.BeginTable(Cells);
    for i := 0 to Min(High(A), MAX_GROUPS - 1) do
    begin
      Style := rsNormal;
      if A[i].Errors > 0 then
        Style := rsError
      else if (A[i].Worst >= ASlowMs) or (A[i].Repeats >= REPEAT_LIMIT) then
        Style := rsWarning;
      Cells := [A[i].Source, A[i].Name, IntToStr(A[i].Count), Format('%.0f', [A[i].Total]),
        Format('%.0f', [A[i].Total / A[i].Count]), Format('%.0f', [Max(0, A[i].Worst)]),
        IntToStr(A[i].Errors)];
      if ASql then
        Cells := Cells + [IntToStr(A[i].Rows), IfThen(A[i].Repeats >= REPEAT_LIMIT,
          '×' + IntToStr(A[i].Repeats))];
      Rep.Row(Cells, Style);
    end;
    Rep.EndTable;
    if Length(A) > MAX_GROUPS then
      Rep.Paragraph(Format(Tx('Showing the %d entries with the longest total time; %d more not shown.'),
        [MAX_GROUPS, Length(A) - MAX_GROUPS]));
    Groups.Clear;
  end;

  { Panelin o anki durumu; hepsi tek bakista }
  procedure WriteSummary;
  var
    S: TArray<TDiagSample>;
    P: TDiagSample;
    E: TEventEntry;
    H: TBackendEntry;
    Q: TSqlEntry;
    Err: TErrorEntry;
    CpuSum, CpuMax, MemMax, Ms: Double;
    N, Bad: Integer;
  begin
    Rep.Heading(Tx('Summary'), riSummary);
    Rep.BeginTable([Tx('Metric'), Tx('Value')]);
    S := FCpuGraph.Samples;
    if S <> nil then
    begin
      CpuSum := 0;
      CpuMax := 0;
      for P in S do
      begin
        CpuSum := CpuSum + P.Value;
        CpuMax := Max(CpuMax, P.Value);
      end;
      Rep.Row([Tx('Graph range'), Format('%s - %s', [FormatDateTime('hh:nn:ss', S[0].Time),
        FormatDateTime('hh:nn:ss', S[High(S)].Time)])]);
      Rep.Row(['CPU', Format(Tx('average %.1f%%, peak %.1f%%'), [CpuSum / Length(S), CpuMax])]);
    end;
    S := FMemGraph.Samples;
    if S <> nil then
    begin
      MemMax := 0;
      for P in S do
        MemMax := Max(MemMax, P.Value);
      Rep.Row([Tx('Memory'), Format(Tx('%.1f MB at start, %.1f MB at end, peak %.1f MB'),
        [S[0].Value, S[High(S)].Value, MemMax])]);
    end;
    Ms := 0;
    Bad := 0;
    for H in FBackend do
    begin
      Ms := Ms + H.DurationMs;
      Inc(Bad, Ord(H.IsError));
    end;
    Rep.Row([Tx('HTTP requests'), Format(Tx('%d requests, %d failed, %.0f ms in total'),
      [FBackend.Count, Bad, Ms])], RISING_STYLE[Bad > 0]);
    Ms := 0;
    Bad := 0;
    for Q in FSql do
    begin
      Ms := Ms + Max(0, Q.DurationMs);
      Inc(Bad, Ord(Q.IsError));
    end;
    Rep.Row([Tx('SQL queries'), Format(Tx('%d queries, %d failed, %.0f ms in total'),
      [FSql.Count, Bad, Ms])], RISING_STYLE[Bad > 0]);
    N := 0;
    for Err in FErrors do
      Inc(N, Err.Count);
    Rep.Row(['Exception', Format(Tx('%d kinds, %d times'), [FErrors.Count, N])],
      RISING_STYLE[N > 0]);
    N := 0;
    Ms := 0;
    for E in FEvents do
      if E.Event = EVENT_FREEZE then
      begin
        Inc(N);
        Ms := Ms + E.Ms;
      end;
    Rep.Row([Tx('Freeze'), Format(Tx('%d times, %.1f s in total'), [N, Ms / 1000])],
      RISING_STYLE[N > 0]);
    Rep.EndTable;
  end;

  { Once toplamlar, sonra her donma; en yeni basta }
  procedure WriteFreezes;
  var
    i, N, Total, Longest, Main: Integer;
    E: TEventEntry;
    L: THotLine;
    State: string;
  begin
    N := 0;
    Total := 0;
    Longest := 0;
    for E in FEvents do
      if E.Event = EVENT_FREEZE then
      begin
        Inc(N);
        Inc(Total, E.Ms);
        Longest := Max(Longest, E.Ms);
      end;
    if N = 0 then
      Exit;
    Rep.Heading(Tx('Freezes'), riFreeze, 0, N);
    Rep.BeginStats;
    Rep.Stat(riFreeze, '#e0504a', IntToStr(N), Tx('freezes'));
    Rep.Stat(riClock, '#d98a35', FreezeText(Total), Tx('total time'));
    Rep.Stat(riRank, '#8a6fe8', FreezeText(Longest), Tx('longest'));
    Rep.EndStats;
    for i := FEvents.Count - 1 downto 0 do
    begin
      E := FEvents[i];
      if E.Event <> EVENT_FREEZE then
        Continue;
      State := E.Facts.State;
      if State = '' then
        State := Tx('not responding');
      Rep.BeginFreeze(E.TimeStr, FreezeText(E.Ms), State, E.Facts.Cpu);
      if E.Facts.HttpCount > 0 then
        Rep.Fact(riHttp, Format(Tx('%d HTTP requests, longest %s'), [E.Facts.HttpCount,
          FreezeText(E.Facts.HttpMs)]), StripUrlQuery(E.Facts.Http));
      if E.Facts.SqlCount > 0 then
        Rep.Fact(riSql, Format(Tx('%d SQL queries, longest %s'), [E.Facts.SqlCount,
          FreezeText(E.Facts.SqlMs)]), E.Facts.Sql);
      Main := MainLine(E.Lines, E.Ms);
      if Main >= 0 then
        Rep.Fact(riCode, Format(Tx('Line with the most time, %d%%'),
          [Min(100, E.Lines[Main].Ms * 100 div Max(1, E.Ms))]),
          TrimRight(E.Lines[Main].Location + '  ' + E.Lines[Main].Routine));
      Rep.EndFreeze;
      if E.Lines = nil then
        Continue;
      Rep.BeginTable([Tx('Location'), Tx('Routine'), Tx('Inside'), '=ms', '#%'], E.Ms);
      for L in E.Lines do
        Rep.Row([L.Location, L.Routine, L.Inside, IntToStr(L.Ms),
          IntToStr(Min(100, L.Ms * 100 div Max(1, E.Ms)))], rsNormal, L.Depth);
      Rep.EndTable;
    end;
  end;

  procedure WriteComputer;
  const
    GB = 1024 * 1024 * 1024;

    { Bos ve dolu orani; ANote'a yazilir }
    function Usage(ATotal, AFree: Int64; out ANote: string): Integer;
    begin
      Result := Round((ATotal - AFree) * 100 / Max(Int64(1), ATotal));
      ANote := Format(Tx('%.*f GB free, %d%% used'), [IfThen(AFree < 100 * Int64(GB), 1, 0),
        AFree / GB, Result]);
    end;

    { Ilki buyuk yazilir, kalanlari altina }
    procedure List(AIcon: TReportIcon; const AColor, ALabel: string;
      const AItems: TArray<string>);
    begin
      if AItems <> nil then
        Rep.Card(AIcon, AColor, ALabel, AItems[0],
          string.Join(' | ', Copy(AItems, 1, MaxInt)));
    end;

  var
    Note: string;
    Percent: Integer;
  begin
    Rep.Heading(Tx('Computer'), riComputer);
    Rep.BeginCards;
    Rep.Card(riComputer, '#3e8fd8', Tx('Computer'), Pc.Name, Format(Tx('up %s, '), [Pc.UpTime]) +
      Pc.Locale + IfThen(Pc.Remote, Tx(', remote desktop')));
    Rep.Card(riWindows, '#2fa8a8', Tx('Operating system'), Pc.OsName, Pc.OsVersion);
    Rep.Card(riChip, '#d98a35', Tx('Processor'), Pc.CpuName, Format(Tx('%d cores, %d threads, %.1f GHz'), [Pc.CpuCores, Pc.CpuThreads, Pc.CpuMHz / 1000]));
    Percent := Usage(Pc.RamTotal, Pc.RamFree, Note);
    Rep.Card(riRam, '#2fa860', Tx('Memory (RAM)'), Format('%.1f GB', [Pc.RamTotal / GB]), Note,
      Percent);
    List(riGpu, '#8a6fe8', Tx('Graphics card'), Pc.Gpus);
    List(riComputer, '#e0689f', Tx('Display'), Pc.Screens);
    Percent := Usage(Pc.DriveTotal, Pc.DriveFree, Note);
    Rep.Card(riDrive, '#5b7fa6', 'Disk', Format('%s %.0f GB', [Pc.Drive, Pc.DriveTotal / GB]),
      Note, Percent);
    Rep.Card(riDelphi, '#e0504a', 'Delphi', Pc.IdeName, Pc.IdeVersion);
    Rep.EndCards;
  end;

  { Son sayimin toplami }
  procedure WriteHeapStats(ACount: Integer; const ALabel: string);
  begin
    Rep.BeginStats;
    Rep.Stat(riObjects, '#b07cf2', Format('%.0n', [FHeapCounts[High(FHeapCounts)].Objects + 0.0]),
      Tx('objects'));
    Rep.Stat(riRam, '#2fa860', Format('%.1f MB', [FHeapCounts[High(FHeapCounts)].Bytes / 1048576]),
      Tx('memory used'));
    Rep.Stat(riRank, '#d98a35', IntToStr(ACount), ALabel);
    Rep.EndStats;
  end;

  { GDI, USER, handle ve is parcacigi sayilari }
  procedure WriteCounters;
  const
    COLORS: array[0..3] of string = ('#b07cf2', '#e0689f', '#2fa8a8', '#d98a35');
  var
    T: TDiagTile;
    S, Cpu: TArray<TDiagSample>;
    i, k, V, Lo, Hi: Integer;
  begin
    if (FTiles.Tiles = nil) or (FTiles.Tiles[0].History = nil) then
      Exit;
    Rep.Heading(Tx('Resource counters'), riCounter);
    Rep.BeginTable([Tx('Counter'), Tx('#Start'), Tx('#End'), Tx('#Change'), Tx('#Min'), Tx('#Max'), Tx('#Limit')]);
    for T in FTiles.Tiles do
    begin
      Lo := MaxInt;
      Hi := 0;
      for V in T.History do
      begin
        Lo := Min(Lo, V);
        Hi := Max(Hi, V);
      end;
      V := T.History[High(T.History)];
      Rep.Row([T.Title, IntToStr(T.Base), IntToStr(V), SignedText(V - T.Base),
        IntToStr(Lo), IntToStr(Hi), IfThen(T.Limit > 0, IntToStr(T.Limit))],
        RISING_STYLE[(T.Limit > 0) and (Hi >= T.Limit * 0.8)]);
    end;
    Rep.EndTable;
    Rep.Paragraph(Tx('Start: the moment the panel attached to the program. The graphs below do not start at zero, so small increases are visible too.'));
    Cpu := FCpuGraph.Samples;
    Rep.BeginPair;
    for i := 0 to High(FTiles.Tiles) do
    begin
      T := FTiles.Tiles[i];
      if Length(T.History) <> Length(Cpu) then
        Continue;
      S := Copy(Cpu); // zaman, donma ve olcum isaretleri ortaktir
      for k := 0 to High(S) do
      begin
        S[k].Value := T.History[k];
        S[k].Issue := diNone;
      end;
      Rep.Chart(T.Title, '', S, COLORS[i mod 4], False);
    end;
    Rep.EndPair;
  end;

  procedure WriteTimeline;
  var
    Items: TArray<TDiagRequest>;
    G: TArray<TDiagRequestGroup>;
    i: Integer;
  begin
    Items := Requests('');
    if Items = nil then
      Exit;
    for i := 0 to High(Items) do
      Items[i].Path := MaskUrl('/' + Items[i].Path).Substring(1);
    G := GroupRequests(Items);
    Rep.Heading(Tx('Timeline'), riTimeline);
    Rep.Paragraph(Tx('Requests with no gap longer than half a second are grouped; newest first. Bars shifting to the right ran one after another, bars stacked under each other ran at the same time. Orange title: running the requests one after another added 200 ms or more.'));
    for i := 0 to Min(High(G), MAX_CHARTS - 1) do
      Rep.Timeline(G[i]);
    if Length(G) > MAX_CHARTS then
      Rep.Paragraph(Format(Tx('Showing the last %d groups; %d older groups not shown.'),
        [MAX_CHARTS, Length(G) - MAX_CHARTS]));
  end;

  { Tek tek yavas veya hatali istekler, en uzun basta }
  procedure WriteSlowRequests;
  var
    A: TArray<TBackendEntry>;
    H: TBackendEntry;
    i: Integer;
  begin
    A := nil;
    for H in FBackend do
      if H.IsError or H.IsSlow then
        A := A + [H];
    if A = nil then
      Exit;
    TArray.Sort<TBackendEntry>(A, TComparer<TBackendEntry>.Construct(
      function(const L, R: TBackendEntry): Integer
      begin
        Result := CompareValue(R.DurationMs, L.DurationMs);
      end));
    Rep.SubHeading(Tx('Slow and failed requests'));
    Rep.BeginTable([Tx('Time'), Tx('Method'), Tx('Address'), Tx('#Status'), '#ms']);
    for i := 0 to Min(High(A), MAX_SINGLES - 1) do
      Rep.Row([A[i].TimeStr, A[i].Method, MaskUrl(A[i].Url),
        IfThen(A[i].Error <> '', Tx('ERROR'), IntToStr(A[i].Status)),
        IntToStr(A[i].DurationMs)], ISSUE_STYLE[A[i].IsError]);
    Rep.EndTable;
    if Length(A) > MAX_SINGLES then
      Rep.Paragraph(Format(Tx('Showing the %d longest entries; %d more not shown.'),
        [MAX_SINGLES, Length(A) - MAX_SINGLES]));
  end;

  procedure WriteSlowQueries;
  var
    A: TArray<TSqlEntry>;
    Q: TSqlEntry;
    i: Integer;
  begin
    A := nil;
    for Q in FSql do
      if Q.IsError or Q.IsSlow then
        A := A + [Q];
    if A = nil then
      Exit;
    TArray.Sort<TSqlEntry>(A, TComparer<TSqlEntry>.Construct(
      function(const L, R: TSqlEntry): Integer
      begin
        Result := CompareValue(R.DurationMs, L.DurationMs);
      end));
    Rep.SubHeading(Tx('Slow and failed queries'));
    Rep.BeginTable([Tx('Time'), Tx('Source'), Tx('Query'), Tx('#Rows'), '#ms']);
    for i := 0 to Min(High(A), MAX_SINGLES - 1) do
      Rep.Row([A[i].TimeStr, A[i].Source, FlatSql(A[i].Sql, False),
        IfThen(A[i].Rows >= 0, IntToStr(A[i].Rows), '-'),
        IfThen(A[i].IsError, Tx('ERROR'), Format('%.0f', [A[i].DurationMs]))],
        ISSUE_STYLE[A[i].IsError]);
    Rep.EndTable;
    if Length(A) > MAX_SINGLES then
      Rep.Paragraph(Format(Tx('Showing the %d longest entries; %d more not shown.'),
        [MAX_SINGLES, Length(A) - MAX_SINGLES]));
  end;

  procedure WriteEvents;
  var
    i: Integer;
    E: TEventEntry;
    Detail: string;
    Style: TRowStyle;
  begin
    if FEvents.Count = 0 then
      Exit;
    Rep.Heading(Tx('Events'), riEvent, FEvents.Count);
    Rep.BeginTable([Tx('Time'), Tx('Event'), Tx('Details')]);
    for i := FEvents.Count - 1 downto 0 do
    begin
      E := FEvents[i];
      Detail := StripUrlQuery(E.Detail);
      Style := rsNormal;
      if E.Event = EVENT_ERROR then
        Style := rsError
      else if (E.Event = EVENT_FREEZE) or (E.Event = EVENT_REPEAT) then
        Style := rsWarning;
      if E.Event = EVENT_REPEAT then
        // sorgu degerleri yazilmaz; olay metni bir degerin ortasinda kesilmis olabilir
        Detail := TRegEx.Replace(FlatSql(Detail, False), '''[^'']*$', '?');
      Rep.Row([E.TimeStr, E.Event, Detail], Style);
    end;
    Rep.EndTable;
  end;

  procedure WriteProfileLines(const ALines: THotLines; ATotal: Integer);
  var
    L: THotLine;
  begin
    Rep.BeginTable([Tx('Location'), Tx('Routine'), Tx('Inside'), '=ms', '#%', '#CPU %'], ATotal);
    for L in ALines do
      Rep.Row([L.Location, L.Routine, L.Inside, IntToStr(L.Ms),
        IntToStr(Min(100, L.Ms * 100 div Max(1, ATotal))),
        IntToStr(Min(100, L.CpuMs * 100 div Max(1, L.Ms)))], rsNormal, L.Depth);
    Rep.EndTable;
  end;

  { Kendi kodun disinda gecen surenin cagri zincirleri: en agir birkac satir icin }
  procedure WriteProfileChains(const ALines: THotLines; ATotal: Integer);
  const
    MAX_CHAINS = 6;
    MIN_PERCENT = 3;
  var
    Picked: TArray<THotLine>;
    L: THotLine;
    F: THotFrame;
  begin
    Picked := nil;
    for L in ALines do
      if (L.Stack <> nil) and (L.Ms * 100 >= ATotal * MIN_PERCENT) then
        Picked := Picked + [L];
    TArray.Sort<THotLine>(Picked, TComparer<THotLine>.Construct(
      function(const A, B: THotLine): Integer
      begin
        Result := B.Ms - A.Ms;
      end));
    if Length(Picked) > MAX_CHAINS then
      SetLength(Picked, MAX_CHAINS);
    if Picked = nil then
      Exit;
    Rep.SubHeading(Tx('Call chains outside your own code'));
    Rep.Paragraph(Tx('Each table is the heaviest chain of the time spent below one line outside ' +
      'your own code: the outermost call on top, the place the time went into at the bottom.'));
    for L in Picked do
    begin
      Rep.Paragraph(Format('%s  %s — %d ms', [L.Location, L.Routine, L.Ms]).Trim);
      Rep.BeginTable([Tx('Call'), '=ms'], L.Ms);
      for F in L.Stack do
        Rep.Row([F.Text, IntToStr(F.Ms)]);
      Rep.EndTable;
    end;
  end;

  procedure WriteProfile(ANo: Integer; const AProfile: TProfileResult);
  var
    T: TThreadLines;
    Title: string;
  begin
    Rep.Heading(Format(Tx('Measurement %d: lines that took the most time'), [ANo]), riMeasure);
    Rep.Paragraph(ProfileNote(ANo, AProfile));
    WriteProfileLines(AProfile.Lines, AProfile.Data.ActiveMs);
    WriteProfileChains(AProfile.Lines, AProfile.Data.ActiveMs);
    for T in AProfile.Threads do
      if T.Lines <> nil then
      begin
        Title := Format(Tx('Thread %d'), [T.ThreadId]);
        if T.Name <> '' then
          Title := Title + ' (' + T.Name + ')';
        Rep.SubHeading(Title);
        Rep.Paragraph(Format(Tx('Seen running for %.0n ms, %.0n ms of processor time in all. ' +
          'The time it waited is not in the tree.'), [T.BusyMs + 0.0, T.CpuMs + 0.0]));
        WriteProfileLines(T.Lines, T.BusyMs);
      end;
  end;

  { Secili iki olcumun profil farki (ana is parcacigi) }
  procedure WriteProfileDiff(const ABefore, AAfter: TMeasureResult);
  const
    MAX_ROWS = 40;
  var
    Old, New: TProfileResult;
    Rows: TArray<TDiffRow>;
    D: TDiffRow;
    Diff: Integer;
  begin
    if not FProfiles.TryGetValue(ABefore.No, Old) or not FProfiles.TryGetValue(AAfter.No, New) or
       (Old.Lines = nil) or (New.Lines = nil) then
      Exit;
    Rows := DiffProfiles(Old.Lines, New.Lines);
    if Rows = nil then
      Exit;
    if Length(Rows) > MAX_ROWS then
      SetLength(Rows, MAX_ROWS);
    Rep.SubHeading(Tx('Profile difference'));
    Rep.Paragraph(Format(Tx('Main thread, busy time %.0n → %.0n ms. Each line is the time ' +
      'including what it calls; differences below 10 ms are left out.'),
      [Old.Data.ActiveMs + 0.0, New.Data.ActiveMs + 0.0]));
    Rep.BeginTable([Tx('Location'), Tx('Routine'), Tx('Below'), Format(Tx('#Measurement %d'), [ABefore.No]),
      Format(Tx('#Measurement %d'), [AAfter.No]), Tx('#Change (ms)')]);
    for D in Rows do
    begin
      Diff := D.After - D.Before;
      Rep.Row([D.Line.Location, D.Line.Routine, D.Line.Inside, IntToStr(D.Before),
        IntToStr(D.After), IfThen(Diff > 0, '+') + IntToStr(Diff)],
        STYLES[TChange(IfThen(Diff > 0, Ord(chWorse), Ord(chBetter)))]);
    end;
    Rep.EndTable;
  end;

var
  R, Before, After: TMeasureResult;
  Prof: TProfileResult;
  M: TMetric;
  Cells: TArray<string>;
  C: TCompareLine;
  H: TBackendEntry;
  Q: TSqlEntry;
  Err: TErrorEntry;
  Frame: TStackFrame;
  Row: THeapRow;
  Rows: TArray<THeapRow>;
  Pattern, Url: string;
  i, N, Biggest: Integer;
begin
  Groups := nil;
  Rep := THtmlReport.Create(IfThen(FReportExe <> '', FReportExe, Tx('No program monitored')));
  try
    Groups := TDictionary<string, TReportGroup>.Create;
    Pc := ReadPcInfo;
    Rep.Chip(riDate, LangDateText('d mmmm yyyy hh:nn', Now));
    if Length(FCpuGraph.Samples) > 1 then
    begin
      N := SecondsBetween(FCpuGraph.Samples[0].Time,
        FCpuGraph.Samples[High(FCpuGraph.Samples)].Time);
      Rep.Chip(riClock, IfThen(N >= 60, Format(Tx('%d min '), [N div 60])) +
        Format(Tx('%d s monitored'), [N mod 60]));
    end;
    Rep.Chip(riComputer, Pc.Name);
    Rep.Chip(riWindows, Pc.OsName);
    WriteSummary;
    WriteComputer;

    if FMeasures.Count > 0 then
    begin
      if SelectedMeasures(Before, After) then
      begin
        Rep.Heading(Format(Tx('Comparison: measurement %d and %d'), [Before.No, After.No]),
          riCompare);
        Rep.BeginTable([Tx('Metric'), Format(Tx('#Measurement %d'), [Before.No]),
          Format(Tx('#Measurement %d'), [After.No]), Tx('#Change'), '#%']);
        for C in CompareMeasures(Before, After) do
          Rep.Row([C.Name, C.Before, C.After, C.Diff, C.Percent], STYLES[C.Change]);
        Rep.EndTable;
        Rep.Paragraph(Tx('Green: decreased. Orange: increased. Changes below 5% are not colored.'));
        WriteProfileDiff(Before, After);
      end;
      Rep.Heading(Tx('Measurements'), riMeasure, FMeasures.Count);
      Cells := ['#No', Tx('#End time')];
      for M := Low(TMetric) to High(TMetric) do
        Cells := Cells + ['#' + MetricName(M)];
      Rep.BeginTable(Cells);
      for R in FMeasures do
      begin
        Cells := [IntToStr(R.No), FormatDateTime('hh:nn:ss', R.EndTime)];
        for M := Low(TMetric) to High(TMetric) do
          Cells := Cells + [R.Text(M)];
        Rep.Row(Cells);
      end;
      Rep.EndTable;
      for R in FMeasures do
        if FProfiles.TryGetValue(R.No, Prof) and (Prof.Lines <> nil) then
          WriteProfile(R.No, Prof);
    end;

    if Length(FCpuGraph.Samples) > 1 then
    begin
      Rep.Heading(Tx('CPU and memory'), riCpu);
      Rep.ChartLegend;
      Rep.Chart('CPU', '%', FCpuGraph.Samples, '#2fa860');
      Rep.Chart(Tx('Memory'), 'MB', FMemGraph.Samples, '#3e8fd8');
    end;
    WriteCounters;

    WriteFreezes;

    if FErrors.Count > 0 then
    begin
      Rep.Heading(Tx('Errors'), riError, 0, FErrors.Count);
      Rep.BeginTable([Tx('#Last'), Tx('#Count'), Tx('Error'), Tx('Message'), Tx('Call stack')]);
      for i := FErrors.Count - 1 downto 0 do
      begin
        Err := FErrors[i];
        Pattern := '';
        for Frame in Err.Error.Frames do
          if Frame.FileName <> '' then
            Pattern := Pattern + IfThen(Pattern <> '', ' < ') + Format('%s:%d',
              [ExtractFileName(Frame.FileName), Frame.Line]);
        Rep.Row([Err.LastTime, IntToStr(Err.Count), Err.Error.ErrorClass,
          StripUrlQuery(Err.Error.Message), Pattern], rsError);
      end;
      Rep.EndTable;
    end;

    Rows := Copy(FHeapRows);
    if Length(FHeapCounts) > 1 then
    begin
      Rep.Heading(Tx('Growing classes in memory'), riHeap);
      WriteHeapStats(Length(FHeapCounts), Tx('counts taken'));
      N := 0;
      Biggest := 0;
      for Row in FHeapRows do
        if (Row.TotalDiff > 0) and (N < MAX_GROUPS) then
        begin
          Inc(N);
          Biggest := Max(Biggest, Row.Bytes div 1024);
        end;
      Rep.BeginTable([Tx('Class'), Tx('Unit'), Tx('#Instances'), Tx('#Change'), '=KB', Tx('Counts')], Biggest);
      N := 0;
      for Row in FHeapRows do
        if (Row.TotalDiff > 0) and (N < MAX_GROUPS) then
        begin
          Inc(N);
          Rep.Row([Row.Name, Row.UnitName, IntToStr(Row.Count), SignedText(Row.TotalDiff),
            IntToStr(Row.Bytes div 1024), Row.History], RISING_STYLE[Row.Rising]);
        end;
      Rep.EndTable;
      Rep.Paragraph(Tx('Orange: grew in each of the last three counts.'));
    end
    else if Length(FHeapCounts) = 1 then
    begin
      Rep.Heading(Tx('Classes in memory'), riHeap);
      TArray.Sort<THeapRow>(Rows, TComparer<THeapRow>.Construct(
        function(const L, R: THeapRow): Integer
        begin
          Result := CompareValue(R.Bytes, L.Bytes);
        end));
      WriteHeapStats(Min(Length(Rows), MAX_GROUPS), Tx('largest classes listed'));
      Biggest := 0;
      if Rows <> nil then
        Biggest := (Rows[0].Bytes + 1023) div 1024;
      Rep.BeginTable([Tx('Class'), Tx('Unit'), Tx('#Instances'), '=KB'], Biggest);
      for i := 0 to Min(High(Rows), MAX_GROUPS - 1) do
        Rep.Row([Rows[i].Name, Rows[i].UnitName, IntToStr(Rows[i].Count),
          IntToStr((Rows[i].Bytes + 1023) div 1024)]);
      Rep.EndTable;
    end;
    if (FHolders.Name <> '') and (FHolders.Error = '') and (FHolders.Rows <> nil) then
    begin
      Rep.Heading(Format(Tx('Holders of %s objects'), [FHolders.Name]), riHeap);
      Rep.Paragraph(HoldersNote(FHolders));
      Rep.BeginTable([Tx('Held by'), Tx('Unit'), Tx('How'), '#' + Tx('Holder objects'), '#' + Tx('Holds')], 0);
      for i := 0 to Min(High(FHolders.Rows), MAX_GROUPS - 1) do
        Rep.Row([FHolders.Rows[i].Name, FHolders.Rows[i].UnitName, HolderHow(FHolders.Rows[i]),
          IntToStr(FHolders.Rows[i].Holders), IntToStr(FHolders.Rows[i].Refs)]);
      Rep.EndTable;
    end;
    if (FCreators.Name <> '') and FCreators.Shown and (FCreators.Rows <> nil) then
    begin
      Rep.Heading(Format(Tx('Creators of %s objects'), [FCreators.Name]), riHeap);
      Rep.Paragraph(CreatorsNote(FCreators));
      Rep.BeginTable([Tx('Created at'), Tx('#Objects'), Tx('Callers')], 0);
      for i := 0 to Min(High(FCreators.Rows), MAX_GROUPS - 1) do
        Rep.Row([FCreators.Rows[i].Frames[0].Text, IntToStr(FCreators.Rows[i].Count),
          FCreators.Rows[i].Callers]);
      Rep.EndTable;
    end;
    WriteTimeline;

    if FBackend.Count > 0 then
    begin
      N := 0;
      for H in FBackend do
        Inc(N, Ord(H.IsError));
      Rep.Heading(Tx('HTTP requests'), riHttp, FBackend.Count, N);
      for H in FBackend do
      begin
        // yalniz numarasi degisen adresler tek satirda toplanir
        Url := MaskUrl(H.Url);
        Collect(H.Method + ' ' + Url, Url, H.Method, H.DurationMs, H.IsError);
      end;
      WriteGroups(Tx('Address'), Tx('Method'), GSlowRequestMs, False);
      WriteSlowRequests;
    end;

    if FSql.Count > 0 then
    begin
      N := 0;
      for Q in FSql do
        Inc(N, Ord(Q.IsError));
      Rep.Heading(Tx('SQL queries'), riSql, FSql.Count, N);
      for Q in FSql do
      begin
        Pattern := FlatSql(Q.Sql, False);
        Collect(Q.Source + '|' + Pattern, Pattern, Q.Source, Q.DurationMs, Q.IsError,
          Q.Rows, Q.RepeatNo);
      end;
      WriteGroups(Tx('Query'), Tx('Source'), GSlowSqlMs, True);
      WriteSlowQueries;
    end;
    WriteEvents;
    if (FBackend.Count >= MAX_ROWS) or (FSql.Count >= MAX_ROWS) then
      Rep.Paragraph(Format(Tx('The panel keeps at most the last %d requests and %0:d queries.'), [MAX_ROWS]));
    Rep.SaveTo(AFileName);
  finally
    Groups.Free;
    Rep.Free;
  end;
end;

procedure TBarutAliDiagToolForm.HandlePipeLine(const ALine: string);
var
  J: TJSONObject;
  V: TJSONValue;
  Kind: string;
  Entry: TBackendEntry;
  Q: TSqlEntry;
begin
  V := TJSONObject.ParseJSONValue(ALine);
  if not (V is TJSONObject) then
  begin
    V.Free;
    Exit;
  end;
  J := TJSONObject(V);
  try
    Kind := J.GetValue<string>('kind', '');
    if Kind = 'sql' then
    begin
      Q := TSqlEntry.Create;
      Inc(FEntryId);
      Q.Id := FEntryId;
      Q.TimeStr := J.GetValue<string>('t', '');
      Q.Source := J.GetValue<string>('src', '');
      Q.Sql := J.GetValue<string>('sql', '');
      Q.Params := J.GetValue<string>('params', '');
      Q.DurationMs := J.GetValue<Double>('dur', -1);
      Q.Rows := J.GetValue<Integer>('rows', -1);
      Q.Error := J.GetValue<string>('err', '');
      AddSqlEntry(Q);
      Exit;
    end;
    if Kind <> 'http' then
      Exit;
    Entry := TBackendEntry.Create;
    Inc(FEntryId);
    Entry.Id := FEntryId;
    Entry.TimeStr := J.GetValue<string>('t', '');
    Entry.Method := J.GetValue<string>('method', '');
    Entry.Url := J.GetValue<string>('url', '');
    Entry.Status := J.GetValue<Integer>('status', 0);
    Entry.DurationMs := J.GetValue<Integer>('dur', 0);
    Entry.RequestBody := J.GetValue<string>('req', '');
    Entry.ResponseBody := J.GetValue<string>('resp', '');
    Entry.Error := J.GetValue<string>('err', '');
    AddBackendEntry(Entry);
  finally
    J.Free;
  end;
end;

{ Kayit geldigi an grafiklerdeki son ornege nokta koyar }
procedure TBarutAliDiagToolForm.MarkIssue(AError: Boolean; const AText: string);
var
  Issue: TDiagIssue;
begin
  if FPaused or (FSampler.Pid = 0) then
    Exit; // grafik ilerlemiyor, son ornek bu ana ait degil
  if AError then
    Issue := diError
  else
    Issue := diWarning;
  FCpuGraph.MarkIssue(Issue, AText);
  FMemGraph.MarkIssue(Issue, AText);
end;

function HttpNote(AEntry: TBackendEntry): string;
begin
  if AEntry.Error <> '' then
    Result := Tx('ERROR')
  else
    Result := IntToStr(AEntry.Status);
  Result := Format('%s, %d ms: %s %s', [Result, AEntry.DurationMs,
    AEntry.Method, AEntry.Url]);
end;

procedure TBarutAliDiagToolForm.AddBackendEntry(AEntry: TBackendEntry);
var
  Last: TListItem;
begin
  AEntry.Tick := GetTickCount64;
  AEntry.Arrived := Now;
  FTimelineDirty := True;
  Inc(FHttpCount);
  Inc(FHttpMs, AEntry.DurationMs);
  if AEntry.IsError then
    Inc(FHttpErrors);
  if AEntry.IsError or AEntry.IsSlow then
    MarkIssue(AEntry.IsError, HttpNote(AEntry));
  FBackend.Add(AEntry); // sahiplik listede
  if not FPaused and BackendVisible(AEntry) then
    ShowBackendEntry(AEntry);
  if FBackend.Count > MAX_ROWS then
  begin
    // en eski kayit listede gorunuyorsa en alttadir; kayittan once satir silinir
    if lvBackend.Items.Count > 0 then
    begin
      Last := lvBackend.Items[lvBackend.Items.Count - 1];
      if Last.Data = FBackend[0] then
        Last.Delete;
    end;
    FBackend.Delete(0);
  end;
end;

procedure TBarutAliDiagToolForm.ShowBackendEntry(AEntry: TBackendEntry);
var
  Item: TListItem;
begin
  Item := lvBackend.Items.Insert(0);
  Item.Data := AEntry;
  Item.Caption := AEntry.TimeStr;
  Item.SubItems.Add(AEntry.Method);
  Item.SubItems.Add(AEntry.Url);
  if AEntry.Error <> '' then
    Item.SubItems.Add(Tx('ERROR'))
  else
    Item.SubItems.Add(IntToStr(AEntry.Status));
  Item.SubItems.Add(IntToStr(AEntry.DurationMs));
end;

{ Cizelgenin istekleri }
function TBarutAliDiagToolForm.Requests(const AFilter: string): TArray<TDiagRequest>;
var
  E: TBackendEntry;
  R: TDiagRequest;
  Path: string;
begin
  Result := nil;
  for E in FBackend do
  begin
    if not E.Matches(AFilter) then
      Continue;
    R := Default(TDiagRequest);
    R.Id := E;
    R.Name := E.Method + ' ' + E.Url;
    Path := E.Url.Split(['?'])[0];
    Path := TRegEx.Replace(Path, '^\w+://[^/]*/?', '');
    if Path = '' then
      Path := E.Url;
    R.Path := Path;
    if SameText(E.Method, 'GET') = False then
      R.Path := E.Method + ' ' + Path;
    R.Status := IfThen(E.Error <> '', Tx('ERROR'), IntToStr(E.Status));
    R.EndMs := E.EndMs;
    R.StartMs := R.EndMs - Max(0, E.DurationMs);
    if E.IsError then
      R.Issue := diError
    else if E.IsSlow then
      R.Issue := diWarning;
    Result := Result + [R];
  end;
end;

{ Arama cizelgeyi de suzer; 'Yalniz hata / yavas' suzmez, siranin tamami gorunmeli }
procedure TBarutAliDiagToolForm.RefreshTimeline;
begin
  FTimelineDirty := False;
  FTimeline.SetRequests(Requests(Trim(edFilter.Text)));
end;

{ Cizelgede cift tiklanan istegi Backend sekmesinde acar }
procedure TBarutAliDiagToolForm.TimelineOpen(Sender: TObject);
var
  Item: TListItem;
  Id: Pointer;
begin
  Id := FTimeline.HoverId;
  Item := lvBackend.FindData(0, Id, True, False);
  if (Item = nil) and chkIssues.Checked then
  begin
    chkIssues.Checked := False; // istek suzuldugu icin listede yok
    Item := lvBackend.FindData(0, Id, True, False);
  end;
  if Item = nil then
    Exit;
  pcTabs.ActivePage := tsBackend;
  pcTabsChange(nil);
  lvBackend.Selected := Item;
  Item.Focused := True;
  Item.MakeVisible(False);
  lvBackend.SetFocus;
end;

procedure TBarutAliDiagToolForm.lvBackendSelectItem(Sender: TObject;
  Item: TListItem; Selected: Boolean);
begin
  // Ctrl ile ikinci satir secilince ya da biri birakilinca gorunum degisir
  if SelectedBackend = nil then
    Exit;
  ShowSelectedBackend;
  btnCurl.Enabled := True;
  // arama kutusundaki metin yeni istekte de gecerli
  if edFind.Text <> '' then
    FindInDetail(True, True);
end;

function TBarutAliDiagToolForm.SelectedBackend: TBackendEntry;
begin
  Result := nil;
  if (lvBackend.Selected <> nil) and (lvBackend.Selected.Data <> nil) then
    Result := TBackendEntry(lvBackend.Selected.Data);
end;

procedure TBarutAliDiagToolForm.BackendMenuPopup(Sender: TObject);
var
  i: Integer;
begin
  for i := 0 to FBackendMenu.Items.Count - 1 do
    if FBackendMenu.Items[i].Tag = 3 then
      FBackendMenu.Items[i].Enabled := (SelectedBackend <> nil) and
        (PreviousSame(SelectedBackend) <> nil)
    else
      FBackendMenu.Items[i].Enabled := SelectedBackend <> nil;
end;

procedure TBarutAliDiagToolForm.BackendMenuClick(Sender: TObject);
var
  Entry, Previous: TBackendEntry;
  This, Other: TListItem;
begin
  Entry := SelectedBackend;
  if Entry = nil then
    Exit;
  case TComponent(Sender).Tag of
    0: btnCurlClick(nil);
    1: Clipboard.AsText := Entry.Url;
    2: Clipboard.AsText := PrettyJson(Entry.ResponseBody);
    3:
      begin
        Previous := PreviousSame(Entry);
        if Previous = nil then
          Exit;
        This := lvBackend.FindData(0, Entry, True, False);
        Other := lvBackend.FindData(0, Previous, True, False);
        if (This = nil) or (Other = nil) then
          ShowBackendDiff(Previous, Entry) // oncekini filtre gizlemis
        else
        begin
          // ikisi secili kalir: hangi iki istegin karsilastirildigi gorunur
          lvBackend.ClearSelection;
          This.Selected := True;
          Other.Selected := True;
        end;
      end;
  end;
end;

{ Ayni adrese giden bir onceki istek; yoksa sorgu parametreleri farkli olan }
function TBarutAliDiagToolForm.PreviousSame(AEntry: TBackendEntry): TBackendEntry;

  function Path(const AUrl: string): string;
  begin
    Result := AUrl.Split(['?'])[0];
  end;

var
  i, Start: Integer;
begin
  Result := nil;
  Start := FBackend.IndexOf(AEntry);
  for i := Start - 1 downto 0 do
    if SameText(FBackend[i].Method, AEntry.Method) and (FBackend[i].Url = AEntry.Url) then
      Exit(FBackend[i]);
  for i := Start - 1 downto 0 do
    if SameText(FBackend[i].Method, AEntry.Method) and
       (Path(FBackend[i].Url) = Path(AEntry.Url)) then
      Exit(FBackend[i]);
end;

{ Tek satir seciliyse ayrintisini, iki satir seciliyse aralarindaki farki gosterir }
procedure TBarutAliDiagToolForm.ShowSelectedBackend;
var
  First, Second: TListItem;
begin
  First := lvBackend.Selected;
  if lvBackend.SelCount = 2 then
  begin
    Second := lvBackend.GetNextItem(First, sdAll, [isSelected]);
    if (First.Data <> nil) and (Second <> nil) and (Second.Data <> nil) then
    begin
      if FBackend.IndexOf(TBackendEntry(First.Data)) < FBackend.IndexOf(TBackendEntry(Second.Data)) then
        ShowBackendDiff(TBackendEntry(First.Data), TBackendEntry(Second.Data))
      else
        ShowBackendDiff(TBackendEntry(Second.Data), TBackendEntry(First.Data));
      Exit;
    end;
  end;
  if SelectedBackend <> nil then
    ShowBackendDetail(SelectedBackend);
end;

{ Iki istegin istek ve yanitlarinda farkli olan yerleri gosterir }
procedure TBarutAliDiagToolForm.ShowBackendDiff(AOld, ANew: TBackendEntry);
const
  MAX_LINES = 200;
  ARROW = '  →  ';
var
  SB: TStringBuilder;  // metin gorunumu
  Tree: Boolean;
  Count: Integer;

  function TreeDiff(AParent: TJsonRow; ADiff: TJsonDiff; const AKey: string): TJsonRow;
  var
    Child: TJsonDiff;
  begin
    case ADiff.Kind of
      jdNested:
        begin
          Result := FJsonView.AddSection(AParent, AKey);
          for Child in ADiff.Items do
            TreeDiff(Result, Child, Child.Key);
        end;
      jdChanged:
        if (ADiff.Old.Kind = jkValue) and (ADiff.New.Kind = jkValue) then
        begin
          Result := FJsonView.AddText(AParent, AKey, ADiff.Old.Text);
          Result.Value2 := ADiff.New.Text;
          Result.Mark := rmChanged;
        end
        else
        begin
          // turu degismis: iki hali alt alta
          Result := FJsonView.AddSection(AParent, AKey);
          Result.Mark := rmChanged;
          FJsonView.AddJson(Result, Tx('old'), ADiff.Old).Mark := rmRemoved;
          FJsonView.AddJson(Result, Tx('new'), ADiff.New).Mark := rmAdded;
        end;
      jdAdded:
        begin
          Result := FJsonView.AddJson(AParent, AKey, ADiff.New);
          Result.Mark := rmAdded;
        end;
    else
      Result := FJsonView.AddJson(AParent, AKey, ADiff.Old);
      Result.Mark := rmRemoved;
    end;
    Result.IsIndex := ADiff.IsIndex;
  end;

  procedure TextDiff(ADiff: TJsonDiff; const APath: string);
  var
    Child: TJsonDiff;
    Path: string;
  begin
    Path := APath;
    if ADiff.IsIndex then
      Path := Path + ADiff.Key
    else if ADiff.Key <> '' then
      Path := Path + IfThen(Path <> '', '.') + ADiff.Key;
    if Path = '' then
      Path := '$'; // govdenin kendisi
    case ADiff.Kind of
      jdNested:
        for Child in ADiff.Items do
          TextDiff(Child, Path);
      jdChanged:
        SB.Append('~ ').Append(Path).Append(': ').Append(JsonText(ADiff.Old, 200))
          .Append(ARROW).AppendLine(JsonText(ADiff.New, 200));
      jdAdded:
        SB.Append('+ ').Append(Path).Append(': ').AppendLine(JsonText(ADiff.New, 200));
      jdRemoved:
        SB.Append('- ').Append(Path).Append(': ').AppendLine(JsonText(ADiff.Old, 200));
    end;
  end;

  { AText'in AOther'da olmayan satirlari }
  procedure TextLines(ARow: TJsonRow; const AText, AOther: string; AMark: TJsonRowMark;
    const ASign: string);
  var
    Seen: TDictionary<string, Boolean>;
    Line: string;
    N: Integer;
  begin
    Seen := TDictionary<string, Boolean>.Create;
    try
      for Line in PrettyJson(AOther).Replace(#13, '').Split([#10]) do
        Seen.AddOrSetValue(Line.Trim, True);
      N := 0;
      for Line in PrettyJson(AText).Replace(#13, '').Split([#10]) do
        if (Line.Trim <> '') and not Seen.ContainsKey(Line.Trim) then
        begin
          Inc(N);
          if N > MAX_LINES then
            Break;
          Inc(Count);
          if Tree then
            FJsonView.AddText(ARow, '', Line.TrimRight).Mark := AMark
          else
            SB.Append(ASign).Append(' ').AppendLine(Line.TrimRight);
        end;
    finally
      Seen.Free;
    end;
  end;

  procedure Compare(const ATitle, AOldText, ANewText: string);
  var
    OldRoot, NewRoot: TJsonNode;
    Diff: TJsonDiff;
    OldCut, NewCut: Boolean;
    Row: TJsonRow;
  begin
    if AOldText.Trim = ANewText.Trim then
      Exit;
    NewRoot := nil;
    OldRoot := ParseJsonTree(AOldText, OldCut);
    try
      NewRoot := ParseJsonTree(ANewText, NewCut);
      Row := nil;
      if (OldRoot <> nil) and (NewRoot <> nil) then
      begin
        Diff := DiffJson(OldRoot, NewRoot);
        if Diff = nil then
          Exit; // yalniz bicimi farkli
        try
          Inc(Count, Diff.Count);
          if Tree then
            Row := TreeDiff(nil, Diff, ATitle)
          else
          begin
            SB.AppendLine.Append('--- ').Append(ATitle).AppendLine(' ---');
            TextDiff(Diff, '');
          end;
        finally
          Diff.Free;
        end;
      end
      else
      begin
        // JSON degil: yalniz bir tarafta olan satirlar
        if Tree then
          Row := FJsonView.AddSection(nil, ATitle)
        else
          SB.AppendLine.Append('--- ').Append(ATitle).AppendLine(' ---');
        TextLines(Row, AOldText, ANewText, rmRemoved, '-');
        TextLines(Row, ANewText, AOldText, rmAdded, '+');
      end;
      if OldCut or NewCut then
        if not Tree then
          SB.AppendLine(IfThen(NewCut, CutNote(ANewText), CutNote(AOldText)))
        else if Row.Kind = rkSection then
          FJsonView.AddNote(Row, IfThen(NewCut, CutNote(ANewText), CutNote(AOldText)));
    finally
      OldRoot.Free;
      NewRoot.Free;
    end;
  end;

  function PartTitle(const APart: TRequestPart): string;
  begin
    Result := Tx('Request') + ' · ' + IfThen(APart.Title <> '', APart.Title, Tx('Body'));
    if APart.Name <> '' then
      Result := Result + ' ' + APart.Name;
  end;

var
  OldParts, NewParts: TArray<TRequestPart>;
  Part, Other: TRequestPart;
  Row: TJsonRow;
  Status, Duration, Text, Head: string;
  Found: Boolean;
begin
  Tree := chkTree.Checked;
  Count := 0;
  Status := IntToStr(ANew.Status);
  if AOld.Status <> ANew.Status then
    Status := IntToStr(AOld.Status) + ARROW.Trim.PadLeft(2).PadRight(3) + Status;
  Duration := Format('%d ms%s%d ms', [AOld.DurationMs, ARROW, ANew.DurationMs]);
  SB := TStringBuilder.Create;
  FJsonView.BeginUpdate;
  try
    FJsonView.Clear;
    if AOld.Url <> ANew.Url then
    begin
      Inc(Count);
      if Tree then
      begin
        Row := FJsonView.AddText(nil, Tx('Address'), AOld.Url);
        Row.Value2 := ANew.Url;
        Row.Mark := rmChanged;
      end
      else
        SB.AppendLine.Append('~ ').Append(Tx('Address')).Append(': ').Append(AOld.Url)
          .Append(ARROW).AppendLine(ANew.Url);
    end;
    OldParts := SplitRequest(AOld.RequestBody);
    NewParts := SplitRequest(ANew.RequestBody);
    for Part in NewParts do
    begin
      Text := '';
      for Other in OldParts do
        if (Other.Kind = Part.Kind) and (Other.Name = Part.Name) then
          Text := Other.Text;
      Compare(PartTitle(Part), Text, Part.Text);
    end;
    for Other in OldParts do
    begin
      Found := False;
      for Part in NewParts do
        Found := Found or ((Other.Kind = Part.Kind) and (Other.Name = Part.Name));
      if not Found then
        Compare(PartTitle(Other), Other.Text, '');
    end;
    Compare(Tx('Response'), AOld.ResponseBody, ANew.ResponseBody);

    if Tree then
    begin
      if Count = 0 then
        FJsonView.AddNote(nil, Tx('Request and response are identical'));
      FJsonView.SetHeader(ANew.Method, ANew.Url, ANew.Status, Status,
        [AOld.TimeStr + '  ↔  ' + ANew.TimeStr, Duration, Format(Tx('%d differences'), [Count])],
        ANew.Error);
    end
    else
    begin
      Head := ANew.Method + ' ' + ANew.Url + sLineBreak +
        'Status: ' + Status + Tx('   Duration: ') + Duration + sLineBreak +
        Tx('Compared: ') + AOld.TimeStr + '  ↔  ' + ANew.TimeStr + '   ' +
        Format(Tx('%d differences'), [Count]) + sLineBreak;
      if Count = 0 then
        Head := Head + sLineBreak + Tx('Request and response are identical');
      mmDetail.Text := Head + SB.ToString;
    end;
  finally
    FJsonView.EndUpdate;
    SB.Free;
  end;
end;

procedure TBarutAliDiagToolForm.btnCurlClick(Sender: TObject);
var
  Entry: TBackendEntry;
begin
  Entry := SelectedBackend;
  if Entry = nil then
    Exit;
  Clipboard.AsText := CurlCommand(Entry.Method, Entry.Url, Entry.RequestBody);
  btnCurl.Caption := Tx('Copied');
  FCurlFlash := 2;
end;

{ Metin gorunumunde arar. AMove: bulunani secer. Sonuc eslesme sayisi; AIndex
  secili olanin sirasi, secili metin eslesme degilse 0. }
function TBarutAliDiagToolForm.FindInMemo(AForward, ACurrent, AMove: Boolean;
  out AIndex: Integer): Integer;
var
  Txt, Find: string;
  Hits: TArray<Integer>;
  P, i, Sel, Pick: Integer;
begin
  AIndex := 0;
  Result := 0;
  Find := AnsiUpperCase(edFind.Text);
  if Find = '' then
    Exit;
  Txt := AnsiUpperCase(mmDetail.Text);
  Hits := nil;
  P := Pos(Find, Txt);
  while P > 0 do
  begin
    Hits := Hits + [P - 1];
    P := Pos(Find, Txt, P + Length(Find));
  end;
  Result := Length(Hits);
  if Result = 0 then
    Exit;
  Sel := mmDetail.SelStart;
  if AMove then
  begin
    Pick := -1;
    if AForward then
    begin
      for i := 0 to High(Hits) do
        if (Hits[i] > Sel) or (ACurrent and (Hits[i] = Sel)) or
           ((Hits[i] = Sel) and (mmDetail.SelLength = 0)) then
        begin
          Pick := i;
          Break;
        end;
      if Pick < 0 then
        Pick := 0;
    end
    else
    begin
      for i := High(Hits) downto 0 do
        if Hits[i] < Sel then
        begin
          Pick := i;
          Break;
        end;
      if Pick < 0 then
        Pick := High(Hits);
    end;
    mmDetail.SelStart := Hits[Pick];
    mmDetail.SelLength := Length(Find);
    mmDetail.Perform(EM_SCROLLCARET, 0, 0);
    AIndex := Pick + 1;
  end
  else if mmDetail.SelLength = Length(Find) then
    for i := 0 to High(Hits) do
      if Hits[i] = Sel then
        AIndex := i + 1;
end;

procedure TBarutAliDiagToolForm.FindInDetail(AForward, ACurrent: Boolean);
var
  Index: Integer;
begin
  if chkTree.Checked then
  begin
    FJsonView.SearchText := Trim(edFind.Text);
    if FJsonView.SearchText <> '' then
      FJsonView.FindNext(AForward, ACurrent);
  end
  else
  begin
    mmDetail.HideSelection := False;
    FindInMemo(AForward, ACurrent, True, Index);
  end;
  ShowFindCount;
end;

procedure TBarutAliDiagToolForm.ShowFindCount;
var
  Count, Index: Integer;
begin
  if Trim(edFind.Text) = '' then
  begin
    lblFind.Caption := '';
    Exit;
  end;
  if chkTree.Checked then
  begin
    Count := FJsonView.MatchCount;
    Index := FJsonView.MatchIndex;
  end
  else
    Count := FindInMemo(True, True, False, Index);
  lblFind.Caption := Format('%d / %d', [Index, Count]);
end;

procedure TBarutAliDiagToolForm.edFindChange(Sender: TObject);
begin
  if not chkTree.Checked then
    mmDetail.SelLength := 0;
  FindInDetail(True, True);
end;

procedure TBarutAliDiagToolForm.edFindKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  case Key of
    VK_RETURN, VK_F3:
      FindInDetail(not (ssShift in Shift), False);
    VK_ESCAPE:
      edFind.Clear;
  else
    Exit;
  end;
  Key := 0;
end;

procedure TBarutAliDiagToolForm.edFindKeyPress(Sender: TObject; var Key: Char);
begin
  if CharInSet(Key, [#13, #27]) then
    Key := #0; // uyari sesi cikmasin
end;

{ Istegi, onay kutusuna gore metin ya da agac olarak gosterir }
procedure TBarutAliDiagToolForm.ShowBackendDetail(AEntry: TBackendEntry);
var
  SB: TStringBuilder;
  Info: TJsonInfo;
  Response, Status: string;
begin
  Response := PrettyJson(AEntry.ResponseBody, Info);
  Status := 'Status: ' + IntToStr(AEntry.Status) + Tx('   Duration: ') +
    IntToStr(AEntry.DurationMs) + ' ms';
  if AEntry.ResponseBody <> '' then
    Status := Status + Tx('   Response: ') + BodySummary(Info);
  if chkTree.Checked then
  begin
    FillDetailTree(AEntry, Info);
    Exit;
  end;
  SB := TStringBuilder.Create;
  try
    SB.Append(AEntry.Method).Append(' ').AppendLine(AEntry.Url);
    SB.AppendLine(Status);
    if AEntry.Error <> '' then
      SB.Append(Tx('Error: ')).AppendLine(AEntry.Error);
    SB.AppendLine('');
    SB.AppendLine(Tx('--- Request ---'));
    SB.AppendLine(PrettyRequest(AEntry.RequestBody));
    SB.AppendLine('');
    SB.AppendLine(Tx('--- Response ---'));
    SB.AppendLine(Response);
    mmDetail.Text := SB.ToString;
  finally
    SB.Free;
  end;
end;

procedure TBarutAliDiagToolForm.FillDetailTree(AEntry: TBackendEntry; const AInfo: TJsonInfo);
const
  MAX_LINES = 200;
var
  Row, Child: TJsonRow;
  Part: TRequestPart;
  Chips: TArray<string>;

  { JSON ise alt dugumleriyle, tek satirsa 'Baslik: deger', degilse satir satir }
  function AddBody(AParent: TJsonRow; const ATitle, AName, AText: string): TJsonRow;
  var
    Root: TJsonNode;
    Truncated: Boolean;
    Lines: TArray<string>;
    Title: string;
    i: Integer;
  begin
    Title := ATitle;
    if AName <> '' then
      Title := Title + ' ' + AName;
    Root := ParseJsonTree(AText, Truncated);
    if Root <> nil then
      try
        Result := FJsonView.AddJson(AParent, Title, Root);
        if Truncated then
          FJsonView.AddNote(Result, CutNote(AText));
        Exit;
      finally
        Root.Free;
      end;
    Lines := AText.Split([#13#10, #10]);
    if Length(Lines) <= 1 then
      Exit(FJsonView.AddText(AParent, ATitle, IfThen(AName <> '', AName + ' = ') + AText));
    Result := FJsonView.AddSection(AParent, Title);
    for i := 0 to Min(High(Lines), MAX_LINES - 1) do
      if Lines[i].Trim <> '' then
        FJsonView.AddText(Result, '', Lines[i]);
  end;

begin
  Chips := [Format('%d ms', [AEntry.DurationMs])];
  if AEntry.ResponseBody <> '' then
    Chips := Chips + [BodySummary(AInfo)];
  FJsonView.BeginUpdate;
  try
    FJsonView.Clear;
    FJsonView.SetHeader(AEntry.Method, AEntry.Url, AEntry.Status,
      IfThen(AEntry.Error <> '', Tx('ERROR'), IntToStr(AEntry.Status)), Chips, AEntry.Error);
    if AEntry.RequestBody.Trim <> '' then
    begin
      Row := FJsonView.AddSection(nil, Tx('Request'));
      for Part in SplitRequest(AEntry.RequestBody) do
        AddBody(Row, IfThen(Part.Title <> '', Part.Title, Tx('Body')), Part.Name, Part.Text);
      Row.ExpandAll;
    end;
    if AEntry.ResponseBody.Trim <> '' then
    begin
      // yanitin ilk iki duzeyi acik gelir; listedeki kayitlar kapalidir
      Row := AddBody(nil, Tx('Response'), '', AEntry.ResponseBody);
      Row.Expanded := True;
      for Child in Row.Items do
        Child.Expanded := True;
    end;
  finally
    FJsonView.EndUpdate;
  end;
end;

procedure TBarutAliDiagToolForm.chkTreeClick(Sender: TObject);
begin
  FJsonView.Visible := chkTree.Checked;
  mmDetail.Visible := not chkTree.Checked;
  SaveDetailTree(chkTree.Checked);
  mmDetail.Clear;
  FJsonView.Clear;
  ShowSelectedBackend;
  if edFind.Text <> '' then
    FindInDetail(True, True)
  else
    FJsonView.SearchText := '';
end;

{ Hatali satiri kirmizi, uyari satirini turuncu yazar }
procedure TBarutAliDiagToolForm.MarkRow(Sender: TCustomListView; AError,
  AWarning: Boolean);
begin
  if not (AError or AWarning) then
    Exit;
  // yazi rengi degisince liste satir zeminini Canvas'tan alir; verilmezse beyaz kalir
  Sender.Canvas.Brush.Color := FListBack;
  if AError then
    Sender.Canvas.Font.Color := $004050E0
  else
    Sender.Canvas.Font.Color := $000090E0;
end;

procedure TBarutAliDiagToolForm.lvBackendCustomDrawItem(Sender: TCustomListView;
  Item: TListItem; State: TCustomDrawState; var DefaultDraw: Boolean);
begin
  DefaultDraw := True;
  if Item.Data <> nil then
    MarkRow(Sender, TBackendEntry(Item.Data).IsError,
      TBackendEntry(Item.Data).IsSlow);
end;

{ ---- SQL ---- }

procedure TBarutAliDiagToolForm.AddSqlEntry(AEntry: TSqlEntry);
var
  Key: string;
  R: TSqlRepeat;
  Last: TListItem;
begin
  AEntry.Tick := GetTickCount64;
  Inc(FSqlCount);
  if AEntry.IsError then
    Inc(FSqlErrors);
  if AEntry.DurationMs > 0 then
    FSqlMs := FSqlMs + AEntry.DurationMs;

  Key := AEntry.Source + '|' + FlatSql(AEntry.Sql, False);
  if not FSqlRepeats.TryGetValue(Key, R) or
     (GetTickCount64 - R.LastTick > REPEAT_WINDOW_MS) then
    R.Count := 0;
  Inc(R.Count);
  R.LastTick := GetTickCount64;
  if FSqlRepeats.Count > 2000 then
    FSqlRepeats.Clear;
  FSqlRepeats.AddOrSetValue(Key, R);
  AEntry.RepeatNo := R.Count;
  if AEntry.IsError then
    MarkIssue(True, Tx('SQL error: ') + Copy(FlatSql(AEntry.Sql, True), 1, 120))
  else if AEntry.IsSlow then
    MarkIssue(False, Format('SQL %.0f ms: %s', [AEntry.DurationMs,
      Copy(FlatSql(AEntry.Sql, True), 1, 120)]))
  else if AEntry.RepeatNo = REPEAT_LIMIT then
    MarkIssue(False, Format('SQL ×%d: %s', [REPEAT_LIMIT,
      Copy(FlatSql(AEntry.Sql, True), 1, 120)]));

  FSql.Add(AEntry); // sahiplik listede
  if not FPaused and SqlVisible(AEntry) then
    ShowSqlEntry(AEntry);
  if FSql.Count > MAX_ROWS then
  begin
    // en eski kayit listede gorunuyorsa en alttadir; kayittan once satir silinir
    if lvSql.Items.Count > 0 then
    begin
      Last := lvSql.Items[lvSql.Items.Count - 1];
      if Last.Data = FSql[0] then
        Last.Delete;
    end;
    FSql.Delete(0);
  end;

  if AEntry.RepeatNo = REPEAT_LIMIT then
    AddEvent(EVENT_REPEAT, Format('%s: %s',
      [AEntry.Source, Copy(FlatSql(AEntry.Sql, True), 1, 200)]));
end;

function DurationText(AMs: Double): string;
begin
  if AMs < 0 then
    Result := '-'
  else if AMs < 10 then
    Result := FormatFloat('0.0', AMs)
  else
    Result := FormatFloat('0', AMs);
end;

function RowsText(ARows: Integer): string;
begin
  if ARows < 0 then
    Result := '-'
  else
    Result := IntToStr(ARows);
end;

procedure TBarutAliDiagToolForm.ShowSqlEntry(AEntry: TSqlEntry);
var
  Item: TListItem;
begin
  Item := lvSql.Items.Insert(0);
  Item.Data := AEntry;
  Item.Caption := AEntry.TimeStr;
  if AEntry.IsError then
    Item.SubItems.Add(Tx('ERROR'))
  else
    Item.SubItems.Add(DurationText(AEntry.DurationMs));
  Item.SubItems.Add(RowsText(AEntry.Rows));
  if AEntry.IsRepeated then
    Item.SubItems.Add('×' + IntToStr(AEntry.RepeatNo))
  else
    Item.SubItems.Add('');
  // liste satiri en cok 259 karakter gosterir
  Item.SubItems.Add(Copy(FlatSql(AEntry.Sql, True), 1, 250));
  Item.SubItems.Add(AEntry.Source);
end;

procedure TBarutAliDiagToolForm.lvSqlSelectItem(Sender: TObject; Item: TListItem;
  Selected: Boolean);
var
  E: TSqlEntry;
  SB: TStringBuilder;
begin
  if not Selected or (Item = nil) or (Item.Data = nil) then
    Exit;
  E := TSqlEntry(Item.Data);
  SB := TStringBuilder.Create;
  try
    SB.Append(E.Source).Append(Tx('   Duration: ')).Append(DurationText(E.DurationMs))
      .Append(Tx(' ms   Rows: ')).AppendLine(RowsText(E.Rows));
    if E.IsRepeated then
      SB.Append(Tx('Ran ')).Append(E.RepeatNo)
        .AppendLine(Tx(' times in a row; the query may be inside a loop.'));
    if E.Error <> '' then
      SB.Append(Tx('Error: ')).AppendLine(E.Error);
    SB.AppendLine('');
    SB.AppendLine(AdjustLineBreaks(E.Sql));
    if E.Params <> '' then
    begin
      SB.AppendLine('');
      SB.AppendLine(Tx('--- Parameters ---'));
      SB.AppendLine(AdjustLineBreaks(E.Params));
    end;
    mmSql.Text := SB.ToString;
  finally
    SB.Free;
  end;
end;

procedure TBarutAliDiagToolForm.lvSqlCustomDrawItem(Sender: TCustomListView;
  Item: TListItem; State: TCustomDrawState; var DefaultDraw: Boolean);
begin
  DefaultDraw := True;
  if Item.Data <> nil then
    MarkRow(Sender, TSqlEntry(Item.Data).IsError,
      TSqlEntry(Item.Data).IsSlow or TSqlEntry(Item.Data).IsRepeated);
end;

{ ---- Donma ---- }

procedure TBarutAliDiagToolForm.StopFreezeWatch;
begin
  FreeAndNil(FFreeze);
  FFreezeShown := False;
end;

{ Durma anini kaydeder. Bu ani iceren sureler donma sayilmaz. }
procedure TBarutAliDiagToolForm.CheckDebuggerStop;
var
  DebugSvc: IOTADebuggerServices;
  Proc: IOTAProcess;
  Stopped: Boolean;
begin
  if not Supports(BorlandIDEServices, IOTADebuggerServices, DebugSvc) then
    Exit;
  try
    Proc := DebugSvc.CurrentProcess;
    // surecin bitmesi durus degildir; donmusken kapanan program kaydedilmeli
    Stopped := (Proc <> nil) and (Proc.ProcessState in [psStopping, psStopped,
      psFault, psResFault, psException]);
    if Stopped then
      FLastStop := GetTickCount64;
    // durma suresi profile de girmesin
    if FProfiler <> nil then
      FProfiler.DebugStop := Stopped;
  except
    // surec henuz hazir degil
  end;
end;

procedure TBarutAliDiagToolForm.FreezeTick(Sender: TObject);
var
  T, Start: UInt64;
begin
  CheckError;
  CheckHeap;
  CheckHolders;
  CheckCreators;
  if FProfiler <> nil then
    CheckDebuggerStop; // devam ettigi bildirilmezse profil durmus sanmasin
  if FFreeze = nil then
    Exit;
  T := GetTickCount64;
  { IDE'nin kendisi takildiysa debug olaylari islenmemis, program da bu yuzden
    beklemis olabilir }
  if T - FLastPoll > 200 then
  begin
    var Stall: TStall;
    Stall.StartTick := FLastPoll;
    Stall.EndTick := T;
    FStalls := FStalls + [Stall];
    if Length(FStalls) > 100 then
      Delete(FStalls, 0, 50);
  end;
  FLastPoll := T;
  CheckDebuggerStop;
  ReportFreezes(False);
  ResolveJobs(False);

  Start := FFreeze.CurrentStart;
  if (Start <> 0) and (FLastStop < Start) and (T >= Start + UInt64(FFreezeLimit)) then
  begin
    FFreezeShown := True;
    lblStatus.Caption := Format(Tx('Not responding (%.1f s): %s'),
      [(T - Start) / 1000, FSampler.ExeName]);
  end
  else if FFreezeShown then
  begin
    FFreezeShown := False;
    ShowWatching;
  end;
end;

{ Biten donmalari yazar. Donmaya yol acan istegin kaydi biraz sonra gelebilir;
  AAll False ise bunun icin kisa sure beklenir. }
procedure TBarutAliDiagToolForm.ReportFreezes(AAll: Boolean);
var
  F: TFreeze;
  T: UInt64;
  EndTime: TDateTime;
  Detail: string;
  Facts: TFreezeFacts;
  E: TEventEntry;
begin
  if FFreeze = nil then
    Exit;
  FFreezes.AddRange(FFreeze.TakeDone);
  T := GetTickCount64;
  while (FFreezes.Count > 0) and (AAll or (T >= FFreezes[0].EndTick + 400)) do
  begin
    F := FFreezes[0];
    FFreezes.Delete(0);
    if FLastStop >= F.StartTick then
      Continue; // breakpoint, adimlama veya exception durusu
    if not F.Closed and (F.DurationMs - StallMs(F) < FFreezeLimit) then
      Continue;
    Inc(FFreezeCount);
    Inc(FFreezeMs, F.DurationMs);
    Detail := FreezeDetail(F, Facts);
    AddEvent(EVENT_FREEZE, Detail, F.DurationMs);
    E := FEvents.Last;
    E.Facts := Facts;
    FEvents[FEvents.Count - 1] := E;
    if F.Samples <> nil then
      FHotJobs.Add(THotJob.Create(F, FEventId));
    EndTime := Now - (T - F.EndTick) / MSecsPerDay;
    FCpuGraph.MarkFreeze(EndTime - F.DurationMs / MSecsPerDay, EndTime);
    FMemGraph.MarkFreeze(EndTime - F.DurationMs / MSecsPerDay, EndTime);
  end;
end;

function TBarutAliDiagToolForm.FreezeDetail(const AFreeze: TFreeze;
  out AFacts: TFreezeFacts): string;

  function Overlaps(ATick: UInt64; ADuration: Double): Boolean;
  begin
    Result := (ADuration > 0) and (ATick >= AFreeze.StartTick) and
      (ATick - Min(ADuration, ATick) <= AFreeze.EndTick);
  end;

var
  i, N: Integer;
  Http: TBackendEntry;
  Q: TSqlEntry;
begin
  AFacts := Default(TFreezeFacts);
  AFacts.Cpu := AFreeze.CpuPercent;
  AFacts.Closed := AFreeze.Closed;
  Result := FreezeText(AFreeze.DurationMs);
  if AFacts.State <> '' then
    Result := Result + ', ' + AFacts.State;
  if not AFacts.Closed and (AFacts.Cpu >= 0) then
    Result := Result + Format(Tx(' (CPU %d%%)'), [AFacts.Cpu]);

  N := 0;
  Http := nil;
  for i := FBackend.Count - 1 downto 0 do
  begin
    if FBackend[i].Tick < AFreeze.StartTick then
      Break;
    if Overlaps(FBackend[i].Tick, FBackend[i].DurationMs) then
    begin
      Inc(N);
      if (Http = nil) or (FBackend[i].DurationMs > Http.DurationMs) then
        Http := FBackend[i];
    end;
  end;
  if Http <> nil then
  begin
    AFacts.HttpCount := N;
    AFacts.HttpMs := Http.DurationMs;
    AFacts.Http := Http.Method + ' ' + Http.Url;
    Result := Result + Format(Tx('; meanwhile %d HTTP requests, longest %d ms: %s'),
      [N, AFacts.HttpMs, AFacts.Http]);
  end;

  N := 0;
  Q := nil;
  for i := FSql.Count - 1 downto 0 do
  begin
    if FSql[i].Tick < AFreeze.StartTick then
      Break;
    if Overlaps(FSql[i].Tick, FSql[i].DurationMs) then
    begin
      Inc(N);
      if (Q = nil) or (FSql[i].DurationMs > Q.DurationMs) then
        Q := FSql[i];
    end;
  end;
  if Q <> nil then
  begin
    AFacts.SqlCount := N;
    AFacts.SqlMs := Round(Q.DurationMs);
    AFacts.Sql := Copy(FlatSql(Q.Sql, False), 1, 120);
    Result := Result + Format(Tx('; %d queries, longest %d ms: %s'), [N, AFacts.SqlMs, AFacts.Sql]);
  end;
end;

{ Bekleyen donmalarin kod satirlarini bulur. AAll: surec bitti; beklemeden,
  o ana kadar cevrilen adreslerle bitirilir }
function TBarutAliDiagToolForm.ProfileBusy(out APercent: Integer): Boolean;
var
  J: THotJob;
begin
  APercent := 0;
  for J in FHotJobs do
    if J.EventId < 0 then
    begin
      APercent := J.Percent;
      Exit(True);
    end;
  Result := False;
end;

{ Profil satirlari bulunurken hata ayiklayiciya surekli adres sorulur. O sirada
  yeni olcum baslatmak ("Debug kernel is not responding") IDE'yi kilitleyebiliyor;
  is bitene kadar panel ortulur ve hicbir seye tiklanamaz. }
procedure TBarutAliDiagToolForm.UpdateBusy;
var
  Busy: Boolean;
  Pct: Integer;
begin
  Busy := ProfileBusy(Pct);
  if not Busy then
  begin
    if (FBusyPanel <> nil) and FBusyPanel.Visible then
    begin
      FBusyPanel.Visible := False;
      FBusyPanel.SetRunning(False);
      pnlTools.Enabled := True;
      pcTabs.Enabled := True;
    end;
    Exit;
  end;
  if FBusyPanel = nil then
  begin
    FBusyPanel := TDiagBusy.Create(Self);
    FBusyPanel.Visible := False;
    FBusyPanel.Parent := Self;
    FBusyPanel.Palette := FStrip.Palette;
    FBusyPanel.Title := Tx('Finding lines…');
    FBusyPanel.Note := Tx('The panel is locked until this finishes; a new measurement cannot start.');
    FBusyPanel.PercentFormat := Tx('%d%%');
  end;
  FBusyPanel.Percent := Pct;
  if not FBusyPanel.Visible then
  begin
    FBusyPanel.SetBounds(0, 0, ClientWidth, ClientHeight);
    FBusyPanel.Anchors := [akLeft, akTop, akRight, akBottom];
    pnlTools.Enabled := False; // klavye kisayollari da gecmesin
    pcTabs.Enabled := False;
    FBusyPanel.SetRunning(True);
    FBusyPanel.Visible := True;
    FBusyPanel.BringToFront;
  end;
end;

procedure TBarutAliDiagToolForm.ResolveJobs(AAll: Boolean);
var
  J: THotJob;
begin
  { Olcum surerken ana is parcacigi saniyede 100 kez durdurulup yigini okunur.
    Ayni anda hata ayiklayiciya adres sorulursa cekirdek yanit vermez oluyor
    ("Debug kernel is not responding"): bekleyen isler olcum bitince cevrilir. }
  if not AAll and (FProfiler <> nil) then
    Exit;
  while FHotJobs.Count > 0 do
  begin
    J := FHotJobs[0];
    // profilde adres coktur; IDE'yi biraz daha uzun mesgul etmek toplam beklemeyi kisaltir
    if not AAll and not FHotspots.Resolve(FSampler.Pid, J, IfThen(J.EventId < 0, 40, 25)) then
    begin
      UpdateBusy; // yuzde ilerler
      Exit;
    end;
    if J.EventId < 0 then
      ResolveProfile(-J.EventId)
    else
      SetEventLines(J.EventId, FHotspots.Analyze(J.Freeze));
    FHotJobs.Delete(0);
    if not AAll then
      Break;
  end;
  UpdateBusy;
end;

procedure TBarutAliDiagToolForm.SetEventLines(AEventId: Integer;
  const ALines: THotLines);
var
  i, Main: Integer;
  E: TEventEntry;
  Item: TListItem;
begin
  i := FindEvent(AEventId);
  if (i < 0) or (ALines = nil) then
    Exit;
  E := FEvents[i];
  E.Lines := ALines;
  Main := MainLine(ALines, E.Ms);
  if Main >= 0 then
    E.Detail := TrimRight(Format(Tx('%s; most time at line %s (%d%%) %s'), [E.Detail,
      ALines[Main].Location, Min(100, ALines[Main].Ms * 100 div E.Ms),
      ALines[Main].Routine]));
  FEvents[i] := E;
  for Item in lvEvents.Items do
    if Integer(NativeInt(Item.Data)) = AEventId then
    begin
      Item.SubItems[1] := E.Detail;
      if Item.Selected then
        ShowHotLines(AEventId);
      Break;
    end;
end;

{ Donma suresince Delphi'nin kendisinin takildigi sure. O sirada debug olaylari
  islenmez, program da bu yuzden beklemis olabilir. }
function TBarutAliDiagToolForm.StallMs(const AFreeze: TFreeze): Integer;
var
  S: TStall;
  A, B: UInt64;
begin
  Result := 0;
  for S in FStalls do
  begin
    A := Max(S.StartTick, AFreeze.StartTick);
    B := Min(S.EndTick, AFreeze.EndTick);
    if B > A then
      Inc(Result, Integer(B - A));
  end;
end;

procedure TBarutAliDiagToolForm.SetFreezeLimit(AValue: Integer);
var
  i: Integer;
begin
  FFreezeLimit := AValue;
  if FFreeze <> nil then
    FFreeze.Limit := AValue;
  for i := 0 to High(FREEZE_LIMITS) do
    if FREEZE_LIMITS[i] = AValue then
      cbFreeze.ItemIndex := i;
  UpdateLegendHint;
end;

procedure TBarutAliDiagToolForm.cbFreezeChange(Sender: TObject);
begin
  if cbFreeze.ItemIndex < 0 then
    Exit;
  SetFreezeLimit(FREEZE_LIMITS[cbFreeze.ItemIndex]);
  SaveFreezeLimit(FFreezeLimit);
end;

procedure TBarutAliDiagToolForm.LoadSlowLimits;
var
  Limit: Integer;
begin
  cbSlow.Items.Clear;
  for Limit in SLOW_LIMITS do
    if Limit < 1000 then
      cbSlow.Items.Add(Format(Tx('Slow: %d ms'), [Limit]))
    else
      cbSlow.Items.Add(Format(Tx('Slow: %d s'), [Limit div 1000]));
  GSlowRequestMs := SavedSlowLimit('SlowRequestMs', SLOW_REQUEST_MS);
  GSlowSqlMs := SavedSlowLimit('SlowSqlMs', SLOW_SQL_MS);
end;

{ Kutu, acik sekmenin sinirini gosterir: Backend'de istek, SQL'de sorgu }
procedure TBarutAliDiagToolForm.ShowSlowLimit;
var
  Limit, i: Integer;
begin
  if pcTabs.ActivePage = tsSql then
    Limit := GSlowSqlMs
  else
    Limit := GSlowRequestMs;
  for i := 0 to High(SLOW_LIMITS) do
    if SLOW_LIMITS[i] = Limit then
      cbSlow.ItemIndex := i;
end;

procedure TBarutAliDiagToolForm.cbSlowChange(Sender: TObject);
begin
  if cbSlow.ItemIndex < 0 then
    Exit;
  if pcTabs.ActivePage = tsSql then
  begin
    GSlowSqlMs := SLOW_LIMITS[cbSlow.ItemIndex];
    SaveSlowLimit('SlowSqlMs', GSlowSqlMs);
  end
  else
  begin
    GSlowRequestMs := SLOW_LIMITS[cbSlow.ItemIndex];
    SaveSlowLimit('SlowRequestMs', GSlowRequestMs);
  end;
  // listedeki renkler, "yalniz yavas" filtresi ve cizelge yeni sinira gore
  UpdateLegendHint;
  RebuildLists;
  RefreshTimeline;
end;

procedure TBarutAliDiagToolForm.UpdateLegendHint;
begin
  FLegend.Hint := Format(
    Tx('Orange dot: HTTP request of %d ms or more, query of %d ms or more, or a query run %d times in a row'#13#10) +
    Tx('Red dot: failed HTTP request, failed query or an exception Delphi stopped on'#13#10) +
    Tx('Red band: the program did not respond for more than %d ms'#13#10) +
    Tx('Orange line: start of a measurement, dashed: its end (measurement number on top)'#13#10) +
    Tx('Red GDI/USER count: close to the Windows limit of 10000'#13#10) +
    Tx('In the lists an orange row is slow, repeated or a freeze; a red row is an error'),
    [GSlowRequestMs, GSlowSqlMs, REPEAT_LIMIT, FFreezeLimit]);
end;

{ ---- Donma satirlari ---- }

function TBarutAliDiagToolForm.FindEvent(AId: Integer): Integer;
var
  i: Integer;
begin
  for i := FEvents.Count - 1 downto 0 do
    if FEvents[i].Id = AId then
      Exit(i);
  Result := -1;
end;

{ Olayin satirlarini alttaki listeye yazar; satiri yoksa liste gizlenir }
procedure TBarutAliDiagToolForm.ShowHotLines(AEventId: Integer);
var
  i: Integer;
  E: TEventEntry;
  L: THotLine;
  Item: TListItem;
  Show: Boolean;
begin
  if (AEventId <> 0) and (AEventId = FHotEvent) then
    Exit;
  FHotEvent := 0;
  i := -1;
  if AEventId <> 0 then
    i := FindEvent(AEventId);
  Show := (i >= 0) and (FEvents[i].Lines <> nil);
  lvHot.Items.BeginUpdate;
  try
    lvHot.Items.Clear;
    if Show then
    begin
      E := FEvents[i];
      FHotEvent := AEventId;
      for L in E.Lines do
      begin
        Item := lvHot.Items.Add;
        Item.Caption := IntToStr(L.Ms);
        Item.SubItems.Add(Format(Tx('%d%%'), [Min(100, L.Ms * 100 div Max(1, E.Ms))]));
        Item.SubItems.Add(StringOfChar(' ', L.Depth * 3) + L.Location);
        Item.SubItems.Add(L.Routine);
        Item.SubItems.Add(L.Inside);
      end;
    end;
  finally
    lvHot.Items.EndUpdate;
  end;
  if lvHot.Visible <> Show then
  begin
    if Show then // kisa panelde olay listesini ezmesin
      lvHot.Height := Min(lvHot.Height, tsEvents.ClientHeight div 2);
    lvHot.Visible := Show;
    splHot.Visible := Show;
    if Show then
      splHot.Top := lvHot.Top - splHot.Height; // ayirici listenin ustunde kalsin
  end;
end;

procedure TBarutAliDiagToolForm.lvEventsSelectItem(Sender: TObject;
  Item: TListItem; Selected: Boolean);
begin
  if Selected and (Item <> nil) then
    ShowHotLines(Integer(NativeInt(Item.Data)));
end;

procedure TBarutAliDiagToolForm.lvEventsDblClick(Sender: TObject);
var
  i, Main: Integer;
begin
  if lvEvents.Selected = nil then
    Exit;
  i := FindEvent(Integer(NativeInt(lvEvents.Selected.Data)));
  if (i < 0) or (FEvents[i].Lines = nil) then
    Exit;
  Main := Max(0, MainLine(FEvents[i].Lines, FEvents[i].Ms));
  OpenSource(FEvents[i].Lines[Main].FileName, FEvents[i].Lines[Main].Line);
end;

procedure TBarutAliDiagToolForm.lvHotDblClick(Sender: TObject);
var
  i, N: Integer;
begin
  if lvHot.Selected = nil then
    Exit;
  N := lvHot.Selected.Index;
  i := FindEvent(FHotEvent);
  if (i >= 0) and (N < Length(FEvents[i].Lines)) then
    OpenSource(FEvents[i].Lines[N].FileName, FEvents[i].Lines[N].Line);
end;

procedure TBarutAliDiagToolForm.lvEventsCustomDrawItem(Sender: TCustomListView;
  Item: TListItem; State: TCustomDrawState; var DefaultDraw: Boolean);
begin
  DefaultDraw := True;
  if Item.SubItems.Count > 0 then
    MarkRow(Sender, Item.SubItems[0] = EVENT_ERROR,
      Item.SubItems[0] = EVENT_FREEZE);
end;

{ ---- Hatalar ---- }

procedure TBarutAliDiagToolForm.CheckError;
var
  E: TCaughtError;
begin
  if (FCatcher <> nil) and FCatcher.Poll(E) then
    AddError(E);
end;

function OneLine(const AText: string): string;
begin
  Result := Trim(StringReplace(StringReplace(AText, #13, '', [rfReplaceAll]),
    #10, ' ', [rfReplaceAll]));
end;

procedure TBarutAliDiagToolForm.AddError(const AError: TCaughtError);
var
  i: Integer;
  E: TErrorEntry;
  Where: string;
begin
  E := nil;
  for i := FErrors.Count - 1 downto 0 do
    if (FErrors[i].Error.ErrorClass = AError.ErrorClass) and
       (FErrors[i].Error.Message = AError.Message) and
       (FErrors[i].Error.Location = AError.Location) then
    begin
      E := FErrors.ExtractAt(i);
      Break;
    end;
  if E = nil then
    E := TErrorEntry.Create;
  E.Error := AError;
  E.LastTime := FormatDateTime('hh:nn:ss', Now);
  Inc(E.Count);
  FErrors.Add(E);

  Where := AError.Location;
  if Where <> '' then
    Where := ' (' + Where + ')';
  AddEvent(EVENT_ERROR, AError.ErrorClass + ': ' + OneLine(AError.Message) + Where);
  MarkIssue(True, AError.ErrorClass + Where + ': ' + OneLine(AError.Message));
  if not FPaused then
    RebuildErrors;
  if FErrors.Count > MAX_ROWS then
  begin
    lvErrors.Items.Clear; // Item.Data silinen kaydi gostermesin
    FErrors.Delete(0);
    RebuildErrors;
  end;
end;

{ Tekrarlayan hata basa tasindigi icin liste her seferinde yeniden kurulur }
procedure TBarutAliDiagToolForm.RebuildErrors;
var
  i: Integer;
  E, Selected: TErrorEntry;
  Item: TListItem;
begin
  Selected := nil;
  if lvErrors.Selected <> nil then
    Selected := TErrorEntry(lvErrors.Selected.Data);
  lvErrors.Items.BeginUpdate;
  try
    lvErrors.Items.Clear;
    for i := FErrors.Count - 1 downto 0 do
    begin
      E := FErrors[i];
      if not E.Matches(Trim(edFilter.Text)) then
        Continue;
      Item := lvErrors.Items.Add;
      Item.Data := E;
      Item.Caption := E.LastTime;
      Item.SubItems.Add(IntToStr(E.Count));
      Item.SubItems.Add(E.Error.ErrorClass);
      Item.SubItems.Add(E.Error.Location);
      Item.SubItems.Add(OneLine(E.Error.Message));
      if E = Selected then
        Item.Selected := True;
    end;
  finally
    lvErrors.Items.EndUpdate;
  end;
  if FErrors.Count > 0 then
    tsErrors.Caption := Format(Tx('Errors (%d)'), [FErrors.Count])
  else
    tsErrors.Caption := Tx('Errors');
end;

procedure TBarutAliDiagToolForm.lvErrorsSelectItem(Sender: TObject;
  Item: TListItem; Selected: Boolean);
var
  E: TErrorEntry;
  F: TStackFrame;
  SB: TStringBuilder;
begin
  if not Selected or (Item = nil) or (Item.Data = nil) then
    Exit;
  E := TErrorEntry(Item.Data);
  SB := TStringBuilder.Create;
  try
    SB.AppendLine(E.Error.ErrorClass);
    SB.AppendLine(E.Error.Message);
    SB.AppendLine(Format(Tx('Times: %d   Thread: %u'), [E.Count, E.Error.ThreadId]));
    SB.AppendLine('');
    SB.AppendLine(Tx('--- Call stack ---'));
    for F in E.Error.Frames do
      if F.FileName <> '' then
        SB.AppendLine(Format('%s  %s:%d', [F.Name, ExtractFileName(F.FileName), F.Line]))
      else
        SB.AppendLine(F.Name);
    mmErrors.Text := SB.ToString;
  finally
    SB.Free;
  end;
end;

procedure TBarutAliDiagToolForm.lvErrorsDblClick(Sender: TObject);
var
  E: TErrorEntry;
begin
  if (lvErrors.Selected = nil) or (lvErrors.Selected.Data = nil) then
    Exit;
  E := TErrorEntry(lvErrors.Selected.Data);
  if E.Error.Source >= 0 then
    OpenSource(E.Error.Frames[E.Error.Source].FileName,
      E.Error.Frames[E.Error.Source].Line);
end;

procedure TBarutAliDiagToolForm.OpenSource(const AFileName: string; ALine: Integer);
var
  Actions: IOTAActionServices;
  Modules: IOTAModuleServices;
  Module: IOTAModule;
  Source: IOTASourceEditor;
  View: IOTAEditView;
  Pos: TOTAEditPos;
  i: Integer;
begin
  if not FileExists(AFileName) or
     not Supports(BorlandIDEServices, IOTAModuleServices, Modules) then
    Exit;
  { Acik birim yeniden acilmaz: OpenFile, formu olan birimde kod ile tasarim
    arasinda gecis yapar }
  Module := Modules.FindModule(AFileName);
  if Module = nil then
  begin
    if not Supports(BorlandIDEServices, IOTAActionServices, Actions) or
       not Actions.OpenFile(AFileName) then
      Exit;
    Module := Modules.FindModule(AFileName);
    if Module = nil then
      Exit;
  end;
  Source := nil;
  for i := 0 to Module.ModuleFileCount - 1 do
    if Supports(Module.ModuleFileEditors[i], IOTASourceEditor, Source) and
       SameFileName(Source.FileName, AFileName) then
      Break
    else
      Source := nil;
  if Source = nil then
    Exit;
  Source.Show; // tasarim ekrani acik olsa da kod ekranina gecer
  if Source.EditViewCount = 0 then
    Exit;
  View := Source.EditViews[0];
  Pos.Line := ALine;
  Pos.Col := 1;
  View.CursorPos := Pos;
  View.MoveViewToCursor;
  View.Paint;
end;

{ ---- Sorgu kanali (MCP sunucusu) ---- }

{ Bir satir JSON soru alir, bir satir JSON yanit verir. Hata olursa
  yanit 'error' alanini tasir. }
function TBarutAliDiagToolForm.HandleQuery(const ALine: string): string;
var
  Value: TJSONValue;
  Reply: TJSONObject;
begin
  Reply := TJSONObject.Create;
  try
    Value := nil;
    try
      try
        Value := TJSONObject.ParseJSONValue(ALine);
        if not (Value is TJSONObject) then
          raise Exception.Create('The request is not a JSON object');
        RunQuery(Value.GetValue<string>('cmd', ''), TJSONObject(Value), Reply);
      finally
        Value.Free;
      end;
    except
      on E: Exception do
      begin
        Reply.Free;
        Reply := TJSONObject.Create;
        Reply.AddPair('error', E.Message);
      end;
    end;
    Result := Reply.ToJSON;
  finally
    Reply.Free;
  end;
end;

procedure TBarutAliDiagToolForm.RunQuery(const ACmd: string; AQuery, AReply: TJSONObject);
var
  Limit, Id, MaxChars: Integer;
  Filter: string;
  Issues: Boolean;

  function Num(AValue: Double; ADigits: Integer = 1): TJSONNumber;
  begin
    Result := TJSONNumber.Create(RoundTo(AValue, -ADigits));
  end;

  function Cut(const S: string; AMax: Integer): string;
  begin
    if Length(S) > AMax then
      Result := Copy(S, 1, AMax) + Format(' ... (%d of %d characters)', [AMax, Length(S)])
    else
      Result := S;
  end;

  procedure NeedProcess;
  begin
    if FSampler.Pid = 0 then
      raise Exception.Create('No process is monitored. Start debugging the program in this IDE first.');
  end;

  procedure Status;
  var
    O: TJSONObject;
  begin
    AReply.AddPair('ide_pid', TJSONNumber.Create(GetCurrentProcessId));
    AReply.AddPair('watching', TJSONBool.Create(FSampler.Pid <> 0));
    AReply.AddPair('pid', TJSONNumber.Create(FSampler.Pid));
    AReply.AddPair('exe', FReportExe);
    AReply.AddPair('status_line', lblStatus.Caption);
    AReply.AddPair('paused', TJSONBool.Create(FPaused));
    AReply.AddPair('measuring', TJSONBool.Create(FMeasure.Active));
    AReply.AddPair('measurements', TJSONNumber.Create(FMeasures.Count));
    if FHaveLast then
    begin
      O := TJSONObject.Create;
      O.AddPair('cpu_percent', Num(FLast.CpuPercent));
      O.AddPair('private_mb', Num(FLast.PrivateMB));
      O.AddPair('working_set_mb', Num(FLast.WorkingSetMB));
      O.AddPair('handles', TJSONNumber.Create(FLast.Handles));
      O.AddPair('gdi', TJSONNumber.Create(FLast.GdiObjects));
      O.AddPair('user', TJSONNumber.Create(FLast.UserObjects));
      O.AddPair('threads', TJSONNumber.Create(FLast.Threads));
      AReply.AddPair('sample', O);
    end;
    // sayaclar son Temizle'den beri; listeler en fazla son 500 kaydi tutar
    O := TJSONObject.Create;
    O.AddPair('http_requests', TJSONNumber.Create(FHttpCount));
    O.AddPair('http_errors', TJSONNumber.Create(FHttpErrors));
    O.AddPair('http_ms', TJSONNumber.Create(FHttpMs));
    O.AddPair('sql_queries', TJSONNumber.Create(FSqlCount));
    O.AddPair('sql_errors', TJSONNumber.Create(FSqlErrors));
    O.AddPair('sql_ms', Num(FSqlMs));
    O.AddPair('freezes', TJSONNumber.Create(FFreezeCount));
    O.AddPair('freeze_ms', TJSONNumber.Create(FFreezeMs));
    O.AddPair('exceptions', TJSONNumber.Create(FErrors.Count));
    O.AddPair('events', TJSONNumber.Create(FEvents.Count));
    AReply.AddPair('totals', O);
    O := TJSONObject.Create;
    O.AddPair('slow_request_ms', TJSONNumber.Create(GSlowRequestMs));
    O.AddPair('slow_query_ms', TJSONNumber.Create(GSlowSqlMs));
    O.AddPair('freeze_ms', TJSONNumber.Create(FFreezeLimit));
    AReply.AddPair('limits', O);
    O := TJSONObject.Create;
    O.AddPair('enabled', TJSONBool.Create(FProfileOn));
    O.AddPair('interval_ms', TJSONNumber.Create(FProfileInterval));
    O.AddPair('other_threads', TJSONBool.Create(FProfileThreads));
    AReply.AddPair('profile_settings', O);
    AReply.AddPair('counting_objects', TJSONBool.Create(FHeapJob <> nil));
    AReply.AddPair('object_counts', TJSONNumber.Create(Length(FHeapCounts)));
    AReply.AddPair('shared_channel_in_other_ide',
      TJSONBool.Create(FPipeServer.SharedElsewhere));
  end;

  procedure Requests;
  var
    Arr: TJSONArray;
    O: TJSONObject;
    E: TBackendEntry;
    i: Integer;
  begin
    Arr := TJSONArray.Create;
    AReply.AddPair('requests', Arr);
    for i := FBackend.Count - 1 downto 0 do
    begin
      E := FBackend[i];
      if (Issues and not (E.IsError or E.IsSlow)) or not E.Matches(Filter) then
        Continue;
      if Arr.Count >= Limit then
        Break;
      O := TJSONObject.Create;
      O.AddPair('id', TJSONNumber.Create(E.Id));
      O.AddPair('time', E.TimeStr);
      O.AddPair('method', E.Method);
      O.AddPair('url', E.Url);
      O.AddPair('status', TJSONNumber.Create(E.Status));
      O.AddPair('ms', TJSONNumber.Create(E.DurationMs));
      if E.Error <> '' then
        O.AddPair('error', E.Error);
      if E.IsSlow then
        O.AddPair('slow', TJSONBool.Create(True));
      O.AddPair('request_chars', TJSONNumber.Create(Length(E.RequestBody)));
      O.AddPair('response_chars', TJSONNumber.Create(Length(E.ResponseBody)));
      // ajan govdeyi kirptiysa tam uzunluk
      if FullLength(E.RequestBody) > 0 then
        O.AddPair('request_full_chars', TJSONNumber.Create(FullLength(E.RequestBody)));
      if FullLength(E.ResponseBody) > 0 then
        O.AddPair('response_full_chars', TJSONNumber.Create(FullLength(E.ResponseBody)));
      Arr.Add(O);
    end;
    AReply.AddPair('listed', TJSONNumber.Create(FBackend.Count));
  end;

  procedure Request;
  var
    E: TBackendEntry;
  begin
    for E in FBackend do
      if E.Id = Id then
      begin
        AReply.AddPair('id', TJSONNumber.Create(E.Id));
        AReply.AddPair('time', E.TimeStr);
        AReply.AddPair('method', E.Method);
        AReply.AddPair('url', E.Url);
        AReply.AddPair('status', TJSONNumber.Create(E.Status));
        AReply.AddPair('ms', TJSONNumber.Create(E.DurationMs));
        AReply.AddPair('error', E.Error);
        AReply.AddPair('request', Cut(E.RequestBody, MaxChars));
        AReply.AddPair('response', Cut(E.ResponseBody, MaxChars));
        if FullLength(E.RequestBody) > 0 then
          AReply.AddPair('request_full_chars', TJSONNumber.Create(FullLength(E.RequestBody)));
        if FullLength(E.ResponseBody) > 0 then
          AReply.AddPair('response_full_chars', TJSONNumber.Create(FullLength(E.ResponseBody)));
        Exit;
      end;
    raise Exception.CreateFmt('Request %d is not in the list any more', [Id]);
  end;

  procedure Queries;
  var
    Arr: TJSONArray;
    O: TJSONObject;
    Q: TSqlEntry;
    i: Integer;
  begin
    Arr := TJSONArray.Create;
    AReply.AddPair('queries', Arr);
    for i := FSql.Count - 1 downto 0 do
    begin
      Q := FSql[i];
      if (Issues and not (Q.IsError or Q.IsSlow or Q.IsRepeated)) or not Q.Matches(Filter) then
        Continue;
      if Arr.Count >= Limit then
        Break;
      O := TJSONObject.Create;
      O.AddPair('id', TJSONNumber.Create(Q.Id));
      O.AddPair('time', Q.TimeStr);
      if Q.DurationMs >= 0 then
        O.AddPair('ms', Num(Q.DurationMs));
      if Q.Rows >= 0 then
        O.AddPair('rows', TJSONNumber.Create(Q.Rows));
      if Q.IsRepeated then
        O.AddPair('repeat', TJSONNumber.Create(Q.RepeatNo));
      if Q.IsSlow then
        O.AddPair('slow', TJSONBool.Create(True));
      O.AddPair('source', Q.Source);
      if Q.Error <> '' then
        O.AddPair('error', Q.Error);
      O.AddPair('sql', Cut(TRegEx.Replace(Q.Sql, '\s+', ' ').Trim, 300));
      Arr.Add(O);
    end;
    AReply.AddPair('listed', TJSONNumber.Create(FSql.Count));
  end;

  procedure Query;
  var
    Q: TSqlEntry;
  begin
    for Q in FSql do
      if Q.Id = Id then
      begin
        AReply.AddPair('id', TJSONNumber.Create(Q.Id));
        AReply.AddPair('time', Q.TimeStr);
        AReply.AddPair('ms', Num(Q.DurationMs));
        AReply.AddPair('rows', TJSONNumber.Create(Q.Rows));
        AReply.AddPair('repeat', TJSONNumber.Create(Q.RepeatNo));
        AReply.AddPair('source', Q.Source);
        AReply.AddPair('error', Q.Error);
        AReply.AddPair('sql', Cut(Q.Sql, MaxChars));
        AReply.AddPair('params', Cut(Q.Params, MaxChars));
        Exit;
      end;
    raise Exception.CreateFmt('Query %d is not in the list any more', [Id]);
  end;

  procedure EventPairs(AObj: TJSONObject; const AEvent: TEventEntry);
  begin
    AObj.AddPair('id', TJSONNumber.Create(AEvent.Id));
    AObj.AddPair('time', AEvent.TimeStr);
    AObj.AddPair('event', AEvent.Event);
    AObj.AddPair('detail', AEvent.Detail);
    if AEvent.Ms > 0 then
      AObj.AddPair('ms', TJSONNumber.Create(AEvent.Ms));
  end;

  procedure Events;
  var
    Arr: TJSONArray;
    O: TJSONObject;
    i: Integer;
  begin
    Arr := TJSONArray.Create;
    AReply.AddPair('events', Arr);
    for i := FEvents.Count - 1 downto 0 do
    begin
      if Arr.Count >= Limit then
        Break;
      if (Filter <> '') and not ContainsText(FEvents[i].Event + ' ' + FEvents[i].Detail, Filter) then
        Continue;
      O := TJSONObject.Create;
      EventPairs(O, FEvents[i]);
      // donmanin kod satirlari 'event' sorgusuyla alinir
      if Length(FEvents[i].Lines) > 0 then
        O.AddPair('code_lines', TJSONNumber.Create(Length(FEvents[i].Lines)));
      Arr.Add(O);
    end;
  end;

  procedure Event;
  var
    Arr: TJSONArray;
    O: TJSONObject;
    E: TEventEntry;
    L: THotLine;
    i: Integer;
  begin
    i := FindEvent(Id);
    if i < 0 then
      raise Exception.CreateFmt('Event %d is not in the list any more', [Id]);
    E := FEvents[i];
    EventPairs(AReply, E);
    if E.Ms > 0 then
    begin
      O := TJSONObject.Create;
      O.AddPair('state', E.Facts.State);
      O.AddPair('main_thread_cpu_percent', TJSONNumber.Create(E.Facts.Cpu));
      O.AddPair('http_requests', TJSONNumber.Create(E.Facts.HttpCount));
      O.AddPair('http_ms', TJSONNumber.Create(E.Facts.HttpMs));
      O.AddPair('longest_request', E.Facts.Http);
      O.AddPair('sql_queries', TJSONNumber.Create(E.Facts.SqlCount));
      O.AddPair('sql_ms', TJSONNumber.Create(E.Facts.SqlMs));
      O.AddPair('longest_query', E.Facts.Sql);
      AReply.AddPair('during_freeze', O);
    end;
    // agac: depth alt cagriyi gosterir; ms o satirda gecen sure
    Arr := TJSONArray.Create;
    AReply.AddPair('code_lines', Arr);
    for L in E.Lines do
    begin
      O := TJSONObject.Create;
      O.AddPair('depth', TJSONNumber.Create(L.Depth));
      O.AddPair('ms', TJSONNumber.Create(L.Ms));
      O.AddPair('routine', L.Routine);
      O.AddPair('file', L.FileName);
      O.AddPair('line', TJSONNumber.Create(L.Line));
      if L.Inside <> '' then
        O.AddPair('inside', L.Inside);
      Arr.Add(O);
    end;
  end;

  procedure Errors;
  var
    Arr, Frames: TJSONArray;
    O: TJSONObject;
    E: TErrorEntry;
    F: TStackFrame;
    i: Integer;
  begin
    Arr := TJSONArray.Create;
    AReply.AddPair('exceptions', Arr);
    for i := FErrors.Count - 1 downto 0 do
    begin
      E := FErrors[i];
      if Arr.Count >= Limit then
        Break;
      if not E.Matches(Filter) then
        Continue;
      O := TJSONObject.Create;
      O.AddPair('last_time', E.LastTime);
      O.AddPair('count', TJSONNumber.Create(E.Count));
      O.AddPair('class', E.Error.ErrorClass);
      O.AddPair('message', E.Error.Message);
      O.AddPair('location', E.Error.Location);
      Frames := TJSONArray.Create;
      for F in E.Error.Frames do
        if Frames.Count < 30 then
          if F.FileName <> '' then
            Frames.Add(Format('%s  %s:%d', [F.Name, F.FileName, F.Line]))
          else
            Frames.Add(F.Name);
      O.AddPair('stack', Frames);
      Arr.Add(O);
    end;
  end;

  procedure Memory;
  const
    HOLDER_VIA_JSON: array[THolderVia] of string = ('field', 'interface', 'list or array');
    MAX_MUTUAL_NAMES = 60; // yalniz ad; satir sinirindan bagimsiz
  var
    Arr, Parts: TJSONArray;
    O, Holders, Creators: TJSONObject;
    Stack: TJSONArray;
    C: TCreatorRow;
    F: TCreatorFrame;
    Real, Mutual: Integer;
    Rows: TArray<THeapRow>;
    R: THeapRow;
    H: THolderRow;
  begin
    AReply.AddPair('counts', TJSONNumber.Create(Length(FHeapCounts)));
    AReply.AddPair('counting', TJSONBool.Create(FHeapJob <> nil));
    AReply.AddPair('note', lblHeap.Caption);
    Rows := Copy(FHeapRows);
    // en cok artan basta
    TArray.Sort<THeapRow>(Rows, TComparer<THeapRow>.Construct(
      function(const A, B: THeapRow): Integer
      begin
        Result := B.TotalDiff - A.TotalDiff;
        if Result = 0 then
          Result := B.Count - A.Count;
      end));
    Arr := TJSONArray.Create;
    AReply.AddPair('classes', Arr);
    for R in Rows do
    begin
      if Arr.Count >= Limit then
        Break;
      if (Issues and (R.TotalDiff <= 0)) or
         ((Filter <> '') and not ContainsText(R.Name + ' ' + R.UnitName, Filter)) then
        Continue;
      O := TJSONObject.Create;
      O.AddPair('name', R.Name);
      if R.UnitName <> '' then
        O.AddPair('unit', R.UnitName);
      O.AddPair('instances', TJSONNumber.Create(R.Count));
      O.AddPair('since_last_count', TJSONNumber.Create(R.LastDiff));
      O.AddPair('since_first_count', TJSONNumber.Create(R.TotalDiff));
      O.AddPair('kb', TJSONNumber.Create(R.Bytes div 1024));
      O.AddPair('kb_since_first_count', TJSONNumber.Create((R.Bytes - R.FirstBytes) div 1024));
      if R.Rising then
        O.AddPair('rising_in_last_three_counts', TJSONBool.Create(True));
      O.AddPair('history', R.History);
      Arr.Add(O);
    end;
    // "kim olusturuyor" izlemesi
    AReply.AddPair('resolving_creators', TJSONBool.Create(FCreatorBusy));
    if FCreators.Name <> '' then
    begin
      Creators := TJSONObject.Create;
      AReply.AddPair('creators', Creators);
      Creators.AddPair('class', FCreators.Name);
      if FCreators.UnitName <> '' then
        Creators.AddPair('unit', FCreators.UnitName);
      Creators.AddPair('watching', TJSONBool.Create(FCreators.Watching));
      Creators.AddPair('note', CreatorsNote(FCreators));
      if FCreators.Shown then
      begin
        Creators.AddPair('living_objects_created_since_watch',
          TJSONNumber.Create(FCreators.Objects));
        Creators.AddPair('without_own_source_line', TJSONNumber.Create(FCreators.Unknown));
        Arr := TJSONArray.Create;
        Creators.AddPair('created_at', Arr);
        for C in FCreators.Rows do
        begin
          if Arr.Count >= Limit then
            Break;
          O := TJSONObject.Create;
          O.AddPair('objects', TJSONNumber.Create(C.Count));
          Stack := TJSONArray.Create;
          O.AddPair('stack_innermost_first', Stack);
          for F in C.Frames do
            Stack.Add(Format('%s  %s:%d', [F.Routine, F.FileName, F.Line]).Trim);
          Arr.Add(O);
        end;
        Creators.AddPair('rows', TJSONNumber.Create(Length(FCreators.Rows)));
      end;
    end;
    // son "kim tutuyor" aramasi
    AReply.AddPair('searching_holders', TJSONBool.Create(FHolderJob <> nil));
    if FHolders.Name <> '' then
    begin
      Holders := TJSONObject.Create;
      AReply.AddPair('holders', Holders);
      Holders.AddPair('class', FHolders.Name);
      if FHolders.UnitName <> '' then
        Holders.AddPair('unit', FHolders.UnitName);
      Holders.AddPair('note', HoldersNote(FHolders));
      Holders.AddPair('instances', TJSONNumber.Create(FHolders.Instances));
      Holders.AddPair('without_holder', TJSONNumber.Create(FHolders.Unheld));
      Arr := TJSONArray.Create;
      Holders.AddPair('held_by', Arr);
      Parts := nil;
      Real := 0;
      Mutual := 0;
      for H in FHolders.Rows do
      begin
        if H.Mutual then
          Inc(Mutual)
        else
          Inc(Real);
        if H.Mutual then
        begin
          // nesnenin de gosterdikleri: cogu kendi parcasi
          if Parts = nil then
          begin
            Parts := TJSONArray.Create;
            Holders.AddPair('mutual_mostly_own_parts', Parts);
          end;
          if Parts.Count < MAX_MUTUAL_NAMES then
            Parts.Add(Format('%s (%d)', [H.Name, H.Holders]));
          Continue;
        end;
        if Arr.Count >= Limit then
          Continue;
        O := TJSONObject.Create;
        O.AddPair('holder', H.Name);
        if H.UnitName <> '' then
          O.AddPair('unit', H.UnitName);
        O.AddPair('through', HOLDER_VIA_JSON[H.Via]);
        O.AddPair('holder_objects', TJSONNumber.Create(H.Holders));
        O.AddPair('references', TJSONNumber.Create(H.Refs));
        Arr.Add(O);
      end;
      // listeler kesilmis olabilir
      Holders.AddPair('holder_rows', TJSONNumber.Create(Real));
      Holders.AddPair('mutual_rows', TJSONNumber.Create(Mutual));
    end;
  end;

  procedure Measurements;
  var
    Arr: TJSONArray;
    O, Values: TJSONObject;
    M: TMetric;
    C: TCompareLine;
    i: Integer;
  begin
    AReply.AddPair('measuring', TJSONBool.Create(FMeasure.Active));
    Arr := TJSONArray.Create;
    AReply.AddPair('measurements', Arr);
    for i := FMeasures.Count - 1 downto 0 do
    begin
      O := TJSONObject.Create;
      O.AddPair('no', TJSONNumber.Create(FMeasures[i].No));
      O.AddPair('ended', FormatDateTime('hh:nn:ss', FMeasures[i].EndTime));
      O.AddPair('exe', FMeasures[i].ExeName);
      if FMeasures[i].ProcessEnded then
        O.AddPair('process_ended', TJSONBool.Create(True));
      Values := TJSONObject.Create;
      for M := Low(TMetric) to High(TMetric) do
        Values.AddPair(MetricName(M), FMeasures[i].Text(M));
      O.AddPair('values', Values);
      Arr.Add(O);
    end;
    // panelde secili olan iki olcum; yeni olcum bir oncekiyle karsilastirilir
    Arr := TJSONArray.Create;
    AReply.AddPair('comparison', Arr);
    for C in FCompare do
    begin
      O := TJSONObject.Create;
      O.AddPair('metric', C.Name);
      O.AddPair('before', C.Before);
      O.AddPair('after', C.After);
      O.AddPair('change', C.Diff);
      if C.Percent <> '' then
        O.AddPair('percent', C.Percent);
      case C.Change of
        chBetter: O.AddPair('verdict', 'better');
        chWorse: O.AddPair('verdict', 'worse');
      end;
      Arr.Add(O);
    end;
  end;

  procedure Profile;
  var
    Arr: TJSONArray;
    O: TJSONObject;
    P, Old: TProfileResult;
    L: THotLine;
    F: THotFrame;
    Lines: THotLines;
    Row: TDiffRow;
    Chain: TJSONArray;
    No, i, ThreadNo, OldNo: Integer;
  begin
    No := AQuery.GetValue<Integer>('measurement', 0);
    if No = 0 then
      for i := FMeasures.Count - 1 downto 0 do
        if FProfiles.ContainsKey(FMeasures[i].No) then
        begin
          No := FMeasures[i].No;
          Break;
        end;
    if not FProfiles.TryGetValue(No, P) then
      raise Exception.Create('No profile. Run a measurement first (diag_measure start, the operation, diag_measure stop); the main thread is sampled while it runs.');
    AReply.AddPair('measurement', TJSONNumber.Create(No));
    AReply.AddPair('resolving_lines', TJSONBool.Create(P.Pending));
    AReply.AddPair('sampled_ms', TJSONNumber.Create(P.Data.TotalMs));
    AReply.AddPair('busy_ms', TJSONNumber.Create(P.Data.ActiveMs));
    AReply.AddPair('idle_ms', TJSONNumber.Create(P.Data.IdleMs));
    if P.Data.DebugMs > 0 then
      AReply.AddPair('debugger_stopped_ms', TJSONNumber.Create(P.Data.DebugMs));
    AReply.AddPair('cpu_ms', TJSONNumber.Create(P.Data.CpuMs));
    AReply.AddPair('samples', TJSONNumber.Create(P.Data.Samples));
    AReply.AddPair('interval_ms', TJSONNumber.Create(P.Data.IntervalMs));
    if P.Data.NoThread then
      AReply.AddPair('main_thread_unreadable', TJSONBool.Create(True));
    if P.Data.Truncated then
      AReply.AddPair('sample_limit_reached', TJSONBool.Create(True));
    AReply.AddPair('note', 'Tree of the program''s own source lines on the main thread: depth is the call level, ms the wall time with that line on the stack (callees included), cpu_ms the processor time in it; cpu_ms far below ms means the line was waiting (network, disk, another thread). Time spent waiting for messages is idle and not in the tree. A row with an empty file is time spent below its parent with no own line on the stack (drawing, components, drivers); routine then names the library or Delphi source line it was in. Short lines (under 2% of busy_ms, at most 40 ms) are left out. Values are sampled, so approximate.' +
      ' "outside_chain" on a row is the heaviest call chain below that row outside the program''s own code, outermost first. "threads" lists the other threads that used the processor; pass thread=<index> to read the tree of one (only the time it was running is in it). Pass compare_with=<older measurement> to get "changes" instead: per source line, the time including callees in both measurements.');
    if P.Threads <> nil then
    begin
      Arr := TJSONArray.Create;
      AReply.AddPair('threads', Arr);
      for i := 0 to High(P.Threads) do
      begin
        O := TJSONObject.Create;
        O.AddPair('index', TJSONNumber.Create(i + 1));
        O.AddPair('thread_id', TJSONNumber.Create(P.Threads[i].ThreadId));
        if P.Threads[i].Name <> '' then
          O.AddPair('name', P.Threads[i].Name);
        O.AddPair('running_ms', TJSONNumber.Create(P.Threads[i].BusyMs));
        O.AddPair('cpu_ms', TJSONNumber.Create(P.Threads[i].CpuMs));
        Arr.Add(O);
      end;
    end;
    OldNo := AQuery.GetValue<Integer>('compare_with', 0);
    if OldNo <> 0 then
    begin
      if not FProfiles.TryGetValue(OldNo, Old) then
        raise Exception.CreateFmt('Measurement %d has no profile', [OldNo]);
      if Old.Pending or P.Pending then
        raise Exception.Create('Lines are still being resolved; read again when resolving_lines is false');
      AReply.AddPair('compared_with', TJSONNumber.Create(OldNo));
      AReply.AddPair('before_busy_ms', TJSONNumber.Create(Old.Data.ActiveMs));
      Arr := TJSONArray.Create;
      AReply.AddPair('changes', Arr);
      for Row in DiffProfiles(Old.Lines, P.Lines) do
      begin
        O := TJSONObject.Create;
        O.AddPair('delta_ms', TJSONNumber.Create(Row.After - Row.Before));
        O.AddPair('before_ms', TJSONNumber.Create(Row.Before));
        O.AddPair('after_ms', TJSONNumber.Create(Row.After));
        O.AddPair('routine', Row.Line.Routine);
        O.AddPair('file', Row.Line.FileName);
        O.AddPair('line', TJSONNumber.Create(Row.Line.Line));
        if Row.Line.Inside <> '' then
          O.AddPair('below', Row.Line.Inside);
        Arr.Add(O);
      end;
      Exit;
    end;
    Lines := P.Lines;
    ThreadNo := AQuery.GetValue<Integer>('thread', 0);
    if ThreadNo <> 0 then
    begin
      if (ThreadNo < 1) or (ThreadNo > Length(P.Threads)) then
        raise Exception.Create('No such thread; see "threads" for the valid indexes');
      Lines := P.Threads[ThreadNo - 1].Lines;
      AReply.AddPair('thread', TJSONNumber.Create(ThreadNo));
    end;
    Arr := TJSONArray.Create;
    AReply.AddPair('code_lines', Arr);
    for L in Lines do
    begin
      O := TJSONObject.Create;
      O.AddPair('depth', TJSONNumber.Create(L.Depth));
      O.AddPair('ms', TJSONNumber.Create(L.Ms));
      O.AddPair('cpu_ms', TJSONNumber.Create(L.CpuMs));
      O.AddPair('routine', L.Routine);
      O.AddPair('file', L.FileName);
      O.AddPair('line', TJSONNumber.Create(L.Line));
      if L.Inside <> '' then
        O.AddPair('inside', L.Inside);
      if L.Stack <> nil then
      begin
        Chain := TJSONArray.Create;
        O.AddPair('outside_chain', Chain);
        for F in L.Stack do
          Chain.Add(Format('%d ms  %s', [F.Ms, F.Text]));
      end;
      Arr.Add(O);
    end;
  end;

  procedure Measure;
  var
    Action: string;
    Pct, Ms: Integer;
  begin
    Action := AQuery.GetValue<string>('action', '');
    if not MatchStr(Action, ['start', 'stop']) then
      raise Exception.Create('action must be "start" or "stop"');
    if (Action = 'start') and not FMeasure.Active then
    begin
      NeedProcess;
      if ProfileBusy(Pct) then
        raise Exception.CreateFmt('The lines of the last profile are still being resolved (%d%%); ' +
          'wait until "profile" returns resolving_lines false, then start again', [Pct]);
      // verilen profil ayarlari paneldeki ayari degistirir
      Ms := AQuery.GetValue<Integer>('interval_ms', FProfileInterval);
      if not MatchStr(IntToStr(Ms), ['2', '5', '10', '20']) then
        raise Exception.Create('interval_ms must be 2, 5, 10 or 20');
      FProfileInterval := Ms;
      FProfileOn := AQuery.GetValue<Boolean>('profile', FProfileOn);
      FProfileThreads := AQuery.GetValue<Boolean>('other_threads', FProfileThreads);
      SaveSlowLimit('ProfileOn', Ord(FProfileOn));
      SaveSlowLimit('ProfileThreads', Ord(FProfileThreads));
      SaveSlowLimit('ProfileMs', FProfileInterval);
      btnMarkClick(nil);
    end
    else if (Action = 'stop') and FMeasure.Active then
      btnMarkClick(nil);
    AReply.AddPair('measuring', TJSONBool.Create(FMeasure.Active));
    AReply.AddPair('measurements', TJSONNumber.Create(FMeasures.Count));
  end;

  procedure FindHolders;
  var
    Name, AUnit: string;
    R, Found: THeapRow;
    Matches: Integer;
  begin
    NeedProcess;
    Name := AQuery.GetValue<string>('class', '');
    AUnit := AQuery.GetValue<string>('unit', '');
    if Name = '' then
      raise Exception.Create('"class" is required');
    if FHolderJob <> nil then
      raise Exception.Create('A search is already running');
    Matches := 0;
    for R in FHeapRows do
      if R.IsClass and SameText(R.Name, Name) and
         ((AUnit = '') or SameText(R.UnitName, AUnit)) then
      begin
        Found := R;
        Inc(Matches);
      end;
    if Matches = 0 then
      raise Exception.CreateFmt('Class "%s" is not in the last count; run "count_objects" ' +
        'first and use the name as "memory" lists it', [Name]);
    if Matches > 1 then
      raise Exception.CreateFmt('%d classes are named "%s"; pass "unit" too', [Matches, Name]);
    StartHolders(Found.Vmt);
    AReply.AddPair('started', TJSONBool.Create(FHolderJob <> nil));
    AReply.AddPair('note', 'The search takes a moment; read "memory" until ' +
      'searching_holders is false, then see "holders"');
  end;

  procedure FindCreators;
  var
    Name, AUnit: string;
    R, Found: THeapRow;
    Matches: Integer;
  begin
    NeedProcess;
    Name := AQuery.GetValue<string>('class', '');
    AUnit := AQuery.GetValue<string>('unit', '');
    if AQuery.GetValue<Boolean>('stop', False) then
    begin
      StopCreators;
      ShowCreators;
      UpdateHeapButton;
      AReply.AddPair('watching', TJSONBool.Create(False));
      Exit;
    end;
    if Name = '' then
      raise Exception.Create('"class" is required');
    if FCreatorBusy then
      raise Exception.Create('The last read is still being resolved; read "memory" ' +
        'until resolving_creators is false');
    Matches := 0;
    for R in FHeapRows do
      if R.IsClass and SameText(R.Name, Name) and
         ((AUnit = '') or SameText(R.UnitName, AUnit)) then
      begin
        Found := R;
        Inc(Matches);
      end;
    if Matches = 0 then
      raise Exception.CreateFmt('Class "%s" is not in the last count; run "count_objects" ' +
        'first and use the name as "memory" lists it', [Name]);
    if Matches > 1 then
      raise Exception.CreateFmt('%d classes are named "%s"; pass "unit" too', [Matches, Name]);
    if (FAlloc <> nil) and (FAllocVmt = Found.Vmt) then
    begin
      ReadCreators;
      AReply.AddPair('reading', TJSONBool.Create(FCreatorBusy));
      AReply.AddPair('note', 'Read "memory" until resolving_creators is false, then see ' +
        '"creators". The watch goes on; call again to read later, or pass stop=true');
    end
    else
    begin
      StartCreators(Found);
      if FCreators.Error <> '' then
        raise Exception.Create(FCreators.Error + ' (the program must be built with the ' +
          'DiagAgent.Alloc unit in its uses list)');
      AReply.AddPair('watching', TJSONBool.Create(True));
      AReply.AddPair('note', 'Only objects created from now on are seen. Let the user ' +
        'repeat the operation in the program, then call this tool again with the same class');
    end;
  end;

  procedure SaveReportTo;
  var
    Path: string;
  begin
    Path := AQuery.GetValue<string>('path', '');
    if Path = '' then
      Path := TPath.Combine(TPath.GetTempPath,
        'diag-report-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.html');
    SaveReport(Path);
    AReply.AddPair('path', Path);
  end;

begin
  Limit := EnsureRange(AQuery.GetValue<Integer>('limit', 50), 1, 500);
  Id := AQuery.GetValue<Integer>('id', 0);
  MaxChars := EnsureRange(AQuery.GetValue<Integer>('max_chars', 20000), 100, 200000);
  Filter := AQuery.GetValue<string>('filter', '');
  Issues := AQuery.GetValue<Boolean>('issues', False);
  if ACmd = 'status' then
    Status
  else if ACmd = 'requests' then
    Requests
  else if ACmd = 'request' then
    Request
  else if ACmd = 'queries' then
    Queries
  else if ACmd = 'query' then
    Query
  else if ACmd = 'events' then
    Events
  else if ACmd = 'event' then
    Event
  else if ACmd = 'errors' then
    Errors
  else if ACmd = 'memory' then
    Memory
  else if ACmd = 'measurements' then
    Measurements
  else if ACmd = 'measure' then
    Measure
  else if ACmd = 'profile' then
    Profile
  else if ACmd = 'count_objects' then
  begin
    NeedProcess;
    if FHeapJob <> nil then
      raise Exception.Create('A count is already running');
    btnHeapClick(nil);
    AReply.AddPair('started', TJSONBool.Create(FHeapJob <> nil));
    AReply.AddPair('note', 'The count takes a few seconds; read "memory" until counting is false');
  end
  else if ACmd = 'find_holders' then
    FindHolders
  else if ACmd = 'find_creators' then
    FindCreators
  else if ACmd = 'clear' then
  begin
    btnClearClick(nil);
    AReply.AddPair('cleared', TJSONBool.Create(True));
  end
  else if ACmd = 'report' then
    SaveReportTo
  else
    raise Exception.CreateFmt('Unknown command "%s"', [ACmd]);
end;

{ Ortak pipe baska bir IDE'deyse durum satirinin sonuna not ekler }
procedure TBarutAliDiagToolForm.ShowChannelNote;
var
  Note, S: string;
begin
  Note := Tx(' · data channel is in another IDE');
  S := lblStatus.Caption;
  if S.EndsWith(Note) then
    S := S.Substring(0, S.Length - Note.Length);
  if (FPipeServer <> nil) and FPipeServer.SharedElsewhere then
  begin
    S := S + Note;
    lblStatus.Hint := Tx('Another Delphi window owns the shared data channel. Records of the program this window debugs still arrive here if it was built with the current agent; older agents and programs that are not debugged go to the other window.');
  end
  else
    lblStatus.Hint := '';
  lblStatus.ShowHint := lblStatus.Hint <> '';
  if S <> lblStatus.Caption then
    lblStatus.Caption := S;
end;

procedure TBarutAliDiagToolForm.TimerTick(Sender: TObject);
begin
  ShowChannelNote;
  if FCurlFlash > 0 then
  begin
    Dec(FCurlFlash);
    if FCurlFlash = 0 then
      btnCurl.Caption := 'cURL';
  end;
  if FTimelineDirty and not FPaused and (pcTabs.ActivePage = tsTimeline) then
    RefreshTimeline;
  RepairDrawing;
  if FSampler.Pid = 0 then
  begin
    // bagli degilsek calisan debug sureci var mi diye dene (sessiz retry)
    TryAttachCurrentProcess;
    Exit;
  end;
  if not TakeSample(True) then
    DetachProcess(FSampler.Pid) // surec kapanmis
  else if FMeasure.Active then
    UpdateMeasureButton;
end;

end.
