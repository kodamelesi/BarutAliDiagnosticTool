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

  FastMM5 de taninir (duzeni baskadir):
  - orta blok alani (span, 4 MB'a kadar): 64 baytlik basligi yoneticisini gosterir;
    icinde art arda orta bloklar, her birinin onunde 8 baytlik baslik
  - kucuk blok alani: bir orta blogun icinde esit boyda bloklar, 2 baytlik baslik
  - hata ayiklama kipinde blogun basinda 64 baytlik ek baslik durur
  Baska bellek yoneticisi kullanan programda havuz bulunamaz. }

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
    InstSize: Integer;  // sinifin nesne boyu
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
    Vmt: UInt64;              // sinifin programdaki adresi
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

  { Bir sinifin nesnelerini tutanlar }
  THolderVia = (
    hvField,      // nesnenin alani dogrudan gosteriyor
    hvInterior,   // nesnenin icini gosteriyor: arayuz (interface) referansi
    hvArray);     // arada bir dizi veya liste blogu var

  THolderRow = record
    IsClass: Boolean;   // False: global degisken, sahipsiz dizi gibi bir aciklama
    Name: string;
    UnitName: string;
    Via: THolderVia;
    Mutual: Boolean;    // aranan nesne de tutani tutuyor: cogunlukla kendi parcasi
    Holders: Integer;   // tutan nesne sayisi
    Refs: Integer;      // tuttuklari isaretci sayisi
  end;

  THeapHolders = record
    Time: TDateTime;
    Ms: Integer;
    Name: string;       // aranan sinif
    UnitName: string;
    Instances: Integer; // bulunan nesne
    Unheld: Integer;    // hicbir isaretci bulunamayan nesne
    Rows: TArray<THolderRow>; // karsilikli olmayanlar, en cok tutan basta
    Skipped: Integer;
    Error: string;
  end;

  { Bellek yoneticisinin bloklarini dolasan ortak is parcacigi; her dolu blok
    icin Block cagrilir }
  THeapWalker = class(TThread)
  protected type
    TPool = record
      Base: UInt64;
      Next: UInt64;
      Fast5: Boolean;   // FastMM5'in orta blok alani (span)
      Size: Cardinal;   // Fast5: alanin boyu
      Manager: UInt64;  // Fast5: alanin bagli oldugu yonetici
      Bytes, User: UInt64; // Fast5 buyuk blok (Size = 0): Windows'tan alinan ve istenen boy
    end;
    TRange = record
      First, Last: UInt64;
    end;
  protected
    FPid: Cardinal;
    FProcess: THandle;
    FTarget64: Boolean;
    FPtr: Integer;                       // isaretci boyu
    FPools: TList<TPool>;
    FImages: TList<TRange>;              // modullerin bellegi, adrese gore sirali
    FGlobals: TList<TRange>;             // modullerin yazilabilir bolumleri
    FLarge: TList<TRange>;               // buyuk bloklarin verisi
    FLargeBytes: Int64;
    FRingHeads: TList<UInt64>;           // halkalarin sonraki dugumleri; biri bastir
    FOwn: TList<TRange>;                 // bellek yoneticisinin kendi degiskenleri
    FTypeLow, FTypeHigh: UInt64;         // kucuk blok turleri tablosu
    FClasses: TDictionary<UInt64, Integer>; // VMT -> FItems sirasi; -1: VMT degil
    FItems: TList<TClassCount>;
    FBuffer: TBytes;
    FFeedBase, FFeedFirst: UInt64;       // o an bastan sona doldurulan havuz
    FError: string;
    FSkipped: Integer;                   // okunamayan havuz
    function ReadMem(AAddress: UInt64; ABuffer: Pointer; ASize: NativeUInt): Boolean;
    function ReadPtr(AAddress: UInt64; out AValue: UInt64): Boolean;
    function ReadName(AAddress: UInt64): string;
    function Ptr(P: PByte): UInt64; inline;
    function InImage(AAddress: UInt64): Boolean;
    function AncestorSize(AVmt: UInt64; const AName: string): Integer;
    function OpenTarget: Boolean;
    procedure Scan;
    procedure FindFeedPool;
    function ClassOf(AVmt: UInt64): Integer;
    function ObjectOf(P: PByte): Integer;
    function IsString(P: PByte; ASize: Cardinal): Boolean;
    procedure WalkSmallPool(P: PByte; AAddress: UInt64; ASize: Cardinal);
    function WalkPool(const APool: TPool): Boolean;
    procedure Emit5(AAddress: UInt64; P: PByte; ASize: Cardinal; AFlags: Word);
    procedure WalkSmallSpan5(P: PByte; AAddress: UInt64; ASize: Cardinal);
    function WalkSpan5(const APool: TPool): Boolean;
    { Programi acar, havuzlari bulur; False: FError dolu }
    function Prepare: Boolean;
    { Butun havuzlari dolasir; False: FError dolu }
    function WalkPools: Boolean;
    { AAddress: blogun verisinin programdaki adresi; P: okunan kopyasi;
      ASize: basligiyla boyu }
    procedure Block(AAddress: UInt64; P: PByte; ASize: Cardinal); virtual; abstract;
  public
    constructor Create(APid: Cardinal);
    destructor Destroy; override;
  end;

  { Sayim is parcacigi; bitince Result okunur }
  THeapCounter = class(THeapWalker)
  private
    FResult: THeapCount;
    procedure Add(AIndex: Integer; ACount: Integer; ABytes: Int64); inline;
  protected
    procedure Block(AAddress: UInt64; P: PByte; ASize: Cardinal); override;
    procedure Execute; override;
  public
    property Result: THeapCount read FResult;
  end;

  { Bir sinifin nesnelerini kimin tuttugunu arar; bitince Result okunur.

    Programa kod eklenmez: bloklar isaretci boyunda adimlarla taranir, degeri
    aranan nesnelerden birinin adresi olan her alan bir "tutma" sayilir. Uc gecis:
    1. aranan sinifin nesneleri toplanir
    2. onlari gosteren alanlar aranir; alan bir nesnedeyse o nesnenin sinifi
       tutandir, dizi veya liste blogundaysa blok not edilir
    3. not edilen bloklari gosteren alanlar aranir (listenin sahibi)
    Modullerin global degiskenleri de taranir. Yigindaki yerel degiskenler
    taranmaz. Aranan nesnenin kendi alanlarinda gosterdigi bir nesne onu
    tutuyorsa tutma "karsilikli" isaretlenir: bir formun bilesenleri gibi,
    nesnenin kendi parcalari sahiplerini geri gosterir ama onu yasatmaz.
    Boyle bir parcanin gosterdigi nesneler de (parcanin parcalari) bir ara
    geciste ayni kumeye eklenir. Tarama tahminidir: birakilmis ama uzerine yazilmamis bir isaretci
    de tutma gibi gorunur. }
  THeapHolderScan = class(THeapWalker)
  private type
    TSpan = record
      First, Last: UInt64;
      Refs: Integer;      // dizi blogunda: icindeki tutma sayisi
      Held: Boolean;
    end;
  private
    FVmt: UInt64;
    FInstSize: Cardinal;
    FPass: Integer;
    FTargets: TList<TSpan>;
    FArrays: TList<TSpan>;
    FSpans: TList<TSpan>;                // o gecisin aradigi: FTargets veya FArrays
    FLow, FHigh: UInt64;
    FHitRefs: Integer;                   // 3. geciste: bulunan dizilerin tuttuklari
    FOwned: TDictionary<UInt64, Boolean>; // aranan nesnelerin alanlarinin gosterdigi adresler
    FAbove: TDictionary<UInt64, Boolean>; // aranan nesnelerin sahipleri ve ebeveynleri
    FParts: TList<UInt64>; // parcalarin gosterdigi adresler; ara geciste toplanir
    FOwnerAt, FParentAt: Cardinal; // TComponent.FOwner ve TControl.FParent'in yeri; 0: yok
    FEdges: TDictionary<Int64, Integer>; // tutan, yol -> FRows sirasi
    FRows: TList<THolderRow>;
    FResult: THeapHolders;
    procedure UseSpans(ASpans: TList<TSpan>);
    function Find(AAddress: UInt64): Integer;
    procedure CountRefs(ASelf: UInt64; P: PByte; ALen: Cardinal;
      var ADirect, AInterior: Integer);
    procedure AddEdge(AHolder: Integer; AVia: THolderVia; AMutual: Boolean;
      AHolders, ARefs: Integer);
    procedure Edge(AHolder: Integer; AMutual: Boolean; ADirect, AInterior: Integer);
    procedure NoteOwned(P: PByte; ALen: Cardinal);
    function Mutual(AAddress: UInt64): Boolean;
    procedure NoteParts(P: PByte; ALen: Cardinal);
    procedure ScanOutside;
  protected
    procedure Block(AAddress: UInt64; P: PByte; ASize: Cardinal); override;
    procedure Execute; override;
  public
    constructor Create(APid: Cardinal; AVmt: UInt64);
    destructor Destroy; override;
    property Result: THeapHolders read FResult;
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
  { FastMM5 }
  F5_HEADER = 64;       // alan, buyuk blok ve hata ayiklama basliklarinin boyu
  F5_FREE = 1;
  F5_DEBUG = 2;
  F5_SMALL = 4;
  F5_MEDIUM = 8;
  F5_LARGE = 16;
  F5_KINDS = F5_SMALL or F5_MEDIUM or F5_LARGE;
  F5_MAX_SPAN = 4 * 1024 * 1024;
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
          R.Vmt := C.Vmt;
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

{ THeapWalker }

constructor THeapWalker.Create(APid: Cardinal);
begin
  inherited Create(False);
  FPid := APid;
end;

destructor THeapWalker.Destroy;
begin
  inherited; // is parcacigi biter, sonra alanlar birakilir
  FPools.Free;
  FImages.Free;
  FGlobals.Free;
  FLarge.Free;
  FOwn.Free;
  FRingHeads.Free;
  FClasses.Free;
  FItems.Free;
  if FProcess <> 0 then
    CloseHandle(FProcess);
end;

function THeapWalker.ReadMem(AAddress: UInt64; ABuffer: Pointer;
  ASize: NativeUInt): Boolean;
var
  N: NativeUInt;
begin
  Result := (AAddress <> 0) and ReadProcessMemory(FProcess,
    Pointer(NativeUInt(AAddress)), ABuffer, ASize, N) and (N = ASize);
end;

function THeapWalker.ReadPtr(AAddress: UInt64; out AValue: UInt64): Boolean;
begin
  AValue := 0;
  Result := ReadMem(AAddress, @AValue, FPtr);
end;

function THeapWalker.Ptr(P: PByte): UInt64;
begin
  if FTarget64 then
    Result := PUInt64(P)^
  else
    Result := PCardinal(P)^;
end;

{ ShortString }
function THeapWalker.ReadName(AAddress: UInt64): string;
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

function THeapWalker.InImage(AAddress: UInt64): Boolean;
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

function THeapWalker.OpenTarget: Boolean;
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
    FError := Tx('Could not open the program: ') + SysErrorMessage(GetLastError);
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
    FError := Tx('The 32-bit IDE cannot read the memory of a 64-bit program; use the 64-bit IDE.');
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
procedure THeapWalker.Scan;
var
  Info: TMemoryBasicInformation;
  A, Limit, Base, Size, BlockSize, User, V: UInt64;
  IsLarge: Boolean;
  R: TRange;
  P: TPool;
  Header: array[0..F5_HEADER - 1] of Byte;
  Flags: Word;
  Fast: TList<TPool>;   // FastMM5 adaylari; moduller bilinince dogrulanir
  Seen: TDictionary<UInt64, Boolean>;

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
  Fast := TList<TPool>.Create;
  Seen := TDictionary<UInt64, Boolean>.Create;
  try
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
      R.First := Base;
      R.Last := A - 1;
      if (Info.Protect = PAGE_READWRITE) or (Info.Protect = PAGE_WRITECOPY) then
        FGlobals.Add(R);
      if (FImages.Count > 0) and (FImages.List[FImages.Count - 1].Last + 1 = Base) then
        FImages.List[FImages.Count - 1].Last := A - 1
      else
        FImages.Add(R);
      Continue;
    end;
    if (Info.Type_9 <> MEM_PRIVATE) or (Info.Protect <> PAGE_READWRITE) or
       (Info.AllocationBase <> Info.BaseAddress) or
       not ReadMem(Base, @Header, SizeOf(Header)) then
      Continue;
    { Iki halkanin dugumu de ayni baslar: onceki, sonraki }
    P := Default(TPool);
    P.Base := Base;
    P.Next := Ptr(@Header[FPtr]);
    if (P.Next = 0) or (Ptr(@Header[0]) = 0) then
      Continue;
    { FastMM5: ucuncu alan yoneticidir (programin global degiskeni). Yonetici bir
      modulun icinde mi, dongu bitince bakilir: moduller henuz tam bilinmiyor.
      Buyuk blokta basligin son iki bayti turu soyler. Orta blok alaninda ilk
      blogun basligina guvenilmez: sirayla (sondan basa) doldurulan alanda henuz
      yazilmamistir. }
    Flags := PWord(@Header[F5_HEADER - 2])^;
    P.Manager := Ptr(@Header[2 * FPtr]);
    BlockSize := Ptr(@Header[3 * FPtr]);
    User := Ptr(@Header[4 * FPtr]);
    V := PCardinal(@Header[3 * FPtr])^;
    if (P.Manager > $10000) and (Flags and (F5_KINDS or F5_FREE) = F5_LARGE) and
       (BlockSize >= $10000) and (BlockSize and $FFFF = 0) and (User <= BlockSize) then
    begin
      P.Fast5 := True;
      P.Size := 0; // buyuk blok
      P.Next := Ptr(@Header[0]); // FastMM5'te sira: sonraki, onceki
      if (User = 0) or (User > Size - F5_HEADER) then
        User := Size - F5_HEADER;
      P.Bytes := BlockSize;
      P.User := User;
      Fast.Add(P);
      Continue;
    end
    else if (P.Manager > $10000) and (P.Manager and 7 = 0) and (V > F5_HEADER) and
      (V <= Size) and (V <= F5_MAX_SPAN) and (V and 63 = 0) then
    begin
      P.Fast5 := True;
      P.Size := V;
      P.Next := Ptr(@Header[0]);
      Fast.Add(P);
      // Delphi'nin kendi havuzu da olabilir; asagida ona da bakilir
      P.Fast5 := False;
      P.Next := Ptr(@Header[FPtr]);
    end;
    V := Ptr(@Header[3 * FPtr]); // ilk orta blogun veya buyuk blogun boyu ve bayraklari
    IsLarge := V and (FLAG_LARGE or FLAG_FREE or FLAG_MEDIUM) = FLAG_LARGE;
    BlockSize := V and not UInt64(15);
    User := Ptr(@Header[2 * FPtr]);  // buyuk blokta: istenen boy
    if (Size = POOL_REGION) and not IsLarge then
    begin
      if Linked(P.Next, 0) and Linked(Ptr(@Header[0]), FPtr) then
      begin
        FPools.Add(P);
        FRingHeads.Add(P.Next);
      end;
    end
    else if IsLarge and (BlockSize >= Size) and Linked(P.Next, 0) and
      Linked(Ptr(@Header[0]), FPtr) then
    begin
      Inc(FLargeBytes, BlockSize);
      R.First := Base + UInt64(4 * FPtr);
      if (User = 0) or (User > Size - UInt64(4 * FPtr)) then
        User := Size - UInt64(4 * FPtr);
      R.Last := R.First + User - 1;
      FLarge.Add(R);
      FRingHeads.Add(P.Next);
    end;
  end;
  { FastMM5 adaylari: yonetici bir modulun icindeyse ve halkadaki komsu bizi
    gosteriyorsa gercektir. Yoneticinin kendisi de bellek yoneticisinin
    degiskenidir; tutan aramasinda taranmaz. }
  for P in Fast do
  begin
    Base := P.Base;
    if not InImage(P.Manager) or not Linked(P.Next, FPtr) then
      Continue;
    if P.Size > 0 then
      FPools.Add(P)
    else
    begin
      Inc(FLargeBytes, P.Bytes);
      R.First := Base + F5_HEADER;
      R.Last := R.First + P.User - 1;
      FLarge.Add(R);
    end;
    if not Seen.ContainsKey(P.Manager) then
    begin
      Seen.Add(P.Manager, True);
      R.First := P.Manager;
      R.Last := P.Manager + 64;
      if P.Size > 0 then // orta blok yoneticisi: 1024 bos blok listesi de icinde
        R.Last := P.Manager + UInt64(64 + 33 * 4 + 1024 * FPtr);
      FOwn.Add(R);
    end;
  end;
  finally
    Seen.Free;
    Fast.Free;
  end;
end;

{ FastMM5: dolu bir blok. Hata ayiklama kipinde verinin onunde ek baslik vardir. }
procedure THeapWalker.Emit5(AAddress: UInt64; P: PByte; ASize: Cardinal; AFlags: Word);
begin
  if (AFlags and F5_DEBUG <> 0) and (ASize > 2 * F5_HEADER) then
    Block(AAddress + F5_HEADER, P + F5_HEADER, ASize - F5_HEADER)
  else
    Block(AAddress, P, ASize);
end;

{ FastMM5: kucuk blok alani. P: alanin basligi (orta blogun verisi). Blok boyu
  ve sirayla doldurulan kismin siniri alanin yoneticisindedir. }
procedure THeapWalker.WalkSmallSpan5(P: PByte; AAddress: UInt64; ASize: Cardinal);
var
  T: array[0..F5_HEADER - 1] of Byte; // TSmallBlockManager
  Manager, FeedSpan: UInt64;
  Size, Offset, Last: Cardinal;
  Total, Feed: Integer;
  Flags: Word;
begin
  Manager := Ptr(P + 3 * FPtr);
  Total := PInteger(P + 4 * FPtr)^;
  if (Total <= 0) or not InImage(Manager) or not ReadMem(Manager, @T, SizeOf(T)) then
    Exit;
  if (FTypeLow = 0) or (Manager < FTypeLow) then
    FTypeLow := Manager;
  if Manager + 63 > FTypeHigh then
    FTypeHigh := Manager + 63;
  if FTarget64 then
  begin
    Feed := PInteger(@T[16])^;
    FeedSpan := Ptr(@T[24]);
    Size := PWord(@T[60])^;
  end
  else
  begin
    Feed := PInteger(@T[8])^;
    FeedSpan := Ptr(@T[16]);
    Size := PWord(@T[40])^;
  end;
  if (Size < 8) or (UInt64(Size) * UInt64(Total) + F5_HEADER > UInt64(ASize) + 8) then
    Exit;
  Last := F5_HEADER + Size * Cardinal(Total - 1);
  Offset := F5_HEADER;
  { Bu alan sirayla (sondan basa) dolduruluyorsa siniri yoneticide yazar; altindaki
    bloklar henuz verilmemistir }
  if (FeedSpan = AAddress) and (Feed > F5_HEADER) then
    Offset := Feed;
  while Offset <= Last do
  begin
    Flags := PWord(P + Offset - 2)^;
    // ust bitler blogun alandaki yeridir; yalniz alttaki uc bit bayraktir
    if Flags and (F5_SMALL or F5_FREE) = F5_SMALL then
      Emit5(AAddress + Offset, P + Offset, Size, Flags);
    Inc(Offset, Size);
  end;
end;

{ FastMM5: bir orta blok alani. False: program o sirada alani degistiriyordu. }
function THeapWalker.WalkSpan5(const APool: TPool): Boolean;
var
  M: array[0..15] of Byte;
  P: PByte;
  First, Offset, Size: Cardinal;
  Flags: Word;
begin
  Result := False;
  First := F5_HEADER;
  { Yonetici: halkanin iki ucu, sonra sirayla doldurulan alanin siniri (Int64) ve
    o alanin adresi }
  if ReadMem(APool.Manager + UInt64(2 * FPtr), @M, 8 + FPtr) and
     (Ptr(@M[8]) = APool.Base) and (PInteger(@M[0])^ > F5_HEADER) then
    First := PInteger(@M[0])^;
  if (First > APool.Size) or not ReadMem(APool.Base, @FBuffer[0], APool.Size) then
    Exit;
  P := @FBuffer[0];
  { once zincirin sona tam ulastigina bakilir }
  Offset := First;
  while Offset < APool.Size do
  begin
    Size := Cardinal(PWord(P + Offset - 8)^) shl 6;
    if (Size = 0) or (PWord(P + Offset - 2)^ and F5_KINDS <> F5_MEDIUM) then
      Exit;
    Inc(Offset, Size);
  end;
  if Offset <> APool.Size then
    Exit;
  Result := True;
  Offset := First;
  while Offset < APool.Size do
  begin
    Size := Cardinal(PWord(P + Offset - 8)^) shl 6;
    Flags := PWord(P + Offset - 2)^;
    if Flags and F5_FREE = 0 then
      if P[Offset - 3] <> 0 then // icinde kucuk bloklar var
        WalkSmallSpan5(P + Offset, APool.Base + Offset, Size)
      else
        Emit5(APool.Base + Offset, P + Offset, Size, Flags);
    Inc(Offset, Size);
  end;
end;

{ Yeni acilan havuz sondan basa doldurulur; on kismi henuz blok degildir. Ilk
  blogun yeri bellek yoneticisinin degiskenlerinde, halkanin basinin yanindadir. }
procedure THeapWalker.FindFeedPool;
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
function THeapWalker.ClassOf(AVmt: UInt64): Integer;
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
      C.InstSize := Integer(Cardinal(Field(52))); // vmtInstanceSize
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

{ Sinif AName'den turuyorsa (ya da kendisiyse) o atanin nesne boyu, degilse 0 }
function THeapWalker.AncestorSize(AVmt: UInt64; const AName: string): Integer;
var
  B: array[0..VMT_BYTES - 1] of Byte;
  Shift, Depth: Integer;
  Parent: UInt64;

  function Field(AOffset: Integer): UInt64;
  begin
    Result := Ptr(@B[VMT_BYTES - AOffset * (FPtr div 4) - Shift]);
  end;

begin
  Result := 0;
  for Depth := 1 to 64 do
  begin
    if not InImage(AVmt) or not ReadMem(AVmt - VMT_BYTES, @B, VMT_BYTES) then
      Exit;
    Shift := 0;
    if FTarget64 then
      Shift := 3 * FPtr;
    if Field(88) <> AVmt then
      Shift := 0;
    if Field(88) <> AVmt then // vmtSelfPtr
      Exit;
    if ReadName(Field(56)) = AName then
      Exit(Integer(Cardinal(Field(52))));
    Parent := Field(48); // vmtParent: atanin VMT'sini tutan yer
    if (Parent = 0) or not ReadPtr(Parent, AVmt) then
      Exit;
  end;
end;

{ Blok bir nesneyse sinifinin sirasi, degilse -1 }
function THeapWalker.ObjectOf(P: PByte): Integer;
var
  V: UInt64;
begin
  Result := -1;
  V := Ptr(P);
  if (V > $10000) and InImage(V) then
    Result := ClassOf(V);
end;

{ StrRec: codePage, elemSize (Word), refCnt, length (Integer); 64 bitte onunde
  4 bayt bosluk }
function THeapWalker.IsString(P: PByte; ASize: Cardinal): Boolean;
var
  S: PByte;
  Elem, Len: Integer;
  Room: Int64;
begin
  S := P;
  if FTarget64 then
    Inc(S, 4);
  Elem := PWord(S + 2)^;
  Len := PInteger(S + 8)^;
  Room := Int64(ASize) - FPtr - (S + 12 - P);
  Result := ((Elem = 2) and (PWord(S)^ = 1200) or (Elem = 1) and (PWord(S)^ <> 0)) and
    (PInteger(S + 4)^ > 0) and (Len > 0) and ((Int64(Len) + 1) * Elem <= Room) and
    ((Elem = 2) and (PWord(S + 12 + Len * 2)^ = 0) or
     (Elem = 1) and (S[12 + Len] = 0));
end;

procedure THeapWalker.WalkSmallPool(P: PByte; AAddress: UInt64; ASize: Cardinal);
var
  T: array[0..47] of Byte; // TSmallBlockType
  Size, Offset, Limit: Cardinal;
  Next: UInt64;
begin
  if not ReadMem(Ptr(P), @T, 48) then
    Exit;
  if (FTypeLow = 0) or (Ptr(P) < FTypeLow) then
    FTypeLow := Ptr(P);
  if Ptr(P) + 63 > FTypeHigh then
    FTypeHigh := Ptr(P) + 63;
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
      Block(AAddress + Offset, P + Offset, Size);
    Inc(Offset, Size);
  end;
end;

{ False: program o sirada havuzu degistiriyordu }
function THeapWalker.WalkPool(const APool: TPool): Boolean;
var
  P: PByte;
  First, Offset, Size: Cardinal;
  H: UInt64;
begin
  if APool.Fast5 then
    Exit(WalkSpan5(APool));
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
        WalkSmallPool(P + Offset, APool.Base + Offset, Size)
      else
        Block(APool.Base + Offset, P + Offset, Size);
    Inc(Offset, Size);
  end;
end;

function THeapWalker.Prepare: Boolean;
const
  OWN_WINDOW = 256;
var
  C: TClassCount;
  R: TRange;
  V: UInt64;
  i: Integer;
begin
  Result := False;
  if not OpenTarget then
    Exit;
  FPools := TList<TPool>.Create;
  FImages := TList<TRange>.Create;
  FGlobals := TList<TRange>.Create;
  FLarge := TList<TRange>.Create;
  FOwn := TList<TRange>.Create;
  FRingHeads := TList<UInt64>.Create;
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
    FError := Tx('Delphi''s memory manager was not found; the program may use a different memory manager.');
    Exit;
  end;
  { Halkalarin basi bellek yoneticisinin degiskenleri arasindadir; cevresinde
    son verilen bloklarin adresleri durur }
  for V in FRingHeads do
    if InImage(V) then
    begin
      R.First := V - OWN_WINDOW;
      R.Last := V + OWN_WINDOW;
      FOwn.Add(R);
    end;
  SetLength(FBuffer, F5_MAX_SPAN);
  Result := True;
end;

function THeapWalker.WalkPools: Boolean;
var
  P: TPool;
  Try_, Skipped: Integer;
  Ok: Boolean;
begin
  Result := False;
  Skipped := 0;
  FFeedBase := 0;
  for P in FPools do
  begin
    if Terminated then
      Exit;
    for Try_ := 1 to 4 do
    begin
      // doldurulan havuz dolasma sirasinda ilerler; yeri okumadan hemen once bulunur
      if not P.Fast5 and ((Try_ > 1) or (FFeedBase = 0) or (P.Base = FFeedBase)) then
        FindFeedPool;
      Ok := WalkPool(P);
      if Ok then
        Break;
      Sleep(Try_);
    end;
    if not Ok then
      Inc(Skipped);
  end;
  FSkipped := Max(FSkipped, Skipped);
  if Skipped = FPools.Count then
    FError := Tx('Could not read the program''s memory; the program may have closed.')
  else
    Result := True;
end;

{ THeapCounter }

procedure THeapCounter.Add(AIndex, ACount: Integer; ABytes: Int64);
begin
  Inc(FItems.List[AIndex].Count, ACount);
  Inc(FItems.List[AIndex].Bytes, ABytes);
end;

procedure THeapCounter.Block(AAddress: UInt64; P: PByte; ASize: Cardinal);
var
  k: Integer;
begin
  k := ObjectOf(P);
  if k >= 0 then
    Add(k, 1, ASize)
  else if IsString(P, ASize) then
    Add(HEAP_STRING, 1, ASize)
  else
    Add(HEAP_OTHER, 1, ASize);
end;

procedure THeapCounter.Execute;
var
  Start: UInt64;
  C: TClassCount;
begin
  NameThreadForDebugging('DiagTool heap');
  Start := GetTickCount64;
  FResult.Time := Now;
  try
    if Prepare and WalkPools then
    begin
      Add(HEAP_LARGE, FLarge.Count, FLargeBytes);
      FResult.Classes := nil;
      for C in FItems do
        if C.Count > 0 then
        begin
          FResult.Classes := FResult.Classes + [C];
          Inc(FResult.Bytes, C.Bytes);
          if C.Vmt >= HEAP_KINDS then
            Inc(FResult.Objects, C.Count);
        end;
    end;
  except
    on E: Exception do
      FError := E.ClassName + ': ' + E.Message;
  end;
  FResult.Error := FError;
  FResult.Skipped := FSkipped;
  FResult.Ms := GetTickCount64 - Start;
end;

{ THeapHolderScan }

const
  { Sinif olmayan tutanlar }
  HOLDER_BLOCK = -1;
  HOLDER_GLOBAL = -2;
  HOLDER_NONE = -3;
  PASS_PARTS = 0; // 1. ve 2. gecis arasinda: parcalarin parcalari
  HOLDER_NAMES: array[1..3] of string = ('(another array or record block)',
    '(global variable)', '(array that nothing holds; may be a local variable)');
  CHUNK = 1024 * 1024;

constructor THeapHolderScan.Create(APid: Cardinal; AVmt: UInt64);
begin
  FVmt := AVmt;
  inherited Create(APid);
end;

destructor THeapHolderScan.Destroy;
begin
  inherited;
  FTargets.Free;
  FArrays.Free;
  FOwned.Free;
  FAbove.Free;
  FParts.Free;
  FEdges.Free;
  FRows.Free;
end;

{ Aranacak araliklar: adrese gore siralanir }
procedure THeapHolderScan.UseSpans(ASpans: TList<TSpan>);
begin
  ASpans.Sort(TComparer<TSpan>.Construct(
    function(const A, B: TSpan): Integer
    begin
      if A.First < B.First then
        Result := -1
      else
        Result := Ord(A.First > B.First);
    end));
  FSpans := ASpans;
  FLow := ASpans.List[0].First;
  FHigh := ASpans.List[ASpans.Count - 1].Last;
end;

{ Adresi iceren araligin sirasi, yoksa -1 }
function THeapHolderScan.Find(AAddress: UInt64): Integer;
var
  L, H, M: Integer;
begin
  L := 0;
  H := FSpans.Count - 1;
  while L <= H do
  begin
    M := (L + H) div 2;
    if AAddress < FSpans.List[M].First then
      H := M - 1
    else if AAddress > FSpans.List[M].Last then
      L := M + 1
    else
      Exit(M);
  end;
  Result := -1;
end;

{ P'deki ALen bayt icinde aranan araliklari gosteren isaretcileri sayar.
  ASelf: taranan blogun adresi; blok kendini tutmaz }
procedure THeapHolderScan.CountRefs(ASelf: UInt64; P: PByte; ALen: Cardinal;
  var ADirect, AInterior: Integer);
var
  Offset: Cardinal;
  V: UInt64;
  t: Integer;
begin
  Offset := 0;
  while Offset + Cardinal(FPtr) <= ALen do
  begin
    V := Ptr(P + Offset);
    Inc(Offset, FPtr);
    if (V < FLow) or (V > FHigh) or (V and 3 <> 0) then
      Continue;
    t := Find(V);
    if (t < 0) or (FSpans.List[t].First = ASelf) then
      Continue;
    FSpans.List[t].Held := True;
    if V = FSpans.List[t].First then
      Inc(ADirect)
    else
      Inc(AInterior);
    Inc(FHitRefs, FSpans.List[t].Refs);
  end;
end;

{ Aranan nesnenin alanlarindaki isaretcileri not eder }
procedure THeapHolderScan.NoteOwned(P: PByte; ALen: Cardinal);
const
  MAX_OWNED = 4000000;
var
  Offset: Cardinal;
  V: UInt64;
begin
  Offset := FPtr; // ilk alan VMT
  while (Offset + Cardinal(FPtr) <= ALen) and (FOwned.Count < MAX_OWNED) do
  begin
    V := Ptr(P + Offset);
    if (V > $10000) and (V and 3 = 0) and not InImage(V) then
      if (Offset = FOwnerAt) or (Offset = FParentAt) then
        FAbove.AddOrSetValue(V, True)
      else
        FOwned.AddOrSetValue(V, True);
    Inc(Offset, FPtr);
  end;
end;

procedure THeapHolderScan.NoteParts(P: PByte; ALen: Cardinal);
const
  MAX_PARTS = 4000000;
var
  Offset: Cardinal;
  V: UInt64;
begin
  Offset := FPtr;
  while (Offset + Cardinal(FPtr) <= ALen) and (FParts.Count < MAX_PARTS) do
  begin
    V := Ptr(P + Offset);
    if (V > $10000) and (V and 3 = 0) and not InImage(V) then
      FParts.Add(V);
    Inc(Offset, FPtr);
  end;
end;

{ Aranan nesne de bu adresi gosteriyor mu? Sahibi ve ebeveyni nesnenin parcasi
  degil, onu tutanlardir; baska bir alandan gosterilseler de (TControl'un kok
  kontrolu gibi) sayilmazlar }
function THeapHolderScan.Mutual(AAddress: UInt64): Boolean;
begin
  Result := FOwned.ContainsKey(AAddress) and not FAbove.ContainsKey(AAddress);
end;

procedure THeapHolderScan.AddEdge(AHolder: Integer; AVia: THolderVia;
  AMutual: Boolean; AHolders, ARefs: Integer);
var
  Key: Int64;
  k: Integer;
  R: THolderRow;
begin
  Key := ((Int64(AHolder) + 16) * 4 + Ord(AVia)) * 2 + Ord(AMutual);
  if not FEdges.TryGetValue(Key, k) then
  begin
    R := Default(THolderRow);
    R.Via := AVia;
    R.Mutual := AMutual;
    R.IsClass := AHolder >= 0;
    if R.IsClass then
    begin
      R.Name := FItems.List[AHolder].Name;
      R.UnitName := FItems.List[AHolder].UnitName;
    end
    else
      R.Name := Tx(HOLDER_NAMES[-AHolder]);
    k := FRows.Add(R);
    FEdges.Add(Key, k);
  end;
  Inc(FRows.List[k].Holders, AHolders);
  Inc(FRows.List[k].Refs, ARefs);
end;

{ Bir blogun taramasi bitti: buldugu tutmalari kaydeder }
procedure THeapHolderScan.Edge(AHolder: Integer; AMutual: Boolean;
  ADirect, AInterior: Integer);
begin
  if FPass = 2 then
  begin
    if ADirect > 0 then
      AddEdge(AHolder, hvField, AMutual, 1, ADirect);
    if AInterior > 0 then
      AddEdge(AHolder, hvInterior, AMutual, 1, AInterior);
  end
  else if ADirect + AInterior > 0 then
    AddEdge(AHolder, hvArray, AMutual, 1, FHitRefs);
end;

procedure THeapHolderScan.Block(AAddress: UInt64; P: PByte; ASize: Cardinal);
var
  S: TSpan;
  Len: Cardinal;
  k, D, I: Integer;
begin
  Len := ASize - Cardinal(FPtr);
  if FPass = 1 then
  begin
    if Ptr(P) = FVmt then
    begin
      S := Default(TSpan);
      S.First := AAddress;
      S.Last := AAddress + Min(Len, FInstSize) - 1;
      FTargets.Add(S);
      NoteOwned(P, Min(Len, FInstSize));
    end;
    Exit;
  end;
  D := 0;
  I := 0;
  FHitRefs := 0;
  k := ObjectOf(P);
  if FPass = PASS_PARTS then
  begin
    { aranan nesnenin gosterdigi ve onu geri gosteren nesne onun parcasidir;
      parcanin gosterdikleri de parca sayilir }
    if (k >= 0) and Mutual(AAddress) then
    begin
      if (FItems.List[k].InstSize > 0) and (Cardinal(FItems.List[k].InstSize) < Len) then
        Len := FItems.List[k].InstSize;
      if Len > Cardinal(FPtr) then
      begin
        CountRefs(AAddress, P + FPtr, Len - Cardinal(FPtr), D, I);
        if D + I > 0 then
          NoteParts(P, Len);
      end;
    end;
    Exit;
  end;
  if k >= 0 then
  begin
    { nesnenin kendi alanlari; blogun artani eski veridir }
    if (FItems.List[k].InstSize > 0) and (Cardinal(FItems.List[k].InstSize) < Len) then
      Len := FItems.List[k].InstSize;
    if Len > Cardinal(FPtr) then
      CountRefs(AAddress, P + FPtr, Len - Cardinal(FPtr), D, I);
    Edge(k, Mutual(AAddress), D, I);
  end
  else if not IsString(P, ASize) then
  begin
    CountRefs(AAddress, P, Len, D, I);
    if FPass = 3 then
      Edge(HOLDER_BLOCK, False, D, I)
    else if D + I > 0 then
    begin
      S := Default(TSpan);
      S.First := AAddress;
      S.Last := AAddress + Len - 1;
      S.Refs := D + I;
      FArrays.Add(S);
    end;
  end;
end;

{ Havuzlarin disindakiler: buyuk bloklar (buyuk diziler) ve global degiskenler }
procedure THeapHolderScan.ScanOutside;
var
  R: TRange;
  S: TSpan;
  D, I: Integer;

  { AFirst adresinden okunan AN baytta ARange'e dusen kismi sifirlar }
  procedure Blank(const ARange: TRange; AFirst, AN: UInt64);
  var
    L, H: UInt64;
  begin
    L := Max(ARange.First, AFirst);
    H := Min(ARange.Last, AFirst + AN - 1);
    if L <= H then
      FillChar(FBuffer[L - AFirst], H - L + 1, 0);
  end;

  { AGlobal: bellek yoneticisinin kendi degiskenleri tutan sayilmaz }
  procedure ScanRange(const ARange: TRange; AGlobal: Boolean);
  var
    A, N: UInt64;
    Own: TRange;
  begin
    D := 0;
    I := 0;
    FHitRefs := 0;
    A := ARange.First;
    while (A <= ARange.Last) and not Terminated do
    begin
      N := Min(UInt64(CHUNK), ARange.Last - A + 1);
      if ReadMem(A, @FBuffer[0], N) then
      begin
        if AGlobal then
        begin
          for Own in FOwn do
            Blank(Own, A, N);
          Own.First := FTypeLow;
          Own.Last := FTypeHigh;
          Blank(Own, A, N);
        end;
        CountRefs(ARange.First, @FBuffer[0], N, D, I);
      end;
      Inc(A, N);
    end;
  end;

begin
  for R in FLarge do
  begin
    ScanRange(R, False);
    if FPass = 3 then
      Edge(HOLDER_BLOCK, False, D, I)
    else if D + I > 0 then
    begin
      S := Default(TSpan);
      S.First := R.First;
      S.Last := R.Last;
      S.Refs := D + I;
      FArrays.Add(S);
    end;
  end;
  for R in FGlobals do
  begin
    ScanRange(R, True);
    if FPass = 3 then
    begin
      if D + I > 0 then
        AddEdge(HOLDER_GLOBAL, hvArray, False, D + I, FHitRefs);
    end
    else
    begin
      if D > 0 then
        AddEdge(HOLDER_GLOBAL, hvField, False, D, D);
      if I > 0 then
        AddEdge(HOLDER_GLOBAL, hvInterior, False, I, I);
    end;
  end;
end;

procedure THeapHolderScan.Execute;
var
  Start: UInt64;
  k, Size: Integer;

  procedure Search;
  var
    S: TSpan;
    V: UInt64;
  begin
    FPass := 1;
    if not WalkPools or Terminated then
      Exit;
    FResult.Instances := FTargets.Count;
    if FTargets.Count = 0 then
      Exit;
    UseSpans(FTargets);
    FPass := PASS_PARTS;
    if not WalkPools or Terminated then
      Exit;
    for V in FParts do
      FOwned.AddOrSetValue(V, True);
    FPass := 2;
    if not WalkPools or Terminated then
      Exit;
    ScanOutside;
    if (FArrays.Count > 0) and not Terminated then
    begin
      UseSpans(FArrays);
      FPass := 3;
      if not WalkPools or Terminated then
        Exit;
      ScanOutside;
      for S in FArrays do
        if not S.Held then
          AddEdge(HOLDER_NONE, hvArray, False, 1, S.Refs);
    end;
    for S in FTargets do
      if not S.Held then
        Inc(FResult.Unheld);
  end;

begin
  NameThreadForDebugging('DiagTool holders');
  Start := GetTickCount64;
  FResult.Time := Now;
  try
    FTargets := TList<TSpan>.Create;
    FArrays := TList<TSpan>.Create;
    FOwned := TDictionary<UInt64, Boolean>.Create;
    FAbove := TDictionary<UInt64, Boolean>.Create;
    FParts := TList<UInt64>.Create;
    FEdges := TDictionary<Int64, Integer>.Create;
    FRows := TList<THolderRow>.Create;
    if Prepare then
    begin
      k := ClassOf(FVmt);
      if k < 0 then
        FError := Tx('Class not found; the program may have restarted.')
      else
      begin
        FResult.Name := FItems.List[k].Name;
        FResult.UnitName := FItems.List[k].UnitName;
        FInstSize := Max(FItems.List[k].InstSize, FPtr);
        { bilesenlerde ilk alan sahibi, kontrollerde TComponent'in alanlarindan
          sonraki ilk alan ebeveynidir (boyun sonundaki gizli alan haric) }
        Size := AncestorSize(FVmt, 'TComponent');
        if Size > FPtr then
        begin
          FOwnerAt := FPtr;
          if AncestorSize(FVmt, 'TControl') > 0 then
            FParentAt := Size - FPtr;
        end;
        Search;
        FRows.Sort(TComparer<THolderRow>.Construct(
          function(const A, B: THolderRow): Integer
          begin
            Result := Ord(A.Mutual) - Ord(B.Mutual);
            if Result = 0 then
              Result := CompareValue(B.Refs, A.Refs);
            if Result = 0 then
              Result := CompareText(A.Name, B.Name);
          end));
        FResult.Rows := FRows.ToArray;
      end;
    end;
  except
    on E: Exception do
      FError := E.ClassName + ': ' + E.Message;
  end;
  FResult.Error := FError;
  FResult.Skipped := FSkipped;
  FResult.Ms := GetTickCount64 - Start;
end;

end.
