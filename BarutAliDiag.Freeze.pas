unit BarutAliDiag.Freeze;

{ Izlenen programin arayuzunun yanit verip vermedigini olcer.

  Arka plandaki is parcacigi programin ana penceresine 50 ms'de bir bos mesaj
  (WM_NULL) gonderir. Mesaj islenmiyorsa ana is parcacigi mesgul demektir;
  Limit'i gecen sureler donma sayilir. Programa kod eklenmez.

  Yanit gelmedigi surece ana is parcaciginin yigini araliklarla okunur; her
  ornek, bir oncekinden beri gecen sureyi tasir.

  Ayni surede ana is parcaciginin harcadigi islemci zamani da olculur:
  yuksekse program kendi isini yapiyordur, dusukse bir seyi (ag, veritabani,
  kilit) bekliyordur. }

interface

uses
  Winapi.Windows, System.Classes, System.SyncObjs, BarutAliDiag.Stack;

const
  FREEZE_MS = 1000; // varsayilan sinir

type
  TClassName = record
    Vmt, Parent: UInt64;
    Name: string;
  end;

  TStackSample = record
    Stack: TArray<UInt64>;  // en icteki basta
    Starts: TArray<UInt64>; // yordamlarin ilk adresi; bilinmiyorsa 0
    Selfs: TArray<UInt64>;  // yalniz ornek alinirken: cercevelerin ilk parametre yuvasi
    Vmts: TArray<UInt64>;   // cercevedeki nesnenin sinifi (TFreeze.Classes); bilinmiyorsa 0 ya da bos
    Ms: Integer;
    CpuMs: Integer;         // is parcaciginin bu surede harcadigi islemci zamani; yalniz profilde
  end;

  TFreeze = record
    StartTick: UInt64;
    EndTick: UInt64;
    CpuPercent: Integer; // ana is parcacigi, tek cekirdege gore; < 0: bilinmiyor
    Closed: Boolean;     // yanit gelmeden pencere kapandi
    Profile: Boolean;    // donma degil, olcum sirasinda alinan profil; sure bosta gecmeyen zamandir
    Samples: TArray<TStackSample>;
    Modules: TModuleRanges;
    Classes: TArray<TClassName>; // orneklerde gecen siniflar ve atalari
    function DurationMs: Integer;
  end;

  TFreezeWatcher = class(TThread)
  private
    FPid: Cardinal;
    FLock: TCriticalSection;
    FDone: TArray<TFreeze>;
    FCurrentStart: UInt64;
    FWnd: HWND;
    FIsApp: Boolean;    // Delphi'nin uygulama penceresi bulundu
    FSeen: Boolean;     // pencere en az bir kez yanit verdi
    FLastFind: UInt64;
    FLimit: Integer;
    FReader: TStackReader;
    FSamples: TArray<TStackSample>;
    FLastSample: UInt64;
    procedure TakeStack(AStart: UInt64);
    procedure FindWindowOf;
    procedure Finish(AStart: UInt64; ACpuStart: Int64; AClosed: Boolean);
    function ThreadCpu100ns: Int64;
  protected
    procedure Execute; override;
  public
    constructor Create(APid: Cardinal);
    destructor Destroy; override;
    { Durdurur ve bekler; suren donma 'kapandi' olarak biter }
    procedure Stop;
    { Biten donmalari alir ve kuyrugu bosaltir }
    function TakeDone: TArray<TFreeze>;
    { Suren donmanin baslangici; yoksa 0 }
    function CurrentStart: UInt64;
    { Donma sayilan en kisa sure (ms) }
    property Limit: Integer read FLimit write FLimit;
  end;

{ Programin arayuz is parcacigi: uygulama penceresinin, yoksa gorunen ilk ust
  pencerenin sahibi. Pencere yoksa 0 }
function MainThreadIdOf(APid: Cardinal): Cardinal;

implementation

uses
  System.SysUtils;

const
  PING_MS = 50;
  MIN_SAMPLE_MS = 40;
  FIND_MS = 2000;
  CLOSED_MS = 5000; // kapanirken kisa sureli yanitsizlik olagandir

function OpenThread(dwDesiredAccess: DWORD; bInheritHandle: BOOL;
  dwThreadId: DWORD): THandle; stdcall; external kernel32 name 'OpenThread';

type
  TFindData = record
    Pid: Cardinal;
    App: HWND;
    Other: HWND;
  end;
  PFindData = ^TFindData;

function EnumProc(AWnd: HWND; AParam: LPARAM): BOOL; stdcall;
var
  D: PFindData;
  Pid: DWORD;
  Name: array[0..63] of Char;
begin
  Result := True;
  D := PFindData(AParam);
  GetWindowThreadProcessId(AWnd, Pid);
  if Pid <> D.Pid then
    Exit;
  Name[0] := #0;
  GetClassName(AWnd, Name, Length(Name));
  if (lstrcmp(Name, 'TApplication') = 0) or (lstrcmp(Name, 'TFMAppClass') = 0) then
  begin
    D.App := AWnd;
    Result := False;
  end
  else if (D.Other = 0) and IsWindowVisible(AWnd) and
    (GetWindow(AWnd, GW_OWNER) = 0) and
    (lstrcmp(Name, 'ConsoleWindowClass') <> 0) then
    D.Other := AWnd;
end;

function MainThreadIdOf(APid: Cardinal): Cardinal;
var
  D: TFindData;
begin
  D.Pid := APid;
  D.App := 0;
  D.Other := 0;
  EnumWindows(@EnumProc, LPARAM(@D));
  if D.App <> 0 then
    Result := GetWindowThreadProcessId(D.App, nil)
  else if D.Other <> 0 then
    Result := GetWindowThreadProcessId(D.Other, nil)
  else
    Result := 0;
end;

{ TFreeze }

function TFreeze.DurationMs: Integer;
begin
  Result := Integer(EndTick - StartTick);
end;

{ TFreezeWatcher }

constructor TFreezeWatcher.Create(APid: Cardinal);
begin
  FPid := APid;
  FLimit := FREEZE_MS;
  FLock := TCriticalSection.Create;
  inherited Create(False);
end;

destructor TFreezeWatcher.Destroy;
begin
  Stop; // en cok bir yoklama suresi surer
  inherited;
  FReader.Free;
  FLock.Free;
end;

procedure TFreezeWatcher.Stop;
begin
  Terminate;
  { TThread.WaitFor beklerken IDE'nin sirada bekleyen islerini calistirir; surecin
    bittigi bildirimi araya girip bu nesneyi serbest birakabilir }
  WaitForSingleObject(Handle, INFINITE);
end;

function TFreezeWatcher.TakeDone: TArray<TFreeze>;
begin
  FLock.Enter;
  try
    Result := FDone;
    FDone := nil;
  finally
    FLock.Leave;
  end;
end;

function TFreezeWatcher.CurrentStart: UInt64;
begin
  FLock.Enter;
  try
    Result := FCurrentStart;
  finally
    FLock.Leave;
  end;
end;

procedure TFreezeWatcher.FindWindowOf;
var
  D: TFindData;
  W: HWND;
begin
  FLastFind := GetTickCount64;
  D.Pid := FPid;
  D.App := 0;
  D.Other := 0;
  EnumWindows(@EnumProc, LPARAM(@D));
  FIsApp := D.App <> 0;
  if FIsApp then
    W := D.App
  else
    W := D.Other;
  if W <> FWnd then
  begin
    FWnd := W;
    FSeen := False;
    FreeAndNil(FReader);
  end;
end;

function TFreezeWatcher.ThreadCpu100ns: Int64;
var
  H: THandle;
  C, E, K, U: TFileTime;
begin
  Result := -1;
  H := OpenThread($0800 {THREAD_QUERY_LIMITED_INFORMATION}, False,
    GetWindowThreadProcessId(FWnd, nil));
  if H = 0 then
    Exit;
  if GetThreadTimes(H, C, E, K, U) then
    Result := (Int64(K.dwHighDateTime) shl 32 or K.dwLowDateTime) +
      (Int64(U.dwHighDateTime) shl 32 or U.dwLowDateTime);
  CloseHandle(H);
end;

{ Surdukce seyreklesir: uzun donmada da ornek sayisi sinirli kalir }
procedure TFreezeWatcher.TakeStack(AStart: UInt64);
var
  T: UInt64;
  S: TStackSample;
  L, i: Integer;
  Same: Boolean;
begin
  T := GetTickCount64;
  if (T - FLastSample < MIN_SAMPLE_MS) or (T - FLastSample < (T - AStart) div 100) then
    Exit;
  if FReader = nil then
    FReader := TStackReader.Create(FPid, GetWindowThreadProcessId(FWnd, nil));
  S.Stack := FReader.Capture;
  if S.Stack = nil then
    Exit;
  S.Ms := T - FLastSample;
  S.CpuMs := 0;
  FLastSample := T;
  L := High(FSamples);
  Same := (L >= 0) and (Length(FSamples[L].Stack) = Length(S.Stack)) and
    CompareMem(@FSamples[L].Stack[0], @S.Stack[0], Length(S.Stack) * SizeOf(UInt64));
  if Same then
    Inc(FSamples[L].Ms, S.Ms)
  else
  begin
    SetLength(S.Starts, Length(S.Stack));
    for i := 0 to High(S.Stack) do
      S.Starts[i] := FReader.RoutineStart(S.Stack[i] - UInt64(Ord(i > 0)));
    FSamples := FSamples + [S];
  end;
end;

procedure TFreezeWatcher.Finish(AStart: UInt64; ACpuStart: Int64;
  AClosed: Boolean);
var
  F: TFreeze;
  Cpu: Int64;
begin
  F := Default(TFreeze);
  F.StartTick := AStart;
  F.EndTick := GetTickCount64;
  F.CpuPercent := -1;
  { Surec biterken bekleyen mesaj 'islendi' diye donebilir; pencere veya is
    parcacigi artik yoksa program yanit vermeden kapanmistir }
  Cpu := ThreadCpu100ns;
  F.Closed := AClosed or not IsWindow(FWnd) or ((Cpu < 0) and (ACpuStart >= 0));
  if not F.Closed and (ACpuStart >= 0) and (F.EndTick > AStart) then
  begin
    if Cpu >= ACpuStart then
      F.CpuPercent := (Cpu - ACpuStart) div (Int64(F.EndTick - AStart) * 100);
    if F.CpuPercent > 100 then
      F.CpuPercent := 100;
  end;
  if FSamples <> nil then
  begin
    Inc(FSamples[High(FSamples)].Ms, F.EndTick - FLastSample);
    F.Samples := FSamples;
    F.Modules := FReader.Ranges;
    FSamples := nil;
  end;
  FLock.Enter;
  try
    FCurrentStart := 0;
    if (F.Closed and (F.DurationMs >= CLOSED_MS)) or
       (not F.Closed and (F.DurationMs >= FLimit)) then
      FDone := FDone + [F];
  finally
    FLock.Leave;
  end;
end;

procedure TFreezeWatcher.Execute;
var
  T, FreezeStart: UInt64;
  Cpu: Int64;
  Res: DWORD_PTR;
begin
  NameThreadForDebugging('BarutAliDiag.Freeze');
  FreezeStart := 0;
  Cpu := -1;
  while not Terminated do
  begin
    if (FreezeStart = 0) and not FIsApp and
       (GetTickCount64 - FLastFind >= FIND_MS) then
      FindWindowOf;
    if FWnd = 0 then
    begin
      Sleep(PING_MS);
      Continue;
    end;

    T := GetTickCount64;
    if FreezeStart = 0 then
      Cpu := ThreadCpu100ns;
    if SendMessageTimeout(FWnd, 0 {WM_NULL}, 0, 0, SMTO_NORMAL, PING_MS,
      @Res) <> 0 then
    begin
      FSeen := True;
      if FreezeStart <> 0 then
        Finish(FreezeStart, Cpu, False);
      FreezeStart := 0;
      Sleep(PING_MS);
    end
    else if not IsWindow(FWnd) then
    begin
      if FreezeStart <> 0 then
        Finish(FreezeStart, Cpu, True);
      FreezeStart := 0;
      FWnd := 0;
      FIsApp := False;
    end
    else
    begin
      // acilista mesaj dongusu henuz baslamamistir; ilk yanita kadar sayilmaz
      if FSeen and (FreezeStart = 0) then
      begin
        FreezeStart := T;
        FLastSample := T;
        FLock.Enter;
        FCurrentStart := T;
        FLock.Leave;
      end;
      if FreezeStart <> 0 then
        TakeStack(FreezeStart);
      if GetTickCount64 - T < PING_MS div 2 then
        Sleep(PING_MS); // zaman asimi disinda bir nedenle hemen dondu
    end;
  end;
  if FreezeStart <> 0 then
    Finish(FreezeStart, Cpu, True);
end;

end.
