unit BarutAliDiag.Heap;

{ Izlenen programin bellegindeki nesneleri sinifina gore sayar.

  Programa kod eklenmez ve program durdurulmaz: Delphi'nin bellek yoneticisinin
  (getmem.inc) bloklari disaridan okunur. Bir blogun ilk alani gecerli bir VMT'yi
  gosteriyorsa blok o sinifin nesnesidir. Program o sirada calisiyorsa sayim
  birkac nesne sasabilir.

  Bellek yoneticisinin duzeni:
  - orta havuz (1,25 MB): cift yonlu halka; icinde art arda orta bloklar
  - kucuk blok havuzu: bir orta blogun icinde esit boyda bloklar
  - buyuk blok: dogrudan Windows'tan alinir, kendi halkasi vardir
  Baska bellek yoneticisi (FastMM5 gibi) kullanan programda havuz bulunamaz. }

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Generics.Collections;

type
  TClassCount = record
    Vmt: UInt64;        // 0..HEAP_KINDS-1: sinif degil, blok turu
    Name: string;
    UnitName: string;
    Count: Integer;
    Bytes: Int64;       // bloklarin toplam boyu
  end;

  THeapCount = record
    Time: TDateTime;
    Ms: Integer;
    Classes: TArray<TClassCount>;
    Objects: Integer;
    Bytes: Int64;       // tum bloklar
    Skipped: Integer;   // okunamayan havuz
    Error: string;      // bos degilse sayilamadi
  end;

  { Bir sinifin butun sayimlardaki durumu }
  THeapRow = record
    IsClass: Boolean;         // False: metin, dizi gibi bloklarin toplami
    Name: string;
    UnitName: string;
    Counts: TArray<Integer>;  // sayim sirasiyla
    Bytes: Int64;             // son sayimda
    FirstBytes: Int64;        // ilk sayimda
    function Count: Integer;
    function LastDiff: Integer;
    function TotalDiff: Integer;
    { Son uc sayimin her birinde artti }
    function Rising: Boolean;
    function History: string;
  end;

  { Sayim is parcacigi; bitince Result okunur }
  THeapCounter = class(TThread)
  private type
    TPool = record
      Base: UInt64;
      Next: UInt64;
    end;
    TRange = record
      First, Last: UInt64;
    end;
  private
    FPid: Cardinal;
    FProcess: THandle;
    FTarget64: Boolean;
    FPtr: Integer;                       // isaretci boyu
    FPools: TList<TPool>;
    FImages: TList<TRange>;              // modullerin bellegi, adrese gore sirali
    FClasses: TDictionary<UInt64, Integer>; // VMT -> FItems sirasi; -1: VMT degil
    FItems: TList<TClassCount>;
    FBuffer: TBytes;
    FFeedBase, FFeedFirst: UInt64;       // o an bastan sona doldurulan havuz
    FResult: THeapCount;
    function ReadMem(AAddress: UInt64; ABuffer: Pointer; ASize: NativeUInt): Boolean;
    function ReadPtr(AAddress: UInt64; out AValue: UInt64): Boolean;
    function ReadName(AAddress: UInt64): string;
    function Ptr(P: PByte): UInt64; inline;
    function InImage(AAddress: UInt64): Boolean;
    function OpenTarget: Boolean;
    procedure Scan;
    procedure FindFeedPool;
    function ClassOf(AVmt: UInt64): Integer;
    procedure Add(AIndex: Integer; ACount: Integer; ABytes: Int64); inline;
    procedure CountBlock(P: PByte; ASize: Cardinal);
    procedure CountSmallPool(P: PByte; AAddress: UInt64; ASize: Cardinal);
    function CountPool(const APool: TPool): Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(APid: Cardinal);
    destructor Destroy; override;
    property Result: THeapCount read FResult;
  end;

const
  { Sinif olmayan satirlar }
  HEAP_STRING = 0;
  HEAP_OTHER = 1;
  HEAP_LARGE = 2;
  HEAP_KINDS = 3;

{ Sayimlari sinif bazinda birlestirir; surekli artanlar basta }
function CompareCounts(const ACounts: TArray<THeapCount>): TArray<THeapRow>;

implementation

uses
  System.Math, System.Generics.Defaults, BarutAliDiag.Lang;

const
  POOL_SIZE = 20 * 64 * 1024 - 16;
  POOL_REGION = 20 * 64 * 1024;       // Windows'un ayirdigi, sayfaya yuvarlanmis
  FLAG_FREE = 1;
  FLAG_MEDIUM = 2;
  FLAG_SMALL_POOL = 4;                // orta blokta: icinde kucuk bloklar var
  FLAG_LARGE = 4;
  VMT_BYTES = 200;
  KIND_NAMES: array[0..HEAP_KINDS - 1] of string =
    ('(string)', '(arrays, records and other blocks)', '(large blocks)');

{ THeapRow }

function THeapRow.Count: Integer;
begin
  Result := Counts[High(Counts)];
end;

function THeapRow.LastDiff: Integer;
begin
  Result := 0;
  if Length(Counts) > 1 then
    Result := Counts[High(Counts)] - Counts[High(Counts) - 1];
end;

function THeapRow.TotalDiff: Integer;
begin
  Result := Counts[High(Counts)] - Counts[0];
end;

function THeapRow.Rising: Boolean;
var
  N: Integer;
begin
  N := High(Counts);
  Result := (N >= 2) and (Counts[N] > Counts[N - 1]) and (Counts[N - 1] > Counts[N - 2]);
end;

function THeapRow.History: string;
const
  SHOWN = 6;
var
  i: Integer;
begin
  Result := '';
  for i := Max(0, Length(Counts) - SHOWN) to High(Counts) do
  begin
    if Result <> '' then
      Result := Result + ' → ';
    Result := Result + IntToStr(Counts[i]);
  end;
  if Length(Counts) > SHOWN then
    Result := '… ' + Result;
end;

function CompareCounts(const ACounts: TArray<THeapCount>): TArray<THeapRow>;
var
  Index: TDictionary<UInt64, Integer>;
  Rows: TList<THeapRow>;
  R: THeapRow;
  C: TClassCount;
  i, k: Integer;
begin
  Index := TDictionary<UInt64, Integer>.Create;
  Rows := TList<THeapRow>.Create;
  try
    for i := 0 to High(ACounts) do
      for C in ACounts[i].Classes do
      begin
        if not Index.TryGetValue(C.Vmt, k) then
        begin
          R := Default(THeapRow);
          R.IsClass := C.Vmt >= HEAP_KINDS;
          R.Name := C.Name;
          R.UnitName := C.UnitName;
          SetLength(R.Counts, Length(ACounts));
          k := Rows.Add(R);
          Index.Add(C.Vmt, k);
        end;
        Rows.List[k].Counts[i] := C.Count;
        if i = 0 then
          Rows.List[k].FirstBytes := C.Bytes;
        if i = High(ACounts) then
          Rows.List[k].Bytes := C.Bytes;
      end;
    Rows.Sort(TComparer<THeapRow>.Construct(
      function(const A, B: THeapRow): Integer
      begin
        Result := Ord(B.Rising) - Ord(A.Rising);
        if Result = 0 then
          Result := Ord(B.TotalDiff > 0) - Ord(A.TotalDiff > 0);
        if Result = 0 then
          Result := Ord(B.IsClass) - Ord(A.IsClass);
        if Result = 0 then
          Result := CompareValue(B.TotalDiff, A.TotalDiff);
        if Result = 0 then
          Result := CompareValue(B.Count, A.Count);
        if Result = 0 then
          Result := CompareText(A.Name, B.Name);
      end));
    Result := Rows.ToArray;
  finally
    Rows.Free;
    Index.Free;
  end;
end;

{ THeapCounter }

constructor THeapCounter.Create(APid: Cardinal);
begin
  inherited Create(False);
  FPid := APid;
end;

destructor THeapCounter.Destroy;
begin
  inherited; // is parcacigi biter, sonra alanlar birakilir
  FPools.Free;
  FImages.Free;
  FClasses.Free;
  FItems.Free;
  if FProcess <> 0 then
    CloseHandle(FProcess);
end;

function THeapCounter.ReadMem(AAddress: UInt64; ABuffer: Pointer;
  ASize: NativeUInt): Boolean;
var
  N: NativeUInt;
begin
  Result := (AAddress <> 0) and ReadProcessMemory(FProcess,
    Pointer(NativeUInt(AAddress)), ABuffer, ASize, N) and (N = ASize);
end;

function THeapCounter.ReadPtr(AAddress: UInt64; out AValue: UInt64): Boolean;
begin
  AValue := 0;
  Result := ReadMem(AAddress, @AValue, FPtr);
end;

function THeapCounter.Ptr(P: PByte): UInt64;
begin
  if FTarget64 then
    Result := PUInt64(P)^
  else
    Result := PCardinal(P)^;
end;

{ ShortString }
function THeapCounter.ReadName(AAddress: UInt64): string;
var
  Len: Byte;
  B: TBytes;
begin
  Result := '';
  if not ReadMem(AAddress, @Len, 1) or (Len = 0) then
    Exit;
  SetLength(B, Len);
  if ReadMem(AAddress + 1, @B[0], Len) then
    try
      Result := TEncoding.UTF8.GetString(B);
    except
      Result := ''; // ad degil
    end;
end;

function THeapCounter.InImage(AAddress: UInt64): Boolean;
var
  L, H, M: Integer;
begin
  L := 0;
  H := FImages.Count - 1;
  while L <= H do
  begin
    M := (L + H) div 2;
    if AAddress < FImages.List[M].First then
      H := M - 1
    else if AAddress > FImages.List[M].Last then
      L := M + 1
    else
      Exit(True);
  end;
  Result := False;
end;

function THeapCounter.OpenTarget: Boolean;
var
  Wow: BOOL;
{$IFNDEF WIN64}
  SelfWow: BOOL;
{$ENDIF}
begin
  Result := False;
  FProcess := OpenProcess(PROCESS_QUERY_INFORMATION or PROCESS_VM_READ, False, FPid);
  if FProcess = 0 then
  begin
    FResult.Error := Tx('Could not open the program: ') + SysErrorMessage(GetLastError);
    Exit;
  end;
  Wow := False;
  IsWow64Process(FProcess, Wow);
{$IFDEF WIN64}
  FTarget64 := not Wow;
{$ELSE}
  SelfWow := False;
  IsWow64Process(GetCurrentProcess, SelfWow);
  if SelfWow and not Wow then
  begin
    FResult.Error := Tx('The 32-bit IDE cannot read the memory of a 64-bit program; use the 64-bit IDE.');
    Exit;
  end;
{$ENDIF}
  if FTarget64 then
    FPtr := 8
  else
    FPtr := 4;
  Result := True;
end;

{ Adres alanini dolasir: modulleri, orta havuzlari ve buyuk bloklari bulur }
procedure THeapCounter.Scan;
var
  Info: TMemoryBasicInformation;
  A, Limit, Base, Size, BlockSize, V: UInt64;
  IsLarge: Boolean;
  R: TRange;
  P: TPool;
  Header: array[0..31] of Byte;

  { Halkadaki komsu bizi gosteriyor; Offset: komsudaki alan }
  function Linked(ANode: UInt64; AOffset: Integer): Boolean;
  begin
    Result := ReadPtr(ANode + UInt64(AOffset), V) and (V = Base);
  end;

begin
  if FTarget64 then
    Limit := UInt64($7FFFFFFF0000)
  else
    Limit := $FFFF0000;
  A := $10000;
  while (A < Limit) and not Terminated and
    (VirtualQueryEx(FProcess, Pointer(NativeUInt(A)), Info, SizeOf(Info)) = SizeOf(Info)) do
  begin
    Base := UInt64(NativeUInt(Info.BaseAddress));
    Size := UInt64(Info.RegionSize);
    if Size = 0 then
      Break;
    A := Base + Size;
    if Info.State <> MEM_COMMIT then
      Continue;
    if Info.Type_9 = MEM_IMAGE then
    begin
      if (FImages.Count > 0) and (FImages.List[FImages.Count - 1].Last + 1 = Base) then
        FImages.List[FImages.Count - 1].Last := A - 1
      else
      begin
        R.First := Base;
        R.Last := A - 1;
        FImages.Add(R);
      end;
      Continue;
    end;
    if (Info.Type_9 <> MEM_PRIVATE) or (Info.Protect <> PAGE_READWRITE) or
       (Info.AllocationBase <> Info.BaseAddress) or
       not ReadMem(Base, @Header, 4 * FPtr) then
      Continue;
    { Iki halkanin dugumu de ayni baslar: onceki, sonraki }
    P.Base := Base;
    P.Next := Ptr(@Header[FPtr]);
    if (P.Next = 0) or (Ptr(@Header[0]) = 0) then
      Continue;
    V := Ptr(@Header[3 * FPtr]); // ilk orta blogun veya buyuk blogun boyu ve bayraklari
    IsLarge := V and (FLAG_LARGE or FLAG_FREE or FLAG_MEDIUM) = FLAG_LARGE;
    BlockSize := V and not UInt64(15);
    if (Size = POOL_REGION) and not IsLarge then
    begin
      if Linked(P.Next, 0) and Linked(Ptr(@Header[0]), FPtr) then
        FPools.Add(P);
    end
    else if IsLarge and (BlockSize >= Size) and Linked(P.Next, 0) and
      Linked(Ptr(@Header[0]), FPtr) then
      Add(HEAP_LARGE, 1, BlockSize);
  end;
end;

{ Yeni acilan havuz sondan basa doldurulur; on kismi henuz blok degildir. Ilk
  blogun yeri bellek yoneticisinin degiskenlerinde, halkanin basinin yanindadir. }
procedure THeapCounter.FindFeedPool;
const
  WINDOW = 256;
var
  Known: TDictionary<UInt64, Boolean>;
  P: TPool;
  Q, Base: UInt64;
  B: array[0..2 * WINDOW - 1] of Byte;
  i, k: Integer;
begin
  Known := TDictionary<UInt64, Boolean>.Create;
  try
    for P in FPools do
      Known.AddOrSetValue(P.Base, True);
    for P in FPools do
      if not Known.ContainsKey(P.Next) and InImage(P.Next) and
         ReadMem(P.Next - WINDOW, @B, SizeOf(B)) then
        for i := 0 to SizeOf(B) div FPtr - 1 do
        begin
          Q := Ptr(@B[i * FPtr]);
          if Q < POOL_REGION + $10000 then
            Continue;
          Base := (Q - 32) and not UInt64($FFFF);
          for k := 0 to 20 do // havuz 64 KB sinirinda baslar
          begin
            if Known.ContainsKey(Base) then
              Break;
            Dec(Base, $10000);
          end;
          if not Known.ContainsKey(Base) or (Q > Base + POOL_SIZE) then
            Continue;
          for k := 0 to SizeOf(B) div 4 - 1 do
            if PCardinal(@B[k * 4])^ = Q - Base - UInt64(4 * FPtr) then
            begin
              FFeedBase := Base;
              FFeedFirst := Q;
              Exit;
            end;
        end;
  finally
    Known.Free;
  end;
end;

{ VMT ise sinifin sirasi, degilse -1 }
function THeapCounter.ClassOf(AVmt: UInt64): Integer;
var
  B: array[0..VMT_BYTES - 1] of Byte;
  Shift, Fixed: Integer;
  C: TClassCount;
  Info: UInt64;
  Kind: array[0..1] of Byte;

  { Win32 duzenindeki yeri; Win64'te her alan iki kat genis }
  function Field(AOffset: Integer): UInt64;
  begin
    Result := Ptr(@B[VMT_BYTES - AOffset * (FPtr div 4) - Shift]);
  end;

begin
  if FClasses.TryGetValue(AVmt, Result) then
    Exit;
  Result := -1;
  if InImage(AVmt) and ReadMem(AVmt - VMT_BYTES, @B, VMT_BYTES) then
  begin
    { Win64 derleyicisi uc alan daha ekler. Once o duzene bakilir: ek alanli
      tabloda eski yerdeki alan da VMT'nin sonunu, yani kendisini gosterebilir }
    Shift := 0;
    if FTarget64 then
      Shift := 3 * FPtr;
    if Field(88) <> AVmt then
      Shift := 0;
    if Field(88) = AVmt then // vmtSelfPtr
    begin
      C := Default(TClassCount);
      C.Vmt := AVmt;
      C.Name := ReadName(Field(56));   // vmtClassName
      Info := Field(72);               // vmtTypeInfo
      if (Info <> 0) and ReadMem(Info, @Kind, 2) and (Kind[0] = 7 {tkClass}) then
      begin
        Fixed := 2 + Kind[1] + 2 * FPtr + 2; // ad, ClassType, ParentInfo, PropCount
        C.UnitName := ReadName(Info + UInt64(Fixed));
      end;
      if C.Name <> '' then
        Result := FItems.Add(C);
    end;
  end;
  FClasses.Add(AVmt, Result);
end;

procedure THeapCounter.Add(AIndex, ACount: Integer; ABytes: Int64);
begin
  Inc(FItems.List[AIndex].Count, ACount);
  Inc(FItems.List[AIndex].Bytes, ABytes);
end;

{ P: blogun verisi; ASize: basligiyla boyu }
procedure THeapCounter.CountBlock(P: PByte; ASize: Cardinal);
var
  V: UInt64;
  S: PByte;
  Elem, Len: Integer;
  Room: Int64;
  k: Integer;
begin
  V := Ptr(P);
  if (V > $10000) and InImage(V) then
  begin
    k := ClassOf(V);
    if k >= 0 then
    begin
      Add(k, 1, ASize);
      Exit;
    end;
  end;
  { StrRec: codePage, elemSize (Word), refCnt, length (Integer); 64 bitte onunde
    4 bayt bosluk }
  S := P;
  if FTarget64 then
    Inc(S, 4);
  Elem := PWord(S + 2)^;
  Len := PInteger(S + 8)^;
  Room := Int64(ASize) - FPtr - (S + 12 - P);
  if ((Elem = 2) and (PWord(S)^ = 1200) or (Elem = 1) and (PWord(S)^ <> 0)) and
     (PInteger(S + 4)^ > 0) and (Len > 0) and ((Int64(Len) + 1) * Elem <= Room) and
     ((Elem = 2) and (PWord(S + 12 + Len * 2)^ = 0) or
      (Elem = 1) and (S[12 + Len] = 0)) then
    Add(HEAP_STRING, 1, ASize)
  else
    Add(HEAP_OTHER, 1, ASize);
end;

procedure THeapCounter.CountSmallPool(P: PByte; AAddress: UInt64; ASize: Cardinal);
var
  T: array[0..47] of Byte; // TSmallBlockType
  Size, Offset, Limit: Cardinal;
  Next: UInt64;
begin
  if not ReadMem(Ptr(P), @T, 48) then
    Exit;
  Size := PWord(@T[2])^;
  if Size < 16 then
    Exit;
  if ASize < Size then
    Exit;
  Limit := ASize - Size + 1;
  { Bu havuz sirayla dolduruluyorsa kalani henuz blok degildir }
  if Ptr(@T[8 + 4 * FPtr]) = AAddress then
  begin
    Next := Ptr(@T[8 + 2 * FPtr]);
    if (Next <= Ptr(@T[8 + 3 * FPtr])) and (Next > AAddress) and
       (Next - AAddress < Limit) then
      Limit := Next - AAddress;
  end;
  if FTarget64 then
    Offset := 48
  else
    Offset := 32;
  while Offset < Limit do
  begin
    if Ptr(P + Offset - FPtr) = AAddress then // bos blokta FLAG_FREE vardir
      CountBlock(P + Offset, Size);
    Inc(Offset, Size);
  end;
end;

{ False: program o sirada havuzu degistiriyordu }
function THeapCounter.CountPool(const APool: TPool): Boolean;
var
  P: PByte;
  First, Offset, Size: Cardinal;
  H: UInt64;
begin
  Result := False;
  if not ReadMem(APool.Base, @FBuffer[0], POOL_SIZE) then
    Exit;
  P := @FBuffer[0];
  First := 4 * FPtr;
  if APool.Base = FFeedBase then
    First := FFeedFirst - APool.Base;
  { once zincirin sona tam ulastigina bakilir }
  Offset := First;
  while Offset < POOL_SIZE do
  begin
    H := Ptr(P + Offset - FPtr);
    Size := Cardinal(H) and not Cardinal(15);
    if (H and FLAG_MEDIUM = 0) or (Size = 0) or (H > POOL_SIZE) then
      Exit;
    Inc(Offset, Size);
  end;
  if Offset <> POOL_SIZE then
    Exit;
  Result := True;
  Offset := First;
  while Offset < POOL_SIZE do
  begin
    H := Ptr(P + Offset - FPtr);
    Size := Cardinal(H) and not Cardinal(15);
    if H and FLAG_FREE = 0 then
      if H and FLAG_SMALL_POOL <> 0 then
        CountSmallPool(P + Offset, APool.Base + Offset, Size)
      else
        CountBlock(P + Offset, Size);
    Inc(Offset, Size);
  end;
end;

procedure THeapCounter.Execute;
var
  Start: UInt64;
  C: TClassCount;
  P: TPool;
  i, Try_: Integer;
  Ok: Boolean;
begin
  NameThreadForDebugging('DiagTool heap');
  Start := GetTickCount64;
  FResult.Time := Now;
  try
    if not OpenTarget then
      Exit;
    FPools := TList<TPool>.Create;
    FImages := TList<TRange>.Create;
    FClasses := TDictionary<UInt64, Integer>.Create;
    FItems := TList<TClassCount>.Create;
    for i := 0 to HEAP_KINDS - 1 do
    begin
      C := Default(TClassCount);
      C.Vmt := i;
      C.Name := Tx(KIND_NAMES[i]);
      FItems.Add(C);
    end;
    Scan;
    if FPools.Count = 0 then
    begin
      FResult.Error := Tx('Delphi''s memory manager was not found; the program may use a different memory manager.');
      Exit;
    end;
    SetLength(FBuffer, POOL_REGION);
    for P in FPools do
    begin
      if Terminated then
        Exit;
      for Try_ := 1 to 4 do
      begin
        // doldurulan havuz sayim sirasinda ilerler; yeri okumadan hemen once bulunur
        if (Try_ > 1) or (FFeedBase = 0) or (P.Base = FFeedBase) then
          FindFeedPool;
        Ok := CountPool(P);
        if Ok then
          Break;
        Sleep(Try_);
      end;
      if not Ok then
        Inc(FResult.Skipped);
    end;
    if FResult.Skipped = FPools.Count then
    begin
      FResult.Error := Tx('Could not read the program''s memory; the program may have closed.');
      Exit;
    end;
    FResult.Classes := nil;
    for C in FItems do
      if C.Count > 0 then
      begin
        FResult.Classes := FResult.Classes + [C];
        Inc(FResult.Bytes, C.Bytes);
        if C.Vmt >= HEAP_KINDS then
          Inc(FResult.Objects, C.Count);
      end;
  except
    on E: Exception do
      FResult.Error := E.ClassName + ': ' + E.Message;
  end;
  FResult.Ms := GetTickCount64 - Start;
end;

end.
