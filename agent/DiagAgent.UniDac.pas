unit DiagAgent.UniDac;

(* Sends UniDAC queries to the SQL tab of BarutAli Diagnostic Tool.
  Adding it to the application's .dpr file is enough, no other code is needed:

    uses
      {$IFDEF DEBUG} DiagAgent.UniDac, {$ENDIF}

  Queries and parameters come from TUniSQLMonitor, the duration and result
  from the component's AfterExecute event. The event is hooked only while the
  query runs; the application's own AfterExecute code still runs.
  The duration is until the server's first response and does not include
  fetching all rows.
  This unit is added to the target APPLICATION, not to the IDE package. *)

interface

implementation

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.SyncObjs,
  System.Generics.Collections, System.Diagnostics, Data.DB, DBAccess,
  DASQLMonitor, UniSQLMonitor, DiagAgent.Http;

type
  TPending = class
  public
    Source: string;
    Sql: string;
    Params: string;
    ThreadId: Cardinal;
    Watch: TStopwatch;
    OldExecute: TAfterExecuteEvent;
    OldUpdate: TUpdateExecuteEvent;
  end;

  TUniDacAgent = class
  private
    FLock: TCriticalSection;
    FMonitor: TUniSQLMonitor;
    FPending: TObjectDictionary<TObject, TPending>;
    procedure MonitorSQL(Sender: TObject; Text: string; Flag: TDATraceFlag);
    procedure AfterExecute(Sender: TObject; Result: Boolean);
    procedure AfterUpdate(Sender: TDataSet; StatementTypes: TStatementTypes;
      Params: TDAParams);
    procedure Hook(ASender: TObject; APending: TPending);
    procedure Unhook(ASender: TObject; APending: TPending);
    function Take(ASender: TObject): TPending;
    procedure QueryStarted(ASender: TObject; const AText: string);
    procedure QueryFailed(const AMessage: string);
  public
    constructor Create;
    destructor Destroy; override;
  end;

var
  GAgent: TUniDacAgent = nil;

{ Monitor metni sorgudan sonra satir satir ':ad(Tip)=deger' ekler }
procedure SplitText(const AText: string; out ASql, AParams: string);
var
  P, LineEnd: Integer;
  Line: string;
begin
  P := Pos(#10':', AText);
  while P > 0 do
  begin
    LineEnd := Pos(#10, AText, P + 1);
    if LineEnd = 0 then
      LineEnd := Length(AText) + 1;
    Line := Copy(AText, P + 1, LineEnd - P - 1);
    if Pos(')=', Line) > 0 then
    begin
      ASql := Trim(Copy(AText, 1, P - 1));
      AParams := Trim(Copy(AText, P + 1, MaxInt));
      Exit;
    end;
    P := Pos(#10':', AText, P + 1);
  end;
  ASql := Trim(AText);
  AParams := '';
end;

function SourceName(ASender: TObject): string;
begin
  Result := ASender.ClassName;
  if (ASender is TComponent) and (TComponent(ASender).Name <> '') then
  begin
    Result := TComponent(ASender).Name;
    if (TComponent(ASender).Owner <> nil) and
       (TComponent(ASender).Owner.Name <> '') then
      Result := TComponent(ASender).Owner.Name + '.' + Result;
  end;
end;

procedure Log(APending: TPending; AMs: Double; ARows: Integer;
  const AError: string);
begin
  DiagLogSql(APending.Source, APending.Sql, APending.Params, AMs, ARows, AError);
end;

{ TUniDacAgent }

constructor TUniDacAgent.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FPending := TObjectDictionary<TObject, TPending>.Create([]);
  FMonitor := TUniSQLMonitor.Create(nil);
  FMonitor.Options := []; // Devart DBMonitor'e gonderme
  FMonitor.TraceFlags := [tfQExecute, tfError, tfParams];
  FMonitor.OnSQL := MonitorSQL;
  FMonitor.Active := True;
end;

destructor TUniDacAgent.Destroy;
var
  P: TPending;
begin
  FMonitor.Free;
  for P in FPending.Values do
    P.Free;
  FPending.Free;
  FLock.Free;
  inherited;
end;

procedure TUniDacAgent.MonitorSQL(Sender: TObject; Text: string;
  Flag: TDATraceFlag);
begin
  try
    case Flag of
      tfQExecute:
        if (Sender <> nil) and DiagAgentActive then
          QueryStarted(Sender, Text);
      tfError:
        QueryFailed(Text);
    end;
  except
    // tanilama kodu uygulamayi asla dusurmemeli
  end;
end;

procedure TUniDacAgent.Hook(ASender: TObject; APending: TPending);
begin
  if ASender is TCustomDADataSet then
  begin
    APending.OldExecute := TCustomDADataSet(ASender).AfterExecute;
    APending.OldUpdate := TCustomDADataSet(ASender).AfterUpdateExecute;
    TCustomDADataSet(ASender).AfterExecute := AfterExecute;
    TCustomDADataSet(ASender).AfterUpdateExecute := AfterUpdate;
  end
  else if ASender is TCustomDASQL then
  begin
    APending.OldExecute := TCustomDASQL(ASender).AfterExecute;
    TCustomDASQL(ASender).AfterExecute := AfterExecute;
  end;
end;

{ Yalniz bizim koydugumuz olay geri alinir: arada uygulama degistirmis ya da
  ayni adreste yeni bir bilesen olusmus olabilir }
procedure TUniDacAgent.Unhook(ASender: TObject; APending: TPending);

  function Ours(const AMethod: TMethod): Boolean;
  begin
    Result := AMethod.Data = Pointer(Self);
  end;

var
  E: TAfterExecuteEvent;
  U: TUpdateExecuteEvent;
begin
  if ASender is TCustomDADataSet then
  begin
    E := TCustomDADataSet(ASender).AfterExecute;
    if Ours(TMethod(E)) then
      TCustomDADataSet(ASender).AfterExecute := APending.OldExecute;
    U := TCustomDADataSet(ASender).AfterUpdateExecute;
    if Ours(TMethod(U)) then
      TCustomDADataSet(ASender).AfterUpdateExecute := APending.OldUpdate;
  end
  else if ASender is TCustomDASQL then
  begin
    E := TCustomDASQL(ASender).AfterExecute;
    if Ours(TMethod(E)) then
      TCustomDASQL(ASender).AfterExecute := APending.OldExecute;
  end;
end;

function TUniDacAgent.Take(ASender: TObject): TPending;
begin
  FLock.Enter;
  try
    if FPending.TryGetValue(ASender, Result) then
      FPending.Remove(ASender)
    else
      Result := nil;
  finally
    FLock.Leave;
  end;
end;

procedure TUniDacAgent.QueryStarted(ASender: TObject; const AText: string);
var
  P: TPending;
begin
  P := Take(ASender);
  if P <> nil then
  try
    // onceki sorgunun bitis olayi gelmemis: suresiz yaz
    Unhook(ASender, P);
    Log(P, -1, -1, '');
  finally
    P.Free;
  end;

  P := TPending.Create;
  P.Source := SourceName(ASender);
  SplitText(AText, P.Sql, P.Params);
  P.ThreadId := GetCurrentThreadId;
  if not ((ASender is TCustomDADataSet) or (ASender is TCustomDASQL)) then
  begin
    Log(P, -1, -1, ''); // bitisi izlenemeyen kaynak
    P.Free;
    Exit;
  end;
  Hook(ASender, P);
  P.Watch := TStopwatch.StartNew;
  FLock.Enter;
  try
    FPending.Add(ASender, P);
  finally
    FLock.Leave;
  end;
end;

{ Hata olayi bileseni bildirmez; ayni thread'de calisan sorguya yazilir }
procedure TUniDacAgent.QueryFailed(const AMessage: string);
var
  Pair: TPair<TObject, TPending>;
  Sender: TObject;
  P: TPending;
  Msg: string;
begin
  Msg := AMessage;
  if Msg.StartsWith('Error: ') then
    Delete(Msg, 1, 7);
  Sender := nil;
  P := nil;
  FLock.Enter;
  try
    for Pair in FPending do
      if (Pair.Value.ThreadId = GetCurrentThreadId) and
         ((P = nil) or (Pair.Value.Watch.ElapsedTicks < P.Watch.ElapsedTicks)) then
      begin
        Sender := Pair.Key;
        P := Pair.Value;
      end;
    if P <> nil then
      FPending.Remove(Sender);
  finally
    FLock.Leave;
  end;
  if P = nil then
  begin
    DiagLogSql('UniDAC', '(error outside a query)', '', -1, -1, Msg);
    Exit;
  end;
  try
    Unhook(Sender, P);
    Log(P, P.Watch.Elapsed.TotalMilliseconds, -1, Msg);
  finally
    P.Free;
  end;
end;

procedure TUniDacAgent.AfterExecute(Sender: TObject; Result: Boolean);
var
  P: TPending;
  Old: TAfterExecuteEvent;
  Rows: Integer;
begin
  P := Take(Sender);
  if P = nil then
    Exit;
  Old := P.OldExecute;
  try
    try
      Rows := -1;
      if Sender is TCustomDADataSet then
      begin
        if not TCustomDADataSet(Sender).IsQuery then
          Rows := TCustomDADataSet(Sender).RowsAffected;
      end
      else
        Rows := TCustomDASQL(Sender).RowsAffected;
      Unhook(Sender, P);
      Log(P, P.Watch.Elapsed.TotalMilliseconds, Rows, '');
    except
      // tanilama kodu uygulamayi asla dusurmemeli
    end;
  finally
    P.Free;
  end;
  if Assigned(Old) then
    Old(Sender, Result);
end;

{ Post/Delete ile calisan INSERT, UPDATE, DELETE }
procedure TUniDacAgent.AfterUpdate(Sender: TDataSet;
  StatementTypes: TStatementTypes; Params: TDAParams);
var
  P: TPending;
  Old: TUpdateExecuteEvent;
begin
  P := Take(Sender);
  if P = nil then
    Exit;
  Old := P.OldUpdate;
  try
    try
      Unhook(Sender, P);
      Log(P, P.Watch.Elapsed.TotalMilliseconds, -1, '');
    except
      // tanilama kodu uygulamayi asla dusurmemeli
    end;
  finally
    P.Free;
  end;
  if Assigned(Old) then
    Old(Sender, StatementTypes, Params);
end;

initialization
  GAgent := TUniDacAgent.Create;

finalization
  FreeAndNil(GAgent);

end.
