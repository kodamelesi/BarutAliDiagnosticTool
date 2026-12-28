unit DiagAgent.FireDac;

(* Sends FireDAC queries to the SQL tab of BarutAli Diagnostic Tool.
  Adding it to the application's .dpr file is enough, no other code is needed:

    uses
      {$IFDEF DEBUG} DiagAgent.FireDac, {$ENDIF}

  How it works:
  - FireDAC tracing needs the MonitorBy parameter on each connection. Right
    before a TFDConnection connects, the agent sets an empty MonitorBy to
    Custom. Connections with MonitorBy=FlatFile or Remote are left alone and
    their queries are not captured.
  - FireDAC's single "custom" monitor client is replaced by a subclass that
    passes the events to the agent first. A TFDMoniCustomClientLink in the
    application keeps working; if its Tracing is turned off the agent gets
    nothing either.
  - Queries and parameters come from FireDAC's own tracing events; the duration
    is measured from sending to the server until the first response and does
    not include fetching all rows. No row count is given for SELECT.
  - For pooled connections MonitorBy works if it can be set before the pool's
    first connection; otherwise add MonitorBy=Custom to the connection
    definition.
  This unit is added to the target APPLICATION, not to the IDE package. *)

interface

implementation

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.SyncObjs,
  System.Generics.Collections, System.Diagnostics,
  FireDAC.Stan.Intf, FireDAC.Stan.Factory, FireDAC.Moni.Base,
  FireDAC.Moni.Custom, FireDAC.Comp.Client, DiagAgent.Http;

type
  TPending = class
  public
    Source: string;
    Sql: string;
    Params: TStringBuilder;
    ThreadId: Cardinal;
    Started: Boolean;   // sunucuya gonderildi (ekSQL esStart)
    Finished: Boolean;  // sunucu yanit verdi (ekSQL esEnd)
    Watch: TStopwatch;
    Ms: Double;
    Error: string;
    constructor Create;
    destructor Destroy; override;
  end;

  TFireDacAgent = class
  private
    FLock: TCriticalSection;
    FPending: TObjectDictionary<TObject, TPending>;
    function Find(ASender: TObject): TPending;
    function Take(ASender: TObject): TPending;
    procedure CommandStarted(ASender: TObject; const AArgs: array of const);
    procedure CommandEnded(ASender: TObject; const AArgs: array of const);
    procedure SqlEvent(AStep: TFDMoniEventStep; ASender: TObject;
      const AMsg: string; const AArgs: array of const);
    procedure ParamEvent(ASender: TObject; const AMsg: string);
    procedure ErrorEvent(const AMsg: string; const AArgs: array of const);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Handle(AKind: TFDMoniEventKind; AStep: TFDMoniEventStep;
      ASender: TObject; const AMsg: string; const AArgs: array of const);
  end;

  { FireDAC'in olusturdugu TFDMoniCustomClient nesnesinin sinifi bununla
    degistirilir; bu yuzden ALAN EKLENMEMELIDIR. }
  TDiagMoniClient = class(TFDMoniCustomClient)
  protected
    procedure Notify(AKind: TFDMoniEventKind; AStep: TFDMoniEventStep;
      ASender: TObject; const AMsg: String; const AArgs: array of const); override;
  end;

  { Baglanmadan once MonitorBy'i ayarlar. TFDCustomConnection'in VMT'sine
    DoConnect yerine konur; ALAN EKLENMEMELIDIR. }
  TConnHook = class(TFDCustomConnection)
  protected
    procedure DoConnect; override;
  end;

var
  GAgent: TFireDacAgent = nil;
  GClient: TObject = nil;          // sinifi degistirilen monitor istemcisi
  GClientIntf: IFDMoniClient = nil;
  GPatched: TList<PPointer> = nil; // degistirilen VMT girisleri
  GOrigDoConnect: Pointer = nil;

{ ---------------------------------------------------------------------------- }
{ Yardimcilar                                                                   }
{ ---------------------------------------------------------------------------- }

function VarRecToStr(const V: TVarRec): string;
begin
  case V.VType of
    vtUnicodeString: Result := string(V.VUnicodeString);
    vtWideString: Result := WideString(V.VWideString);
    vtAnsiString: Result := string(AnsiString(V.VAnsiString));
    vtPWideChar: Result := string(V.VPWideChar);
    vtWideChar: Result := V.VWideChar;
    vtChar: Result := string(V.VChar);
    vtInteger: Result := IntToStr(V.VInteger);
    vtInt64: Result := IntToStr(V.VInt64^);
    vtBoolean: Result := BoolToStr(V.VBoolean, True);
  else
    Result := '';
  end;
end;

{ AArgs: ad, deger, ad, deger, ... }
function FindArg(const AArgs: array of const; const AName: string;
  out AValue: TVarRec): Boolean;
var
  I: Integer;
begin
  I := Low(AArgs);
  while I < High(AArgs) do
  begin
    if SameText(VarRecToStr(AArgs[I]), AName) then
    begin
      AValue := AArgs[I + 1];
      Exit(True);
    end;
    Inc(I, 2);
  end;
  Result := False;
end;

function ArgInt(const AArgs: array of const; const AName: string): Int64;
var
  V: TVarRec;
begin
  Result := -1;
  if FindArg(AArgs, AName, V) then
    case V.VType of
      vtInteger: Result := V.VInteger;
      vtInt64: Result := V.VInt64^;
    end;
end;

{ Komutun sahibi olan bilesen: 'DataModule1.qryCustomer'. FireDAC adlari
  'Rol: Ad' bicimindedir; adi olmayan ic nesneler 'TSinif($1234ABCD)' olur,
  bunlar atlanir. Ilk rol (Update, Insert...) parantez icinde eklenir:
  Post ile calisan guncelleme 'CUSTOMER (Update)' gibi gorunur. }
function SourceName(ASender: TObject): string;
var
  Obj: IFDStanObject;
  Name, Role, FirstRole: string;
  Names: TArray<string>;
  P, Level: Integer;
begin
  Result := 'FireDAC';
  if not Supports(ASender, IFDStanObject, Obj) then
    Exit;
  FirstRole := '';
  Names := nil;
  Level := 0;
  while (Obj <> nil) and (Level < 8) do
  begin
    Name := Obj.Name;
    Role := '';
    P := Pos(': ', Name);
    if P > 0 then
    begin
      Role := Copy(Name, 1, P - 1);
      Delete(Name, 1, P + 1);
    end;
    if (Level = 0) and (Role <> '') then
      FirstRole := Role;
    if (Name <> '') and (Pos('($', Name) = 0) then
      Names := [Name] + Names
    else if (Level > 0) and (Role <> '') then
      Names := [Role] + Names; // tablo adapter'i: rolu tablo adidir
    Obj := Obj.Parent;
    Inc(Level);
  end;
  if Length(Names) > 2 then
    Names := Copy(Names, Length(Names) - 2, 2);
  if Length(Names) > 0 then
    Result := string.Join('.', Names);
  if FirstRole <> '' then
    Result := Result + ' (' + FirstRole + ')';
end;

{ 'VAR ID IN = 5' -> 'ID=5' }
function ParamLine(const AMsg: string): string;
var
  P, Sp: Integer;
  Name: string;
begin
  Result := AMsg;
  if Result.StartsWith('VAR ') then
    Delete(Result, 1, 4);
  P := Pos(' = ', Result);
  if P = 0 then
    Exit;
  Name := Copy(Result, 1, P - 1);
  Sp := LastDelimiter(' ', Name);
  if Sp > 0 then
    Name := Copy(Name, 1, Sp - 1); // IN / OUT / INOUT
  Result := Name + '=' + Copy(Result, P + 3, MaxInt);
end;

procedure Log(P: TPending; AMs: Double; ARows: Int64);
begin
  if ARows > MaxInt then
    ARows := MaxInt;
  DiagLogSql(P.Source, P.Sql, P.Params.ToString.TrimRight, AMs, ARows, P.Error);
end;

{ ---------------------------------------------------------------------------- }
{ TPending                                                                      }
{ ---------------------------------------------------------------------------- }

constructor TPending.Create;
begin
  inherited Create;
  Params := TStringBuilder.Create;
  ThreadId := GetCurrentThreadId;
  Ms := -1;
end;

destructor TPending.Destroy;
begin
  Params.Free;
  inherited;
end;

{ ---------------------------------------------------------------------------- }
{ TFireDacAgent                                                                 }
{ ---------------------------------------------------------------------------- }

constructor TFireDacAgent.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FPending := TObjectDictionary<TObject, TPending>.Create([doOwnsValues]);
end;

destructor TFireDacAgent.Destroy;
begin
  FPending.Free;
  FLock.Free;
  inherited;
end;

function TFireDacAgent.Find(ASender: TObject): TPending;
begin
  if not FPending.TryGetValue(ASender, Result) then
    Result := nil;
end;

function TFireDacAgent.Take(ASender: TObject): TPending;
var
  Pair: TPair<TObject, TPending>;
begin
  Result := nil;
  FLock.Enter;
  try
    if FPending.ContainsKey(ASender) then
    begin
      Pair := FPending.ExtractPair(ASender);
      Result := Pair.Value;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TFireDacAgent.Handle(AKind: TFDMoniEventKind;
  AStep: TFDMoniEventStep; ASender: TObject; const AMsg: string;
  const AArgs: array of const);
begin
  case AKind of
    ekCmdExecute:
      if (AMsg = 'Execute') or (AMsg = 'Open') then
        case AStep of
          esStart:
            if DiagAgentActive then
              CommandStarted(ASender, AArgs);
          esEnd:
            CommandEnded(ASender, AArgs);
        end;
    ekSQL:
      SqlEvent(AStep, ASender, AMsg, AArgs);
    ekSQLVarIn:
      if AStep = esProgress then
        ParamEvent(ASender, AMsg);
    ekError:
      if AStep = esProgress then
        ErrorEvent(AMsg, AArgs);
  end;
end;

procedure TFireDacAgent.CommandStarted(ASender: TObject;
  const AArgs: array of const);
var
  P: TPending;
  V: TVarRec;
begin
  P := Take(ASender);
  if P <> nil then
  try
    // onceki calismanin bitis olayi gelmemis: suresiz yaz
    if P.Started then
      Log(P, -1, -1);
  finally
    P.Free;
  end;

  P := TPending.Create;
  P.Source := SourceName(ASender);
  if FindArg(AArgs, 'Command', V) then
    P.Sql := Trim(VarRecToStr(V));
  FLock.Enter;
  try
    FPending.AddOrSetValue(ASender, P);
  finally
    FLock.Leave;
  end;
end;

procedure TFireDacAgent.SqlEvent(AStep: TFDMoniEventStep; ASender: TObject;
  const AMsg: string; const AArgs: array of const);
var
  P: TPending;
begin
  FLock.Enter;
  try
    P := Find(ASender);
    if P = nil then
      Exit;
    case AStep of
      esStart:
        begin
          P.Started := True;
          P.Watch := TStopwatch.StartNew;
        end;
      esProgress:
        // ilk arguman False ise FireDAC'in kendi metadata sorgusudur
        if (Length(AArgs) > 0) and (AArgs[0].VType = vtBoolean) and
           not AArgs[0].VBoolean then
          FPending.Remove(ASender)
        else if P.Sql = '' then
          P.Sql := Trim(AMsg);
      esEnd:
        if P.Started and not P.Finished then
        begin
          P.Finished := True;
          P.Ms := P.Watch.Elapsed.TotalMilliseconds;
        end;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TFireDacAgent.ParamEvent(ASender: TObject; const AMsg: string);
var
  P: TPending;
begin
  FLock.Enter;
  try
    P := Find(ASender);
    if P <> nil then
      P.Params.AppendLine(ParamLine(AMsg));
  finally
    FLock.Leave;
  end;
end;

procedure TFireDacAgent.CommandEnded(ASender: TObject;
  const AArgs: array of const);
var
  P: TPending;
  Rows: Int64;
begin
  P := Take(ASender);
  if P = nil then
    Exit;
  try
    if not P.Started then
      Exit; // sonraki sonuc kumesi; sunucuya yeni sorgu gitmedi
    if not P.Finished then
      P.Ms := P.Watch.Elapsed.TotalMilliseconds;
    Rows := ArgInt(AArgs, 'RowsAffected'); // Open'da yok: -1
    Log(P, P.Ms, Rows);
  finally
    P.Free;
  end;
end;

{ Hata olayini surucu katmani gonderir, komutu bildirmez; ayni thread'de en son
  baslayan sorguya yazilir }
procedure TFireDacAgent.ErrorEvent(const AMsg: string;
  const AArgs: array of const);
var
  Pair: TPair<TObject, TPending>;
  P: TPending;
  V: TVarRec;
  State: string;
begin
  // ODBC bilgi mesajlari da (PRINT, "Changed database context") bu olayla
  // gelir; SQLSTATE 00 / 01 hata degildir
  if FindArg(AArgs, 'SQLState', V) then
  begin
    State := VarRecToStr(V);
    if State.StartsWith('00') or State.StartsWith('01') then
      Exit;
  end;
  if AMsg = '' then
    Exit;

  P := nil;
  FLock.Enter;
  try
    for Pair in FPending do
      if (Pair.Value.ThreadId = GetCurrentThreadId) and Pair.Value.Started and
         ((P = nil) or (Pair.Value.Watch.ElapsedTicks < P.Watch.ElapsedTicks)) then
        P := Pair.Value;
    if P <> nil then
    begin
      if P.Error = '' then
        P.Error := AMsg
      else if Pos(AMsg, P.Error) = 0 then
        P.Error := P.Error + sLineBreak + AMsg;
    end;
  finally
    FLock.Leave;
  end;
  if (P = nil) and DiagAgentActive then
    DiagLogSql('FireDAC', '(error outside a query)', '', -1, -1, AMsg);
end;

{ ---------------------------------------------------------------------------- }
{ TDiagMoniClient                                                               }
{ ---------------------------------------------------------------------------- }

procedure TDiagMoniClient.Notify(AKind: TFDMoniEventKind;
  AStep: TFDMoniEventStep; ASender: TObject; const AMsg: String;
  const AArgs: array of const);
begin
  if GAgent <> nil then
    try
      GAgent.Handle(AKind, AStep, ASender, AMsg, AArgs);
    except
      // tanilama kodu uygulamayi asla dusurmemeli
    end;
  // metne cevirmek pahali: yalniz uygulamanin kendi izleyicisi varsa
  if GetOutputHandler <> nil then
    inherited;
end;

{ ---------------------------------------------------------------------------- }
{ TConnHook                                                                     }
{ ---------------------------------------------------------------------------- }

procedure TConnHook.DoConnect;
var
  Def: IFDStanConnectionDef;
begin
  try
    if not Connected and (Params.MonitorBy = mbNone) then
    begin
      Params.MonitorBy := mbCustom;
      // havuzlu baglanti ust tanimi kullanir
      if Params.Pooled then
      begin
        Def := ResultConnectionDef.ParentDefinition as IFDStanConnectionDef;
        if (Def <> nil) and (Def.Params.MonitorBy = mbNone) then
          Def.Params.MonitorBy := mbCustom;
      end;
    end;
  except
    // tanilama kodu uygulamayi asla dusurmemeli
  end;
  inherited DoConnect; // TFDCustomConnection.DoConnect
end;

{ ---------------------------------------------------------------------------- }
{ Kurulum                                                                       }
{ ---------------------------------------------------------------------------- }

{ TCustomConnection.DoConnect'in VMT'deki yeri }
function DoConnectOffset: NativeInt;
asm
{$IFDEF CPUX64}
  MOV RAX, VMTOFFSET TConnHook.DoConnect
{$ELSE}
  MOV EAX, VMTOFFSET TConnHook.DoConnect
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

procedure PatchClass(AClass: TClass);
var
  Slot: PPointer;
begin
  Slot := PPointer(PByte(AClass) + DoConnectOffset);
  if Slot^ <> GOrigDoConnect then
    Exit; // sinif DoConnect'i kendisi eziyor; dokunma
  WriteSlot(Slot, @TConnHook.DoConnect);
  GPatched.Add(Slot);
end;

procedure Install;
var
  Intf: IFDMoniCustomClient;
  Obj: TObject;
begin
  // monitor istemcisi: FireDAC'ta tekildir, butun baglantilar paylasir
  FDCreateInterface(IFDMoniCustomClient, Intf);
  Obj := Intf as TObject;
  if Obj.ClassType <> TFDMoniCustomClient then
    Exit; // baska bir surum ya da baska bir ajan; dokunma
  if TDiagMoniClient.InstanceSize <> TFDMoniCustomClient.InstanceSize then
    Exit;
  GAgent := TFireDacAgent.Create;
  PPointer(Obj)^ := Pointer(TDiagMoniClient);
  GClient := Obj;
  GClientIntf := Intf;
  Intf.EventKinds := Intf.EventKinds + [ekCmdExecute, ekSQL, ekSQLVarIn, ekError];
  Intf.Tracing := True;

  GPatched := TList<PPointer>.Create;
  GOrigDoConnect := PPointer(PByte(TFDCustomConnection) + DoConnectOffset)^;
  PatchClass(TFDCustomConnection);
  PatchClass(TFDConnection);
end;

procedure Uninstall;
var
  Slot: PPointer;
begin
  if GPatched <> nil then
  begin
    for Slot in GPatched do
      WriteSlot(Slot, GOrigDoConnect);
    FreeAndNil(GPatched);
  end;
  if GClient <> nil then
  begin
    // FireDAC nesneyi kendi finalization'inda serbest birakir
    PPointer(GClient)^ := Pointer(TFDMoniCustomClient);
    GClient := nil;
  end;
  GClientIntf := nil;
  FreeAndNil(GAgent);
end;

initialization
  try
    Install;
  except
    // FireDAC izlemesi derlenmemis ya da kurulamadi: ajan sessizce devre disi
  end;

finalization
  Uninstall;

end.
