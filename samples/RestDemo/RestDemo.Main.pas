unit RestDemo.Main;

{ BarutAli Diagnostic Tool sample: HTTP requests on the Backend tab.

  The program starts its own small test API (Indy, 127.0.0.1 only, on a free
  port), so no server has to be installed. Requests are sent with TRESTClient
  through DiagExecute (DiagAgent.Rest) instead of TRESTRequest.Execute; the
  Backend tab shows each one with its duration, status, request and response.
  Run it with F9 while the panel is open and press the buttons:
  - Log in: a POST with a password; the response has a token. Both appear as
    *** on the Backend tab.
  - Get customers: a fast GET with the token in the Authorization header.
  - Slow report: the API takes 1.5 s; the request runs on the main thread,
    so the panel also marks a freeze while it waits.
  - Not found / Server error: 404 and 500 answers.
  - Connection refused: a port where nothing listens; the request fails with
    an exception.
  - Slow report in the background: DiagExecuteAsync, the UI stays responsive. }

interface

uses
  System.SysUtils, System.Classes, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls,
  Vcl.ExtCtrls, REST.Client, REST.Types, IdContext, IdCustomHTTPServer,
  IdHTTPServer, DiagAgent.Rest;

type
  TMainForm = class(TForm)
  private
    FButtons: TPanel;
    FLog: TListBox;
    FServer: TIdHTTPServer;
    FBaseUrl: string;
    FToken: string;
    FAsyncClient: TRESTClient;
    FAsyncRequest: TRESTRequest;
    FAsyncResponse: TRESTResponse;
    FAsyncButton: TButton;
    function AddButton(const ACaption: string; AOnClick: TNotifyEvent): TButton;
    procedure Log(const AText: string);
    procedure StartServer;
    procedure ServerCommand(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo;
      AResponseInfo: TIdHTTPResponseInfo);
    procedure ServerParseAuthentication(AContext: TIdContext; const AAuthType, AAuthData: string;
      var VUsername, VPassword: string; var VHandled: Boolean);
    procedure Send(const ABaseUrl, AResource: string; AMethod: TRESTRequestMethod;
      const ABody: string = '');
    procedure LoginClick(Sender: TObject);
    procedure CustomersClick(Sender: TObject);
    procedure SlowReportClick(Sender: TObject);
    procedure NotFoundClick(Sender: TObject);
    procedure ServerErrorClick(Sender: TObject);
    procedure RefusedClick(Sender: TObject);
    procedure AsyncReportClick(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  MainForm: TMainForm;

implementation

uses
  System.JSON, IdSocketHandle;

constructor TMainForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Caption := 'REST demo - BarutAli Diagnostic Tool sample';
  ClientWidth := 720;
  ClientHeight := 440;
  Position := poScreenCenter;

  FButtons := TPanel.Create(Self);
  FButtons.Parent := Self;
  FButtons.Align := alLeft;
  FButtons.Width := 250;
  FButtons.BevelOuter := bvNone;
  FButtons.Padding.SetBounds(8, 8, 8, 8);

  FLog := TListBox.Create(Self);
  FLog.Parent := Self;
  FLog.Align := alClient;

  FAsyncButton := AddButton('Slow report in the background', AsyncReportClick);
  AddButton('Connection refused', RefusedClick);
  AddButton('Server error (500)', ServerErrorClick);
  AddButton('Not found (404)', NotFoundClick);
  AddButton('Slow report (1.5 s, freezes)', SlowReportClick);
  AddButton('Get customers', CustomersClick);
  AddButton('Log in', LoginClick);

  StartServer;

  FAsyncClient := TRESTClient.Create(FBaseUrl);
  FAsyncResponse := TRESTResponse.Create(nil);
  FAsyncRequest := TRESTRequest.Create(nil);
  FAsyncRequest.Client := FAsyncClient;
  FAsyncRequest.Response := FAsyncResponse;
  FAsyncRequest.Resource := 'api/reports/sales';

  Log('Start debugging with F9 and open Tools > BarutAli Diagnostic Tool.');
end;

destructor TMainForm.Destroy;
begin
  FAsyncRequest.Free;
  FAsyncResponse.Free;
  FAsyncClient.Free;
  FServer.Active := False;
  FServer.Free;
  inherited;
end;

function TMainForm.AddButton(const ACaption: string; AOnClick: TNotifyEvent): TButton;
begin
  Result := TButton.Create(Self);
  Result.Parent := FButtons;
  Result.Align := alTop;
  Result.Height := 34;
  Result.AlignWithMargins := True;
  Result.Caption := ACaption;
  Result.OnClick := AOnClick;
end;

procedure TMainForm.Log(const AText: string);
begin
  FLog.Items.Insert(0, FormatDateTime('hh:nn:ss  ', Now) + AText);
end;

{ Test API }

procedure TMainForm.StartServer;
var
  Binding: TIdSocketHandle;
begin
  FServer := TIdHTTPServer.Create(nil);
  Binding := FServer.Bindings.Add;
  Binding.IP := '127.0.0.1';
  Binding.Port := 0; // any free port
  FServer.OnCommandGet := ServerCommand;
  FServer.OnParseAuthentication := ServerParseAuthentication;
  FServer.Active := True;
  FBaseUrl := Format('http://127.0.0.1:%d', [FServer.Bindings[0].Port]);
  Log('Test API listening on ' + FBaseUrl);
end;

{ Indy itself only knows Basic authentication and answers 401 to anything
  else; the test API accepts the Bearer token without checking it }
procedure TMainForm.ServerParseAuthentication(AContext: TIdContext; const AAuthType,
  AAuthData: string; var VUsername, VPassword: string; var VHandled: Boolean);
begin
  VHandled := True;
end;

{ Runs on Indy's own threads, so the delays do not block the form }
procedure TMainForm.ServerCommand(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo;
  AResponseInfo: TIdHTTPResponseInfo);
var
  Doc: string;
begin
  Doc := ARequestInfo.Document;
  AResponseInfo.ContentType := 'application/json';
  AResponseInfo.CharSet := 'utf-8';
  if Doc = '/api/login' then
  begin
    Sleep(120);
    AResponseInfo.ContentText := '{"token":"eyJhbGciOiJIUzI1NiJ9.ZGVtbw.c2lnbmF0dXJl","expiresIn":3600}';
  end
  else if Doc = '/api/customers' then
  begin
    Sleep(60);
    AResponseInfo.ContentText := '[{"id":1,"name":"Customer 1","city":"Lisbon"},' +
      '{"id":2,"name":"Customer 2","city":"Oslo"}]';
  end
  else if Doc = '/api/reports/sales' then
  begin
    Sleep(1500);
    AResponseInfo.ContentText := '{"month":"2026-12","total":48210.75,"orders":312}';
  end
  else if Doc = '/api/sync' then
  begin
    Sleep(200);
    AResponseInfo.ResponseNo := 500;
    AResponseInfo.ContentText := '{"error":"Sync queue is not available"}';
  end
  else
  begin
    Sleep(30);
    AResponseInfo.ResponseNo := 404;
    AResponseInfo.ContentText := '{"error":"Not found"}';
  end;
end;

{ Client side }

procedure TMainForm.Send(const ABaseUrl, AResource: string; AMethod: TRESTRequestMethod;
  const ABody: string);
var
  Client: TRESTClient;
  Request: TRESTRequest;
  Response: TRESTResponse;
begin
  Client := TRESTClient.Create(ABaseUrl);
  Request := TRESTRequest.Create(nil);
  Response := TRESTResponse.Create(nil);
  try
    Client.RaiseExceptionOn500 := False;
    Request.Client := Client;
    Request.Response := Response;
    Request.Method := AMethod;
    Request.Resource := AResource;
    if FToken <> '' then
      Request.AddParameter('Authorization', 'Bearer ' + FToken, pkHTTPHEADER, [poDoNotEncode]);
    if ABody <> '' then
      Request.AddBody(ABody, ctAPPLICATION_JSON);
    try
      DiagExecute(Request); // instead of Request.Execute
      Log(Format('%s %s -> %d', [RESTRequestMethodToString(AMethod), AResource, Response.StatusCode]));
      if (AResource = 'api/login') and (Response.StatusCode = 200) then
        FToken := Response.JSONValue.GetValue<string>('token');
    except
      on E: Exception do
        Log(Format('%s %s failed: %s', [RESTRequestMethodToString(AMethod), AResource, E.Message]));
    end;
  finally
    Response.Free;
    Request.Free;
    Client.Free;
  end;
end;

procedure TMainForm.LoginClick(Sender: TObject);
begin
  FToken := '';
  Send(FBaseUrl, 'api/login', rmPOST, '{"user":"demo","password":"Secret-123"}');
end;

procedure TMainForm.CustomersClick(Sender: TObject);
begin
  Send(FBaseUrl, 'api/customers', rmGET);
end;

procedure TMainForm.SlowReportClick(Sender: TObject);
begin
  Send(FBaseUrl, 'api/reports/sales', rmGET);
end;

procedure TMainForm.NotFoundClick(Sender: TObject);
begin
  Send(FBaseUrl, 'api/invoices/999', rmGET);
end;

procedure TMainForm.ServerErrorClick(Sender: TObject);
begin
  Send(FBaseUrl, 'api/sync', rmPOST, '{"since":"2026-12-01"}');
end;

procedure TMainForm.RefusedClick(Sender: TObject);
begin
  Send('http://127.0.0.1:1', 'api/customers', rmGET);
end;

procedure TMainForm.AsyncReportClick(Sender: TObject);
begin
  FAsyncButton.Enabled := False;
  Log('Report requested in the background; the form stays responsive');
  DiagExecuteAsync(FAsyncRequest, // instead of FAsyncRequest.ExecuteAsync
    procedure
    begin
      Log(Format('Background report -> %d', [FAsyncResponse.StatusCode]));
      FAsyncButton.Enabled := True;
    end,
    True, True,
    procedure(AError: TObject)
    begin
      Log('Background report failed');
      FAsyncButton.Enabled := True;
    end);
end;

end.
