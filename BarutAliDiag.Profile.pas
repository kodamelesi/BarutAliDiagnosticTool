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
  donmalarla ortaktir. }

interface

uses
  Winapi.Windows, System.Classes, System.Generics.Collections, BarutAliDiag.Stack,
  BarutAliDiag.Freeze;

const
  PROFILE_INTERVAL_MS = 10;

type
  TProfileData = record
    Freeze: TFreeze;      // bosta gecmeyen ornekler; DurationMs = ActiveMs
    TotalMs: Integer;     // ornek alinabilen toplam sure
    ActiveMs: Integer;    // bosta gecmeyen sure
    IdleMs: Integer;      // mesaj beklenen sure
    CpuMs: Integer;       // is parcaciginin harcadigi islemci zamani
    LostMs: Integer;      // yigin okunamadigi icin sayilmayan sure
    Samples: Integer;     // okunan yigin sayisi
    Truncated: Boolean;   // sinir doldu, sonraki ornekler saklanmadi
    NoThread: Boolean;    // arayuz is parcacigi bulunamadi ya da okunamiyor
  end;

  TProfiler = class(TThread)
  private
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
    FMhz: Cardinal; // islemcinin saat hizi; 0: bilinmiyor
    function FindThread: Boolean;
    function ThreadCpu100ns: Int64;
    function IsIdle(AAddress: UInt64): Boolean;
    procedure Take(ANowUs: Int64);
  protected
    procedure Execute; override;
  public
    constructor Create(APid: Cardinal; AIntervalMs: Integer = PROFILE_INTERVAL_MS);
    destructor Destroy; override;
    { Durdurur, bekler ve toplananlari verir; bir kez cagrilir }
    function Finish: TProfileData;
  end;

implementation

uses
  System.SysUtils, System.Diagnostics, System.Win.Registry, Winapi.MMSystem;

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

constructor TProfiler.Create(APid: Cardinal; AIntervalMs: Integer);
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
  Module := GetModuleHandle('win32u.dll');
  if Module <> 0 then
    for Name in NAMES do
    begin
      P := GetProcAddress(Module, Name);
      if P <> nil then
        FIdleStubs := FIdleStubs + [UInt64(NativeUInt(P))];
    end;
  inherited Create(False);
end;

destructor TProfiler.Destroy;
begin
  Terminate;
  WaitForSingleObject(Handle, INFINITE); // TThread.WaitFor IDE'nin islerini araya sokar
  inherited;
  FReader.Free;
  if FThread <> 0 then
    CloseHandle(FThread);
  FSamples.Free;
end;

function TProfiler.Finish: TProfileData;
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
  if FReader <> nil then
    FData.Freeze.Modules := FReader.Ranges;
  FSamples.Clear;
  Result := FData;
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

function TProfiler.IsIdle(AAddress: UInt64): Boolean;
var
  Stub: UInt64;
begin
  for Stub in FIdleStubs do
    if (AAddress >= Stub) and (AAddress < Stub + STUB_BYTES) then
      Exit(SameText(ModuleNameOf(FReader.Ranges, AAddress), 'win32u.dll'));
  Result := False;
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
  if IsIdle(S.Stack[0]) then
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
  FSamples.Add(S);
end;

procedure TProfiler.Execute;
var
  SW: TStopwatch;
  NowUs, LastFind, Due: Int64;
  Seed: Cardinal;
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
          end;
        end;
      end
      else
        Take(NowUs);
      Seed := Seed * 1103515245 + 12345;
      Due := Int64(FInterval) * 1000 - JITTER_US div 2 + Int64((Seed shr 8) mod JITTER_US);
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
