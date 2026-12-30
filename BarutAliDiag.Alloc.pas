unit BarutAliDiag.Alloc;

{ Ajanin (DiagAgent.Alloc) paylastigi bellek alanini okur: izlenen boydaki
  yasayan bloklarin adresi ve olusturulduklari cagri yigini.

  Panel izlenecek nesne boyunu alana yazar (Start); ajan o andan sonra o boydaki
  her ayirmayi kaydeder, blok serbest kalinca kaydi siler. Alan yoksa program
  ajan birimiyle derlenmemistir. }

interface

uses
  Winapi.Windows, System.SysUtils, System.Generics.Collections,
  System.Generics.Defaults;

const
  // DiagAgent.Alloc ile ayni olmali
  ALLOC_MAGIC = $41444C45;
  ALLOC_VERSION = 2;
  ALLOC_FRAMES = 62;
  ALLOC_SLOTS = 65536;
  ALLOC_TOMBSTONE = 1;

type
  PAllocEntry = ^TAllocEntry;
  TAllocEntry = record
    Seq: Cardinal;
    Depth: Cardinal;
    Address: UInt64;
    Frames: array[0..ALLOC_FRAMES - 1] of UInt64;
  end;

  PAllocShared = ^TAllocShared;
  TAllocShared = record
    Magic, Version: Cardinal;
    PtrSize, Slots: Cardinal;
    WatchSize: Int64;
    Recorded: Int64;
    Dropped: Int64;
    Live: Int64;
    Reserved: array[0..3] of Int64;
    Entries: array[0..ALLOC_SLOTS - 1] of TAllocEntry;
  end;

  TAllocRecord = record
    Address: UInt64;
    Frames: TArray<UInt64>; // en icteki basta
  end;

  { Yigindaki bir kaynak satiri }
  TCreatorFrame = record
    FileName: string;
    Line: Integer;
    Routine: string;
    function Text: string;
  end;

  { Ayni satirlardan gecerek olusturulmus yasayan nesneler }
  TCreatorRow = record
    Count: Integer;
    Frames: TArray<TCreatorFrame>; // programin kendi satirlari; en icteki basta
    function Callers: string;
  end;

  TCreators = record
    Name, UnitName: string;  // Name bos: sonuc yok
    Error: string;
    Watching: Boolean;       // izleme suruyor
    Shown: Boolean;          // en az bir kez okundu
    Objects: Integer;        // izleme basladiktan sonra olusturulup hala yasayan
    Unknown: Integer;        // yigininda programin satiri bulunmayan
    Dropped: Int64;          // alana sigmayan ayirma
    Rows: TArray<TCreatorRow>;
  end;

  { Adres programin kendi kaynagindaysa satirini verir }
  TPlaceFunc = reference to function(AAddress: UInt64; out AFrame: TCreatorFrame): Boolean;

  TAllocWatch = class
  private
    FMapping: THandle;
    FShared: PAllocShared;
    FProcess: THandle;
    function ReadPtr(AAddress: UInt64; out AValue: UInt64): Boolean;
  public
    constructor Create(APid: Cardinal);
    destructor Destroy; override;
    { Program ajan birimiyle derlenmis ve alan hazir }
    function Available: Boolean;
    { Izlenen boy; 0: kapali }
    function WatchSize: Int64;
    { Kayitlari temizleyip ASize boyundaki ayirmalari izlemeye baslar }
    procedure Start(ASize: Integer);
    procedure Stop;
    { Sinifin nesne boyu; okunamadiysa 0 }
    function InstanceSizeOf(AVmt: UInt64): Integer;
    { Su an yasayan kayitli bloklar. AVmt verilirse yalniz o sinifin nesneleri:
      ayni boydaki baska siniflar ve metinler de kaydedilir }
    function Snapshot(AVmt: UInt64 = 0): TArray<TAllocRecord>;
    function Recorded: Int64;
    function Dropped: Int64;
    property Shared: PAllocShared read FShared;
  end;

{ Yigin adresi donus adresidir; cagrinin kendi satiri icin bir bayt oncesi aranir }
function CallSite(AFrame: UInt64): UInt64; inline;
{ Kayitlardaki ayri adresler; CallSite uygulanmis }
function CreatorAddresses(const ARecords: TArray<TAllocRecord>): TArray<UInt64>;
{ Kayitlari ayni satir zincirine gore toplar; en kalabalik basta }
function GroupCreators(const ARecords: TArray<TAllocRecord>; const APlace: TPlaceFunc;
  out AUnknown: Integer): TArray<TCreatorRow>;

implementation

{$IF SizeOf(TAllocEntry) <> 512}
  {$MESSAGE ERROR 'TAllocEntry 512 bayt olmali'}
{$IFEND}

function TCreatorFrame.Text: string;
begin
  Result := Format('%s:%d', [ExtractFileName(FileName), Line]);
  if Routine <> '' then
    Result := Routine + '  ' + Result;
end;

function TCreatorRow.Callers: string;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to High(Frames) do
  begin
    if Result <> '' then
      Result := Result + '  <  ';
    Result := Result + Frames[i].Text;
  end;
end;

function CallSite(AFrame: UInt64): UInt64;
begin
  Result := AFrame - 1;
end;

function CreatorAddresses(const ARecords: TArray<TAllocRecord>): TArray<UInt64>;
var
  Seen: TDictionary<UInt64, Boolean>;
  R: TAllocRecord;
  A: UInt64;
begin
  Seen := TDictionary<UInt64, Boolean>.Create;
  try
    for R in ARecords do
      for A in R.Frames do
        if A > 1 then
          Seen.AddOrSetValue(CallSite(A), True);
    Result := Seen.Keys.ToArray;
  finally
    Seen.Free;
  end;
end;

function GroupCreators(const ARecords: TArray<TAllocRecord>; const APlace: TPlaceFunc;
  out AUnknown: Integer): TArray<TCreatorRow>;
var
  Index: TDictionary<string, Integer>;
  R: TAllocRecord;
  Row: TCreatorRow;
  F: TCreatorFrame;
  A: UInt64;
  Key: string;
  i, N: Integer;
begin
  Result := nil;
  AUnknown := 0;
  Index := TDictionary<string, Integer>.Create;
  try
    for R in ARecords do
    begin
      Row := Default(TCreatorRow);
      Row.Count := 1;
      Key := '';
      for A in R.Frames do
      begin
        if (A <= 1) or not APlace(CallSite(A), F) then
          Continue;
        // bir satirda birkac cagri olabilir
        N := Length(Row.Frames);
        if (N > 0) and (Row.Frames[N - 1].Line = F.Line) and
           SameText(Row.Frames[N - 1].FileName, F.FileName) then
          Continue;
        Row.Frames := Row.Frames + [F];
        Key := Key + Format('%s:%d|', [LowerCase(F.FileName), F.Line]);
      end;
      if Row.Frames = nil then
      begin
        Inc(AUnknown);
        Continue;
      end;
      if Index.TryGetValue(Key, i) then
        Inc(Result[i].Count)
      else
      begin
        Index.Add(Key, Length(Result));
        Result := Result + [Row];
      end;
    end;
  finally
    Index.Free;
  end;
  TArray.Sort<TCreatorRow>(Result, TComparer<TCreatorRow>.Construct(
    function(const L, R: TCreatorRow): Integer
    begin
      Result := R.Count - L.Count;
    end));
end;

constructor TAllocWatch.Create(APid: Cardinal);
begin
  inherited Create;
  FProcess := OpenProcess(PROCESS_VM_READ, False, APid);
  FMapping := OpenFileMapping(FILE_MAP_ALL_ACCESS, False,
    PChar(Format('Local\BarutAliDiagAlloc-%d', [APid])));
  if FMapping <> 0 then
    FShared := MapViewOfFile(FMapping, FILE_MAP_ALL_ACCESS, 0, 0, SizeOf(TAllocShared));
end;

destructor TAllocWatch.Destroy;
begin
  if FShared <> nil then
    UnmapViewOfFile(FShared);
  if FMapping <> 0 then
    CloseHandle(FMapping);
  if FProcess <> 0 then
    CloseHandle(FProcess);
  inherited;
end;

function TAllocWatch.Available: Boolean;
begin
  Result := (FShared <> nil) and (FShared.Magic = ALLOC_MAGIC) and
    (FShared.Version = ALLOC_VERSION) and (FShared.Slots = ALLOC_SLOTS);
end;

function TAllocWatch.WatchSize: Int64;
begin
  Result := 0;
  if Available then
    Result := FShared.WatchSize;
end;

procedure TAllocWatch.Stop;
begin
  if Available then
    FShared.WatchSize := 0;
end;

procedure TAllocWatch.Start(ASize: Integer);
begin
  if not Available then
    Exit;
  FShared.WatchSize := 0;
  Sleep(20); // kancaya girmis is parcaciklari kaydini bitirsin
  FillChar(FShared.Entries, SizeOf(FShared.Entries), 0);
  FShared.Recorded := 0;
  FShared.Dropped := 0;
  FShared.Live := 0;
  FShared.WatchSize := ASize;
end;

function TAllocWatch.Recorded: Int64;
begin
  Result := 0;
  if Available then
    Result := FShared.Recorded;
end;

function TAllocWatch.Dropped: Int64;
begin
  Result := 0;
  if Available then
    Result := FShared.Dropped;
end;

function TAllocWatch.ReadPtr(AAddress: UInt64; out AValue: UInt64): Boolean;
var
  Got: NativeUInt;
begin
  AValue := 0;
  Result := (FProcess <> 0) and (AAddress <= High(NativeUInt)) and
    ReadProcessMemory(FProcess, Pointer(NativeUInt(AAddress)), @AValue,
      FShared.PtrSize, Got) and (Got = FShared.PtrSize);
end;

function TAllocWatch.InstanceSizeOf(AVmt: UInt64): Integer;
var
  Scale, Shift: UInt64;
  V: UInt64;
begin
  Result := 0;
  if not Available then
    Exit;
  { BarutAliDiag.Heap ile ayni: alanlar Win32 duzenindeki yerin isaretci boyuyla
    carpimindadir, Win64 derleyicisi uc alan daha ekler }
  Scale := FShared.PtrSize div 4;
  Shift := 0;
  if FShared.PtrSize = 8 then
    Shift := 3 * 8;
  if not ReadPtr(AVmt - 88 * Scale - Shift, V) or (V <> AVmt) then
    Shift := 0;
  if not ReadPtr(AVmt - 88 * Scale - Shift, V) or (V <> AVmt) then // vmtSelfPtr
    Exit;
  if ReadPtr(AVmt - 52 * Scale - Shift, V) then                     // vmtInstanceSize
    Result := Integer(Cardinal(V));
  if (Result < 0) or (Result > 64 * 1024 * 1024) then
    Result := 0;
end;

function TAllocWatch.Snapshot(AVmt: UInt64): TArray<TAllocRecord>;
var
  i, k, N, Attempt: Integer;
  E: TAllocEntry;
  Src: PAllocEntry;
  V: UInt64;
begin
  Result := nil;
  if not Available then
    Exit;
  SetLength(Result, 1024);
  N := 0;
  for i := 0 to ALLOC_SLOTS - 1 do
  begin
    Src := @FShared.Entries[i];
    if Src.Address <= ALLOC_TOMBSTONE then
      Continue;
    // ajan yazarken okunan kayit yinelenir
    for Attempt := 1 to 4 do
    begin
      E := Src^;
      if (E.Seq and 1 = 0) and (E.Seq = Src.Seq) then
        Break;
      E.Address := 0;
      Sleep(0);
    end;
    if (E.Address <= ALLOC_TOMBSTONE) or (E.Depth > ALLOC_FRAMES) then
      Continue;
    if (AVmt <> 0) and (not ReadPtr(E.Address, V) or (V <> AVmt)) then
      Continue;
    if N = Length(Result) then
      SetLength(Result, N * 2);
    Result[N].Address := E.Address;
    SetLength(Result[N].Frames, E.Depth);
    for k := 0 to Integer(E.Depth) - 1 do
      Result[N].Frames[k] := E.Frames[k];
    Inc(N);
  end;
  SetLength(Result, N);
end;

end.
