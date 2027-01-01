unit DiagAgent.Http;

{ BarutAli Diagnostic Tool agent core.
  Sends HTTP and SQL records to the panel in the IDE over a named pipe.
  When the panel is closed / the pipe does not exist it stays COMPLETELY silent
  and does not affect the application.
  This unit is added to the target APPLICATION, not to the IDE package. }

interface

{ Panel dinliyor mu? (pahali islemleri atlamak icin once bunu kontrol edin) }
function DiagAgentActive: Boolean;

{ Tamamlanmis bir HTTP cagrisini panele gonderir. Token, sifre ve benzeri gizli
  degerler gonderilmeden once maskelenir (MaskSecrets).
  AStatus = 0 ve AError dolu ise istek exception ile bitmistir. }
procedure DiagLogHttp(const AMethod, AUrl: string; AStatus, ADurationMs: Integer;
  const ARequestBody, AResponseBody, AError: string);

{ Tamamlanmis bir SQL cagrisini panele gonderir. UniDAC, FireDAC ve ADO
  kullanan uygulamalarda elle cagirmak gerekmez, DiagAgent.UniDac,
  DiagAgent.FireDac ve DiagAgent.Ado bunu kendisi yapar.
  ADurationMs < 0: sure bilinmiyor; ARows < 0: satir sayisi bilinmiyor. }
procedure DiagLogSql(const ASource, ASql, AParams: string; ADurationMs: Double;
  ARows: Integer; const AError: string);

{ Gizli degerleri '***' yapar: JSON alanlari, 'Ad = deger' satirlari, sorgu
  parametreleri, Bearer/Basic basliklari, JWT'ler ve 6 haneli 2FA kodu }
function MaskSecrets(const S: string): string;

implementation

uses
  Winapi.Windows, System.SysUtils, System.SyncObjs, System.JSON,
  System.RegularExpressions;

const
  DIAG_PIPE_NAME = '\\.\pipe\BarutAliDiagTool';
  MAX_BODY_LEN = 32000;
  RETRY_INTERVAL_MS = 5000;

var
  GLock: TCriticalSection = nil;
  GPipe: THandle = INVALID_HANDLE_VALUE;
  GNextRetry: UInt64 = 0;
  GOwnPipe: Boolean = False;   // GPipe bu surece ozel pipe
  GNextOwnCheck: UInt64 = 0;

function OpenPipe(const AName: string): THandle;
begin
  Result := CreateFile(PChar(AName), GENERIC_WRITE, 0, nil, OPEN_EXISTING, 0, 0);
end;

(* Bu sureci debug eden IDE'nin paneli <ad>-<PID> pipe'ini acar. Iki IDE acikken
  ortak ad yalniz birindedir; surece ozel pipe varsa kayitlar dogru panele gider. *)
function OwnPipeName: string;
begin
  Result := Format('%s-%d', [DIAG_PIPE_NAME, GetCurrentProcessId]);
end;

function TryOpenPipe: Boolean;
var
  Own: THandle;
begin
  if GPipe <> INVALID_HANDLE_VALUE then
  begin
    // ortak pipe'a baglandiktan sonra panel surece ozel olani acmis olabilir
    if not GOwnPipe and (GetTickCount64 >= GNextOwnCheck) then
    begin
      GNextOwnCheck := GetTickCount64 + RETRY_INTERVAL_MS;
      Own := OpenPipe(OwnPipeName);
      if Own <> INVALID_HANDLE_VALUE then
      begin
        CloseHandle(GPipe);
        GPipe := Own;
        GOwnPipe := True;
      end;
    end;
    Exit(True);
  end;
  if GetTickCount64 < GNextRetry then
    Exit(False);
  GPipe := OpenPipe(OwnPipeName);
  GOwnPipe := GPipe <> INVALID_HANDLE_VALUE;
  if not GOwnPipe then
  begin
    GPipe := OpenPipe(DIAG_PIPE_NAME);
    GNextOwnCheck := GetTickCount64 + RETRY_INTERVAL_MS;
  end;
  Result := GPipe <> INVALID_HANDLE_VALUE;
  if not Result then
    GNextRetry := GetTickCount64 + RETRY_INTERVAL_MS;
end;

procedure ClosePipe;
begin
  if GPipe <> INVALID_HANDLE_VALUE then
  begin
    CloseHandle(GPipe);
    GPipe := INVALID_HANDLE_VALUE;
    GOwnPipe := False;
  end;
  GNextRetry := GetTickCount64 + RETRY_INTERVAL_MS;
end;

function DiagAgentActive: Boolean;
begin
  if GLock = nil then
    Exit(False);
  GLock.Enter;
  try
    Result := TryOpenPipe;
  finally
    GLock.Leave;
  end;
end;

function Truncated(const S: string): string;
begin
  if Length(S) > MAX_BODY_LEN then
    // tam uzunluk da gider; panel neyin eksik oldugunu gosterir
    Result := Copy(S, 1, MAX_BODY_LEN) + sLineBreak + Format('... (truncated %d)', [Length(S)])
  else
    Result := S;
end;

{ AKey, gizli alanin acilis tirnagina kadar olan kismini bulur; deger kapanis
  tirnagina kadar dongu ile atlanir. Degeri regex ile eslemek uzun token'larda
  yigini tasirir: PCRE yinelenen her grup icin kendini cagirir. }
function MaskQuoted(const S, AKey, AMask: string): string;
var
  M: TMatch;
  SB: TStringBuilder;
  P, Q: Integer;
begin
  SB := TStringBuilder.Create(Length(S));
  try
    P := 1;
    for M in TRegEx.Matches(S, AKey, [roIgnoreCase]) do
    begin
      if M.Index < P then
        Continue; // az once maskelenen degerin icinde
      Q := M.Index + M.Length;
      SB.Append(Copy(S, P, Q - P)).Append(AMask).Append('"');
      while (Q <= Length(S)) and (S[Q] <> '"') do
        if S[Q] = '\' then
          Inc(Q, 2)
        else
          Inc(Q);
      P := Q + 1;
    end;
    SB.Append(Copy(S, P, MaxInt));
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

function MaskSecrets(const S: string): string;
const
  MASK = '***';
  // alan adinda bunlardan biri gecerse degeri gizlidir
  NAMES = '(?:token|password|passwd|pwd|parola|[sşŞ]ifre|secret|' +
    'authorization|api[-_]?key|cookie|otp)';
  OPTS = [roIgnoreCase];
begin
  Result := S;
  if Result = '' then
    Exit;
  // "RefreshToken": "deger"   (kirpilmis metinde kapanis tirnagi olmayabilir)
  Result := MaskQuoted(Result, '"[^"\\\r\n]*' + NAMES +
    '[^"\\\r\n]*"\s*:\s*"', MASK);
  // metin icine gomulu JSON: \"Password\":\"deger\"
  Result := TRegEx.Replace(Result, '(\\"[^"\\\r\n]*' + NAMES +
    '[^"\\\r\n]*\\"\s*:\s*\\")[^"\\]*', '$1' + MASK, OPTS);
  // sayisal deger: "Password": 1234
  Result := TRegEx.Replace(Result, '("[^"\\\r\n]*' + NAMES +
    '[^"\\\r\n]*"\s*:\s*)-?\d[\d.]*', '$1"' + MASK + '"', OPTS);
  // 2FA kodu; API'nin sayisal "Code": 200 alanina dokunulmaz
  Result := TRegEx.Replace(Result, '("code"\s*:\s*)"\d{6}"',
    '$1"' + MASK + '"', OPTS);
  // [pkHTTPHEADER] Authorization = Bearer ...
  Result := TRegEx.Replace(Result, '(?m)^(\[\w+\] [^=\r\n]*' + NAMES +
    '[^=\r\n]* = )[^\r\n]*', '$1' + MASK, OPTS);
  // ?token=...&  ve form govdesi
  Result := TRegEx.Replace(Result, '((?:^|[?&\s])[\w.\-]*' + NAMES +
    '[\w.\-]*=)[^&\s]+', '$1' + MASK, OPTS);
  Result := TRegEx.Replace(Result, '\b(Bearer|Basic)\s+[\w\-.~+/=]{8,}',
    '$1 ' + MASK, OPTS);
  // alan adi ne olursa olsun JWT
  Result := TRegEx.Replace(Result, 'eyJ[\w\-]{10,}(?:\.[\w\-]*){0,2}', MASK);
end;

procedure WritePipeLine(const S: string);
var
  Data: TBytes;
  Written: DWORD;
begin
  Data := TEncoding.UTF8.GetBytes(S + #10);
  if not WriteFile(GPipe, Data[0], DWORD(Length(Data)), Written, nil) then
    ClosePipe;
end;

{ AJson'i gonderir ve serbest birakir }
procedure SendJson(AJson: TJSONObject);
begin
  try
    if GLock = nil then
      Exit;
    GLock.Enter;
    try
      if TryOpenPipe then
        WritePipeLine(AJson.ToJSON);
    finally
      GLock.Leave;
    end;
  finally
    AJson.Free;
  end;
end;

procedure DiagLogHttp(const AMethod, AUrl: string; AStatus, ADurationMs: Integer;
  const ARequestBody, AResponseBody, AError: string);
var
  J: TJSONObject;
begin
  if not DiagAgentActive then
    Exit;
  try
    J := TJSONObject.Create;
    J.AddPair('kind', 'http');
    J.AddPair('t', FormatDateTime('hh:nn:ss.zzz', Now));
    J.AddPair('method', AMethod);
    J.AddPair('url', MaskSecrets(AUrl));
    J.AddPair('status', TJSONNumber.Create(AStatus));
    J.AddPair('dur', TJSONNumber.Create(ADurationMs));
    J.AddPair('req', MaskSecrets(Truncated(ARequestBody)));
    J.AddPair('resp', MaskSecrets(Truncated(AResponseBody)));
    J.AddPair('err', MaskSecrets(AError));
    SendJson(J);
  except
    // tanilama kodu uygulamayi asla dusurmemeli
  end;
end;

procedure DiagLogSql(const ASource, ASql, AParams: string; ADurationMs: Double;
  ARows: Integer; const AError: string);
var
  J: TJSONObject;
begin
  if not DiagAgentActive then
    Exit;
  try
    J := TJSONObject.Create;
    J.AddPair('kind', 'sql');
    J.AddPair('t', FormatDateTime('hh:nn:ss.zzz', Now));
    J.AddPair('src', ASource);
    J.AddPair('sql', Truncated(ASql));
    J.AddPair('params', Truncated(AParams));
    J.AddPair('dur', TJSONNumber.Create(ADurationMs));
    J.AddPair('rows', TJSONNumber.Create(ARows));
    J.AddPair('err', AError);
    SendJson(J);
  except
    // tanilama kodu uygulamayi asla dusurmemeli
  end;
end;

initialization
  GLock := TCriticalSection.Create;

finalization
  ClosePipe;
  FreeAndNil(GLock);

end.
