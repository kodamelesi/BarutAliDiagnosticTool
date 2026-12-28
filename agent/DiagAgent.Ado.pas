unit DiagAgent.Ado;

(* Sends ADO (dbGo) queries to the SQL tab of BarutAli Diagnostic Tool.
  Adding it to the application's .dpr file is enough, no other code is needed:

    uses
      {$IFDEF DEBUG} DiagAgent.Ado, {$ENDIF}

  How it works:
  - When a TADOConnection connects, a second event sink is attached to the ADO
    connection object (WillExecute / ExecuteComplete). The application's own
    OnWillExecute / OnExecuteComplete events are not affected.
  - Only queries running through a TADOConnection are captured. Datasets and
    commands that have their own ConnectionString instead of a Connection use
    a hidden ADO connection and are not visible.
  - The query text and parameters are taken from the Delphi components
    (TADOQuery.SQL, Parameters); ADO's parameter list is not touched and no
    extra request goes to the server.
  - The duration is the time between ADO's WillExecute and ExecuteComplete
    events. With a client-side cursor (clUseClient, the default) it may include
    fetching the rows. No row count is given for SELECT.
  This unit is added to the target APPLICATION, not to the IDE package. *)

interface

implementation

uses
  Winapi.Windows, Winapi.ActiveX, System.SysUtils, System.Classes,
  System.SyncObjs, System.Variants, System.Generics.Collections,
  System.Diagnostics, Data.DB, Winapi.ADOInt, Data.Win.ADODB, DiagAgent.Http;

type
  TPending = class
  public
    Source: string;
    Sql: string;
    Params: string;
    Command: Pointer;   // yalniz karsilastirma icin, referans tutulmaz
    Recordset: Pointer;
    ThreadId: Cardinal;
    Watch: TStopwatch;
  end;

  { Bir TADOConnection'in ADO baglanti nesnesine eklenen dinleyici }
  TAdoSink = class(TInterfacedObject, ConnectionEventsVt)
  private
    FOwner: TADOConnection;
    FConnection: _Connection;
    FCookie: Integer;
    FLock: TCriticalSection;
    FPending: TObjectList<TPending>;
    procedure Describe(const pCommand: _Command; const pRecordset: _Recordset;
      const ASource: string; P: TPending);
    function TakePending(const pCommand: _Command;
      const pRecordset: _Recordset): TPending;
  protected
    { ConnectionEventsVt }
    procedure InfoMessage(const pError: Error; var adStatus: EventStatusEnum;
      const pConnection: _Connection); safecall;
    procedure BeginTransComplete(TransactionLevel: Integer; const pError: Error;
      var adStatus: EventStatusEnum; const pConnection: _Connection); safecall;
    procedure CommitTransComplete(const pError: Error; var adStatus: EventStatusEnum;
      const pConnection: _Connection); safecall;
    procedure RollbackTransComplete(const pError: Error; var adStatus: EventStatusEnum;
      const pConnection: _Connection); safecall;
    procedure WillExecute(var Source: WideString; var CursorType: CursorTypeEnum;
      var LockType: LockTypeEnum; var Options: Integer;
      var adStatus: EventStatusEnum; const pCommand: _Command;
      const pRecordset: _Recordset; const pConnection: _Connection); safecall;
    procedure ExecuteComplete(RecordsAffected: Integer; const pError: Error;
      var adStatus: EventStatusEnum; const pCommand: _Command;
      const pRecordset: _Recordset; const pConnection: _Connection); safecall;
    procedure WillConnect(var ConnectionString: WideString; var UserID: WideString;
      var Password: WideString; var Options: Integer;
      var adStatus: EventStatusEnum; const pConnection: _Connection); safecall;
    procedure ConnectComplete(const pError: Error; var adStatus: EventStatusEnum;
      const pConnection: _Connection); safecall;
    procedure Disconnect(var adStatus: EventStatusEnum;
      const pConnection: _Connection); safecall;
  public
    constructor Create(AOwner: TADOConnection);
    destructor Destroy; override;
    function Attach: Boolean;
    procedure Detach;
  end;

  { TADOConnection'in VMT'sine DoConnect / DoDisconnect yerine konur;
    ALAN EKLENMEMELIDIR. }
  TConnHook = class(TADOConnection)
  protected
    procedure DoConnect; override;
    procedure DoDisconnect; override;
  end;

  { korunan Command ozelligine erisim }
  TDataSetAccess = class(TCustomADODataSet);

var
  GLock: TCriticalSection = nil;
  GSinks: TDictionary<TADOConnection, TAdoSink> = nil;
  GSlots: TList<PPointer> = nil;
  GOrig: TList<Pointer> = nil;

{ ---------------------------------------------------------------------------- }
{ Yardimcilar                                                                   }
{ ---------------------------------------------------------------------------- }

function ComponentPath(AComp: TComponent): string;
begin
  Result := AComp.Name;
  if Result = '' then
    Result := AComp.ClassName;
  if (AComp.Owner <> nil) and (AComp.Owner.Name <> '') then
    Result := AComp.Owner.Name + '.' + Result;
end;

function ParamsText(AParams: TParameters): string;
var
  I: Integer;
  SB: TStringBuilder;
  V: Variant;
begin
  Result := '';
  if (AParams = nil) or (AParams.Count = 0) then
    Exit;
  SB := TStringBuilder.Create;
  try
    for I := 0 to AParams.Count - 1 do
    begin
      if AParams[I].Direction in [pdOutput, pdReturnValue] then
        Continue;
      V := AParams[I].Value;
      SB.Append(AParams[I].Name).Append('=');
      if VarIsNull(V) or VarIsEmpty(V) then
        SB.Append('NULL')
      else if VarIsArray(V) then
        SB.Append('<binary>')
      else
        try
          SB.Append(VarToStr(V));
        except
          SB.Append('<...>');
        end;
      SB.AppendLine;
    end;
    Result := SB.ToString.TrimRight;
  finally
    SB.Free;
  end;
end;

{ ---------------------------------------------------------------------------- }
{ TAdoSink                                                                      }
{ ---------------------------------------------------------------------------- }

constructor TAdoSink.Create(AOwner: TADOConnection);
begin
  inherited Create;
  FOwner := AOwner;
  FLock := TCriticalSection.Create;
  FPending := TObjectList<TPending>.Create(True);
end;

destructor TAdoSink.Destroy;
begin
  FPending.Free;
  FLock.Free;
  inherited;
end;

function TAdoSink.Attach: Boolean;
var
  Container: IConnectionPointContainer;
  Point: IConnectionPoint;
begin
  Result := False;
  FConnection := FOwner.ConnectionObject;
  if (FConnection = nil) or
     not Supports(FConnection, IConnectionPointContainer, Container) then
    Exit;
  if Failed(Container.FindConnectionPoint(DIID_ConnectionEvents, Point)) then
    Exit;
  Result := Succeeded(Point.Advise(Self as IUnknown, FCookie));
  if not Result then
    FConnection := nil;
end;

procedure TAdoSink.Detach;
var
  Container: IConnectionPointContainer;
  Point: IConnectionPoint;
begin
  if (FConnection <> nil) and (FCookie <> 0) and
     Supports(FConnection, IConnectionPointContainer, Container) and
     Succeeded(Container.FindConnectionPoint(DIID_ConnectionEvents, Point)) then
    Point.Unadvise(FCookie);
  FCookie := 0;
  FConnection := nil;
end;

{ Komutu calistiran bileseni bulur; SQL'i ve parametreleri ondan alir }
procedure TAdoSink.Describe(const pCommand: _Command;
  const pRecordset: _Recordset; const ASource: string; P: TPending);
var
  I: Integer;
  DS: TCustomADODataSet;
  Cmd: TADOCommand;
begin
  P.Source := ComponentPath(FOwner);
  P.Sql := Trim(ASource);
  for I := 0 to FOwner.DataSetCount - 1 do
  begin
    DS := FOwner.DataSets[I];
    if ((pRecordset <> nil) and (Pointer(DS.Recordset) = Pointer(pRecordset))) or
       ((pCommand <> nil) and (TDataSetAccess(DS).Command <> nil) and
        (Pointer(TDataSetAccess(DS).Command.CommandObject) = Pointer(pCommand))) then
    begin
      P.Source := ComponentPath(DS);
      if DS is TADOQuery then
        P.Sql := Trim(TADOQuery(DS).SQL.Text);
      if TDataSetAccess(DS).Command <> nil then
        P.Params := ParamsText(TDataSetAccess(DS).Command.Parameters);
      Exit;
    end;
  end;
  if pCommand <> nil then
    for I := 0 to FOwner.CommandCount - 1 do
    begin
      Cmd := FOwner.Commands[I];
      if Pointer(Cmd.CommandObject) = Pointer(pCommand) then
      begin
        P.Source := ComponentPath(Cmd);
        P.Params := ParamsText(Cmd.Parameters);
        Exit;
      end;
    end;
end;

procedure TAdoSink.WillExecute(var Source: WideString;
  var CursorType: CursorTypeEnum; var LockType: LockTypeEnum;
  var Options: Integer; var adStatus: EventStatusEnum;
  const pCommand: _Command; const pRecordset: _Recordset;
  const pConnection: _Connection);
var
  P: TPending;
begin
  try
    if not DiagAgentActive then
      Exit;
    P := TPending.Create;
    P.Command := Pointer(pCommand);
    P.Recordset := Pointer(pRecordset);
    P.ThreadId := GetCurrentThreadId;
    Describe(pCommand, pRecordset, Source, P);
    FLock.Enter;
    try
      FPending.Add(P);
    finally
      FLock.Leave;
    end;
    P.Watch := TStopwatch.StartNew;
  except
    // tanilama kodu uygulamayi asla dusurmemeli
  end;
end;

function TAdoSink.TakePending(const pCommand: _Command;
  const pRecordset: _Recordset): TPending;
var
  I, Found: Integer;
begin
  Result := nil;
  FLock.Enter;
  try
    Found := -1;
    for I := FPending.Count - 1 downto 0 do
      if ((pRecordset <> nil) and (FPending[I].Recordset = Pointer(pRecordset))) or
         ((pCommand <> nil) and (FPending[I].Command = Pointer(pCommand))) then
      begin
        Found := I;
        Break;
      end;
    if Found < 0 then
      // eslesmedi: ayni thread'de en son baslayan
      for I := FPending.Count - 1 downto 0 do
        if FPending[I].ThreadId = GetCurrentThreadId then
        begin
          Found := I;
          Break;
        end;
    if Found >= 0 then
      Result := FPending.Extract(FPending[Found]);
  finally
    FLock.Leave;
  end;
end;

procedure TAdoSink.ExecuteComplete(RecordsAffected: Integer;
  const pError: Error; var adStatus: EventStatusEnum;
  const pCommand: _Command; const pRecordset: _Recordset;
  const pConnection: _Connection);
var
  P: TPending;
  Ms: Double;
  Rows: Integer;
  Err: string;
begin
  try
    P := TakePending(pCommand, pRecordset);
    if P = nil then
      Exit;
    try
      Ms := P.Watch.Elapsed.TotalMilliseconds;
      Err := '';
      if pError <> nil then
        Err := Trim(pError.Description);
      if (Err = '') and (adStatus = adStatusErrorsOccurred) then
        Err := 'ADO error';
      Rows := RecordsAffected;
      // SELECT: ADO satir sayisi vermez
      if (pRecordset <> nil) and ((pRecordset.State and adStateOpen) <> 0) and
         (pRecordset.Fields.Count > 0) then
        Rows := -1;
      if (Rows < -1) or (Err <> '') then
        Rows := -1;
      DiagLogSql(P.Source, P.Sql, P.Params, Ms, Rows, Err);
    finally
      P.Free;
    end;
  except
    // tanilama kodu uygulamayi asla dusurmemeli
  end;
end;

procedure TAdoSink.InfoMessage(const pError: Error;
  var adStatus: EventStatusEnum; const pConnection: _Connection);
begin
end;

procedure TAdoSink.BeginTransComplete(TransactionLevel: Integer;
  const pError: Error; var adStatus: EventStatusEnum;
  const pConnection: _Connection);
begin
end;

procedure TAdoSink.CommitTransComplete(const pError: Error;
  var adStatus: EventStatusEnum; const pConnection: _Connection);
begin
end;

procedure TAdoSink.RollbackTransComplete(const pError: Error;
  var adStatus: EventStatusEnum; const pConnection: _Connection);
begin
end;

procedure TAdoSink.WillConnect(var ConnectionString, UserID,
  Password: WideString; var Options: Integer; var adStatus: EventStatusEnum;
  const pConnection: _Connection);
begin
end;

procedure TAdoSink.ConnectComplete(const pError: Error;
  var adStatus: EventStatusEnum; const pConnection: _Connection);
begin
end;

procedure TAdoSink.Disconnect(var adStatus: EventStatusEnum;
  const pConnection: _Connection);
begin
end;

{ ---------------------------------------------------------------------------- }
{ TConnHook                                                                     }
{ ---------------------------------------------------------------------------- }

procedure Attach(AConn: TADOConnection);
var
  Sink: TAdoSink;
begin
  if (GLock = nil) or (csDesigning in AConn.ComponentState) then
    Exit;
  GLock.Enter;
  try
    if GSinks.ContainsKey(AConn) then
      Exit;
    Sink := TAdoSink.Create(AConn);
    Sink._AddRef; // GSinks'teki referans
    if Sink.Attach then
      GSinks.Add(AConn, Sink)
    else
      Sink._Release;
  finally
    GLock.Leave;
  end;
end;

procedure Detach(AConn: TADOConnection);
var
  Sink: TAdoSink;
begin
  if GLock = nil then
    Exit;
  GLock.Enter;
  try
    if not GSinks.TryGetValue(AConn, Sink) then
      Exit;
    GSinks.Remove(AConn);
  finally
    GLock.Leave;
  end;
  Sink.Detach;
  Sink._Release;
end;

procedure TConnHook.DoConnect;
begin
  inherited DoConnect; // TADOConnection.DoConnect
  try
    Attach(Self);
  except
    // tanilama kodu uygulamayi asla dusurmemeli
  end;
end;

procedure TConnHook.DoDisconnect;
begin
  try
    Detach(Self);
  except
    // tanilama kodu uygulamayi asla dusurmemeli
  end;
  inherited DoDisconnect; // TADOConnection.DoDisconnect
end;

{ ---------------------------------------------------------------------------- }
{ Kurulum                                                                       }
{ ---------------------------------------------------------------------------- }

function DoConnectOffset: NativeInt;
asm
{$IFDEF CPUX64}
  MOV RAX, VMTOFFSET TConnHook.DoConnect
{$ELSE}
  MOV EAX, VMTOFFSET TConnHook.DoConnect
{$ENDIF}
end;

function DoDisconnectOffset: NativeInt;
asm
{$IFDEF CPUX64}
  MOV RAX, VMTOFFSET TConnHook.DoDisconnect
{$ELSE}
  MOV EAX, VMTOFFSET TConnHook.DoDisconnect
{$ENDIF}
end;

procedure WriteSlot(ASlot: PPointer; AValue: Pointer);
var
  Old: DWORD;
begin
  if VirtualProtect(ASlot, SizeOf(Pointer), PAGE_EXECUTE_READWRITE, Old) then
  begin
    ASlot^ := AValue;
    VirtualProtect(ASlot, SizeOf(Pointer), Old, Old);
    FlushInstructionCache(GetCurrentProcess, ASlot, SizeOf(Pointer));
  end;
end;

procedure Patch(AOffset: NativeInt; ANew: Pointer);
var
  Slot: PPointer;
begin
  Slot := PPointer(PByte(TADOConnection) + AOffset);
  GSlots.Add(Slot);
  GOrig.Add(Slot^);
  WriteSlot(Slot, ANew);
end;

procedure Install;
begin
  GLock := TCriticalSection.Create;
  GSinks := TDictionary<TADOConnection, TAdoSink>.Create;
  GSlots := TList<PPointer>.Create;
  GOrig := TList<Pointer>.Create;
  Patch(DoConnectOffset, @TConnHook.DoConnect);
  Patch(DoDisconnectOffset, @TConnHook.DoDisconnect);
end;

procedure Uninstall;
var
  I: Integer;
  Pair: TPair<TADOConnection, TAdoSink>;
  L: TCriticalSection;
begin
  if GSlots <> nil then
    for I := 0 to GSlots.Count - 1 do
      WriteSlot(GSlots[I], GOrig[I]);
  FreeAndNil(GSlots);
  FreeAndNil(GOrig);
  if GSinks <> nil then
  begin
    for Pair in GSinks do
    begin
      try
        Pair.Value.Detach;
      except
      end;
      Pair.Value._Release;
    end;
    FreeAndNil(GSinks);
  end;
  L := GLock;
  GLock := nil;
  L.Free;
end;

initialization
  try
    Install;
  except
    // kurulamadi: ajan sessizce devre disi
  end;

finalization
  Uninstall;

end.
