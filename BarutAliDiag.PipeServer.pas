unit BarutAliDiag.PipeServer;

{ Named pipe sunucusu: DiagAgent'lardan gelen JSON satirlarini dinler ve ana
  thread'e iletir. Ayni anda birden cok istemci baglanabilir (uygulama + yerel API).
  Pipe adi: \\.\pipe\BarutAliDiagTool, panel acikken var olur. Iki IDE aciksa pipe'in
  sahibi paneli once acandir; o kapaninca digeri devralir. Izlenen surec icin
  ayrica <ad>-<PID> acilir (Watch): guncel ajan once onu dener, boylece iki IDE
  acikken her programin kayitlari kendisini debug eden IDE'ye gelir. }

interface

uses
  System.Classes, System.SysUtils;

const
  DIAG_PIPE_NAME = '\\.\pipe\BarutAliDiagTool';

type
  TDiagPipeServer = class
  private
    FThread: TThread;     // ortak ad
    FOwnThread: TThread;  // izlenen surece ozel ad
    FQueryThread: TThread; // sorgu kanali
    FOwnPid: Cardinal;
    FOnLine: TProc<string>;
  public
    { AOnLine ana thread'de (TThread.Queue ile) cagirilir; Destroy'dan sonra
      cagrilmaz. }
    constructor Create(const AOnLine: TProc<string>);
    destructor Destroy; override;
    { Izlenen surecin ajani icin ayri bir pipe acar: <ad>-<PID>. Iki IDE acikken
      her programin kayitlari kendisini debug eden IDE'ye gelir. 0: kapat. }
    procedure Watch(APid: Cardinal);
    { Sorgu kanalini acar: <ad>Query-<bu IDE'nin PID'i>. Istemci (MCP sunucusu)
      her satirda bir JSON soru yollar, AOnRequest'in dondurdugu satiri okur.
      AOnRequest ana thread'de cagirilir. }
    procedure Serve(const AOnRequest: TFunc<string, string>);
    { Ortak ad baska bir IDE'de mi }
    function SharedElsewhere: Boolean;
  end;

implementation

uses
  Winapi.Windows, System.Generics.Collections;

const
  PIPE_REJECT_REMOTE_CLIENTS = $00000008; // Winapi.Windows'ta yok

type
  { Tek istemcinin satirlarini okur }
  TPipeClientThread = class(TThread)
  private
    FPipe: THandle;
    FQueueOwner: TThread;
    FOnLine: TProc<string>;
    FOnRequest: TFunc<string, string>;
    procedure EmitLine(const ALine: string);
    procedure Answer(const ALine: string);
  protected
    procedure Execute; override;
  public
    constructor Create(APipe: THandle; AQueueOwner: TThread;
      const AOnLine: TProc<string>; const AOnRequest: TFunc<string, string>);
  end;

  { Yeni istemcileri kabul eder }
  TPipeListenerThread = class(TThread)
  private
    FOnLine: TProc<string>;
    FClients: TObjectList<TPipeClientThread>;
    FName: string;
    FOnRequest: TFunc<string, string>;
    FBlocked: Boolean; // ad baska bir IDE'de
    function NewPipe(AFirst: Boolean): THandle;
    procedure DropFinished;
  protected
    procedure Execute; override;
  public
    { AOnRequest verilirse her satir bir sorudur ve yaniti ayni pipe'a yazilir }
    constructor Create(const AName: string; const AOnLine: TProc<string>;
      const AOnRequest: TFunc<string, string> = nil);
    destructor Destroy; override;
    property Blocked: Boolean read FBlocked;
  end;

  { Sorunun yaniti ana thread'de uretilir. Soran thread beklerken durdurulursa
    kuyruktaki is sonradan calisabilir; ikisi de bu nesneyi tutar. }
  IPipeAnswer = interface
    procedure Put(const AText: string);
    function Wait(AMs: Cardinal): Boolean;
    function Text: string;
  end;

  TPipeAnswer = class(TInterfacedObject, IPipeAnswer)
  private
    FDone: THandle;
    FText: string;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Put(const AText: string);
    function Wait(AMs: Cardinal): Boolean;
    function Text: string;
  end;

constructor TPipeAnswer.Create;
begin
  inherited;
  FDone := CreateEvent(nil, True, False, nil);
end;

destructor TPipeAnswer.Destroy;
begin
  CloseHandle(FDone);
  inherited;
end;

procedure TPipeAnswer.Put(const AText: string);
begin
  FText := AText;
  SetEvent(FDone);
end;

function TPipeAnswer.Wait(AMs: Cardinal): Boolean;
begin
  Result := WaitForSingleObject(FDone, AMs) = WAIT_OBJECT_0;
end;

function TPipeAnswer.Text: string;
begin
  Result := FText;
end;

function ConvertStringSecurityDescriptorToSecurityDescriptorW(AText: PWideChar;
  ARevision: DWORD; var ADescriptor: Pointer; ASize: PULONG): BOOL; stdcall;
  external advapi32;
function ConvertSidToStringSidW(ASid: PSID; var AText: PWideChar): BOOL; stdcall;
  external advapi32;

var
  GSecurity: TSecurityAttributes;
  GSecurityReady: Boolean;

{ Pipe'in izinleri: SYSTEM, yoneticiler ve oturumu acan kullanici. Varsayilan
  izinlerde, IDE yonetici olarak calisirken ayni kullanicinin yetkisiz surecleri
  (IDE disindan baslatilan program, yerel API) pipe'a yazamaz. Alinamazsa nil:
  varsayilan izinler. }
function PipeSecurity: PSecurityAttributes;
type
  PTokenUser = ^TTokenUser;
  TTokenUser = record
    User: TSidAndAttributes;
  end;
var
  Token: THandle;
  Buf: TBytes;
  Len: DWORD;
  SidText: PWideChar;
  Sddl: string;
  Descriptor: Pointer;
begin
  Result := nil;
  if not GSecurityReady then
  begin
    GSecurityReady := True;
    if OpenProcessToken(GetCurrentProcess, TOKEN_QUERY, Token) then
      try
        Len := 0;
        GetTokenInformation(Token, TokenUser, nil, 0, Len);
        SetLength(Buf, Len);
        if (Len > 0) and GetTokenInformation(Token, TokenUser, @Buf[0], Len, Len) and
           ConvertSidToStringSidW(PTokenUser(@Buf[0]).User.Sid, SidText) then
        begin
          Sddl := 'D:(A;;GA;;;SY)(A;;GA;;;BA)(A;;GA;;;' + SidText + ')';
          LocalFree(HLOCAL(SidText));
          Descriptor := nil;
          if ConvertStringSecurityDescriptorToSecurityDescriptorW(PWideChar(Sddl), 1,
            Descriptor, nil) then
          begin
            GSecurity.nLength := SizeOf(GSecurity);
            GSecurity.lpSecurityDescriptor := Descriptor; // surec boyunca kalir
            GSecurity.bInheritHandle := False;
          end;
        end;
      finally
        CloseHandle(Token);
      end;
  end;
  if GSecurity.lpSecurityDescriptor <> nil then
    Result := @GSecurity;
end;

{ Thread'i durdurur. Iptal, thread tam okumaya girerken kacabilecegi icin
  bitene kadar yinelenir. }
procedure StopThread(AThread: TThread);
begin
  AThread.Terminate;
  repeat
    CancelSynchronousIo(AThread.Handle);
  until WaitForSingleObject(AThread.Handle, 20) <> WAIT_TIMEOUT;
end;

{ TPipeClientThread }

constructor TPipeClientThread.Create(APipe: THandle; AQueueOwner: TThread;
  const AOnLine: TProc<string>; const AOnRequest: TFunc<string, string>);
begin
  FPipe := APipe;
  FQueueOwner := AQueueOwner;
  FOnLine := AOnLine;
  FOnRequest := AOnRequest;
  inherited Create(False);
end;

procedure TPipeClientThread.EmitLine(const ALine: string);
var
  Line: string;
  OnLine: TProc<string>;
begin
  if Terminated then
    Exit;
  Line := ALine;
  OnLine := FOnLine;
  // sahip olarak dinleyici verilir: istemci kapansa da satirlari kaybolmaz
  TThread.Queue(FQueueOwner,
    procedure
    begin
      OnLine(Line);
    end);
end;

{ Soruyu ana thread'e verir, yaniti bekleyip pipe'a yazar }
procedure TPipeClientThread.Answer(const ALine: string);
var
  Reply: IPipeAnswer;
  OnRequest: TFunc<string, string>;
  Line: string;
  Data: TBytes;
  Written: DWORD;
begin
  Reply := TPipeAnswer.Create;
  OnRequest := FOnRequest;
  Line := ALine;
  TThread.Queue(FQueueOwner,
    procedure
    begin
      Reply.Put(OnRequest(Line));
    end);
  while not Reply.Wait(100) do
    if Terminated then
      Exit;
  Data := TEncoding.UTF8.GetBytes(Reply.Text + #10);
  WriteFile(FPipe, Data[0], Length(Data), Written, nil);
end;

procedure TPipeClientThread.Execute;
var
  Buf: array[0..8191] of Byte;
  BytesRead: DWORD;
  Acc: TBytes;
  i, LineStart: Integer;
begin
  try
    SetLength(Acc, 0);
    while not Terminated and
          ReadFile(FPipe, Buf, SizeOf(Buf), BytesRead, nil) and
          (BytesRead > 0) do
    begin
      LineStart := Length(Acc);
      SetLength(Acc, LineStart + Integer(BytesRead));
      Move(Buf, Acc[LineStart], BytesRead);

      // \n ile biten tam satirlari ayikla
      LineStart := 0;
      for i := 0 to High(Acc) do
        if Acc[i] = 10 then
        begin
          if i > LineStart then
            if Assigned(FOnRequest) then
              Answer(TEncoding.UTF8.GetString(Acc, LineStart, i - LineStart))
            else
              EmitLine(TEncoding.UTF8.GetString(Acc, LineStart, i - LineStart));
          LineStart := i + 1;
        end;
      if LineStart > 0 then
        Acc := Copy(Acc, LineStart, Length(Acc) - LineStart);
      // asiri buyume korumasi (bozuk istemciye karsi)
      if Length(Acc) > 4 * 1024 * 1024 then
        SetLength(Acc, 0);
    end;
  finally
    DisconnectNamedPipe(FPipe);
    CloseHandle(FPipe);
  end;
end;

{ TPipeListenerThread }

constructor TPipeListenerThread.Create(const AName: string;
  const AOnLine: TProc<string>; const AOnRequest: TFunc<string, string>);
begin
  FName := AName;
  FOnLine := AOnLine;
  FOnRequest := AOnRequest;
  FClients := TObjectList<TPipeClientThread>.Create(True);
  inherited Create(False);
end;

destructor TPipeListenerThread.Destroy;
begin
  inherited;
  FClients.Free;
end;

function TPipeListenerThread.NewPipe(AFirst: Boolean): THandle;
var
  Mode: DWORD;
begin
  // Node.js tek yonlu pipe'i ilk satirdan sonra kapatir; buradan hic yazilmaz
  Mode := PIPE_ACCESS_DUPLEX;
  if AFirst then
    Mode := Mode or FILE_FLAG_FIRST_PIPE_INSTANCE;
  Result := CreateNamedPipe(PChar(FName), Mode,
    PIPE_TYPE_BYTE or PIPE_READMODE_BYTE or PIPE_WAIT or
    PIPE_REJECT_REMOTE_CLIENTS, PIPE_UNLIMITED_INSTANCES, 65536, 65536, 0,
    PipeSecurity);
end;

procedure TPipeListenerThread.DropFinished;
var
  i: Integer;
begin
  for i := FClients.Count - 1 downto 0 do
    if FClients[i].Finished then
      FClients.Delete(i);
end;

procedure TPipeListenerThread.Execute;
var
  Pipe, Connected: THandle;
  i: Integer;
begin
  Pipe := INVALID_HANDLE_VALUE;
  while not Terminated do
  begin
    if Pipe = INVALID_HANDLE_VALUE then
      Pipe := NewPipe(True);
    FBlocked := Pipe = INVALID_HANDLE_VALUE;
    if Pipe = INVALID_HANDLE_VALUE then
    begin
      // ad baska bir IDE'de; o kapaninca devral
      for i := 1 to 20 do
        if not Terminated then
          Sleep(50);
      Continue;
    end;

    if ConnectNamedPipe(Pipe, nil) or (GetLastError = ERROR_PIPE_CONNECTED) then
    begin
      Connected := Pipe;
      Pipe := NewPipe(False); // ad bosta kalmasin diye istemciden once
      DropFinished;
      FClients.Add(TPipeClientThread.Create(Connected, Self, FOnLine, FOnRequest));
    end
    else
    begin
      CloseHandle(Pipe);
      Pipe := INVALID_HANDLE_VALUE;
    end;
  end;
  if Pipe <> INVALID_HANDLE_VALUE then
    CloseHandle(Pipe);
  for i := 0 to FClients.Count - 1 do
    StopThread(FClients[i]);
end;

{ TDiagPipeServer }

constructor TDiagPipeServer.Create(const AOnLine: TProc<string>);
begin
  inherited Create;
  FOnLine := AOnLine;
  FThread := TPipeListenerThread.Create(DIAG_PIPE_NAME, AOnLine);
end;

procedure TDiagPipeServer.Watch(APid: Cardinal);
begin
  if APid = FOwnPid then
    Exit;
  if FOwnThread <> nil then
  begin
    StopThread(FOwnThread);
    TThread.RemoveQueuedEvents(FOwnThread);
    FreeAndNil(FOwnThread);
  end;
  FOwnPid := APid;
  if APid <> 0 then
    FOwnThread := TPipeListenerThread.Create(Format('%s-%d', [DIAG_PIPE_NAME, APid]),
      FOnLine);
end;

procedure TDiagPipeServer.Serve(const AOnRequest: TFunc<string, string>);
begin
  if FQueryThread = nil then
    FQueryThread := TPipeListenerThread.Create(
      Format('%sQuery-%d', [DIAG_PIPE_NAME, GetCurrentProcessId]), nil, AOnRequest);
end;

function TDiagPipeServer.SharedElsewhere: Boolean;
begin
  Result := (FThread <> nil) and TPipeListenerThread(FThread).Blocked;
end;

destructor TDiagPipeServer.Destroy;
begin
  if FQueryThread <> nil then
  begin
    StopThread(FQueryThread);
    TThread.RemoveQueuedEvents(FQueryThread);
    FQueryThread.Free;
  end;
  if FOwnThread <> nil then
  begin
    StopThread(FOwnThread);
    TThread.RemoveQueuedEvents(FOwnThread);
    FOwnThread.Free;
  end;
  if FThread <> nil then
  begin
    StopThread(FThread);
    TThread.RemoveQueuedEvents(FThread);
    FThread.Free;
  end;
  inherited;
end;

end.
