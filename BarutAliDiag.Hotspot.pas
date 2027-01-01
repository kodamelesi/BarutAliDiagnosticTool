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
  { Kendi kodun disinda gecen surenin cagri zincirindeki bir halka }
  THotFrame = record
    Ms: Integer;      // bu halkanin zincirde bulundugu sure
    Text: string;     // 'Birim.pas:123 Yordam' ya da 'kitaplik.dll!Ad'
    FileName: string; // kaynak satiri biliniyorsa
    Line: Integer;
  end;

  { Agacin satiri; dizi, ekrandaki siradadir }
  THotLine = record
    Depth: Integer;
    Ms: Integer;
    CpuMs: Integer; // islemci zamani; yalniz profilde
    FileName: string;
    Line: Integer;
    Routine: string; // FileName bossa: kendi kodun disinda gecen surenin yeri
    Inside: string; // en cok zaman gecen ic nokta; altinda satir varsa bos
    { Yalniz profilde: satirin altinda, kendi kodun disinda en cok sure gecen
      cagri zinciri; bizim satira en yakin halka basta, en icteki sonda }
    Stack: TArray<THotFrame>;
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
      Cls: string;  // yordam temel sinifinsa, nesnenin turetilmis sinifi; yalniz agac kurulurken
    end;
    TNode = class
      Ms: Integer;
      CpuMs: Integer;
      Place: TPlace;
      Children: TObjectList<TNode>;
      Inside: TDictionary<string, Integer>;
      InsideCpu: TDictionary<string, Integer>;
      { Inside'in her adi icin: ornek no ve o ornekte kendi satirimizin
        altinda kalan cerceve sayisi }
      InsideSamples: TObjectDictionary<string, TList<TPair<Integer, Integer>>>;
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
    FFrames: TDictionary<UInt64, THotFrame>; // adrese gore halka metni
    FSources: TDictionary<string, string>;   // Delphi kaynaklari: dosya adina gore yol
    FRoutines: TDictionary<string, string>;  // 'dosya:satir' -> yordam
    FClassNames: TDictionary<UInt64, TClassName>; // Analyze suresince
    FDerived: TDictionary<string, string>;   // 'sinif adresi|yordamin sinifi' -> turetilmis sinif ya da bos
    FNow: TFreeze;    // Analyze suresince: agaci kurulan ornekler
    FExact: Boolean;  // FNow'da yordam baslangiclari biliniyor (64 bit program)
    function SourceFile(const AFileName: string): string;
    function FindRoutine(const APlace: TPlace): string;
    function DerivedOf(const ASample: TStackSample; AIndex: Integer;
      const APlace: TPlace): string;
    function FrameOf(const ASample: TStackSample; AIndex: Integer): THotFrame;
    function HotPath(AList: TList<TPair<Integer, Integer>>): TArray<THotFrame>;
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
  System.RegularExpressions, System.IOUtils, BarutAliDiag.Stack, BarutAliDiag.Lang;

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
  InsideSamples := TObjectDictionary<string, TList<TPair<Integer, Integer>>>.Create([doOwnsValues]);
end;

destructor THotspots.TNode.Destroy;
begin
  InsideSamples.Free;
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
    if (N.Place.Line = APlace.Line) and SameText(N.Place.FileName, APlace.FileName) and
       (N.Place.Cls = APlace.Cls) then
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
  FFrames := TDictionary<UInt64, THotFrame>.Create;
  FSources := TDictionary<string, string>.Create;
  FRoutines := TDictionary<string, string>.Create;
  FClassNames := TDictionary<UInt64, TClassName>.Create;
  FDerived := TDictionary<string, string>.Create;
  FRtlSource := IncludeTrailingPathDelimiter(
    (BorlandIDEServices as IOTAServices).GetRootDirectory) + 'source\';
end;

destructor THotspots.Destroy;
begin
  FDerived.Free;
  FClassNames.Free;
  FRoutines.Free;
  FSources.Free;
  FFrames.Free;
  FFiles.Free;
  FPlaces.Free;
  inherited;
end;

procedure THotspots.Clear;
begin
  FGaveUp := False;
  FRoutines.Clear;
  FFrames.Clear;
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

{ Hata ayiklayici Delphi'nin kendi birimleri icin yalniz dosya adini ya da
  derlendigi makinedeki yolu verebilir; dosya yoksa kurulu kaynaklarda aranir. }
function THotspots.SourceFile(const AFileName: string): string;
var
  F: string;
begin
  if (AFileName = '') or FileExists(AFileName) then
    Exit(AFileName);
  if FSources.Count = 0 then
  begin
    FSources.Add('', '');
    try
      for F in TDirectory.GetFiles(FRtlSource, '*.pas', TSearchOption.soAllDirectories) do
        FSources.AddOrSetValue(LowerCase(ExtractFileName(F)), F);
    except
      // kaynak klasoru yok: yordam adi yazilmaz
    end;
  end;
  if not FSources.TryGetValue(LowerCase(ExtractFileName(AFileName)), Result) then
    Result := AFileName;
end;

{ Satirin ustundeki ilk yordam basligi. Girintisiz olan aranir; girintili olan
  ic ice yordamdir ve satirdan once bitmis olabilir. }
function THotspots.RoutineOf(const APlace: TPlace): string;
var
  Key: string;
begin
  Key := LowerCase(APlace.FileName) + ':' + IntToStr(APlace.Line);
  if not FRoutines.TryGetValue(Key, Result) then
  begin
    Result := FindRoutine(APlace);
    FRoutines.Add(Key, Result);
  end;
  if APlace.Cls <> '' then
    Result := Format('%s [%s]', [Result, APlace.Cls]);
end;

{ Cercevedeki nesne, yordamin yazildigi sinifin bir torunuysa torunun adi.
  Temel formda yazilmis kod boylece hangi turetilmis form icin calistigini
  gosterir. Nesne yordamin sinifindan degilse ya da turemiyorsa (yuvada baska
  bir deger var) bos doner. }
function THotspots.DerivedOf(const ASample: TStackSample; AIndex: Integer;
  const APlace: TPlace): string;

  function Bare(const AName: string): string;
  var
    N: Integer;
  begin
    Result := AName;
    N := Pos('<', Result);
    if N > 0 then
      SetLength(Result, N - 1);
  end;

var
  Routine, Base, Key: string;
  C: TClassName;
  V: UInt64;
  N, Guard: Integer;
begin
  Result := '';
  if (AIndex > High(ASample.Vmts)) or (ASample.Vmts[AIndex] = 0) or
     (APlace.FileName = '') then
    Exit;
  Key := LowerCase(APlace.FileName) + ':' + IntToStr(APlace.Line);
  if not FRoutines.TryGetValue(Key, Routine) then
  begin
    Routine := FindRoutine(APlace);
    FRoutines.Add(Key, Routine);
  end;
  Routine := Bare(Routine);
  N := LastDelimiter('.', Routine);
  if N < 2 then
    Exit;
  Base := Copy(Routine, 1, N - 1);
  V := ASample.Vmts[AIndex];
  Key := IntToHex(V, 1) + '|' + LowerCase(Base);
  if FDerived.TryGetValue(Key, Result) then
    Exit;
  if FClassNames.TryGetValue(V, C) and not SameText(Bare(C.Name), Base) then
  begin
    Result := C.Name;
    Guard := 0;
    // atalardan biri yordamin sinifi olmali
    while True do
    begin
      if (C.Parent = 0) or not FClassNames.TryGetValue(C.Parent, C) or (Guard > 64) then
      begin
        Result := '';
        Break;
      end;
      if SameText(Bare(C.Name), Base) then
        Break;
      Inc(Guard);
    end;
  end;
  FDerived.Add(Key, Result);
end;

function THotspots.FindRoutine(const APlace: TPlace): string;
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
      Lines.LoadFromFile(SourceFile(APlace.FileName));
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
      Api := ApiNameOf(AFreeze.Modules, AddressOf(ASample, i - 1),
        ASample.Starts[i - 1], FExact);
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

{ Yigindaki bir cercevenin zincirde gorunen metni: kaynak satiri biliniyorsa
  satir ve yordam, degilse kitaplik ve (Windows'ta) disa acilan ad }
function THotspots.FrameOf(const ASample: TStackSample; AIndex: Integer): THotFrame;
var
  Address, Key: UInt64;
  P: TPlace;
  Name, Api: string;
  C: TClassName;
begin
  Address := AddressOf(ASample, AIndex);
  Key := Address;
  // ayni satir baska sinifin nesnesi icin calisiyorsa metni de baskadir
  if (AIndex <= High(ASample.Vmts)) and (ASample.Vmts[AIndex] <> 0) then
    Key := Address xor (ASample.Vmts[AIndex] shl 20) xor (ASample.Vmts[AIndex] shr 44);
  if FFrames.TryGetValue(Key, Result) then
    Exit;
  Result := Default(THotFrame);
  if FPlaces.TryGetValue(Address, P) and (P.FileName <> '') then
  begin
    P.Cls := DerivedOf(ASample, AIndex, P);
    Result.FileName := SourceFile(P.FileName);
    Result.Line := P.Line;
    Result.Text := Trim(Format('%s:%d  %s', [ExtractFileName(P.FileName), P.Line,
      RoutineOf(P)]));
  end
  else
  begin
    Name := ModuleNameOf(FNow.Modules, Address);
    if Name = '' then
      Name := '?';
    Api := ApiNameOf(FNow.Modules, Address, ASample.Starts[AIndex], FExact);
    if Api <> '' then
      Name := Name + '!' + Api
    { Kaynak satiri olmayan (hata ayiklama bilgisiz derlenmis) Delphi kodu: yordam
      bilinmez ama nesnenin sinifi okunabildiyse yazilir. Yordamin sinifi
      bilinmedigi icin soy denetimi yapilamaz; Windows kitapliklarinda yazilmaz. }
    else if (AIndex <= High(ASample.Vmts)) and (ASample.Vmts[AIndex] <> 0) and
      not IsSystemAddress(FNow.Modules, Address) and
      FClassNames.TryGetValue(ASample.Vmts[AIndex], C) then
      Name := Format('%s [%s]', [Name, C.Name]);
    Result.Text := Name;
  end;
  FFrames.Add(Key, Result);
end;

{ Verilen orneklerin, kendi satirimizdan iceri dogru en cok sure gecen yolu.
  Her adimda orneklerin cogunun gectigi halka secilir ve yalniz o halkadan
  gecenlerle devam edilir. }
function THotspots.HotPath(AList: TList<TPair<Integer, Integer>>): TArray<THotFrame>;
const
  MAX_FRAMES = 60;
var
  Cur, Next: TArray<TPair<Integer, Integer>>;
  Sums: TDictionary<string, Integer>;
  Pair: TPair<Integer, Integer>;
  F, Best: THotFrame;
  K, Ms, BestMs, N: Integer;
begin
  Result := nil;
  if AList = nil then
    Exit;
  Cur := AList.ToArray;
  K := 0;
  Sums := TDictionary<string, Integer>.Create;
  try
    while (Length(Cur) > 0) and (Length(Result) < MAX_FRAMES) do
    begin
      Sums.Clear;
      BestMs := 0;
      Best := Default(THotFrame);
      for Pair in Cur do
      begin
        if Pair.Value <= K then
          Continue;
        F := FrameOf(FNow.Samples[Pair.Key], Pair.Value - 1 - K);
        if not Sums.TryGetValue(F.Text, Ms) then
          Ms := 0;
        Inc(Ms, FNow.Samples[Pair.Key].Ms);
        Sums.AddOrSetValue(F.Text, Ms);
        if Ms > BestMs then
        begin
          BestMs := Ms;
          Best := F;
        end;
      end;
      if BestMs = 0 then
        Break;
      Best.Ms := BestMs;
      N := Length(Result);
      // ardisik ayni halka (ozyineleme, ayni satirdan ic ice cagri) bir kez yazilir
      if (N = 0) or (Result[N - 1].Text <> Best.Text) then
        Result := Result + [Best]
      else
        Result[N - 1].Ms := BestMs;
      Next := nil;
      for Pair in Cur do
        if (Pair.Value > K) and
           (FrameOf(FNow.Samples[Pair.Key], Pair.Value - 1 - K).Text = Best.Text) then
          Next := Next + [Pair];
      Cur := Next;
      Inc(K);
    end;
  finally
    Sums.Free;
  end;
end;

procedure THotspots.Flatten(ANode: TNode; ADepth, AMinMs, AMaxLines: Integer;
  AOutside: Boolean; var ALines: THotLines);
var
  N: TNode;
  List: TList<TPair<Integer, Integer>>;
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
    if (N.Children.Count = 0) and N.InsideSamples.TryGetValue(L.Inside, List) then
      L.Stack := HotPath(List);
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
    if ANode.InsideSamples.TryGetValue(Pair.Key, List) then
      L.Stack := HotPath(List);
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
  i, k, Inner, Ms: Integer;
  P: TPlace;
  List: TList<TPair<Integer, Integer>>;
begin
  Result := nil;
  FNow := AFreeze;
  FFrames.Clear; // onceki olcumde cevrilmemis adresin metni eskimis olabilir
  FDerived.Clear;
  FClassNames.Clear;
  for var C in AFreeze.Classes do
    FClassNames.AddOrSetValue(C.Vmt, C);
  FExact := False;
  for S in AFreeze.Samples do
  begin
    for i := 0 to High(S.Starts) do
      if S.Starts[i] <> 0 then
      begin
        FExact := True;
        Break;
      end;
    if FExact then
      Break;
  end;
  Root := TNode.Create;
  try
    for k := 0 to High(AFreeze.Samples) do
    begin
      S := AFreeze.Samples[k];
      N := Root;
      Inner := Length(S.Stack);
      for i := High(S.Stack) downto 0 do
      begin
        P := PlaceOf(S, i);
        if not P.Own then
          Continue;
        P.Cls := DerivedOf(S, i, P);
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
        if AFreeze.Profile then
        begin
          if not N.InsideSamples.TryGetValue(Name, List) then
          begin
            List := TList<TPair<Integer, Integer>>.Create;
            N.InsideSamples.Add(Name, List);
          end;
          List.Add(TPair<Integer, Integer>.Create(k, Inner));
        end;
      end;
    end;
    Flatten(Root, 0, MinMs(AFreeze), IfThen(AFreeze.Profile, MAX_PROFILE_LINES, MAX_LINES),
      AFreeze.Profile, Result);
  finally
    Root.Free;
    FNow := Default(TFreeze);
  end;
end;

end.
