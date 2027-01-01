unit BarutAliDiag.Hotspot;

{ Donma sirasinda okunan yiginlari kaynak satirlarina cevirir ve suresine gore
  agac yapar. Adresi satira Delphi'nin kendi debugger'i cevirir
  (IOTAProcess.SourceLocationFromAddress); map dosyasi gerekmez.

  Program calisirken debugger bir adresi 16 ms kadar surede cevirir. Bu yuzden
  cevirme isi (THotJob) IDE'yi bekletmeden parca parca yapilir.

  Agacta yalniz programin kendi satirlari vardir. Kaynak satiri olmayanlar
  (Windows, debug bilgisi olmayan bilesenler) ile Delphi'nin kaynaklari agaca
  girmez; en icteki satirin nerede bekledigini gosteren 'Inside' icin kullanilir.

  Profilde bir satirin altinda kendi satirimiz olmadan gecen sure de ayrica
  gosterilir (FileName bos, Routine gecen yer): cizim ya da bilesen icinde gecen
  zaman boylece kaybolmaz. }

interface

uses
  ToolsAPI, System.Generics.Collections, System.Classes, BarutAliDiag.Freeze;

type
  { Agacin satiri; dizi, ekrandaki siradadir }
  THotLine = record
    Depth: Integer;
    Ms: Integer;
    CpuMs: Integer; // islemci zamani; yalniz profilde
    FileName: string;
    Line: Integer;
    Routine: string; // FileName bossa: kendi kodun disinda gecen surenin yeri
    Inside: string; // en cok zaman gecen ic nokta; altinda satir varsa bos
    function Location: string;
  end;
  THotLines = TArray<THotLine>;

  { Satirlari aranan donma }
  THotJob = class
  private
    FFreeze: TFreeze;
    FEventId: Integer;
    FNext: Integer;
    FTodo: TArray<TPair<Integer, Integer>>; // ornek ve cerceve no; onemli olan basta
  public
    constructor Create(const AFreeze: TFreeze; AEventId: Integer);
    property Freeze: TFreeze read FFreeze;
    property EventId: Integer read FEventId;
    { Cevrilen adreslerin yuzdesi }
    function Percent: Integer;
  end;

  THotspots = class
  private type
    TPlace = record
      FileName: string;
      Line: Integer;
      Own: Boolean; // programin kendi kaynagi
    end;
    TNode = class
      Ms: Integer;
      CpuMs: Integer;
      Place: TPlace;
      Children: TObjectList<TNode>;
      Inside: TDictionary<string, Integer>;
      InsideCpu: TDictionary<string, Integer>;
      constructor Create;
      destructor Destroy; override;
      function Child(const APlace: TPlace): TNode;
    end;
  private
    FPlaces: TDictionary<UInt64, TPlace>;
    FInLookup: Boolean; // hata ayiklayiciya sorulan adresin yaniti bekleniyor
    FGaveUp: Boolean;   // hata ayiklayici yanit vermedi; bir daha sorulmaz
    FFiles: TObjectDictionary<string, TStringList>;
    FRtlSource: string;
    function Lookup(const AProcess: IOTAProcess; AAddress: UInt64;
      out AFileName: string; out ALine: Integer): Boolean;
    procedure FindPlace(const AProcess: IOTAProcess; const ASample: TStackSample;
      AIndex: Integer);
    function PlaceOf(const ASample: TStackSample; AIndex: Integer): TPlace;
    function RoutineOf(const APlace: TPlace): string;
    function InsideOf(const AFreeze: TFreeze;
      const ASample: TStackSample; ACount: Integer): string;
    procedure Flatten(ANode: TNode; ADepth, AMinMs, AMaxLines: Integer;
      AOutside: Boolean; var ALines: THotLines);
  public
    constructor Create;
    destructor Destroy; override;
    { Surec degisince adresler gecersizdir }
    procedure Clear;
    { Adresleri en cok ABudgetMs kadar cevirir; True: hepsi bitti }
    function Resolve(APid: Cardinal; AJob: THotJob; ABudgetMs: Integer): Boolean;
    { Cevrilmis adreslerden agaci kurar; satir yoksa bos }
    function Analyze(const AFreeze: TFreeze): THotLines;
    { Verilen adresleri ANext'ten baslayarak en cok ABudgetMs kadar cevirir;
      True: hepsi bitti ya da surec debugger'da degil }
    function ResolveAddresses(APid: Cardinal; const AAddresses: TArray<UInt64>;
      var ANext: Integer; ABudgetMs: Integer): Boolean;
    { Cevrilmis adres programin kendi kaynagindaysa satiri ve yordami }
    function OwnPlace(AAddress: UInt64; out AFileName: string; out ALine: Integer;
      out ARoutine: string): Boolean;
  end;

{ Surenin en az yarisinin gectigi en icteki satir; yoksa -1 }
function MainLine(const ALines: THotLines; ATotalMs: Integer): Integer;

implementation

uses
  Winapi.Windows, System.SysUtils, System.StrUtils, System.Math, System.Generics.Defaults,
  System.RegularExpressions, BarutAliDiag.Stack, BarutAliDiag.Lang;

const
  MAX_LINES = 60;
  { Hata ayiklayici bir adrese bu kadar surede yanit vermezse cekirdegi takilmistir
    ("Debug kernel is not responding" penceresi cikar): surec bitene kadar bir daha
    adres sorulmaz, isler o ana kadar bulunanlarla biter. }
  SLOW_LOOKUP_MS = 3000;
  MAX_PROFILE_LINES = 200;
  MAX_PROFILE_ADDRESSES = 1500; // adres basina 16 ms: en cok yarim dakika kadar

{ Bundan kisa satirlar gosterilmez. Profilde esik uzun olcumde buyumez: yoksa
  suresi belli olan satirlar toplamin yuzdesine takilip kaybolur. }
function MinMs(const AFreeze: TFreeze): Integer;
begin
  if AFreeze.Profile then
    Result := EnsureRange(AFreeze.DurationMs div 50, 10, 40)
  else
    Result := Max(30, AFreeze.DurationMs div 20);
end;

function AddressOf(const ASample: TStackSample; AIndex: Integer): UInt64;
begin
  // donus adresi cagridan sonraki satira ait olabilir
  Result := ASample.Stack[AIndex] - UInt64(Ord(AIndex > 0));
end;

{ THotJob }

function THotJob.Percent: Integer;
begin
  if Length(FTodo) = 0 then
    Exit(100);
  Result := Int64(FNext) * 100 div Length(FTodo);
end;

constructor THotJob.Create(const AFreeze: TFreeze; AEventId: Integer);
type
  TItem = record
    Ms, Last, Sample, Frame: Integer;
  end;
var
  Items: TDictionary<UInt64, TItem>;
  Item: TItem;
  Sorted: TList<TItem>;
  i, j: Integer;
  A: UInt64;
begin
  inherited Create;
  FFreeze := AFreeze;
  FEventId := AEventId;
  Sorted := nil;
  Items := TDictionary<UInt64, TItem>.Create;
  try
    for i := 0 to High(AFreeze.Samples) do
      for j := 0 to High(AFreeze.Samples[i].Stack) do
      begin
        A := AddressOf(AFreeze.Samples[i], j);
        if IsSystemAddress(AFreeze.Modules, A) then
          Continue;
        if not Items.TryGetValue(A, Item) then
        begin
          Item := Default(TItem);
          Item.Last := -1;
          Item.Sample := i;
          Item.Frame := j;
        end;
        if Item.Last <> i then // ozyinelemede ayni ornek bir kez sayilir
          Inc(Item.Ms, AFreeze.Samples[i].Ms);
        Item.Last := i;
        Items.AddOrSetValue(A, Item);
      end;
    Sorted := TList<TItem>.Create(TComparer<TItem>.Construct(
      function(const L, R: TItem): Integer
      begin
        Result := R.Ms - L.Ms;
      end));
    for Item in Items.Values do
      if Item.Ms * 4 >= MinMs(AFreeze) then // bir satirda birkac adres olabilir
        Sorted.Add(Item);
    Sorted.Sort;
    for Item in Sorted do
    begin
      if AFreeze.Profile and (Length(FTodo) >= MAX_PROFILE_ADDRESSES) then
        Break;
      FTodo := FTodo + [TPair<Integer, Integer>.Create(Item.Sample, Item.Frame)];
    end;
  finally
    Sorted.Free;
    Items.Free;
  end;
end;

function THotLine.Location: string;
begin
  if FileName = '' then
    Result := Tx('(outside own code)')
  else
    Result := Format('%s:%d', [ExtractFileName(FileName), Line]);
end;

function MainLine(const ALines: THotLines; ATotalMs: Integer): Integer;
var
  i: Integer;
begin
  Result := -1;
  if ATotalMs <= 0 then
    Exit;
  { Kardesler sureye gore sirali; yarisindan fazlasi olan en cok bir tanedir }
  for i := 0 to High(ALines) do
    if (ALines[i].Ms * 2 >= ATotalMs) and
       ((Result < 0) or (ALines[i].Depth > ALines[Result].Depth)) then
      Result := i;
end;

{ THotspots.TNode }

constructor THotspots.TNode.Create;
begin
  inherited;
  Children := TObjectList<TNode>.Create(True);
  Inside := TDictionary<string, Integer>.Create;
  InsideCpu := TDictionary<string, Integer>.Create;
end;

destructor THotspots.TNode.Destroy;
begin
  InsideCpu.Free;
  Inside.Free;
  Children.Free;
  inherited;
end;

function THotspots.TNode.Child(const APlace: TPlace): TNode;
var
  N: TNode;
begin
  for N in Children do
    if (N.Place.Line = APlace.Line) and SameText(N.Place.FileName, APlace.FileName) then
      Exit(N);
  Result := TNode.Create;
  Result.Place := APlace;
  Children.Add(Result);
end;

{ THotspots }

constructor THotspots.Create;
begin
  inherited;
  FPlaces := TDictionary<UInt64, TPlace>.Create;
  FFiles := TObjectDictionary<string, TStringList>.Create([doOwnsValues]);
  FRtlSource := IncludeTrailingPathDelimiter(
    (BorlandIDEServices as IOTAServices).GetRootDirectory) + 'source\';
end;

destructor THotspots.Destroy;
begin
  FFiles.Free;
  FPlaces.Free;
  inherited;
end;

procedure THotspots.Clear;
begin
  FGaveUp := False;
  FPlaces.Clear;
  FFiles.Clear;
end;

function THotspots.Lookup(const AProcess: IOTAProcess; AAddress: UInt64;
  out AFileName: string; out ALine: Integer): Boolean;
var
  Tick: UInt64;
begin
  AFileName := '';
  ALine := 0;
  if FGaveUp then
    Exit(False);
  Tick := GetTickCount64;
  AProcess.SourceLocationFromAddress(TOTAAddress(AAddress), AFileName, ALine);
  if GetTickCount64 - Tick > SLOW_LOOKUP_MS then
    FGaveUp := True;
  Result := (AFileName <> '') and (ALine > 0);
end;

function THotspots.PlaceOf(const ASample: TStackSample; AIndex: Integer): TPlace;
begin
  if not FPlaces.TryGetValue(AddressOf(ASample, AIndex), Result) then
    Result := Default(TPlace);
end;

procedure THotspots.FindPlace(const AProcess: IOTAProcess;
  const ASample: TStackSample; AIndex: Integer);
var
  Address: UInt64;
  P: TPlace;
  FileName: string;
  Line: Integer;
begin
  Address := AddressOf(ASample, AIndex);
  if FPlaces.ContainsKey(Address) then
    Exit;
  P := Default(TPlace);
  try
    if not Lookup(AProcess, Address, P.FileName, P.Line) then
      P := Default(TPlace)
    { Satir bilgisi olmayan kod (generic yordamlarin kopyalari) icin debugger
      kendinden onceki son satiri verir. Yordamin bir bayt oncesi de ayni satirsa
      satir bu yordamin degildir. }
    else if (ASample.Starts[AIndex] <> 0) and
       Lookup(AProcess, ASample.Starts[AIndex] - 1, FileName, Line) and
       (Line = P.Line) and SameText(FileName, P.FileName) then
      P := Default(TPlace);
  except
    Exit; // surec o anda bitiyor; sonuc saklanmaz
  end;
  P.Own := (P.FileName <> '') and
    not StartsText(FRtlSource, P.FileName) and FileExists(P.FileName);
  FPlaces.Add(Address, P);
end;

{ Satirin ustundeki ilk yordam basligi. Girintisiz olan aranir; girintili olan
  ic ice yordamdir ve satirdan once bitmis olabilir. }
function THotspots.RoutineOf(const APlace: TPlace): string;
var
  Lines: TStringList;
  i: Integer;
  M: TMatch;
  Any: string;
begin
  if not FFiles.TryGetValue(APlace.FileName, Lines) then
  begin
    Lines := TStringList.Create;
    FFiles.Add(APlace.FileName, Lines);
    try
      Lines.LoadFromFile(APlace.FileName);
    except
      on Exception do
        Lines.Clear; // ad gosterilmez, satir yine gorunur
    end;
  end;
  { .dpr'nin son girintisiz begin'i programin ana blogudur }
  if SameText(ExtractFileExt(APlace.FileName), '.dpr') then
    for i := Lines.Count - 1 downto 0 do
      if StartsText('begin', Lines[i]) then
      begin
        if APlace.Line > i then
          Exit(Tx('(main program)'));
        Break;
      end;
  Any := '';
  for i := Min(APlace.Line, Lines.Count) - 1 downto 0 do
  begin
    if not ContainsText(Lines[i], 'procedure') and not ContainsText(Lines[i], 'function') and
       not ContainsText(Lines[i], 'constructor') and not ContainsText(Lines[i], 'destructor') and
       not ContainsText(Lines[i], 'operator') then
    begin
      if SameText(Trim(Lines[i]), 'implementation') then
        Break;
      Continue;
    end;
    M := TRegEx.Match(Lines[i],
      '^(\s*)(?:class\s+)?(?:procedure|function|constructor|destructor|operator)\s+([\w.<>,&]+)',
      [roIgnoreCase]);
    if not M.Success then
      Continue;
    if M.Groups[1].Length = 0 then
      Exit(M.Groups[2].Value);
    if Any = '' then
      Any := M.Groups[2].Value;
  end;
  Result := Any;
end;

{ En icteki kendi satirimizin altinda ne calisiyordu: Delphi kaynagindaki satir,
  yoksa bekleme cagrilarinin disindaki ilk modul. Profilde en icteki yabanci
  kitaplik (cizim, surucu) Delphi satirindan once gelir: sure orada geciyordur. }
function THotspots.InsideOf(const AFreeze: TFreeze;
  const ASample: TStackSample; ACount: Integer): string;
var
  i: Integer;
  P: TPlace;
  Name, Api: string;
begin
  Result := '';
  Api := '';
  if AFreeze.Profile then
  begin
    { Delphi kodunun cagirdigi Windows yordami: en icteki Windows
      cercevelerinin sonuncusu }
    i := 0;
    while (i < ACount) and IsSystemAddress(AFreeze.Modules, ASample.Stack[i]) do
      Inc(i);
    if i > 0 then
      Api := ApiNameOf(AFreeze.Modules, ASample.Stack[i - 1]);
  end;
  for i := 0 to ACount - 1 do
  begin
    Name := ModuleNameOf(AFreeze.Modules, ASample.Stack[i]);
    P := PlaceOf(ASample, i);
    if P.FileName <> '' then
    begin
      if AFreeze.Profile and (Result <> '') and
         not SameText(ExtractFileExt(Result), '.exe') then
        Exit;
      Result := Format('%s:%d', [ExtractFileName(P.FileName), P.Line]);
      if Api <> '' then
        Result := Format('%s (%s)', [Api, Result]);
      Exit;
    end;
    if (Result = '') and not MatchText(Name, ['', 'ntdll.dll', 'win32u.dll',
      'KERNELBASE.dll', 'KERNEL32.DLL', 'USER32.dll', 'wow64.dll', 'wow64win.dll',
      'wow64cpu.dll', 'gdi32.dll', 'gdi32full.dll', 'msvcrt.dll', 'ucrtbase.dll']) then
      Result := Name;
  end;
  if (Result = '') and (ACount > 0) then
    Result := ModuleNameOf(AFreeze.Modules, ASample.Stack[0]);
end;

procedure THotspots.Flatten(ANode: TNode; ADepth, AMinMs, AMaxLines: Integer;
  AOutside: Boolean; var ALines: THotLines);
var
  N: TNode;
  L: THotLine;
  Pair: TPair<string, Integer>;
  Pairs: TArray<TPair<string, Integer>>;
  Best: Integer;
begin
  ANode.Children.Sort(TComparer<TNode>.Construct(
    function(const A, B: TNode): Integer
    begin
      Result := B.Ms - A.Ms;
    end));
  for N in ANode.Children do
  begin
    if (N.Ms < AMinMs) or (Length(ALines) >= AMaxLines) then
      Break;
    L := Default(THotLine);
    L.Depth := ADepth;
    L.Ms := N.Ms;
    L.CpuMs := N.CpuMs;
    L.FileName := N.Place.FileName;
    L.Line := N.Place.Line;
    L.Routine := RoutineOf(N.Place);
    Best := 0;
    for Pair in N.Inside do
      if Pair.Value > Best then
      begin
        Best := Pair.Value;
        L.Inside := Pair.Key;
      end;
    ALines := ALines + [L];
    Flatten(N, ADepth + 1, AMinMs, AMaxLines, AOutside, ALines);
  end;
  { Altinda kendi satirimiz olmadan gecen sure. Altinda hic satir yoksa yeri
    satirin Inside'inda zaten yazar. }
  if not AOutside or ((ADepth > 0) and (ANode.Children.Count = 0)) then
    Exit;
  Pairs := ANode.Inside.ToArray;
  TArray.Sort<TPair<string, Integer>>(Pairs, TComparer<TPair<string, Integer>>.Construct(
    function(const A, B: TPair<string, Integer>): Integer
    begin
      Result := B.Value - A.Value;
    end));
  for Pair in Pairs do
  begin
    if (Pair.Value < AMinMs) or (Length(ALines) >= AMaxLines) then
      Break;
    L := Default(THotLine);
    L.Depth := ADepth;
    L.Ms := Pair.Value;
    ANode.InsideCpu.TryGetValue(Pair.Key, L.CpuMs);
    L.Routine := Pair.Key;
    ALines := ALines + [L];
  end;
end;

function THotspots.Resolve(APid: Cardinal; AJob: THotJob;
  ABudgetMs: Integer): Boolean;
var
  DebugSvc: IOTADebuggerServices;
  Process: IOTAProcess;
  Limit: UInt64;
begin
  { Hata ayiklayici yanit vermeyince IDE kendi uyari penceresini acar; o pencerenin
    mesaj dongusu zamanlayicimizi yeniden calistirir. Icerideki cagri bitmeden
    yenisi yapilirsa IDE kilitlenir ve pencereye tiklanamaz. }
  if FInLookup then
    Exit(False);
  Result := True;
  if AJob.FNext >= Length(AJob.FTodo) then
    Exit;
  if not Supports(BorlandIDEServices, IOTADebuggerServices, DebugSvc) then
    Exit;
  Process := DebugSvc.CurrentProcess;
  try
    if (Process = nil) or (Cardinal(Process.OSProcessId) <> APid) then
      Exit;
  except
    Exit; // surec o anda bitiyor
  end;
  Limit := GetTickCount64 + UInt64(ABudgetMs);
  FInLookup := True;
  try
    repeat
      FindPlace(Process, AJob.FFreeze.Samples[AJob.FTodo[AJob.FNext].Key],
        AJob.FTodo[AJob.FNext].Value);
      Inc(AJob.FNext);
      if AJob.FNext >= Length(AJob.FTodo) then
        Exit;
    until GetTickCount64 >= Limit;
  finally
    FInLookup := False;
  end;
  Result := False;
end;

function THotspots.ResolveAddresses(APid: Cardinal; const AAddresses: TArray<UInt64>;
  var ANext: Integer; ABudgetMs: Integer): Boolean;
var
  DebugSvc: IOTADebuggerServices;
  Process: IOTAProcess;
  Limit: UInt64;
  P: TPlace;
begin
  if FInLookup then
    Exit(False); // bkz. Resolve
  Result := True;
  if ANext >= Length(AAddresses) then
    Exit;
  if not Supports(BorlandIDEServices, IOTADebuggerServices, DebugSvc) then
    Exit;
  Process := DebugSvc.CurrentProcess;
  try
    if (Process = nil) or (Cardinal(Process.OSProcessId) <> APid) then
      Exit;
  except
    Exit; // surec o anda bitiyor
  end;
  Limit := GetTickCount64 + UInt64(ABudgetMs);
  repeat
    if not FPlaces.ContainsKey(AAddresses[ANext]) then
    begin
      P := Default(TPlace);
      FInLookup := True;
      try
        try
          if not Lookup(Process, AAddresses[ANext], P.FileName, P.Line) then
            P := Default(TPlace);
        except
          Exit;
        end;
      finally
        FInLookup := False;
      end;
      P.Own := (P.FileName <> '') and
        not StartsText(FRtlSource, P.FileName) and FileExists(P.FileName);
      FPlaces.Add(AAddresses[ANext], P);
    end;
    Inc(ANext);
    if ANext >= Length(AAddresses) then
      Exit;
  until GetTickCount64 >= Limit;
  Result := False;
end;

function THotspots.OwnPlace(AAddress: UInt64; out AFileName: string;
  out ALine: Integer; out ARoutine: string): Boolean;
var
  P: TPlace;
begin
  Result := FPlaces.TryGetValue(AAddress, P) and P.Own;
  if not Result then
    Exit;
  AFileName := P.FileName;
  ALine := P.Line;
  ARoutine := RoutineOf(P);
end;

function THotspots.Analyze(const AFreeze: TFreeze): THotLines;
var
  Root, N: TNode;
  S: TStackSample;
  i, Inner, Ms: Integer;
  P: TPlace;
begin
  Result := nil;
  Root := TNode.Create;
  try
    for S in AFreeze.Samples do
    begin
      N := Root;
      Inner := Length(S.Stack);
      for i := High(S.Stack) downto 0 do
      begin
        P := PlaceOf(S, i);
        if not P.Own then
          Continue;
        N := N.Child(P);
        Inc(N.Ms, S.Ms);
        Inc(N.CpuMs, S.CpuMs);
        Inner := i;
      end;
      { Profilde kendi satiri hic olmayan ornek de sayilir: yigin programin
        satirlarina kadar izlenememis ya da is baska yerden baslamistir }
      if ((N <> Root) or AFreeze.Profile) and (Inner > 0) then
      begin
        var Name := InsideOf(AFreeze, S, Inner);
        if not N.Inside.TryGetValue(Name, Ms) then
          Ms := 0;
        N.Inside.AddOrSetValue(Name, Ms + S.Ms);
        if not N.InsideCpu.TryGetValue(Name, Ms) then
          Ms := 0;
        N.InsideCpu.AddOrSetValue(Name, Ms + S.CpuMs);
      end;
    end;
    Flatten(Root, 0, MinMs(AFreeze), IfThen(AFreeze.Profile, MAX_PROFILE_LINES, MAX_LINES),
      AFreeze.Profile, Result);
  finally
    Root.Free;
  end;
end;

end.
