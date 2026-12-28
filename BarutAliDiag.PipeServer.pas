unit BarutAliDiag.PipeServer;

{ Named pipe sunucusu: DiagAgent'lardan gelen JSON satirlarini dinler ve ana
  thread'e iletir. Ayni anda birden cok istemci baglanabilir (uygulama + yerel API).
  Pipe adi: \\.\pipe\BarutAliDiagTool, panel acikken var olur. Iki IDE aciksa pipe'in
  sahibi paneli once acandir; o kapaninca digeri devralir. }

interface

uses
  System.Classes, System.SysUtils;

const
  DIAG_PIPE_NAME = '\\.\pipe\BarutAliDiagTool';

type
  TDiagPipeServer = class
  private
    FThread: TThread;
  public
    { AOnLine ana thread'de (TThread.Queue ile) cagirilir; Destroy'dan sonra
      cagrilmaz. }
    constructor Create(const AOnLine: TProc<string>);
    destructor Destroy; override;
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
    procedure EmitLine(const ALine: string);
  protected
    procedure Execute; override;
  public
    constructor Create(APipe: THandle; AQueueOwner: TThread;
      const AOnLine: TProc<string>);
  end;

  { Yeni istemcileri kabul eder }
  TPipeListenerThread = class(TThread)
  private
    FOnLine: TProc<string>;
    FClients: TObjectList<TPipeClientThread>;
    function NewPipe(AFirst: Boolean): THandle;
    procedure DropFinished;
  protected
    procedure Execute; override;
  public
    constructor Create(const AOnLine: TProc<string>);
    destructor Destroy; override;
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
  const AOnLine: TProc<string>);
begin
  FPipe := APipe;
  FQueueOwner := AQueueOwner;
  FOnLine := AOnLine;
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

constructor TPipeListenerThread.Create(const AOnLine: TProc<string>);
begin
  FOnLine := AOnLine;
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
  Result := CreateNamedPipe(DIAG_PIPE_NAME, Mode,
    PIPE_TYPE_BYTE or PIPE_READMODE_BYTE or PIPE_WAIT or
    PIPE_REJECT_REMOTE_CLIENTS, PIPE_UNLIMITED_INSTANCES, 65536, 65536, 0, nil);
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
      FClients.Add(TPipeClientThread.Create(Connected, Self, FOnLine));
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
  FThread := TPipeListenerThread.Create(AOnLine);
end;

destructor TDiagPipeServer.Destroy;
begin
  if FThread <> nil then
  begin
    StopThread(FThread);
    TThread.RemoveQueuedEvents(FThread);
    FThread.Free;
  end;
  inherited;
end;

end.
