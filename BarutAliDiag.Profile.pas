unit BarutAliDiag.Profile;

{ Olcum surerken programin arayuz is parcaciginin cagri yiginini sabit aralikla
  okur (ornekleme). Donma olmasa da hangi satirlarin ne kadar surdugu boylece
  gorulur. Programa kod eklenmez.

  Her ornek, bir oncekinden beri gecen sureyi ve is parcaciginin o anda
  islemciyi ne kadar kullandigini tasir: dusukse satir bir seyi (ag, disk,
  baska is parcacigi) bekliyordur. Kullanim, yigin okunmadan hemen once cok
  kisa bir sure (CPU_WINDOW_US) olculur. Iki ornek arasindaki islemci zamani
  bunun icin kullanilmaz: program kisa kisa calisip bekliyorsa o zamanin cogu
  yiginin goruldugu ana degil, aradaki beklemeye aittir.

  Is parcacigi mesaj beklerken (program bosta) alinan orneklerin yigini
  saklanmaz, yalniz suresi toplanir. Bosta olma, en icteki adresin Windows'un
  mesaj bekleme cagrilarindan biri olmasindan anlasilir; bu cagrilarin adresi
  ayni bit genisligindeki butun sureclerde aynidir. IDE ile program farkli bit
  genisligindeyse bosta gecen sure ayrilamaz, agacta gorunur.

  Sonuc TFreeze olarak verilir: satira cevirme ve agac (BarutAliDiag.Hotspot)
  donmalarla ortaktir.

  Istenirse surecin diger is parcaciklari da izlenir. Onlarin yigini yalniz son
  araliklarinda islemci harcadilarsa okunur: bekleyen is parcacigi durdurulmaz,
  agaclarinda yalniz calistiklari sure gorunur. }

interface

uses
  Winapi.Windows, System.Classes, System.Generics.Collections, BarutAliDiag.Stack,
  BarutAliDiag.Freeze;

const
  PROFILE_INTERVAL_MS = 10;

type
  { Arayuz disindaki bir is parcaciginin calistigi sure }
  TThreadProfile = record
    ThreadId: Cardinal;
    Name: string;     // programin verdigi ad; yoksa bos
    BusyMs: Integer;  // yigini okunan (islemci harcadigi) sure
    CpuMs: Integer;   // olcum boyunca harcadigi islemci zamani
    Freeze: TFreeze;
  end;

  TProfileData = record
    Freeze: TFreeze;      // bosta gecmeyen ornekler; DurationMs = ActiveMs
    TotalMs: Integer;     // ornek alinabilen toplam sure
    ActiveMs: Integer;    // bosta gecmeyen sure
    IdleMs: Integer;      // mesaj beklenen sure
    CpuMs: Integer;       // is parcaciginin harcadigi islemci zamani
    LostMs: Integer;      // yigin okunamadigi icin sayilmayan sure
    DebugMs: Integer;     // debugger programi durdurmusken gecen, sayilmayan sure
    Samples: Integer;     // okunan yigin sayisi
    Truncated: Boolean;   // sinir doldu, sonraki ornekler saklanmadi
    NoThread: Boolean;    // arayuz is parcacigi bulunamadi ya da okunamiyor
    IntervalMs: Integer;  // ornekleme araligi
    Threads: TArray<TThreadProfile>; // en cok calisan basta; izlenmediyse bos
  end;

  TProfiler = class(TThread)
  private type
    TOther = class
      ThreadId: Cardinal;
      Handle: THandle;
      Cycles: UInt64;
      CarryUs, CpuUs: Int64;
      BusyMs: Integer;
      LastBusy: Boolean;
      Samples: TList<TStackSample>;
      destructor Destroy; override;
    end;
  private
    FOtherThreads: Boolean;
    FOthers: TObjectList<TOther>;
    FOthersUs, FOthersFind: Int64;
    FClasses: TDictionary<UInt64, TClassName>; // orneklerde gorulen siniflar ve atalari
    FPid: Cardinal;
    FInterval: Integer;
    FThreadId: Cardinal;
    FThread: THandle;
    FReader: TStackReader;
    FSamples: TList<TStackSample>;
    FData: TProfileData;
    FStartTick: UInt64;
    FLastUs: Int64;
    FLastCpu: Int64;
    FLastIdle: Boolean;
    FIdleStubs: TArray<UInt64>;
    FWaitStub: UInt64; // NtUserMsgWaitForMultipleObjectsEx
    FDebugStop: Boolean; // debugger programi durdurdu (arayuzden yazilir)
    FMhz: Cardinal; // islemcinin saat hizi; 0: bilinmiyor
    function FindThread: Boolean;
    function ThreadCpu100ns: Int64;
    function IsIdle(const AStack: TArray<UInt64>): Boolean;
    procedure Take(ANowUs: Int64);
    procedure FindClasses(var ASample: TStackSample);
    procedure FindOthers;
    procedure TakeOthers(ANowUs: Int64);
  protected
    procedure Execute; override;
  public
    constructor Create(APid: Cardinal; AIntervalMs: Integer = PROFILE_INTERVAL_MS;
      AOtherThreads: Boolean = False);
    destructor Destroy; override;
    { Durdurur, bekler ve toplananlari verir; bir kez cagrilir }
    function Finish: TProfileData;
    { Debugger programi durdurdugunda (breakpoint, adimlama, exception) True:
      o sure ne is ne bosta sayilir. Her is parcacigindan cagrilabilir. }
    property DebugStop: Boolean read FDebugStop write FDebugStop;
  end;

implementation

uses
  System.SysUtils, System.Diagnostics, System.Win.Registry, Winapi.MMSystem,
  Winapi.TlHelp32, System.Generics.Defaults;

const
  MAX_SAMPLES = 30000; // birbirinden farkli ardisik yigin
  FIND_MS = 500;
  STUB_BYTES = 32;     // sistem cagrisi yapan yordamin boyu
  CPU_WINDOW_US = 150; // yigin okunmadan once islemci kullaniminin olculdugu sure
  { Sleep sistemin saat vurusunda uyandirir; programin zamanlayicilari da ayni
    vurusta calisir. IDE arkada kalinca Windows vurusu 15,6 ms'ye cikarir
    (timeBeginPeriod gorunmeyen surecte gecmez) ve her ornek zamanlayici isine
    denk gelir: is suresi birkac kat fazla gorunur. Bu yuzden vurusa bagli
    olmayan yuksek cozunurluklu zamanlayici kullanilir ve aralik her seferinde
    rastgele bu kadar oynatilir. }
  JITTER_US = 4000;
  OTHERS_FIND_US = 500000;   // yeni is parcaciklari bu aralikla aranir
  OTHER_BUSY_PERCENT = 25;   // araligin en az bu kadarinda calistiysa yigini okunur
  MAX_OTHER_SAMPLES = 8000;
  MAX_THREADS = 8;           // sonuca giren is parcacigi sayisi
  MIN_THREAD_MS = 10;
  CREATE_WAITABLE_TIMER_HIGH_RESOLUTION = 2;

function OpenThread(dwDesiredAccess: DWORD; bInheritHandle: BOOL;
  dwThreadId: DWORD): THandle; stdcall; external kernel32 name 'OpenThread';
function QueryThreadCycleTime(ThreadHandle: THandle; var CycleTime: UInt64): BOOL;
  stdcall; external kernel32 name 'QueryThreadCycleTime';

function CreateWaitableTimerExW(lpTimerAttributes: Pointer; lpTimerName: PWideChar;
  dwFlags, dwDesiredAccess: DWORD): THandle; stdcall;
  external kernel32 name 'CreateWaitableTimerExW';

function ProcessorMhz: Cardinal;
var
  Reg: TRegistry;
begin
  Result := 0;
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_LOCAL_MACHINE;
    if Reg.OpenKeyReadOnly('HARDWARE\DESCRIPTION\System\CentralProcessor\0') and
       Reg.ValueExists('~MHz') then
      Result := Cardinal(Reg.ReadInteger('~MHz'));
  except
    Result := 0;
  end;
  Reg.Free;
end;

destructor TProfiler.TOther.Destroy;
begin
  if Handle <> 0 then
    CloseHandle(Handle);
  Samples.Free;
  inherited;
end;

{ Programin is parcacigina verdigi ad (NameThreadForDebugging); yoksa bos }
function ThreadNameOf(AThread: THandle): string;
type
  TGetDescription = function(hThread: THandle; out Description: PWideChar): HRESULT; stdcall;
var
  Get: TGetDescription;
  P: PWideChar;
begin
  Result := '';
  @Get := GetProcAddress(GetModuleHandle(kernel32), 'GetThreadDescription');
  if not Assigned(Get) then
    Exit;
  P := nil;
  if Succeeded(Get(AThread, P)) and (P <> nil) then
  begin
    Result := P;
    LocalFree(HLOCAL(P));
  end;
end;

constructor TProfiler.Create(APid: Cardinal; AIntervalMs: Integer;
  AOtherThreads: Boolean);
const
  NAMES: array[0..2] of PAnsiChar = ('NtUserWaitMessage', 'NtUserGetMessage',
    'NtUserMsgWaitForMultipleObjectsEx');
var
  Module: HMODULE;
  P: Pointer;
  Name: PAnsiChar;
begin
  FPid := APid;
  FInterval := AIntervalMs;
  if FInterval < 1 then
    FInterval := 1;
  FSamples := TList<TStackSample>.Create;
  FMhz := ProcessorMhz;
  FData.IntervalMs := FInterval;
  FOthers := TObjectList<TOther>.Create(True);
  FClasses := TDictionary<UInt64, TClassName>.Create;
  FOtherThreads := AOtherThreads and (FMhz > 0); // calisma, dongu sayacindan anlasilir
  Module := GetModuleHandle('win32u.dll');
  if Module <> 0 then
    for Name in NAMES do
    begin
      P := GetProcAddress(Module, Name);
      if P <> nil then
      begin
        FIdleStubs := FIdleStubs + [UInt64(NativeUInt(P))];
        if Name = NAMES[High(NAMES)] then
          FWaitStub := UInt64(NativeUInt(P));
      end;
    end;
  inherited Create(False);
end;

destructor TProfiler.Destroy;
begin
  Terminate;
  WaitForSingleObject(Handle, INFINITE); // TThread.WaitFor IDE'nin islerini araya sokar
  inherited;
  FClasses.Free;
  FOthers.Free;
  FReader.Free;
  if FThread <> 0 then
    CloseHandle(FThread);
  FSamples.Free;
end;

function TProfiler.Finish: TProfileData;
var
  O: TOther;
  T: TThreadProfile;
begin
  Terminate;
  WaitForSingleObject(Handle, INFINITE);
  FData.ActiveMs := FData.TotalMs - FData.IdleMs;
  FData.NoThread := (FReader = nil) or not FReader.Supported;
  FData.Freeze := Default(TFreeze);
  FData.Freeze.Profile := True;
  FData.Freeze.CpuPercent := -1;
  FData.Freeze.StartTick := FStartTick;
  FData.Freeze.EndTick := FStartTick + UInt64(FData.ActiveMs);
  FData.Freeze.Samples := FSamples.ToArray;
  FData.Freeze.Classes := FClasses.Values.ToArray;
  if FReader <> nil then
    FData.Freeze.Modules := FReader.Ranges;
  FSamples.Clear;
  for O in FOthers do
    if O.BusyMs >= MIN_THREAD_MS then
    begin
      T := Default(TThreadProfile);
      T.ThreadId := O.ThreadId;
      T.Name := ThreadNameOf(O.Handle);
      T.BusyMs := O.BusyMs;
      T.CpuMs := O.CpuUs div 1000;
      T.Freeze.Profile := True;
      T.Freeze.CpuPercent := -1;
      T.Freeze.StartTick := FStartTick;
      T.Freeze.EndTick := FStartTick + UInt64(O.BusyMs);
      T.Freeze.Samples := O.Samples.ToArray;
      T.Freeze.Modules := FData.Freeze.Modules;
      T.Freeze.Classes := FData.Freeze.Classes;
      FData.Threads := FData.Threads + [T];
    end;
  FOthers.Clear;
  TArray.Sort<TThreadProfile>(FData.Threads, TComparer<TThreadProfile>.Construct(
    function(const A, B: TThreadProfile): Integer
    begin
      Result := B.BusyMs - A.BusyMs;
    end));
  if Length(FData.Threads) > MAX_THREADS then
    SetLength(FData.Threads, MAX_THREADS);
  Result := FData;
end;

{ Yeni ornegin cercevelerindeki nesnelerin sinifini bulur: temel siniftaki kod
  calisirken hangi turetilmis sinifin nesnesi icin calistigi boylece gorulur.
  Siniflarin adi ilk goruldugunde okunur; surec bittikten sonra okunamaz. }
procedure TProfiler.FindClasses(var ASample: TStackSample);
var
  i, Guard: Integer;
  V, Parent: UInt64;
  C: TClassName;
begin
  if Length(ASample.Selfs) = Length(ASample.Stack) then
  begin
    SetLength(ASample.Vmts, Length(ASample.Stack));
    for i := 0 to High(ASample.Stack) do
    begin
      V := FReader.ClassAt(ASample.Selfs[i], ASample.Starts[i]);
      ASample.Vmts[i] := V;
      Guard := 0;
      while (V <> 0) and not FClasses.ContainsKey(V) and (Guard < 64) do
      begin
        C := Default(TClassName);
        C.Vmt := V;
        if not FReader.ClassInfo(V, C.Name, Parent) then
        begin
          ASample.Vmts[i] := 0;
          Break;
        end;
        C.Parent := Parent;
        FClasses.Add(V, C);
        V := Parent;
        Inc(Guard);
      end;
    end;
  end;
  ASample.Selfs := nil; // yalniz ornek alinirken gerekir
end;

procedure TProfiler.FindOthers;
var
  Snap: THandle;
  E: TThreadEntry32;
  O: TOther;
  Known: Boolean;
begin
  Snap := CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
  if Snap = INVALID_HANDLE_VALUE then
    Exit;
  try
    E.dwSize := SizeOf(E);
    if Thread32First(Snap, E) then
      repeat
        if (E.th32OwnerProcessID <> FPid) or (E.th32ThreadID = FThreadId) then
          Continue;
        Known := False;
        for O in FOthers do
          if O.ThreadId = E.th32ThreadID then
          begin
            Known := True;
            Break;
          end;
        if Known then
          Continue;
        O := TOther.Create;
        O.ThreadId := E.th32ThreadID;
        O.Handle := TStackReader.OpenForCapture(O.ThreadId);
        O.Samples := TList<TStackSample>.Create;
        if (O.Handle = 0) or not QueryThreadCycleTime(O.Handle, O.Cycles) then
          O.Free
        else
          FOthers.Add(O);
      until not Thread32Next(Snap, E);
  finally
    CloseHandle(Snap);
  end;
end;

procedure TProfiler.TakeOthers(ANowUs: Int64);
var
  O: TOther;
  S, Last: TStackSample;
  C: UInt64;
  ElapsedUs, CpuUs: Int64;
  i, L: Integer;
begin
  if ANowUs - FOthersFind >= OTHERS_FIND_US then
  begin
    FOthersFind := ANowUs;
    FindOthers;
  end;
  ElapsedUs := ANowUs - FOthersUs;
  if ElapsedUs < 1000 then
    Exit;
  FOthersUs := ANowUs;
  for O in FOthers do
  begin
    if (O.Handle = 0) or not QueryThreadCycleTime(O.Handle, C) then
      Continue;
    CpuUs := Int64((C - O.Cycles) div FMhz);
    O.Cycles := C;
    Inc(O.CpuUs, CpuUs);
    if CpuUs * 100 < ElapsedUs * OTHER_BUSY_PERCENT then
    begin
      O.LastBusy := False;
      Continue;
    end;
    if CpuUs > ElapsedUs then
      CpuUs := ElapsedUs;
    Inc(O.CarryUs, ElapsedUs);
    S := Default(TStackSample);
    S.Ms := O.CarryUs div 1000;
    if S.Ms <= 0 then
      Continue;
    Dec(O.CarryUs, Int64(S.Ms) * 1000);
    S.CpuMs := (Int64(S.Ms) * CpuUs + ElapsedUs div 2) div ElapsedUs;
    S.Stack := FReader.CaptureThread(O.Handle);
    S.Selfs := FReader.LastSelfs;
    if S.Stack = nil then
    begin
      O.LastBusy := False;
      Continue;
    end;
    Inc(O.BusyMs, S.Ms);
    L := O.Samples.Count - 1;
    if O.LastBusy and (L >= 0) then
    begin
      Last := O.Samples[L];
      if (Length(Last.Stack) = Length(S.Stack)) and
         CompareMem(@Last.Stack[0], @S.Stack[0], Length(S.Stack) * SizeOf(UInt64)) then
      begin
        Inc(Last.Ms, S.Ms);
        Inc(Last.CpuMs, S.CpuMs);
        O.Samples[L] := Last;
        Continue;
      end;
    end;
    O.LastBusy := True;
    if O.Samples.Count >= MAX_OTHER_SAMPLES then
    begin
      FData.Truncated := True;
      Continue;
    end;
    SetLength(S.Starts, Length(S.Stack));
    for i := 0 to High(S.Stack) do
      S.Starts[i] := FReader.RoutineStart(S.Stack[i] - UInt64(Ord(i > 0)));
    FindClasses(S);
    O.Samples.Add(S);
  end;
end;

function TProfiler.FindThread: Boolean;
begin
  FThreadId := MainThreadIdOf(FPid);
  if FThreadId = 0 then
    Exit(False);
  FReader := TStackReader.Create(FPid, FThreadId);
  FThread := OpenThread($0800 {THREAD_QUERY_LIMITED_INFORMATION}, False, FThreadId);
  Result := True;
end;

function TProfiler.ThreadCpu100ns: Int64;
var
  C, E, K, U: TFileTime;
  Cycles: UInt64;
begin
  Result := -1;
  { GetThreadTimes saat vurusuyla (15,6 ms) sayar: zamanlayiciyla uyanip kisa
    calisan is hic sayilmaz. Islemci dongusu sayaci her calismayi sayar. }
  if (FThread <> 0) and (FMhz > 0) and QueryThreadCycleTime(FThread, Cycles) then
    Exit(Int64(Cycles div FMhz) * 10);
  if (FThread <> 0) and GetThreadTimes(FThread, C, E, K, U) then
    Result := (Int64(K.dwHighDateTime) shl 32 or K.dwLowDateTime) +
      (Int64(U.dwHighDateTime) shl 32 or U.dwLowDateTime);
end;

{ Ana is parcacigi mesaj mi bekliyor. MsgWaitForMultipleObjects ile beklemek her
  zaman bosta olmak degildir: TThread.WaitFor gibi yordamlar bir olay yordaminin
  icinden boyle bekler; gonderilen mesajlar yanitlanir ama fare ve klavye
  islenmez, ekran takilir. Yiginin asagisinda user32 (pencere yordami cagrisi)
  varsa bekleme bir olayin icindedir ve is suresi sayilir. }
function TProfiler.IsIdle(const AStack: TArray<UInt64>): Boolean;
var
  Stub, A: UInt64;
  i: Integer;
  Name: string;
begin
  Result := False;
  A := AStack[0];
  for Stub in FIdleStubs do
    if (A >= Stub) and (A < Stub + STUB_BYTES) then
    begin
      Result := SameText(ModuleNameOf(FReader.Ranges, A), 'win32u.dll');
      if Result and (Stub = FWaitStub) then
      begin
        // bastaki user32 / win32u halkalari beklemenin kendisi
        i := 1;
        while i <= High(AStack) do
        begin
          Name := ModuleNameOf(FReader.Ranges, AStack[i]);
          if not SameText(Name, 'user32.dll') and not SameText(Name, 'win32u.dll') then
            Break;
          Inc(i);
        end;
        for i := i to High(AStack) do
          if SameText(ModuleNameOf(FReader.Ranges, AStack[i]), 'user32.dll') then
            Exit(False);
      end;
      Exit;
    end;
end;

procedure TProfiler.Take(ANowUs: Int64);
var
  S: TStackSample;
  Last: TStackSample;
  Cpu: Int64;
  i, L, DeltaCpu: Integer;
  C0, C1: UInt64;
  Q0, Q1, Freq, Us: Int64;
begin
  S.Ms := (ANowUs - FLastUs) div 1000;
  if S.Ms <= 0 then
    Exit;
  Inc(FLastUs, Int64(S.Ms) * 1000); // artan mikrosaniyeler sonraki ornege kalir
  S.CpuMs := 0;
  Cpu := ThreadCpu100ns;
  if (Cpu >= 0) and (FLastCpu >= 0) then
  begin
    S.CpuMs := (Cpu - FLastCpu) div 10000;
    Inc(FLastCpu, Int64(S.CpuMs) * 10000);
  end
  else
    FLastCpu := Cpu;
  DeltaCpu := S.CpuMs; // iki ornek arasi: yalniz toplam icin
  if FDebugStop then
  begin
    Inc(FData.DebugMs, S.Ms);
    FLastIdle := True; // sonraki ornek oncekiyle birlesmesin
    Exit;
  end;
  if (FThread <> 0) and (FMhz > 0) and QueryThreadCycleTime(FThread, C0) and
     QueryPerformanceFrequency(Freq) and QueryPerformanceCounter(Q0) then
  begin
    repeat
      QueryPerformanceCounter(Q1);
      Us := (Q1 - Q0) * 1000000 div Freq;
    until Us >= CPU_WINDOW_US;
    if QueryThreadCycleTime(FThread, C1) then
    begin
      C1 := (C1 - C0) div FMhz; // mikrosaniye
      if C1 > UInt64(Us) then
        C1 := UInt64(Us);
      S.CpuMs := (Int64(S.Ms) * Int64(C1) + Us div 2) div Us;
    end;
  end;
  S.Stack := FReader.Capture;
  S.Selfs := FReader.LastSelfs;
  if S.Stack = nil then
  begin
    Inc(FData.LostMs, S.Ms);
    FLastIdle := True; // sonraki ornek oncekiyle birlesmesin
    if (FThread <> 0) and (WaitForSingleObject(FThread, 0) = WAIT_OBJECT_0) then
      Terminate; // is parcacigi bitti
    Exit;
  end;
  Inc(FData.Samples);
  Inc(FData.TotalMs, S.Ms);
  Inc(FData.CpuMs, DeltaCpu);
  if IsIdle(S.Stack) then
  begin
    Inc(FData.IdleMs, S.Ms);
    FLastIdle := True;
    Exit;
  end;
  L := FSamples.Count - 1;
  if not FLastIdle and (L >= 0) then
  begin
    Last := FSamples[L];
    if (Length(Last.Stack) = Length(S.Stack)) and
       CompareMem(@Last.Stack[0], @S.Stack[0], Length(S.Stack) * SizeOf(UInt64)) then
    begin
      Inc(Last.Ms, S.Ms);
      Inc(Last.CpuMs, S.CpuMs);
      FSamples[L] := Last;
      Exit;
    end;
  end;
  FLastIdle := False;
  if FSamples.Count >= MAX_SAMPLES then
  begin
    // sure sayilmaya devam eder ama agaca girmez; bosta sayilir ki oranlar bozulmasin
    FData.Truncated := True;
    Inc(FData.IdleMs, S.Ms);
    Exit;
  end;
  SetLength(S.Starts, Length(S.Stack));
  for i := 0 to High(S.Stack) do
    S.Starts[i] := FReader.RoutineStart(S.Stack[i] - UInt64(Ord(i > 0)));
  FindClasses(S);
  FSamples.Add(S);
end;

procedure TProfiler.Execute;
var
  SW: TStopwatch;
  NowUs, LastFind, Due: Int64;
  Seed: Cardinal;
  Jitter: Integer;
  Timer: THandle;
begin
  Seed := GetTickCount;
  Timer := CreateWaitableTimerExW(nil, nil, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION,
    $1F0003 {TIMER_ALL_ACCESS}); // eski Windows'ta 0: Sleep kullanilir
  NameThreadForDebugging('BarutAliDiag.Profile');
  FStartTick := GetTickCount64;
  timeBeginPeriod(1); // Sleep'in adimi 1 ms olsun
  try
    SW := TStopwatch.StartNew;
    LastFind := -FIND_MS * 1000;
    FLastCpu := -1;
    while not Terminated do
    begin
      NowUs := SW.ElapsedTicks * 1000000 div TStopwatch.Frequency;
      if FReader = nil then
      begin
        if NowUs - LastFind >= FIND_MS * 1000 then
        begin
          LastFind := NowUs;
          if FindThread then
          begin
            if not FReader.Supported then
              Exit;
            FLastUs := NowUs;
            FLastCpu := ThreadCpu100ns;
            FOthersUs := NowUs;
            FOthersFind := NowUs - OTHERS_FIND_US;
          end;
        end;
      end
      else
      begin
        Take(NowUs);
        if FOtherThreads and not Terminated then
          TakeOthers(NowUs);
      end;
      Seed := Seed * 1103515245 + 12345;
      Jitter := JITTER_US;
      if Jitter > FInterval * 400 then
        Jitter := FInterval * 400; // kisa aralikta oynama da kuculur
      Due := Int64(FInterval) * 1000 - Jitter div 2 + Int64((Seed shr 8) mod Cardinal(Jitter));
      if Due < 1000 then
        Due := 1000;
      Due := -Due * 10; // 100 ns, simdiden itibaren
      if (Timer <> 0) and SetWaitableTimer(Timer, Due, 0, nil, nil, False) then
        WaitForSingleObject(Timer, 1000)
      else
        Sleep(FInterval);
    end;
  finally
    timeEndPeriod(1);
    if Timer <> 0 then
      CloseHandle(Timer);
  end;
end;

end.
