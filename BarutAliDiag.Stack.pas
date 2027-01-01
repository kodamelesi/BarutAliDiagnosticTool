unit BarutAliDiag.Stack;

{ Izlenen programin bir is parcaciginin cagri yiginini okur.

  Is parcacigi yalniz yazmaclari ve yigininin kopyasi alinirken durdurulur
  (mikrosaniyeler); yigin sonra kopyadan, bu surecte cozulur. Programa kod
  eklenmez, programin icinde bir sey calistirilmaz.

  64 bit program: modullerin .pdata bolumundeki cozme (unwind) bilgisi kullanilir.
  32 bit program: cozme bilgisi yoktur; yigindaki donus adresi adaylari, onlerindeki
  CALL komutunun hedefiyle dogrulanarak zincire dizilir, EBP zinciri yardimci olur
  (Walk32).
  32 bit IDE 64 bit programin yazmaclarini okuyamaz, bu durumda kullanilamaz. }

interface

uses
  Winapi.Windows, System.SysUtils, System.Generics.Collections;

type
  TModuleRange = record
    Base: UInt64;
    Size: Cardinal;
    Name: string;
    IsSystem: Boolean; // Windows klasorunden
  end;
  TModuleRanges = TArray<TModuleRange>;

  TStackReader = class
  private type
    TRuntimeFunction = packed record
      BeginRva, EndRva, UnwindRva: Cardinal;
    end;
    TModule = record
      Range: TModuleRange;
      Loaded: Boolean;               // Functions okundu
      Functions: TArray<TRuntimeFunction>;
    end;
  private
    FProcess: THandle;
    FThread: THandle;
    FTarget64: Boolean;
    FModules: TArray<TModule>;       // adrese gore sirali
    FRanges: TModuleRanges;
    FStack: TBytes;
    FStackBase: UInt64;
    FStackSize: NativeUInt;
    FContext: TBytes;
    FRefreshed: Boolean;             // bu okumada modul listesi yenilendi
    FSelfs: TArray<UInt64>;          // son okumada her cercevenin ilk parametre yuvasi
    FSpills: TDictionary<UInt64, Boolean>; // yordam basi -> Self'i yuvasina yaziyor
    FVmts: TDictionary<UInt64, Boolean>;   // adres -> gecerli sinif
    FCalls: TDictionary<UInt64, UInt64>;   // donus adresi -> cagrilan yer (CallTarget)
    function ReadMem(AAddress: UInt64; ABuffer: Pointer; ASize: NativeUInt): Boolean;
    function StackValue(AAddress: UInt64; out AValue: UInt64): Boolean;
    procedure LoadModules;
    function FindModule(AAddress: UInt64): Integer;
    function Context: PByte;
    function Snapshot: Boolean;
{$IFDEF WIN64}
    procedure LoadFunctions(var AModule: TModule);
    function FindFunction(AIndex: Integer; ARva: Cardinal;
      out AFunction: TRuntimeFunction): Boolean;
    function Walk64: TArray<UInt64>;
{$ENDIF}
    function AfterCall(AAddress: UInt64): Boolean;
    function IsFrame(AAddress: UInt64): Boolean;
    function CallTarget(AReturn: UInt64): UInt64;
    function Walk32: TArray<UInt64>;
  public
    constructor Create(APid, AThreadId: Cardinal);
    destructor Destroy; override;
    { En icteki adres basta. Bos: okunamadi }
    function Capture: TArray<UInt64>;
    { Ayni surecin baska bir is parcaciginin yigini. AThread, OpenForCapture ile
      acilmis olmalidir }
    function CaptureThread(AThread: THandle): TArray<UInt64>;
    class function OpenForCapture(AThreadId: Cardinal): THandle; static;
    { Son okumada her cercevenin ilk parametre yuvasindaki deger (64 bit program;
      degilse bos). Metotlarda, yordam Self'i oraya yaziyorsa nesnenin adresidir }
    property LastSelfs: TArray<UInt64> read FSelfs;
    { AStart ile baslayan yordam Self'i yuvasina yaziyorsa (optimizasyonsuz
      derlenmis Delphi metodu) ve ASelf gecerli bir nesneyse sinifinin adresi;
      degilse 0. Sinif, yordamin sinifindan turuyor mu diye ayrica bakilmalidir }
    function ClassAt(ASelf, AStart: UInt64): UInt64;
    { Sinifin adi ve atasi (yoksa 0) }
    function ClassInfo(AVmt: UInt64; out AName: string; out AParent: UInt64): Boolean;
    function VmtShift(AVmt: UInt64): Integer;
    function Supported: Boolean;
    { Yordamin ilk adresi; bilinmiyorsa 0 (32 bit program her zaman) }
    function RoutineStart(AAddress: UInt64): UInt64;
    { Son okumadaki moduller; adrese gore sirali }
    property Ranges: TModuleRanges read FRanges;
  end;

{ Adresin bulundugu modulun adi; yoksa bos }
function ModuleNameOf(const ARanges: TModuleRanges; AAddress: UInt64): string;
{ Windows'un modulu veya hicbir modulde degil }
function IsSystemAddress(const ARanges: TModuleRanges; AAddress: UInt64): Boolean;
{ Adres bir Windows kitapliginin disa actigi yordamin icindeyse yordamin adi
  (PeekMessageW gibi); bilinmiyorsa bos. Kitaplik bu surecte de ayni adreste
  yuklu olmalidir: Windows kitapliklari ayni bit genisligindeki sureclerde
  ayni adrestedir. Yalniz ana is parcacigindan cagrilir.
  AExact (64 bit program: yordam baslangiclari bilinir): ad yalniz adresin
  bulundugu yordamin kendi adiysa verilir. AStart o yordamin ilk adresidir; 0 ise
  (cozme bilgisi olmayan kisa yordam) adres addan en cok birkac komut uzakta
  olmalidir. Boylece disa acilmayan ic yordamlar, kendilerinden onceki ilgisiz
  bir adla gorunmez. }
function ApiNameOf(const ARanges: TModuleRanges; AAddress: UInt64;
  AStart: UInt64 = 0; AExact: Boolean = False): string;

implementation

uses
  System.Math, System.Generics.Defaults,
  Winapi.PsAPI;

const
  MAX_STACK = 512 * 1024;
  MAX_DEPTH = 400;
  CONTEXT_BYTES = 1232 + 16;

function OpenThread(dwDesiredAccess: DWORD; bInheritHandle: BOOL;
  dwThreadId: DWORD): THandle; stdcall; external kernel32 name 'OpenThread';
function K32EnumProcessModulesEx(hProcess: THandle; lphModule: PHandle;
  cb: DWORD; out lpcbNeeded: DWORD; dwFilterFlag: DWORD): BOOL; stdcall;
  external kernel32 name 'K32EnumProcessModulesEx';
function GetContextRaw(hThread: THandle; lpContext: Pointer): BOOL; stdcall;
  external kernel32 name 'GetThreadContext';
{$IFDEF WIN64}
function Wow64SuspendThread(hThread: THandle): DWORD; stdcall;
  external kernel32 name 'Wow64SuspendThread';
function Wow64GetContextRaw(hThread: THandle; lpContext: Pointer): BOOL; stdcall;
  external kernel32 name 'Wow64GetThreadContext';
{$ENDIF}

function IndexOfRange(const ARanges: TModuleRanges; AAddress: UInt64): Integer;
var
  L, H, M: Integer;
begin
  Result := -1;
  L := 0;
  H := High(ARanges);
  while L <= H do
  begin
    M := (L + H) div 2;
    if AAddress < ARanges[M].Base then
      H := M - 1
    else if AAddress >= ARanges[M].Base + ARanges[M].Size then
      L := M + 1
    else
      Exit(M);
  end;
end;

function ModuleNameOf(const ARanges: TModuleRanges; AAddress: UInt64): string;
var
  i: Integer;
begin
  i := IndexOfRange(ARanges, AAddress);
  if i < 0 then
    Result := ''
  else
    Result := ARanges[i].Name;
end;

function IsSystemAddress(const ARanges: TModuleRanges; AAddress: UInt64): Boolean;
var
  i: Integer;
begin
  i := IndexOfRange(ARanges, AAddress);
  Result := (i < 0) or ARanges[i].IsSystem;
end;

type
  TExport = record
    Rva: Cardinal;
    Name: string;
  end;

const
  MAX_API_BYTES = $300; // disa acilan addan bu kadar uzaktaki kod baska yordamdir

var
  ExportLists: TDictionary<HMODULE, TArray<TExport>>;

function LoadExports(AModule: HMODULE): TArray<TExport>;
var
  Base: PByte;
  Nt: PImageNtHeaders;
  Dir: TImageDataDirectory;
  Exp: PImageExportDirectory;
  Names, Funcs: PCardinal;
  Ords: PWord;
  i: Integer;
  E: TExport;
begin
  Result := nil;
  try
    Base := PByte(AModule);
    if PImageDosHeader(Base)^.e_magic <> IMAGE_DOS_SIGNATURE then
      Exit;
    Nt := PImageNtHeaders(Base + PImageDosHeader(Base)^._lfanew);
    Dir := Nt^.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT];
    if (Dir.VirtualAddress = 0) or (Dir.Size = 0) then
      Exit;
    Exp := PImageExportDirectory(Base + Dir.VirtualAddress);
    Names := PCardinal(Base + Cardinal(Exp^.AddressOfNames));
    Funcs := PCardinal(Base + Cardinal(Exp^.AddressOfFunctions));
    Ords := PWord(Base + Cardinal(Exp^.AddressOfNameOrdinals));
    for i := 0 to Integer(Exp^.NumberOfNames) - 1 do
    begin
      E.Rva := PCardinal(PByte(Funcs) + PWord(PByte(Ords) + i * 2)^ * 4)^;
      // baska kitapliga yonlendirme: adres disa aktarma tablosunun icindedir
      if (E.Rva >= Dir.VirtualAddress) and (E.Rva < Dir.VirtualAddress + Dir.Size) then
        Continue;
      E.Name := string(AnsiString(PAnsiChar(Base + PCardinal(PByte(Names) + i * 4)^)));
      Result := Result + [E];
    end;
    TArray.Sort<TExport>(Result, TComparer<TExport>.Construct(
      function(const A, B: TExport): Integer
      begin
        Result := CompareValue(A.Rva, B.Rva);
      end));
  except
    Result := nil; // kitaplik o anda bosaltildi
  end;
end;

function ApiNameOf(const ARanges: TModuleRanges; AAddress: UInt64;
  AStart: UInt64; AExact: Boolean): string;
const
  LEAF_BYTES = $40;
var
  i, L, H, M: Integer;
  Module: HMODULE;
  List: TArray<TExport>;
  Rva, Base: UInt64;
begin
  Result := '';
  i := IndexOfRange(ARanges, AAddress);
  if (i < 0) or not ARanges[i].IsSystem then
    Exit;
  Module := GetModuleHandle(PChar(ARanges[i].Name));
  if (Module = 0) or (UInt64(Module) <> ARanges[i].Base) then
    Exit;
  if ExportLists = nil then
    ExportLists := TDictionary<HMODULE, TArray<TExport>>.Create;
  if not ExportLists.TryGetValue(Module, List) then
  begin
    List := LoadExports(Module);
    ExportLists.Add(Module, List);
  end;
  Base := ARanges[i].Base;
  Rva := AAddress - Base;
  L := 0;
  H := High(List);
  M := -1;
  while L <= H do
  begin
    i := (L + H) div 2;
    if List[i].Rva <= Rva then
    begin
      M := i;
      L := i + 1;
    end
    else
      H := i - 1;
  end;
  if M < 0 then
    Exit;
  if AExact then
  begin
    if AStart <> 0 then
    begin
      if (AStart < Base) or (List[M].Rva <> AStart - Base) then
        Exit;
    end
    else if Rva - List[M].Rva >= LEAF_BYTES then
      Exit;
  end
  else if Rva - List[M].Rva >= MAX_API_BYTES then
    Exit;
  Result := List[M].Name;
end;

{ TStackReader }

constructor TStackReader.Create(APid, AThreadId: Cardinal);
var
  Wow: BOOL;
{$IFNDEF WIN64}
  SelfWow: BOOL;
{$ENDIF}
begin
  inherited Create;
  FSpills := TDictionary<UInt64, Boolean>.Create;
  FVmts := TDictionary<UInt64, Boolean>.Create;
  FProcess := OpenProcess(PROCESS_QUERY_INFORMATION or PROCESS_VM_READ, False, APid);
  if FProcess = 0 then
    Exit;
  Wow := False;
  IsWow64Process(FProcess, Wow);
{$IFDEF WIN64}
  FTarget64 := not Wow;
{$ELSE}
  SelfWow := False;
  IsWow64Process(GetCurrentProcess, SelfWow);
  FTarget64 := SelfWow and not Wow;
  if FTarget64 then
    Exit;
{$ENDIF}
  FThread := OpenThread($0002 or $0008 or $0040 {SUSPEND_RESUME, GET_CONTEXT,
    QUERY_INFORMATION}, False, AThreadId);
  SetLength(FStack, MAX_STACK);
  SetLength(FContext, CONTEXT_BYTES);
end;

destructor TStackReader.Destroy;
begin
  if FThread <> 0 then
    CloseHandle(FThread);
  if FProcess <> 0 then
    CloseHandle(FProcess);
  FVmts.Free;
  FCalls.Free;
  FSpills.Free;
  inherited;
end;

const
  // 64 bit Delphi sinif tablosundaki alanlar (System.pas: vmtSelfPtr, vmtClassName, vmtParent)
  VMT_SELF = 176;
  VMT_NAME = 112;
  VMT_PARENT = 96;

{ Win64 derleyicisi sinif tablosuna uc alan daha ekler (bkz. THeapWalker.ClassOf).
  Once o duzene bakilir. Adres bir sinif degilse -1. }
function TStackReader.VmtShift(AVmt: UInt64): Integer;
var
  V: UInt64;
begin
  if ReadMem(AVmt - VMT_SELF - 24, @V, 8) and (V = AVmt) then
    Exit(24);
  if ReadMem(AVmt - VMT_SELF, @V, 8) and (V = AVmt) then
    Exit(0);
  Result := -1;
end;

function TStackReader.ClassAt(ASelf, AStart: UInt64): UInt64;
var
  Code: array[0..191] of Byte;
  Ok: Boolean;
  i: Integer;
  V: UInt64;
begin
  Result := 0;
  if not FTarget64 or (ASelf < $10000) or (AStart = 0) then
    Exit;
  if not FSpills.TryGetValue(AStart, Ok) then
  begin
    { mov [rbp+n], rcx: giris kodunda Self'in cagiranin ayirdigi yuvaya yazilmasi.
      Yonetilen yerel degiskeni cok olan yordamda once onlar sifirlanir, bu yuzden
      genis bir aralik taranir; yanlis eslesmeyi sinifin soyu denetimi eler }
    Ok := False;
    if ReadMem(AStart, @Code, SizeOf(Code)) then
      for i := 0 to High(Code) - 2 do
        if (Code[i] = $48) and (Code[i + 1] = $89) and
           ((Code[i + 2] = $4D) or (Code[i + 2] = $8D)) then
        begin
          Ok := True;
          Break;
        end;
    FSpills.Add(AStart, Ok);
  end;
  if not Ok or not ReadMem(ASelf, @V, 8) or (V < $10000) then
    Exit;
  if not FVmts.TryGetValue(V, Ok) then
  begin
    // modul listesi burada yenilenmez: yuvadaki degerlerin cogu nesne degildir
    Ok := (IndexOfRange(FRanges, V) >= 0) and (VmtShift(V) >= 0);
    FVmts.Add(V, Ok);
  end;
  if Ok then
    Result := V;
end;

function TStackReader.ClassInfo(AVmt: UInt64; out AName: string;
  out AParent: UInt64): Boolean;
var
  P: UInt64;
  Len: Byte;
  Raw: RawByteString;
  i, Shift: Integer;
begin
  AName := '';
  AParent := 0;
  Shift := VmtShift(AVmt);
  if Shift < 0 then
    Exit(False);
  Result := ReadMem(AVmt - VMT_NAME - UInt64(Shift), @P, 8) and ReadMem(P, @Len, 1) and
    (Len > 0);
  if not Result then
    Exit;
  SetLength(Raw, Len);
  Result := ReadMem(P + 1, @Raw[1], Len);
  if not Result then
    Exit;
  // sinif adi olmayan bir sey okunduysa (denetim cevrilmez karakterde takilir) vazgecilir
  for i := 1 to Len do
    if Raw[i] < ' ' then
      Exit(False);
  AName := UTF8ToString(Raw);
  Result := AName <> '';
  if not Result then
    Exit;
  // vmtParent, atanin sinif adresini tutan yeri gosterir
  if ReadMem(AVmt - VMT_PARENT - UInt64(Shift), @P, 8) and (P <> 0) then
    ReadMem(P, @AParent, 8);
end;

function TStackReader.Supported: Boolean;
begin
  Result := FThread <> 0;
end;

function TStackReader.Context: PByte;
begin
  Result := PByte((NativeUInt(@FContext[0]) + 15) and not NativeUInt(15));
end;

function TStackReader.ReadMem(AAddress: UInt64; ABuffer: Pointer;
  ASize: NativeUInt): Boolean;
var
  N: NativeUInt;
begin
  Result := (AAddress <> 0) and ReadProcessMemory(FProcess,
    Pointer(NativeUInt(AAddress)), ABuffer, ASize, N) and (N = ASize);
end;

function TStackReader.StackValue(AAddress: UInt64; out AValue: UInt64): Boolean;
var
  Size: Integer;
begin
  AValue := 0;
  Size := IfThen(FTarget64, 8, 4);
  Result := (AAddress >= FStackBase) and
    (AAddress + UInt64(Size) <= FStackBase + FStackSize);
  if Result then
    Move(FStack[AAddress - FStackBase], AValue, Size);
end;

procedure TStackReader.LoadModules;
var
  H: TArray<HMODULE>;
  Needed: DWORD;
  i, N: Integer;
  Info: TModuleInfo;
  Name: array[0..MAX_PATH] of Char;
  Old: TArray<TModule>;
  M: TModule;
  Pos: Integer;
  WinDir: string;
begin
  SetString(WinDir, Name, GetWindowsDirectory(Name, Length(Name)));
  WinDir := IncludeTrailingPathDelimiter(WinDir);
  FRefreshed := True;
  SetLength(H, 1024);
  if not K32EnumProcessModulesEx(FProcess, @H[0], Length(H) * SizeOf(HMODULE),
    Needed, 3 {LIST_MODULES_ALL}) then
    Exit;
  N := Min(Needed div SizeOf(HMODULE), Length(H));
  Old := FModules;
  FModules := nil;
  for i := 0 to N - 1 do
  begin
    if not GetModuleInformation(FProcess, H[i], @Info, SizeOf(Info)) then
      Continue;
    M := Default(TModule);
    M.Range.Base := UInt64(NativeUInt(Info.lpBaseOfDll));
    M.Range.Size := Info.SizeOfImage;
    // bilinen modulun okunmus bilgisi korunur
    Pos := IndexOfRange(FRanges, M.Range.Base);
    if (Pos >= 0) and (Old[Pos].Range.Base = M.Range.Base) and
       (Old[Pos].Range.Size = M.Range.Size) then
      M := Old[Pos]
    else if GetModuleFileNameEx(FProcess, H[i], Name, Length(Name)) > 0 then
    begin
      M.Range.Name := ExtractFileName(Name);
      M.Range.IsSystem := SameText(Copy(Name, 1, Length(WinDir)), WinDir);
    end;
    FModules := FModules + [M];
  end;
  TArray.Sort<TModule>(FModules, TComparer<TModule>.Construct(
    function(const A, B: TModule): Integer
    begin
      Result := CompareValue(A.Range.Base, B.Range.Base);
    end));
  FRanges := nil;
  SetLength(FRanges, Length(FModules));
  for i := 0 to High(FModules) do
    FRanges[i] := FModules[i].Range;
end;

function TStackReader.FindModule(AAddress: UInt64): Integer;
begin
  Result := IndexOfRange(FRanges, AAddress);
  if (Result < 0) and not FRefreshed then
  begin
    LoadModules; // yeni yuklenmis olabilir
    Result := IndexOfRange(FRanges, AAddress);
  end;
end;

function TStackReader.Snapshot: Boolean;
var
  Info: TMemoryBasicInformation;
  N: NativeUInt;
  C: PByte;
  Suspended: Boolean;
begin
  Result := False;
  C := Context;
  FillChar(C^, CONTEXT_BYTES - 16, 0);
{$IFDEF WIN64}
  if FTarget64 then
  begin
    PCardinal(C + $30)^ := $0010000B; // CONTEXT_FULL
    Suspended := SuspendThread(FThread) <> DWORD(-1);
  end
  else
  begin
    PCardinal(C)^ := $00010001; // WOW64_CONTEXT_CONTROL
    Suspended := Wow64SuspendThread(FThread) <> DWORD(-1);
  end;
{$ELSE}
  PCardinal(C)^ := $00010001; // CONTEXT_CONTROL
  Suspended := SuspendThread(FThread) <> DWORD(-1);
{$ENDIF}
  if not Suspended then
    Exit;
  { Is parcacigi dururken bellek ayirma, kilit ve hata firlatabilecek is yapilmaz }
  try
{$IFDEF WIN64}
    if FTarget64 then
    begin
      if not GetContextRaw(FThread, C) then
        Exit;
      FStackBase := PUInt64(C + $98)^;
    end
    else
    begin
      if not Wow64GetContextRaw(FThread, C) then
        Exit;
      FStackBase := PCardinal(C + $C4)^;
    end;
{$ELSE}
    if not GetContextRaw(FThread, C) then
      Exit;
    FStackBase := PCardinal(C + $C4)^;
{$ENDIF}
    if VirtualQueryEx(FProcess, Pointer(NativeUInt(FStackBase)), Info,
      SizeOf(Info)) = 0 then
      Exit;
    N := NativeUInt(Info.BaseAddress) + Info.RegionSize - NativeUInt(FStackBase);
    if N > MAX_STACK then
      N := MAX_STACK;
    Result := ReadProcessMemory(FProcess, Pointer(NativeUInt(FStackBase)),
      @FStack[0], N, FStackSize) and (FStackSize > 0);
  finally
    ResumeThread(FThread);
  end;
end;

class function TStackReader.OpenForCapture(AThreadId: Cardinal): THandle;
begin
  Result := OpenThread($0002 or $0008 or $0040 {SUSPEND_RESUME, GET_CONTEXT,
    QUERY_INFORMATION}, False, AThreadId);
end;

function TStackReader.CaptureThread(AThread: THandle): TArray<UInt64>;
var
  Own: THandle;
begin
  Result := nil;
  if not Supported or (AThread = 0) then
    Exit;
  Own := FThread;
  FThread := AThread;
  try
    Result := Capture;
  finally
    FThread := Own;
  end;
end;

function TStackReader.Capture: TArray<UInt64>;
begin
  Result := nil;
  FSelfs := nil;
  if not Supported or not Snapshot then
    Exit;
  FRefreshed := False;
{$IFDEF WIN64}
  if FTarget64 then
    Exit(Walk64);
{$ENDIF}
  Result := Walk32;
end;

{$IFDEF WIN64}
procedure TStackReader.LoadFunctions(var AModule: TModule);
var
  Lfanew, Rva, Size: Cardinal;
begin
  AModule.Loaded := True;
  // PE32+ basliginda istisna dizini: imza(4) + dosya basligi(20) + 112 + 3 * 8
  if not ReadMem(AModule.Range.Base + $3C, @Lfanew, 4) or
     not ReadMem(AModule.Range.Base + Lfanew + 24 + 112 + 24, @Rva, 4) or
     not ReadMem(AModule.Range.Base + Lfanew + 24 + 112 + 28, @Size, 4) or
     (Rva = 0) or (Size = 0) or (Size > AModule.Range.Size) then
    Exit;
  SetLength(AModule.Functions, Size div SizeOf(TRuntimeFunction));
  if (AModule.Functions = nil) or not ReadMem(AModule.Range.Base + Rva,
    @AModule.Functions[0], Length(AModule.Functions) * SizeOf(TRuntimeFunction)) then
    AModule.Functions := nil;
end;

function TStackReader.FindFunction(AIndex: Integer; ARva: Cardinal;
  out AFunction: TRuntimeFunction): Boolean;
var
  L, H, M: Integer;
begin
  if not FModules[AIndex].Loaded then
    LoadFunctions(FModules[AIndex]);
  L := 0;
  H := High(FModules[AIndex].Functions);
  while L <= H do
  begin
    M := (L + H) div 2;
    AFunction := FModules[AIndex].Functions[M];
    if ARva < AFunction.BeginRva then
      H := M - 1
    else if ARva >= AFunction.EndRva then
      L := M + 1
    else
      Exit(True);
  end;
  Result := False;
end;

function TStackReader.Walk64: TArray<UInt64>;
type
  TUnwindInfo = packed record
    VersionFlags, PrologSize, CodeCount, Frame: Byte;
    Codes: array[0..259] of Word;
  end;
var
  R: array[0..15] of UInt64; // yazmac sirasi cozme kodlariyla ayni: 4 = RSP
  Pc, Base, Value: UInt64;
  F: TRuntimeFunction;
  U: TUnwindInfo;
  Module, Depth, i, Chain, Op, Info: Integer;
  Offset, Size: Cardinal;
  MachineFrame: Boolean;
begin
  Result := nil;
  Move((Context + $78)^, R, SizeOf(R));
  Pc := PUInt64(Context + $F8)^;
  for Depth := 1 to MAX_DEPTH do
  begin
    Module := FindModule(Pc);
    if (Module < 0) and (Depth > 1) then
      Break;
    Result := Result + [Pc];
    FSelfs := FSelfs + [0];
    MachineFrame := False;
    { Cagridan sonraki adres bir sonraki yordamin basi olabilir }
    if (Module >= 0) and FindFunction(Module,
      Cardinal(Pc - FModules[Module].Range.Base) - Cardinal(Ord(Depth > 1)), F) then
    begin
      Offset := Cardinal(Pc - FModules[Module].Range.Base) - F.BeginRva;
      for Chain := 0 to 31 do
      begin
        FillChar(U, SizeOf(U), 0);
        if F.UnwindRva and 1 <> 0 then // baska bir girdiyi gosterir
        begin
          if not ReadMem(FModules[Module].Range.Base + (F.UnwindRva and not 1),
            @F, SizeOf(F)) then
            Exit;
          Continue;
        end;
        if not ReadMem(FModules[Module].Range.Base + F.UnwindRva, @U, 4) then
          Exit;
        Size := (U.CodeCount + 1) and not 1;
        if (U.VersionFlags shr 3) and 4 <> 0 then
          Inc(Size, 6); // zincirdeki RUNTIME_FUNCTION
        if (Size > 0) and not ReadMem(FModules[Module].Range.Base + F.UnwindRva + 4,
          @U.Codes, Size * 2) then
          Exit;
        if Chain > 0 then
          Offset := $FFFFFFFF; // zincirdeki giris kodu tamamlanmistir
        Base := R[4];
        if (U.Frame and 15 <> 0) and (Offset >= U.PrologSize) then
          Base := R[U.Frame and 15] - UInt64(U.Frame shr 4) * 16;
        i := 0;
        while i < U.CodeCount do
        begin
          Op := (U.Codes[i] shr 8) and 15;
          Info := U.Codes[i] shr 12;
          if (U.Codes[i] and $FF > Offset) and (Op <> 6) then
          begin
            // giris kodunun henuz calismamis kismi
            case Op of
              1: Inc(i, IfThen(Info = 0, 2, 3));
              4, 8: Inc(i, 2);
              5, 9: Inc(i, 3);
            else
              Inc(i);
            end;
            Continue;
          end;
          case Op of
            0: // PUSH_NONVOL
              begin
                if not StackValue(R[4], Value) then
                  Exit;
                Inc(R[4], 8);
                if Info <> 4 then
                  R[Info] := Value;
              end;
            1: // ALLOC_LARGE
              if Info = 0 then
              begin
                Inc(R[4], UInt64(U.Codes[i + 1]) * 8);
                Inc(i);
              end
              else
              begin
                Inc(R[4], UInt64(PCardinal(@U.Codes[i + 1])^));
                Inc(i, 2);
              end;
            2: // ALLOC_SMALL
              Inc(R[4], Info * 8 + 8);
            3: // SET_FPREG
              R[4] := R[U.Frame and 15] - UInt64(U.Frame shr 4) * 16;
            4: // SAVE_NONVOL
              begin
                if StackValue(Base + UInt64(U.Codes[i + 1]) * 8, Value) then
                  R[Info] := Value;
                Inc(i);
              end;
            5: // SAVE_NONVOL_FAR
              begin
                if StackValue(Base + PCardinal(@U.Codes[i + 1])^, Value) then
                  R[Info] := Value;
                Inc(i, 2);
              end;
            8: Inc(i);     // SAVE_XMM128
            9: Inc(i, 2);  // SAVE_XMM128_FAR
            10: // PUSH_MACHFRAME: donanim istisnasi
              begin
                Base := R[4] + UInt64(Info) * 8;
                if not StackValue(Base, Pc) or not StackValue(Base + 24, Value) then
                  Exit;
                R[4] := Value;
                MachineFrame := True;
              end;
          end;
          Inc(i);
        end;
        if (U.VersionFlags shr 3) and 4 = 0 then
          Break;
        Move(U.Codes[(U.CodeCount + 1) and not 1], F, SizeOf(F));
      end;
    end;
    if not MachineFrame then
    begin
      // donus adresinin hemen ustu: yordamin ilk parametresi icin ayrilan yuva
      if StackValue(R[4] + 8, Value) then
        FSelfs[High(FSelfs)] := Value;
      if not StackValue(R[4], Pc) then
        Break;
      Inc(R[4], 8);
    end;
    if Pc = 0 then
      Break;
  end;
end;
{$ENDIF}

function TStackReader.RoutineStart(AAddress: UInt64): UInt64;
{$IFDEF WIN64}
var
  i: Integer;
  F: TRuntimeFunction;
{$ENDIF}
begin
  Result := 0;
{$IFDEF WIN64}
  if not FTarget64 then
    Exit;
  i := IndexOfRange(FRanges, AAddress);
  if (i >= 0) and FindFunction(i, Cardinal(AAddress - FRanges[i].Base), F) then
    Result := FRanges[i].Base + F.BeginRva;
{$ENDIF}
end;

{ Adresten hemen once bir CALL komutu var mi }
function TStackReader.AfterCall(AAddress: UInt64): Boolean;
var
  B: array[0..6] of Byte; // B[7 - n]: adresten n bayt oncesi
begin
  Result := (IndexOfRange(FRanges, AAddress) >= 0) and ReadMem(AAddress - 7, @B, 7) and
    ((B[2] = $E8) or
     ((B[5] = $FF) and (B[6] and $38 = $10)) or
     ((B[4] = $FF) and (B[5] and $F8 = $50)) or
     ((B[3] = $FF) and (B[4] and $F8 = $50)) or
     ((B[1] = $FF) and (B[2] and $38 = $10)) or
     ((B[0] = $FF) and (B[1] and $38 = $10)));
end;

{ Adreste [onceki EBP][donus adresi] cifti ve onun da gecerli bir ustu var mi }
function TStackReader.IsFrame(AAddress: UInt64): Boolean;
var
  Next, Ret: UInt64;
begin
  Result := StackValue(AAddress, Next) and (Next > AAddress) and
    StackValue(AAddress + 4, Ret) and AfterCall(Ret) and
    StackValue(Next + 4, Ret) and AfterCall(Ret);
end;

{ Donus adresinden hemen onceki CALL komutunun gittigi yer.
  0: adresten once CALL yok; 1: var ama hedefi bilinmiyor (yazmac veya sanal
  yontem uzerinden); digerleri: cagrilan yordamin adresi. Araya giren atlama
  kaliplari (ice aktarma tablosu, JMP) izlenir. Kod degismedigi icin sonuc saklanir. }
function TStackReader.CallTarget(AReturn: UInt64): UInt64;
const
  UNKNOWN = 1;
var
  B: array[0..6] of Byte; // B[7 - n]: adresten n bayt oncesi
  J: array[0..5] of Byte;
  V: Cardinal;
  Hop: Integer;
begin
  if FCalls = nil then
    FCalls := TDictionary<UInt64, UInt64>.Create;
  if FCalls.TryGetValue(AReturn, Result) then
    Exit;
  Result := 0;
  if ReadMem(AReturn - 7, @B, 7) then
  begin
    if B[2] = $E8 then
    begin
      Result := (AReturn + UInt64(Int64(PInteger(@B[3])^))) and $FFFFFFFF;
      if IndexOfRange(FRanges, Result) < 0 then
        Result := 0; // rastlanti: E8 baska bir komutun parcasi
    end;
    if (Result = 0) and (B[1] = $FF) and (B[2] = $15) then // CALL [adres]
    begin
      Result := UNKNOWN;
      if ReadMem(PCardinal(@B[3])^, @V, 4) and (IndexOfRange(FRanges, V) >= 0) then
        Result := V;
    end;
    if (Result = 0) and
       (((B[5] = $FF) and (B[6] and $38 = $10)) or
        ((B[4] = $FF) and (B[5] and $F8 = $50)) or
        ((B[3] = $FF) and (B[4] and $F8 = $50)) or
        ((B[1] = $FF) and (B[2] and $38 = $10)) or
        ((B[0] = $FF) and (B[1] and $38 = $10))) then
      Result := UNKNOWN;
    Hop := 0;
    while (Result > UNKNOWN) and (Hop < 4) and ReadMem(Result, @J, 6) do
    begin
      if (J[0] = $FF) and (J[1] = $25) then // JMP [adres]
      begin
        if not ReadMem(PCardinal(@J[2])^, @V, 4) or (IndexOfRange(FRanges, V) < 0) then
          Break;
        Result := V;
      end
      else if J[0] = $E9 then
        Result := (Result + 5 + UInt64(Int64(PInteger(@J[1])^))) and $FFFFFFFF
      else if J[0] = $EB then
        Result := (Result + 2 + UInt64(Int64(ShortInt(J[1])))) and $FFFFFFFF
      else
        Break;
      Inc(Hop);
    end;
  end;
  FCalls.Add(AReturn, Result);
end;

{ 32 bit programda cozme bilgisi yoktur ve her yordam EBP cercevesi kurmaz
  (Delphi'nin kisa yordamlari, RTL'in assembler yordamlari, Windows'un bazi ic
  yordamlari). Yalniz EBP zinciri izlenirse bu yordamlar ve onlari cagiran satir
  atlanir, zincir bazen programin satirlarina hic ulasmaz.

  Burada yigindaki butun donus adresi adaylari toplanir ve zincir asagidan yukari
  kurulur: bir adayin onundeki CALL, o an icinde bulunulan yordami cagiriyorsa
  aday gercektir. Birden cok aday uyuyorsa hedefi bulunulan adrese en yakin olan
  secilir (yordamin gercek basi, adresten onceki en yakin yordam basidir). EBP
  zincirindeki yuvalar guvenilir sayilir: arama bir sonraki guvenilir yuvada
  durur. Hedefi bilinmeyen cagri (sanal yontem, olay) yalniz uyan aday yoksa
  kabul edilir. }
function TStackReader.Walk32: TArray<UInt64>;
const
  UNKNOWN = 1;
  FUNC_LIMIT = 32 * 1024; // bir yordamin en cok boyu
  WINDOW = 16 * 1024;     // guvenilir yuva yokken bir cercevenin en cok boyu
  NEAR = 48;              // cercevesiz yordamin yigindaki en cok boyu
type
  TCand = record
    Slot, Ret, Target: UInt64;
  end;
var
  Cands: TArray<TCand>;
  Trusted: TArray<UInt64>;
  N, NT, i, j, ti, Best, FirstUnknown, AtTrusted, Pick: Integer;
  Pc, Ebp, Slot, Limit, Cur, T, Pos: UInt64;
  V: Cardinal;

  { EBP zincirindeki donus adresi yuvalari }
  procedure Trust(AFrame: UInt64);
  var
    Next, Ret: UInt64;
    Depth: Integer;
  begin
    NT := 0;
    ti := 0;
    for Depth := 1 to MAX_DEPTH do
    begin
      if not StackValue(AFrame, Next) or not StackValue(AFrame + 4, Ret) or
         (IndexOfRange(FRanges, Ret) < 0) then
        Break;
      if NT = Length(Trusted) then
        SetLength(Trusted, NT + 64);
      Trusted[NT] := AFrame + 4;
      Inc(NT);
      if Next <= AFrame then
        Break;
      AFrame := Next;
    end;
  end;

begin
  Pc := PCardinal(Context + $B8)^;
  Ebp := PCardinal(Context + $B4)^;
  FindModule(Pc);
  Result := [Pc];
  N := 0;
  Slot := (FStackBase + 3) and not UInt64(3);
  while Slot + 4 <= FStackBase + FStackSize do
  begin
    V := PCardinal(@FStack[Slot - FStackBase])^;
    if (V > $10000) and (IndexOfRange(FRanges, V) >= 0) then
    begin
      T := CallTarget(V);
      if T <> 0 then
      begin
        if N = Length(Cands) then
          SetLength(Cands, N + 256);
        Cands[N].Slot := Slot;
        Cands[N].Ret := V;
        Cands[N].Target := T;
        Inc(N);
      end;
    end;
    Inc(Slot, 4);
  end;
  NT := 0;
  ti := 0;
  if IsFrame(Ebp) then
    Trust(Ebp);
  Cur := Pc;
  Pos := FStackBase;
  i := 0;
  while (i < N) and (Length(Result) < MAX_DEPTH) do
  begin
    while (ti < NT) and (Trusted[ti] < Cands[i].Slot) do
      Inc(ti);
    if ti < NT then
      Limit := Trusted[ti]
    else
      Limit := Cands[i].Slot + WINDOW;
    Best := -1;
    FirstUnknown := -1;
    AtTrusted := -1;
    j := i;
    while (j < N) and (Cands[j].Slot <= Limit) do
    begin
      T := Cands[j].Target;
      if (T > UNKNOWN) and (T <= Cur) and (Cur - T < FUNC_LIMIT) then
      begin
        if (Best < 0) or (T > Cands[Best].Target) then
          Best := j;
      end
      else if (T = UNKNOWN) and (FirstUnknown < 0) then
        FirstUnknown := j;
      if (ti < NT) and (Cands[j].Slot = Limit) then
        AtTrusted := j;
      Inc(j);
    end;
    if Best >= 0 then
      Pick := Best
    else if AtTrusted >= 0 then
    begin
      Pick := AtTrusted;
      { Arada cerceve kurmayan, hedefi bilinmeyen bir cagriyla (sanal yontem,
        olay, arayuz) girilmis bir yordam olabilir. Iki durumda kabul edilir:
        guvenilir yuvadaki cagri baska bir yordama gidiyorsa, veya aday onceki
        donus adresinin hemen ustundeyse (cercevesiz yordamin yigini kisadir;
        daha uzaktaki aday, cerceveli yordamin yerel degiskenlerinde kalmis
        eski bir deger olabilir) }
      if (FirstUnknown >= 0) and ((Cands[AtTrusted].Target > UNKNOWN) or
         (Cands[FirstUnknown].Slot - Pos <= NEAR)) then
        Pick := FirstUnknown;
    end
    else if FirstUnknown >= 0 then
      Pick := FirstUnknown
    else if ti < NT then
      Break // guvenilir yuva aday degil: zincir bozuk
    else
      Pick := i; // hicbiri uymuyor; zinciri koparmamak icin ilk aday
    if Cands[Pick].Ret <> Result[High(Result)] then
      Result := Result + [Cands[Pick].Ret];
    Cur := Cands[Pick].Ret - 1;
    i := Pick + 1;
    Pos := Cands[Pick].Slot + 4;
    { Guvenilir zincir bittiyse ve bu yuvanin altinda bir cerceve varsa oradan surer }
    if (ti >= NT) and IsFrame(Cands[Pick].Slot - 4) then
    begin
      Trust(Cands[Pick].Slot - 4);
      while (ti < NT) and (Trusted[ti] <= Cands[Pick].Slot) do
        Inc(ti);
    end;
  end;
end;

initialization

finalization
  ExportLists.Free;

end.
