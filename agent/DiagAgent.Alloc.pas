unit DiagAgent.Alloc;

{ BarutAli Diagnostic Tool: nesneleri hangi kodun olusturdugunu kaydeden ajan birimi.

  Panel, Bellek sekmesinde secilen sinifin nesne boyunu ajanla paylasilan bellek
  alanina yazar. Ajan o boydaki her ayirmada cagri yiginini ayni alana kaydeder,
  blok serbest birakilinca kaydi siler. Boylece alanda yalniz hala yasayan
  bloklar kalir; panel bunlardan aranan sinifa ait olanlari secip yiginlari
  kaynak satirina cevirir.

  Izleme kapaliyken (panel bir boy yazmamisken) her ayirmanin maliyeti bir
  karsilastirmadir. Ayirma sirasinda bellek ayrilmaz, metin islenmez, pipe
  kullanilmaz.

  Bu unit hedef UYGULAMAYA eklenir, IDE paketine degil. Baska bir bellek
  yoneticisi (FastMM gibi) kullaniliyorsa ondan SONRA baslatilmalidir: uses
  listesinde onun ardina yazin. }

interface

{$Q-}{$R-} // karma hesabi tasar; kanca icinde denetim istenmez

const
  ALLOC_MAGIC = $41444C45;
  ALLOC_VERSION = 2;
  ALLOC_FRAMES = 62;
  ALLOC_SLOTS = 65536; // ikinin kuvveti
  ALLOC_PROBES = 24;
  ALLOC_TOMBSTONE = 1; // silinmis kayit; arama surer

type
  PAllocEntry = ^TAllocEntry;
  TAllocEntry = record
    Seq: Cardinal;     // tek: yaziliyor
    Depth: Cardinal;
    Address: UInt64;   // 0: bos
    Frames: array[0..ALLOC_FRAMES - 1] of UInt64; // en icteki basta
  end;

  PAllocShared = ^TAllocShared;
  TAllocShared = record
    Magic, Version: Cardinal;
    PtrSize, Slots: Cardinal;
    WatchSize: Int64;  // panel yazar; 0: izleme kapali
    Recorded: Int64;   // ajan yazar: kaydedilen ayirma
    Dropped: Int64;    // yer bulunamayan ayirma
    Live: Int64;       // alandaki kayit
    Reserved: array[0..3] of Int64;
    Entries: array[0..ALLOC_SLOTS - 1] of TAllocEntry;
  end;

{ Paylasilan alanin adi; panel ayni adi acar }
function AllocMapName(APid: Cardinal): string;

implementation

uses
  Winapi.Windows, System.SysUtils;

{$IF SizeOf(TAllocEntry) <> 512}
  {$MESSAGE ERROR 'TAllocEntry 512 bayt olmali'}
{$IFEND}

function RtlCaptureStackBackTrace(AFramesToSkip, AFramesToCapture: Cardinal;
  ABackTrace: Pointer; ABackTraceHash: PCardinal): Word; stdcall;
  external kernel32 name 'RtlCaptureStackBackTrace';

var
  GOld: TMemoryManagerEx;
  GShared: PAllocShared = nil;
  GMapping: THandle = 0;
  GLock: Integer = 0;
  GInstalled: Boolean = False;

function AllocMapName(APid: Cardinal): string;
begin
  Result := Format('Local\BarutAliDiagAlloc-%d', [APid]);
end;

procedure Lock; inline;
begin
  while AtomicCmpExchange(GLock, 1, 0) <> 0 do
    SwitchToThread;
end;

procedure Unlock; inline;
begin
  GLock := 0;
end;

function SlotOf(AAddress: UInt64): Cardinal; inline;
begin
  Result := Cardinal((AAddress shr 3) * 2654435761) and (ALLOC_SLOTS - 1);
end;

{$IFDEF CPUX86}
var
  GCodeLow: NativeUInt = 0;  // programin kod bolumu
  GCodeHigh: NativeUInt = 0;

function StackPointer: Pointer;
asm
  mov eax, esp
end;

function StackLimit: Pointer;
asm
  mov eax, fs:[4]
end;

{ Programin ilk calistirilabilir bolumunun sinirlari }
procedure FindCode;
var
  Dos: PImageDosHeader;
  Nt: PImageNtHeaders;
  Section: PImageSectionHeader;
  i: Integer;
begin
  Dos := PImageDosHeader(HInstance);
  Nt := PImageNtHeaders(NativeUInt(Dos) + NativeUInt(Dos._lfanew));
  Section := PImageSectionHeader(NativeUInt(@Nt.OptionalHeader) +
    Nt.FileHeader.SizeOfOptionalHeader);
  for i := 0 to Nt.FileHeader.NumberOfSections - 1 do
  begin
    if Section.Characteristics and IMAGE_SCN_MEM_EXECUTE <> 0 then
    begin
      GCodeLow := HInstance + Section.VirtualAddress;
      GCodeHigh := GCodeLow + Section.Misc.VirtualSize;
      Exit;
    end;
    Inc(Section);
  end;
end;

{ 32 bit: Delphi yordamlarinin cogu yigin cercevesi kurmaz, Windows'un yigin
  okuyucusu ilk cercevede kalir. Yigindaki sozcuklerden programin koduna donen
  ve bir cagri komutunun ardini gosterenler alinir. Eski cagrilardan kalmis bir
  donus adresi de girebilir. }
function CaptureStack(AFrames: Pointer): Integer;
const
  MAX_WORDS = 2048;
var
  P, Top: PNativeUInt;
  V: NativeUInt;
  Words: Integer;
  B: PByte;
  Out: PPointer;
begin
  Result := 0;
  if GCodeHigh = 0 then
    Exit;
  P := StackPointer;
  Top := StackLimit;
  Out := AFrames;
  Words := 0;
  while (NativeUInt(P) < NativeUInt(Top)) and (Words < MAX_WORDS) and
        (Result < ALLOC_FRAMES) do
  begin
    V := P^;
    // cikti dizisi de yiginda: az once yazilanlar yeniden okunmasin
    if (NativeUInt(P) >= NativeUInt(AFrames)) and
       (NativeUInt(P) < NativeUInt(AFrames) + ALLOC_FRAMES * SizeOf(Pointer)) then
      V := 0;
    if (V >= GCodeLow + 8) and (V < GCodeHigh) then
    begin
      B := PByte(V);
      // call rel32; call [reg], call [reg+d8], call [mem] veya call [reg+d32]
      if (B[-5] = $E8) or
         ((B[-2] = $FF) and (B[-1] and $38 = $10)) or
         ((B[-3] = $FF) and (B[-2] and $38 = $10)) or
         ((B[-6] = $FF) and (B[-5] and $38 = $10)) then
      begin
        Out^ := Pointer(V);
        Inc(Out);
        Inc(Result);
      end;
    end;
    Inc(P);
    Inc(Words);
  end;
end;
{$ELSE}
function CaptureStack(AFrames: Pointer): Integer; inline;
begin
  Result := RtlCaptureStackBackTrace(2, ALLOC_FRAMES, AFrames, nil);
end;
{$ENDIF}

{ Yeni blogu ve cagri yiginini kaydeder }
procedure Note(P: Pointer);
var
  Frames: array[0..ALLOC_FRAMES - 1] of Pointer;
  Depth, i: Integer;
  Probe, Slot: Cardinal;
  A: UInt64;
  E, Found, Free: PAllocEntry;
begin
  Depth := CaptureStack(@Frames);
  A := UInt64(NativeUInt(P));
  Slot := SlotOf(A);
  Lock;
  Found := nil;
  Free := nil;
  for Probe := 0 to ALLOC_PROBES - 1 do
  begin
    E := @GShared.Entries[(Slot + Probe) and (ALLOC_SLOTS - 1)];
    if E.Address = A then
    begin
      Found := E;
      Break;
    end;
    if (E.Address = ALLOC_TOMBSTONE) and (Free = nil) then
      Free := E;
    if E.Address = 0 then
    begin
      if Free = nil then
        Free := E;
      Break;
    end;
  end;
  E := Found;
  if E = nil then
  begin
    E := Free;
    if E <> nil then
      Inc(GShared.Live);
  end;
  if E = nil then
    Inc(GShared.Dropped)
  else
  begin
    Inc(E.Seq);
    E.Address := A;
    E.Depth := Depth;
    for i := 0 to Depth - 1 do
      E.Frames[i] := UInt64(NativeUInt(Frames[i]));
    Inc(E.Seq);
    Inc(GShared.Recorded);
  end;
  Unlock;
end;

{ Blok kayitliysa kaydini siler }
procedure Forget(P: Pointer);
var
  Probe, Slot: Cardinal;
  A: UInt64;
  E: PAllocEntry;
  Found: Boolean;
begin
  A := UInt64(NativeUInt(P));
  Slot := SlotOf(A);
  // kilitsiz on bakis: cogu blok kayitli degildir ve ilk yuva bostur
  Found := False;
  for Probe := 0 to ALLOC_PROBES - 1 do
  begin
    E := @GShared.Entries[(Slot + Probe) and (ALLOC_SLOTS - 1)];
    if E.Address = A then
    begin
      Found := True;
      Break;
    end;
    if E.Address = 0 then
      Break;
  end;
  if not Found then
    Exit;
  Lock;
  for Probe := 0 to ALLOC_PROBES - 1 do
  begin
    E := @GShared.Entries[(Slot + Probe) and (ALLOC_SLOTS - 1)];
    if E.Address = A then
    begin
      Inc(E.Seq);
      E.Address := ALLOC_TOMBSTONE;
      E.Depth := 0;
      Inc(E.Seq);
      Dec(GShared.Live);
      Break;
    end;
    if E.Address = 0 then
      Break;
  end;
  Unlock;
end;

function HookGetMem(Size: NativeInt): Pointer;
begin
  Result := GOld.GetMem(Size);
  if (Size = GShared.WatchSize) and (Result <> nil) then
    Note(Result);
end;

function HookFreeMem(P: Pointer): Integer;
begin
  // once kayit silinir: blok serbest kalinca baska bir is parcacigi ayni adresi alabilir
  if GShared.WatchSize <> 0 then
    Forget(P);
  Result := GOld.FreeMem(P);
end;

function HookReallocMem(P: Pointer; Size: NativeInt): Pointer;
begin
  if GShared.WatchSize <> 0 then
    Forget(P);
  Result := GOld.ReallocMem(P, Size);
end;

procedure Install;
var
  New: TMemoryManagerEx;
begin
  GMapping := CreateFileMapping(INVALID_HANDLE_VALUE, nil, PAGE_READWRITE, 0,
    SizeOf(TAllocShared), PChar(AllocMapName(GetCurrentProcessId)));
  if GMapping = 0 then
    Exit;
  GShared := MapViewOfFile(GMapping, FILE_MAP_ALL_ACCESS, 0, 0, SizeOf(TAllocShared));
  if GShared = nil then
    Exit;
  GShared.Version := ALLOC_VERSION;
  GShared.PtrSize := SizeOf(Pointer);
  GShared.Slots := ALLOC_SLOTS;
  GShared.Magic := ALLOC_MAGIC; // en son: panel alani hazir gorur
{$IFDEF CPUX86}
  FindCode;
{$ENDIF}
  GetMemoryManager(GOld);
  New := GOld;
  New.GetMem := HookGetMem;
  New.FreeMem := HookFreeMem;
  New.ReallocMem := HookReallocMem;
  SetMemoryManager(New);
  GInstalled := True;
end;

initialization
  try
    Install;
  except
    // tanilama kodu uygulamayi asla dusurmemeli
  end;

finalization
  { Kanca yerinde kalir: sonraki birimler kapanirken de bellek birakir ve alan
    surec bitene kadar gecerlidir. Yalniz panel artik hazir gormesin. }
  if GInstalled then
    GShared.Magic := 0;

end.
