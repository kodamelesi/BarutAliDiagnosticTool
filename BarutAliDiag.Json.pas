unit BarutAliDiag.Json;

{ Backend sekmesindeki istek ve yanit metinlerini okunur hale getirir: JSON'u
  girintiler, DiagAgent.Rest'in parametre satirlarini sadelestirir.
  Ajan uzun govdeleri kirptigi icin metin yarida bitebilir; System.JSON boyle
  metni reddeder. Buradaki girintileyici metni ayristirmaz, karakterleri
  sirayla gecer ve yarim kalan metinde de calisir. }

interface

uses
  System.Generics.Collections;

type
  TJsonInfo = record
    IsJson: Boolean;
    Truncated: Boolean;  // ajan govdeyi kirpmis
    Total: Integer;      // kirpilmadan onceki karakter sayisi; ajan bildirmediyse 0
    Bytes: Integer;      // govdenin UTF-8 boyu (kirpildiysa gelen kismin)
    ListName: string;    // en cok elemani olan dizinin alan adi; kokteyse bos
    ListCount: Integer;
  end;

(* JSON'u alan basina bir satir olacak sekilde girintiler. Metin '{' veya '['
  ile baslamiyorsa aynen doner. *)
function PrettyJson(const S: string; out AInfo: TJsonInfo): string; overload;
function PrettyJson(const S: string): string; overload;

{ '[pkREQUESTBODY] body<32 hane> = deger' satirlarini 'Body:' gibi basliklara
  cevirir, JSON degerleri girintiler. Baska bicimde gelen metin (dogrudan
  DiagLogHttp cagrisi) JSON ise girintilenir, degilse aynen doner. }
function PrettyRequest(const S: string): string;

{ '31.2 KB, Items: 14 entries' }
function BodySummary(const AInfo: TJsonInfo): string;

type
  TJsonKind = (jkObject, jkArray, jkValue);

  { Agac gorunumu icin ayristirilmis JSON }
  TJsonNode = class
  public
    Key: string;   // alan adi; dizi elemaninda ve kokte bos
    Kind: TJsonKind;
    Text: string;  // jkValue: "metin", 12, true, null
    Raw: string;   // jkValue: kaynak metindeki hali, kacislariyla
    Items: TObjectList<TJsonNode>;
    constructor Create;
    destructor Destroy; override;
  end;

  TRequestPart = record
    Title: string;  // 'Body', 'Header'; parametre satiri degilse bos
    Name: string;
    Text: string;
    Kind: string;   // 'HTTPHEADER', 'REQUESTBODY'...; parametre satiri degilse bos
  end;

(* Kirpilmis metni de ayristirir; gelen kisim agaca girer. Metin '{' veya '['
  ile baslamiyorsa nil doner. Sonucu cagiran serbest birakir. *)
function ParseJsonTree(const S: string; out ATruncated: Boolean): TJsonNode;

{ Govde kirpilmissa gosterilecek not ('... (kirpildi, tamami N karakter)'), degilse bos }
function CutNote(const S: string): string;
{ Kirpilmis govdenin ajanin bildirdigi tam uzunlugu; kirpilmamissa veya bilinmiyorsa 0 }
function FullLength(const S: string): Integer;

{ Istek metnini parametrelerine ayirir; PrettyRequest ile ayni kurallar }
function SplitRequest(const S: string): TArray<TRequestPart>;

type
  TJsonDiffKind = (jdNested, jdChanged, jdAdded, jdRemoved);

  { Iki JSON arasindaki fark. Agaca yalniz farkli yerler girer; ayni kalan
    alanlar atlanir. }
  TJsonDiff = class
  public
    Key: string;          // alan adi, [3] ya da [id=7]
    IsIndex: Boolean;     // Key bir dizi elemanini gosterir
    Kind: TJsonDiffKind;  // jdNested: fark alt dugumlerde
    Old, New: TJsonNode;  // karsilastirilan dugumler; sahibi degildir
    Items: TObjectList<TJsonDiff>;
    constructor Create;
    destructor Destroy; override;
    { Degisen, eklenen ve silinen yerlerin sayisi }
    function Count: Integer;
  end;

(* Ayniysa nil. Nesnelerde alan sirasi onemsizdir. Dizilerde elemanlar sirayla
  eslestirilir; butun elemanlar tekil bir 'id' alani tasiyorsa id'ye gore. *)
function DiffJson(AOld, ANew: TJsonNode): TJsonDiff;

{ Tek satirda JSON; AMaxLen'den uzunsa kesilir }
function JsonText(ANode: TJsonNode; AMaxLen: Integer): string;

{ Istegi bash icin cURL komutuna cevirir. Ajanin maskeledigi degerler '***'
  olarak kalir. }
function CurlCommand(const AMethod, AUrl, ARequest: string): string;

implementation

uses
  System.SysUtils, System.Math, System.StrUtils, System.RegularExpressions, BarutAliDiag.Lang;

const
  INDENT = 2;
  S_TRUNCATED = '... (truncated)';

{ Ajanin kirpilmis govdenin sonuna ekledigi '... (kirpildi 148230)' satirini
  ayirir. Sayi govdenin tam uzunlugudur; eski ajanlar yazmaz (ATotal = 0). }
function SplitTruncated(const S: string; out ABody: string; out ATotal: Integer): Boolean; overload;
var
  M, N: TMatch;
begin
  ATotal := 0;
  M := TRegEx.Match(S, '\r?\n\.\.\. \(([^()\r\n]{1,30})\)\s*$');
  Result := M.Success;
  if Result then
  begin
    ABody := Copy(S, 1, M.Index - 1);
    N := TRegEx.Match(M.Groups[1].Value, ' (\d{1,9})$');
    if N.Success then
      ATotal := StrToIntDef(N.Groups[1].Value, 0);
  end
  else
    ABody := S;
end;

function SplitTruncated(const S: string; out ABody: string): Boolean; overload;
var
  Total: Integer;
begin
  Result := SplitTruncated(S, ABody, Total);
end;

function NoteText(ATotal: Integer): string;
begin
  if ATotal > 0 then
    Result := Format(Tx('... (truncated, %.0n characters in all)'), [ATotal * 1.0])
  else
    Result := Tx(S_TRUNCATED);
end;

function CutNote(const S: string): string;
var
  Body: string;
  Total: Integer;
begin
  if SplitTruncated(S, Body, Total) then
    Result := NoteText(Total)
  else
    Result := '';
end;

function FullLength(const S: string): Integer;
var
  Body: string;
begin
  if not SplitTruncated(S, Body, Result) then
    Result := 0;
end;

function PrettyJson(const S: string; out AInfo: TJsonInfo): string;
type
  TFrame = record
    IsArray: Boolean;
    Key: string;
    Count: Integer;
  end;
var
  SB: TStringBuilder;
  Stack: TArray<TFrame>;
  Depth, i, j, N, Start: Integer;
  Body, LastStr: string;
  C, Prev, Closer: Char;

  procedure NewLine;
  begin
    SB.AppendLine;
    SB.Append(' ', Depth * INDENT);
  end;

  { Dizinin icinde yeni bir eleman basladi }
  procedure Value;
  begin
    if (Depth > 0) and Stack[Depth - 1].IsArray and CharInSet(Prev, ['[', ',']) then
      Inc(Stack[Depth - 1].Count);
  end;

  procedure Leave;
  begin
    Dec(Depth);
    if Stack[Depth].IsArray and (Stack[Depth].Count > AInfo.ListCount) then
    begin
      AInfo.ListCount := Stack[Depth].Count;
      AInfo.ListName := Stack[Depth].Key;
    end;
  end;

begin
  AInfo := Default(TJsonInfo);
  AInfo.Truncated := SplitTruncated(S, Body, AInfo.Total);
  Body := Body.Trim;
  AInfo.Bytes := TEncoding.UTF8.GetByteCount(Body);
  if (Body = '') or not CharInSet(Body[1], ['{', '[']) then
    Exit(S);
  AInfo.IsJson := True;

  N := Length(Body);
  Depth := 0;
  Prev := #0;
  SB := TStringBuilder.Create(N * 2);
  try
    i := 1;
    while i <= N do
    begin
      C := Body[i];
      case C of
        ' ', #9, #10, #13:
          begin
            Inc(i);
            Continue;
          end;
        '{', '[':
          begin
            Value;
            if Depth = Length(Stack) then
              SetLength(Stack, Depth + 16);
            Stack[Depth].IsArray := C = '[';
            Stack[Depth].Count := 0;
            Stack[Depth].Key := '';
            if Prev = ':' then
              Stack[Depth].Key := LastStr;
            Inc(Depth);
            SB.Append(C);
            // bos {} ve [] tek satirda kalir
            Closer := Char(Ord(C) + 2);
            j := i + 1;
            while (j <= N) and CharInSet(Body[j], [' ', #9, #10, #13]) do
              Inc(j);
            if (j <= N) and (Body[j] = Closer) then
            begin
              SB.Append(Closer);
              Leave;
              i := j;
              C := Closer;
            end
            else
              NewLine;
          end;
        '}', ']':
          begin
            if Depth > 0 then
              Leave;
            NewLine;
            SB.Append(C);
          end;
        ',':
          begin
            SB.Append(C);
            NewLine;
          end;
        ':':
          SB.Append(': ');
        '"':
          begin
            Value;
            Start := i;
            Inc(i);
            while (i <= N) and (Body[i] <> '"') do
              if Body[i] = '\' then
                Inc(i, 2)
              else
                Inc(i);
            // kirpilmis metinde kapanis tirnagi olmayabilir
            LastStr := Copy(Body, Start + 1, Min(i, N + 1) - Start - 1);
            SB.Append(Body, Start - 1, Min(i, N) - Start + 1);
          end;
      else
        // sayi, true, false, null
        Value;
        Start := i;
        while (i < N) and not CharInSet(Body[i + 1], [',', '}', ']', ':', ' ', #9, #10, #13]) do
          Inc(i);
        SB.Append(Body, Start - 1, i - Start + 1);
      end;
      Prev := C;
      Inc(i);
    end;
    // kirpilmis metinde kapanmamis diziler kalir
    while Depth > 0 do
      Leave;
    if AInfo.Truncated then
      SB.AppendLine.Append(NoteText(AInfo.Total));
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

function PrettyJson(const S: string): string;
var
  Info: TJsonInfo;
begin
  Result := PrettyJson(S, Info);
end;

function SplitRequest(const S: string): TArray<TRequestPart>;
const
  // TRESTRequestParameterKind adlari, 'pk' on eki olmadan
  KINDS: array[0..6] of string = ('COOKIE', 'GETorPOST', 'URLSEGMENT', 'HTTPHEADER',
    'REQUESTBODY', 'FILE', 'QUERY');
  LABELS: array[0..6] of string = ('Cookie', 'Parameter', 'URL segment', 'Header',
    'Body', 'File', 'Query');
  BODY_KIND = 4;
var
  Parts: TMatchCollection;
  M: TMatch;
  Part: TRequestPart;
  i, k, Kind, Stop: Integer;
begin
  Result := nil;
  if S.Trim = '' then
    Exit;
  Parts := TRegEx.Matches(S, '^\[pk(\w+)\] ', [roMultiLine]);
  // parametre satirlarindan once gelen ya da hic parametre satiri olmayan metin
  Part := Default(TRequestPart);
  if Parts.Count = 0 then
    Part.Text := S.Trim
  else
    Part.Text := Copy(S, 1, Parts[0].Index - 1).Trim;
  if Part.Text <> '' then
    Result := [Part];

  for i := 0 to Parts.Count - 1 do
  begin
    if i < Parts.Count - 1 then
      Stop := Parts[i + 1].Index
    else
      Stop := Length(S) + 1;
    k := Parts[i].Index + Parts[i].Length;
    Part := Default(TRequestPart);
    Part.Text := Copy(S, k, Stop - k).TrimRight;

    Kind := -1;
    Part.Title := Parts[i].Groups[1].Value;
    Part.Kind := Part.Title.ToUpper;
    for k := Low(KINDS) to High(KINDS) do
      if SameText(Part.Title, KINDS[k]) then
        Kind := k;
    if Kind >= 0 then
      Part.Title := Tx(LABELS[Kind]);

    // 'Ad = deger'; adsiz parametrede yalniz deger vardir
    M := TRegEx.Match(Part.Text, '^([^\s={"]+) = ');
    if M.Success then
    begin
      Part.Name := M.Groups[1].Value;
      Delete(Part.Text, 1, M.Length);
    end;
    // TRESTRequest.AddBody adi kendi uretir: 'body' + 32 haneli GUID
    if (Kind = BODY_KIND) and TRegEx.IsMatch(Part.Name, '^body[0-9A-Fa-f]{32}$') then
      Part.Name := '';
    Result := Result + [Part];
  end;
end;

{ TJsonDiff }

constructor TJsonDiff.Create;
begin
  inherited;
  Items := TObjectList<TJsonDiff>.Create;
end;

destructor TJsonDiff.Destroy;
begin
  Items.Free;
  inherited;
end;

function TJsonDiff.Count: Integer;
var
  Child: TJsonDiff;
begin
  if Kind <> jdNested then
    Exit(1);
  Result := 0;
  for Child in Items do
    Inc(Result, Child.Count);
end;

function FindKey(ANode: TJsonNode; const AKey: string): TJsonNode;
var
  Child: TJsonNode;
begin
  for Child in ANode.Items do
    if Child.Key = AKey then
      Exit(Child);
  Result := nil;
end;

function SameJson(A, B: TJsonNode): Boolean;
var
  i: Integer;
  Other: TJsonNode;
begin
  if (A.Kind <> B.Kind) or (A.Items.Count <> B.Items.Count) then
    Exit(False);
  if A.Kind = jkValue then
    Exit(A.Text = B.Text);
  for i := 0 to A.Items.Count - 1 do
  begin
    Other := B.Items[i];
    if (A.Kind = jkObject) and (Other.Key <> A.Items[i].Key) then
      Other := FindKey(B, A.Items[i].Key);
    if (Other = nil) or not SameJson(A.Items[i], Other) then
      Exit(False);
  end;
  Result := True;
end;

{ Dizinin butun elemanlari tekil bir 'id' degeri tasiyan nesnelerse id'leri }
function ArrayIds(ANode: TJsonNode; out AIds: TArray<string>): Boolean;
var
  Seen: TDictionary<string, Boolean>;
  Item, Field: TJsonNode;
  Id: string;
  i: Integer;
begin
  Result := ANode.Items.Count > 0;
  SetLength(AIds, ANode.Items.Count);
  Seen := TDictionary<string, Boolean>.Create;
  try
    for i := 0 to ANode.Items.Count - 1 do
    begin
      Item := ANode.Items[i];
      Id := '';
      if Item.Kind = jkObject then
        for Field in Item.Items do
          if SameText(Field.Key, 'id') and (Field.Kind = jkValue) then
            Id := Field.Text;
      if (Id = '') or Seen.ContainsKey(Id) then
        Exit(False);
      Seen.Add(Id, True);
      AIds[i] := Id;
    end;
  finally
    Seen.Free;
  end;
end;

function DiffJson(AOld, ANew: TJsonNode): TJsonDiff;

  procedure Add(AParent: TJsonDiff; AKind: TJsonDiffKind; const AKey: string;
    A, B: TJsonNode);
  var
    Child: TJsonDiff;
  begin
    if AKind = jdNested then
    begin
      Child := DiffJson(A, B);
      if Child = nil then
        Exit;
    end
    else
    begin
      Child := TJsonDiff.Create;
      Child.Kind := AKind;
      Child.Old := A;
      Child.New := B;
    end;
    Child.Key := AKey;
    Child.IsIndex := AParent.Old.Kind = jkArray;
    AParent.Items.Add(Child);
  end;

var
  Node, Other: TJsonNode;
  OldIds, NewIds: TArray<string>;
  Index: TDictionary<string, Integer>;
  i, k: Integer;
begin
  Result := nil;
  if SameJson(AOld, ANew) then
    Exit;
  Result := TJsonDiff.Create;
  Result.Old := AOld;
  Result.New := ANew;
  if (AOld.Kind <> ANew.Kind) or (AOld.Kind = jkValue) then
  begin
    Result.Kind := jdChanged;
    Exit;
  end;
  Result.Kind := jdNested;
  if AOld.Kind = jkObject then
  begin
    for Node in AOld.Items do
    begin
      Other := FindKey(ANew, Node.Key);
      if Other = nil then
        Add(Result, jdRemoved, Node.Key, Node, nil)
      else
        Add(Result, jdNested, Node.Key, Node, Other);
    end;
    for Node in ANew.Items do
      if FindKey(AOld, Node.Key) = nil then
        Add(Result, jdAdded, Node.Key, nil, Node);
  end
  else if ArrayIds(AOld, OldIds) and ArrayIds(ANew, NewIds) then
  begin
    Index := TDictionary<string, Integer>.Create;
    try
      for i := 0 to High(NewIds) do
        Index.Add(NewIds[i], i);
      for i := 0 to High(OldIds) do
        if Index.TryGetValue(OldIds[i], k) then
        begin
          Add(Result, jdNested, '[id=' + OldIds[i] + ']', AOld.Items[i], ANew.Items[k]);
          Index[OldIds[i]] := -1;
        end
        else
          Add(Result, jdRemoved, '[id=' + OldIds[i] + ']', AOld.Items[i], nil);
      for i := 0 to High(NewIds) do
        if Index[NewIds[i]] >= 0 then
          Add(Result, jdAdded, '[id=' + NewIds[i] + ']', nil, ANew.Items[i]);
    finally
      Index.Free;
    end;
  end
  else
    for i := 0 to Max(AOld.Items.Count, ANew.Items.Count) - 1 do
      if i >= ANew.Items.Count then
        Add(Result, jdRemoved, Format('[%d]', [i]), AOld.Items[i], nil)
      else if i >= AOld.Items.Count then
        Add(Result, jdAdded, Format('[%d]', [i]), nil, ANew.Items[i])
      else
        Add(Result, jdNested, Format('[%d]', [i]), AOld.Items[i], ANew.Items[i]);
end;

function JsonText(ANode: TJsonNode; AMaxLen: Integer): string;
var
  SB: TStringBuilder;

  procedure Add(N: TJsonNode);
  var
    i: Integer;
  begin
    if SB.Length > AMaxLen then
      Exit;
    if N.Kind = jkValue then
    begin
      SB.Append(N.Text);
      Exit;
    end;
    SB.Append(IfThen(N.Kind = jkArray, '[', '{'));
    for i := 0 to N.Items.Count - 1 do
    begin
      if i > 0 then
        SB.Append(', ');
      if N.Kind = jkObject then
        SB.Append('"').Append(N.Items[i].Key).Append('": ');
      Add(N.Items[i]);
    end;
    SB.Append(IfThen(N.Kind = jkArray, ']', '}'));
  end;

begin
  SB := TStringBuilder.Create;
  try
    Add(ANode);
    Result := SB.ToString;
    if Length(Result) > AMaxLen then
      Result := Copy(Result, 1, AMaxLen) + '…';
  finally
    SB.Free;
  end;
end;

function CurlCommand(const AMethod, AUrl, ARequest: string): string;

  { bash: tek tirnak icinde yalniz tek tirnagin kendisi kacirilir }
  function Quoted(const S: string): string;
  begin
    Result := '''' + S.Replace('''', '''\''''') + '''';
  end;

var
  Part: TRequestPart;
  Url, Line, Body: string;
  Lines: TArray<string>;
  HasType: Boolean;
begin
  Url := AUrl;
  Lines := nil;
  Body := '';
  HasType := False;
  for Part in SplitRequest(ARequest) do
    if Part.Kind = 'HTTPHEADER' then
    begin
      Lines := Lines + ['-H ' + Quoted(Part.Name + ': ' + Part.Text)];
      HasType := HasType or SameText(Part.Name, 'Content-Type');
    end
    else if Part.Kind = 'COOKIE' then
      Lines := Lines + ['-b ' + Quoted(Part.Name + '=' + Part.Text)]
    else if (Part.Kind = 'QUERY') or
            ((Part.Kind = 'GETORPOST') and SameText(AMethod, 'GET')) then
    begin
      // adres cogu zaman sorgu parametreleriyle birlikte gelir
      if Pos(Part.Name + '=', Url) = 0 then
        if Pos('?', Url) > 0 then
          Url := Url + '&' + Part.Name + '=' + Part.Text
        else
          Url := Url + '?' + Part.Name + '=' + Part.Text;
    end
    else if Part.Kind = 'GETORPOST' then
      Lines := Lines + ['--data-urlencode ' + Quoted(Part.Name + '=' + Part.Text)]
    else if (Part.Kind = 'REQUESTBODY') or (Part.Kind = '') then
      Body := Part.Text;
  if Body <> '' then
  begin
    if not HasType and CharInSet(Body.TrimLeft[1], ['{', '[']) then
      Lines := Lines + ['-H ' + Quoted('Content-Type: application/json')];
    Lines := Lines + ['--data-raw ' + Quoted(Body)];
  end;
  Result := 'curl -X ' + AMethod.ToUpper + ' ' + Quoted(Url);
  for Line in Lines do
    Result := Result + ' \'#10'  ' + Line;
end;

function PrettyRequest(const S: string): string;
var
  SB: TStringBuilder;
  Info: TJsonInfo;
  Part: TRequestPart;
  Pretty: string;
begin
  SB := TStringBuilder.Create(Length(S) * 2);
  try
    for Part in SplitRequest(S) do
    begin
      if SB.Length > 0 then
        SB.AppendLine;
      Pretty := PrettyJson(Part.Text, Info);
      if Part.Title = '' then
        SB.Append(Pretty)
      else if Info.IsJson then
      begin
        SB.Append(Part.Title);
        if Part.Name <> '' then
          SB.Append(' ').Append(Part.Name);
        SB.AppendLine(':').Append(Pretty);
      end
      else
      begin
        SB.Append(Part.Title).Append(': ');
        if Part.Name <> '' then
          SB.Append(Part.Name).Append(' = ');
        SB.Append(Part.Text);
      end;
    end;
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

function BodySummary(const AInfo: TJsonInfo): string;
begin
  if AInfo.Bytes < 1024 then
    Result := Format('%d B', [AInfo.Bytes])
  else
    Result := Format('%.1f KB', [AInfo.Bytes / 1024]);
  if AInfo.Truncated and (AInfo.Total > 0) then
    Result := Format(Tx('first %s (truncated, %.0n characters in all)'), [Result, AInfo.Total * 1.0])
  else if AInfo.Truncated then
    Result := Format(Tx('first %s (truncated)'), [Result]);
  if AInfo.ListCount < 2 then
    Exit;
  Result := Result + ', ';
  if AInfo.ListName <> '' then
    Result := Result + AInfo.ListName + ': ';
  if AInfo.Truncated then
    Result := Result + Format(Tx('at least %d entries'), [AInfo.ListCount])
  else
    Result := Result + Format(Tx('%d entries'), [AInfo.ListCount]);
end;

{ TJsonNode }

constructor TJsonNode.Create;
begin
  inherited;
  Items := TObjectList<TJsonNode>.Create;
end;

destructor TJsonNode.Destroy;
begin
  Items.Free;
  inherited;
end;

function ParseJsonTree(const S: string; out ATruncated: Boolean): TJsonNode;
const
  MAX_DEPTH = 100; // bozuk metinde yigin tasmasin
var
  Body: string;
  P, N: Integer;

  procedure SkipWs;
  begin
    while (P <= N) and CharInSet(Body[P], [' ', #9, #10, #13]) do
      Inc(P);
  end;

  { P acilis tirnagindadir; kapanis tirnagi yoksa metnin sonuna kadar okur }
  function ReadString: string;
  var
    SB: TStringBuilder;
    Code: Integer;
  begin
    SB := TStringBuilder.Create;
    try
      Inc(P);
      while (P <= N) and (Body[P] <> '"') do
      begin
        if (Body[P] = '\') and (P < N) then
        begin
          Inc(P);
          case Body[P] of
            'n', 'r', 't', 'b', 'f':
              SB.Append(' ');
            'u':
              if (P + 4 <= N) and TryStrToInt('$' + Copy(Body, P + 1, 4), Code) then
              begin
                SB.Append(Char(Code));
                Inc(P, 4);
              end
              else
                SB.Append('\u');
          else
            SB.Append(Body[P]);
          end;
        end
        else
          SB.Append(Body[P]);
        Inc(P);
      end;
      Inc(P);
      Result := SB.ToString;
    finally
      SB.Free;
    end;
  end;

  { Sayi, true, false, null. En az bir karakter okur: bozuk metinde de ilerler }
  function ReadBare: string;
  var
    Start: Integer;
  begin
    Start := P;
    Inc(P);
    while (P <= N) and not CharInSet(Body[P], [',', '}', ']', ':', ' ', #9, #10, #13]) do
      Inc(P);
    Result := Copy(Body, Start, P - Start);
  end;

  { Cagiran P <= N oldugunu ve P'nin bosluk olmadigini saglar }
  function ParseValue(ADepth: Integer): TJsonNode;
  var
    Child: TJsonNode;
    Key: string;
    Closer: Char;
    Start: Integer;
  begin
    Result := TJsonNode.Create;
    Result.Kind := jkValue;
    if (ADepth < MAX_DEPTH) and CharInSet(Body[P], ['{', '[']) then
    begin
      if Body[P] = '[' then
        Result.Kind := jkArray
      else
        Result.Kind := jkObject;
      Closer := Char(Ord(Body[P]) + 2);
      Inc(P);
      while True do
      begin
        SkipWs;
        if P > N then
          Break; // kirpilmis
        if Body[P] = Closer then
        begin
          Inc(P);
          Break;
        end;
        if Body[P] = ',' then
        begin
          Inc(P);
          Continue;
        end;
        Key := '';
        if Result.Kind = jkObject then
        begin
          if Body[P] = '"' then
            Key := ReadString
          else
            Key := ReadBare;
          SkipWs;
          if (P <= N) and (Body[P] = ':') then
            Inc(P);
          SkipWs;
          if P > N then
            Break; // alanin degeri gelmeden kirpilmis
        end;
        Child := ParseValue(ADepth + 1);
        Child.Key := Key;
        Result.Items.Add(Child);
      end;
    end
    else if Body[P] = '"' then
    begin
      Start := P;
      Result.Text := '"' + ReadString + '"';
      Result.Raw := Copy(Body, Start, P - Start);
      // kirpilmis metinde kapanis tirnagi yoktur
      if (Length(Result.Raw) < 2) or not Result.Raw.EndsWith('"') then
        Result.Raw := Result.Raw + '"';
    end
    else
    begin
      Result.Text := ReadBare;
      Result.Raw := Result.Text;
    end;
  end;

begin
  ATruncated := SplitTruncated(S, Body);
  Body := Body.Trim;
  N := Length(Body);
  P := 1;
  if (N = 0) or not CharInSet(Body[1], ['{', '[']) then
    Exit(nil);
  Result := ParseValue(0);
end;

end.
