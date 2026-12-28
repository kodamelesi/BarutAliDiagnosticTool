unit BarutAliDiag.PcInfo;

{ Rapordaki bilgisayar bilgileri. Kullanici adi, IP ve seri numarasi bilerek yoktur;
  rapor baskasina gonderilebilir. }

interface

type
  TPcInfo = record
    Name: string;
    UpTime: string;          // '1 sa 20 dk'
    Locale: string;
    Remote: Boolean;         // uzak masaustu
    OsName, OsVersion: string;
    CpuName: string;
    CpuCores, CpuThreads, CpuMHz: Integer;
    RamTotal, RamFree: Int64;
    Gpus: TArray<string>;    // goruntu veren basta
    Screens: TArray<string>; // '1920 × 1080, %100'; ana ekran basta
    Drive: string;           // Windows'un surucusu
    DriveTotal, DriveFree: Int64;
    IdeName, IdeVersion: string;
  end;

function ReadPcInfo: TPcInfo;

implementation

uses
  Winapi.Windows, Winapi.MultiMon, Winapi.ShellScaling, System.SysUtils, System.Classes, System.StrUtils,
  System.Win.Registry, System.RegularExpressions, ToolsAPI, BarutAliDiag.Lang;

const
  ALL_GROUPS = $FFFF;
  RELATION_CORE = 0;
  CURRENT_SETTINGS = DWORD(-1); // ENUM_CURRENT_SETTINGS

function GetLogicalProcessorInformationEx(ARelation: DWORD; ABuffer: Pointer;
  var ALength: DWORD): BOOL; stdcall; external kernel32;

function ReadKey(const AKey, AName: string; AView: Cardinal): string;
var
  R: TRegistry;
begin
  Result := '';
  R := TRegistry.Create(KEY_QUERY_VALUE or AView);
  try
    R.RootKey := HKEY_LOCAL_MACHINE;
    if R.OpenKeyReadOnly(AKey) and R.ValueExists(AName) then
      if R.GetDataType(AName) = rdInteger then
        Result := IntToStr(R.ReadInteger(AName))
      else
        Result := R.ReadString(AName);
  finally
    R.Free;
  end;
end;

procedure ReadWindows(var AInfo: TPcInfo);
const
  KEY = '\SOFTWARE\Microsoft\Windows NT\CurrentVersion';

  function Value(const AName: string): string;
  begin
    Result := ReadKey(KEY, AName, KEY_WOW64_64KEY);
  end;

var
  Locale: array[0..LOCALE_NAME_MAX_LENGTH] of Char;
  Wow: BOOL;
  Build: Integer;
  Min: UInt64;
begin
  AInfo.Name := GetEnvironmentVariable('COMPUTERNAME');
  Min := GetTickCount64 div 60000;
  if Min >= 1440 then
    AInfo.UpTime := Format(Tx('%d d %d h'), [Min div 1440, Min mod 1440 div 60])
  else
    AInfo.UpTime := Format(Tx('%d h %d min'), [Min div 60, Min mod 60]);
  if GetUserDefaultLocaleName(Locale, Length(Locale)) > 0 then
    AInfo.Locale := Locale;
  AInfo.Remote := GetSystemMetrics(SM_REMOTESESSION) <> 0;

  Build := StrToIntDef(Value('CurrentBuild'), 0);
  AInfo.OsName := Value('ProductName');
  if Build >= 22000 then // Windows 11 de kendini 'Windows 10' diye yazar
    AInfo.OsName := AInfo.OsName.Replace('Windows 10', 'Windows 11');
  Wow := False;
  AInfo.OsVersion := Format(Tx('%s, build %d.%s, %s'), [Value('DisplayVersion'), Build,
    Value('UBR'), IfThen((SizeOf(Pointer) = 8) or
    (IsWow64Process(GetCurrentProcess, Wow) and Wow), '64 bit', '32 bit')]);
end;

{ 'Intel(R) Core(TM) ... CPU @ 2.70GHz' -> 'Intel Core ...' }
function CleanName(const AName: string): string;
begin
  Result := TRegEx.Replace(AName, '\((R|TM)\)|\bCPU\b|@.*$', '', [roIgnoreCase]);
  Result := Trim(TRegEx.Replace(Result, '\s+', ' '));
end;

procedure ReadCpu(var AInfo: TPcInfo);
const
  KEY = '\HARDWARE\DESCRIPTION\System\CentralProcessor\0';
var
  Buf: TBytes;
  Size, Pos: DWORD;
begin
  AInfo.CpuName := CleanName(ReadKey(KEY, 'ProcessorNameString', 0));
  AInfo.CpuMHz := StrToIntDef(ReadKey(KEY, '~MHz', 0), 0);
  AInfo.CpuThreads := GetActiveProcessorCount(ALL_GROUPS);
  Size := 0;
  GetLogicalProcessorInformationEx(RELATION_CORE, nil, Size);
  SetLength(Buf, Size);
  if (Size > 0) and GetLogicalProcessorInformationEx(RELATION_CORE, Buf, Size) then
  begin
    Pos := 0;
    while Pos + 8 <= Size do // kayit: tur, uzunluk, ...
    begin
      Inc(AInfo.CpuCores);
      if PDWORD(@Buf[Pos + 4])^ = 0 then
        Break;
      Inc(Pos, PDWORD(@Buf[Pos + 4])^);
    end;
  end;
end;

function AddMonitor(AMonitor: HMONITOR; ADC: HDC; ARect: PRect; AData: LPARAM): BOOL; stdcall;
type
  TNames = TArray<string>;
  PNames = ^TNames;
var
  M: TMonitorInfoEx;
  Mode: TDevMode;
  X, Y: UINT;
  S: string;
begin
  Result := True;
  M := Default(TMonitorInfoEx);
  M.cbSize := SizeOf(M);
  if not GetMonitorInfo(AMonitor, @M) then
    Exit;
  Mode := Default(TDevMode);
  Mode.dmSize := SizeOf(Mode);
  if not EnumDisplaySettings(M.szDevice, CURRENT_SETTINGS, Mode) then
    Exit;
  S := Format('%d × %d', [Mode.dmPelsWidth, Mode.dmPelsHeight]);
  if Succeeded(GetDpiForMonitor(AMonitor, MDT_EFFECTIVE_DPI, X, Y)) then
    S := S + Format(Tx(', %d%%'), [MulDiv(X, 100, 96)]);
  if M.dwFlags and MONITORINFOF_PRIMARY <> 0 then
    PNames(AData)^ := [S] + PNames(AData)^
  else
    PNames(AData)^ := PNames(AData)^ + [S];
end;

procedure ReadDisplay(var AInfo: TPcInfo);
var
  D: TDisplayDevice;
  i: Integer;
  Name: string;
  Active, Idle: TArray<string>;
  Old: DPI_AWARENESS_CONTEXT;
begin
  D := Default(TDisplayDevice);
  D.cb := SizeOf(D);
  i := 0;
  while EnumDisplayDevices(nil, i, D, 0) do
  begin
    Name := CleanName(D.DeviceString);
    // her cikis ayri satirdir, kart bir kez yazilir
    if (Name <> '') and (D.StateFlags and DISPLAY_DEVICE_MIRRORING_DRIVER = 0) then
      if D.StateFlags and DISPLAY_DEVICE_ATTACHED_TO_DESKTOP <> 0 then
      begin
        if IndexStr(Name, Active) < 0 then
          Active := Active + [Name];
      end
      else if IndexStr(Name, Idle) < 0 then
        Idle := Idle + [Name];
    Inc(i);
  end;
  for Name in Idle do
    if IndexStr(Name, Active) < 0 then
      Active := Active + [Name];
  AInfo.Gpus := Active;

  // Delphi olcek bilmez kipte calissa da gercek olcek okunur
  Old := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  try
    EnumDisplayMonitors(0, nil, @AddMonitor, LPARAM(@AInfo.Screens));
  finally
    if Old <> DPI_AWARENESS_CONTEXT(0) then
      SetThreadDpiAwarenessContext(Old);
  end;
end;

procedure ReadMemoryAndDrive(var AInfo: TPcInfo);
var
  M: TMemoryStatusEx;
  Free, Total: Int64;
begin
  M := Default(TMemoryStatusEx);
  M.dwLength := SizeOf(M);
  if GlobalMemoryStatusEx(M) then
  begin
    AInfo.RamTotal := M.ullTotalPhys;
    AInfo.RamFree := M.ullAvailPhys;
  end;
  AInfo.Drive := GetEnvironmentVariable('SystemDrive');
  if GetDiskFreeSpaceEx(PChar(AInfo.Drive + '\'), Free, Total, nil) then
  begin
    AInfo.DriveTotal := Total;
    AInfo.DriveFree := Free;
  end;
end;

procedure ReadIde(var AInfo: TPcInfo);
var
  Services: IOTAServices;
  Sku: IOTAVersionSKUInfoService290;
  M: TMatch;
  Major, Minor, Release, Build: Cardinal;
  FileName: string;
  Info: TBytes;
  Size, Dummy: DWORD;
  Fixed: PVSFixedFileInfo;
begin
  if Supports(BorlandIDEServices, IOTAServices, Services) then
  begin
    AInfo.IdeName := Services.GetProductIdentifier.Replace('Delphi ', '');
    // 'Delphi 13 and C++Builder 13 Update 2' -> 13.2
    // HKLM altindaki surum anahtari IDE'ninkiyle ayni ad: ...\BDS\37.0
    M := TRegEx.Match(ReadKey('\SOFTWARE\Embarcadero\BDS\' +
      ExtractFileName(Services.GetBaseRegistryKey) + '\InstalledUpdates',
      'Main Product Update', KEY_WOW64_32KEY), 'Update (\d+)');
    if M.Success and not AInfo.IdeName.Contains('.') then
      AInfo.IdeName := AInfo.IdeName + '.' + M.Groups[1].Value;
  end;
  if Supports(BorlandIDEServices, IOTAVersionSKUInfoService290, Sku) then
    AInfo.IdeName := Trim(AInfo.IdeName + ' ' + Sku.SKUName);

  AInfo.IdeVersion := {$IFDEF WIN64}'64 bit'{$ELSE}'32 bit'{$ENDIF};
  FileName := ParamStr(0);
  Size := GetFileVersionInfoSize(PChar(FileName), Dummy);
  SetLength(Info, Size);
  if (Size > 0) and GetFileVersionInfo(PChar(FileName), 0, Size, Info) and
     VerQueryValue(Info, '\', Pointer(Fixed), Dummy) then
  begin
    Major := HiWord(Fixed.dwFileVersionMS);
    Minor := LoWord(Fixed.dwFileVersionMS);
    Release := HiWord(Fixed.dwFileVersionLS);
    Build := LoWord(Fixed.dwFileVersionLS);
    AInfo.IdeVersion := AInfo.IdeVersion + Format(', %d.%d.%d.%d', [Major, Minor, Release, Build]);
  end;
end;

function ReadPcInfo: TPcInfo;
begin
  Result := Default(TPcInfo);
  ReadWindows(Result);
  ReadCpu(Result);
  ReadMemoryAndDrive(Result);
  ReadDisplay(Result);
  ReadIde(Result);
end;

end.
