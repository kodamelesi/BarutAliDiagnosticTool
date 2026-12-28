unit BarutAliDiag.Sampler;

{ Debug edilen surecin CPU ve bellek metriklerini Windows API ile orneklar.
  CPU: GetProcessTimes delta / duvar saati / cekirdek sayisi.
  Bellek: GetProcessMemoryInfo (working set + private bytes).
  Kaynaklar: handle, GDI, USER ve thread sayilari. }

interface

uses
  Winapi.Windows;

type
  TProcSample = record
    CpuPercent: Single;    // 0..100 (tum cekirdeklere gore normalize)
    WorkingSetMB: Single;
    PrivateMB: Single;
    Handles: Integer;
    GdiObjects: Integer;
    UserObjects: Integer;
    Threads: Integer;
  end;

  TProcessSampler = class
  private
    FPid: Cardinal;
    FHandle: THandle;
    FExeName: string;
    FCpuCount: Integer;
    FLastCpu100ns: UInt64;
    FLastWallMs: UInt64;
    FHasLast: Boolean;
    function ReadImageName: string;
  public
    constructor Create;
    destructor Destroy; override;
    function Attach(APid: Cardinal): Boolean;
    procedure Detach;
    { False donerse surec artik yasamiyor demektir. }
    function Sample(out S: TProcSample): Boolean;
    property Pid: Cardinal read FPid;
    property ExeName: string read FExeName;
    property Attached: THandle read FHandle;
  end;

implementation

uses
  System.SysUtils, Winapi.PsAPI, Winapi.TlHelp32;

const
  PROCESS_QUERY_LIMITED_INFORMATION = $1000;

function QueryFullProcessImageNameW(hProcess: THandle; dwFlags: DWORD;
  lpExeName: PWideChar; var lpdwSize: DWORD): BOOL; stdcall;
  external kernel32 name 'QueryFullProcessImageNameW';

function GetProcessHandleCount(hProcess: THandle; var pdwHandleCount: DWORD): BOOL;
  stdcall; external kernel32 name 'GetProcessHandleCount';

function GetGuiResources(hProcess: THandle; uiFlags: DWORD): DWORD; stdcall;
  external user32 name 'GetGuiResources';

function ThreadCountOf(APid: Cardinal): Integer;
var
  Snap: THandle;
  E: TProcessEntry32;
begin
  Result := 0;
  Snap := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if Snap = INVALID_HANDLE_VALUE then
    Exit;
  try
    E.dwSize := SizeOf(E);
    if Process32First(Snap, E) then
      repeat
        if E.th32ProcessID = APid then
          Exit(E.cntThreads);
      until not Process32Next(Snap, E);
  finally
    CloseHandle(Snap);
  end;
end;

constructor TProcessSampler.Create;
var
  SI: TSystemInfo;
begin
  inherited Create;
  GetSystemInfo(SI);
  FCpuCount := Integer(SI.dwNumberOfProcessors);
  if FCpuCount < 1 then
    FCpuCount := 1;
end;

destructor TProcessSampler.Destroy;
begin
  Detach;
  inherited;
end;

function TProcessSampler.ReadImageName: string;
var
  Buf: array[0..MAX_PATH] of Char;
  Len: DWORD;
begin
  Result := '';
  Len := Length(Buf);
  if QueryFullProcessImageNameW(FHandle, 0, Buf, Len) then
    Result := ExtractFileName(Buf);
end;

function TProcessSampler.Attach(APid: Cardinal): Boolean;
var
  H: THandle;
begin
  { Once yeni handle'i acmayi dene; basarisizsa mevcut baglanti bozulmasin
    (debugger bazen ProcessCreated'da gecersiz PID bildirebiliyor). }
  H := OpenProcess(PROCESS_QUERY_INFORMATION, False, APid); // GDI/USER sayimi icin
  if H = 0 then
    H := OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, APid);
  Result := H <> 0;
  if Result then
  begin
    Detach;
    FHandle := H;
    FPid := APid;
    FExeName := ReadImageName;
  end;
end;

procedure TProcessSampler.Detach;
begin
  if FHandle <> 0 then
    CloseHandle(FHandle);
  FHandle := 0;
  FPid := 0;
  FExeName := '';
  FHasLast := False;
end;

function TProcessSampler.Sample(out S: TProcSample): Boolean;
var
  CT, ET, KT, UT: TFileTime;
  Mem: TProcessMemoryCountersEx;
  Cpu100ns, WallMs, DeltaCpu, DeltaWall100ns: UInt64;
  ExitCode, HandleCount: DWORD;
begin
  S := Default(TProcSample);
  Result := False;
  if FHandle = 0 then
    Exit;

  if GetExitCodeProcess(FHandle, ExitCode) and (ExitCode <> STILL_ACTIVE) then
    Exit;

  if not GetProcessTimes(FHandle, CT, ET, KT, UT) then
    Exit;
  Cpu100ns := (UInt64(KT.dwHighDateTime) shl 32 or KT.dwLowDateTime) +
              (UInt64(UT.dwHighDateTime) shl 32 or UT.dwLowDateTime);
  WallMs := GetTickCount64;

  if FHasLast and (WallMs > FLastWallMs) then
  begin
    DeltaCpu := Cpu100ns - FLastCpu100ns;
    DeltaWall100ns := (WallMs - FLastWallMs) * 10000;
    S.CpuPercent := DeltaCpu / DeltaWall100ns / FCpuCount * 100;
    if S.CpuPercent > 100 then
      S.CpuPercent := 100;
  end;
  FLastCpu100ns := Cpu100ns;
  FLastWallMs := WallMs;
  FHasLast := True;

  FillChar(Mem, SizeOf(Mem), 0);
  Mem.cb := SizeOf(Mem);
  if GetProcessMemoryInfo(FHandle, PPROCESS_MEMORY_COUNTERS(@Mem), SizeOf(Mem)) then
  begin
    S.WorkingSetMB := Mem.WorkingSetSize / (1024 * 1024);
    S.PrivateMB := Mem.PrivateUsage / (1024 * 1024);
  end;

  if GetProcessHandleCount(FHandle, HandleCount) then
    S.Handles := HandleCount;
  S.GdiObjects := GetGuiResources(FHandle, 0);  // GR_GDIOBJECTS
  S.UserObjects := GetGuiResources(FHandle, 1); // GR_USEROBJECTS
  S.Threads := ThreadCountOf(FPid);

  Result := True;
end;

end.
