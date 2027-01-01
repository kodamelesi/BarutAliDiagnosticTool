unit OrderDesk.Main;
{ Demo program for the screenshots: calls its own test API on 127.0.0.1:8765,
  queries an in-memory SQLite database, freezes now and then and keeps
  allocating objects, so every tab of the panel has something to show. }
interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Variants, System.Generics.Collections,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Graphics, Data.DB,
  REST.Client, REST.Types, IdContext, IdCustomHTTPServer, IdHTTPServer, IdSocketHandle,
  FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Error, FireDAC.Stan.Def,
  FireDAC.Stan.Pool, FireDAC.Stan.Async, FireDAC.Stan.Param, FireDAC.Stan.ExprFuncs,
  FireDAC.Phys.Intf, FireDAC.Phys, FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef,
  FireDAC.Phys.SQLiteWrapper.Stat, FireDAC.DatS, FireDAC.DApt.Intf, FireDAC.DApt,
  FireDAC.UI.Intf, FireDAC.VCLUI.Wait, FireDAC.Comp.Client, FireDAC.Comp.DataSet;

type
  TOrderLine = class
  public
    ProductId: Integer;
    Qty: Double;
    Note: string;
  end;

  { The rule is written in the base class and runs for a derived one: the
    profile shows it as TPriceRule.Apply [TSeasonalRule]. }
  TPriceRule = class
  private
    FRate: Double;
  public
    constructor Create(ARate: Double);
    function Apply(AValue: Double): Double;
  end;

  TSeasonalRule = class(TPriceRule);

  TAsyncCall = class
  public
    Client: TRESTClient;
    Request: TRESTRequest;
    Response: TRESTResponse;
    constructor Create(const AResource: string);
    destructor Destroy; override;
  end;

  TMainForm = class(TForm)
  private
    FServer: TIdHTTPServer;
    FTimer: TTimer;
    FLog: TListBox;
    FStep: Integer;
    FConn: TFDConnection;
    qryOrders: TFDQuery;
    FLines: TObjectList<TOrderLine>;
    FPreviews: TList<TBitmap>;
    FAsync: TObjectList<TAsyncCall>;
    FTotal: Double;
    procedure Tick(Sender: TObject);
    procedure Command(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo; AResponseInfo: TIdHTTPResponseInfo);
    procedure ParseAuth(AContext: TIdContext; const AAuthType, AAuthData: string; var VUsername, VPassword: string; var VHandled: Boolean);
    procedure Get(const AResource: string);
    procedure Post(const AResource, ABody: string);
    procedure Send(const AResource: string; AMethod: TRESTRequestMethod; const ABody: string);
    procedure InBackground(const AResource: string);
    procedure CreateDatabase;
    procedure LoadDashboard;
    procedure LoadCustomers(const ACity: string);
    procedure LoadPrices;
    procedure ApplyDiscounts;
    procedure RecalculateTotals;
    procedure WaitForExport;
    procedure AddOrderLines;
    procedure CheckStock;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  MainForm: TMainForm;

implementation

uses
  DiagAgent.Rest;

const
  BASE_URL = 'http://127.0.0.1:8765';

{ TAsyncCall }

constructor TAsyncCall.Create(const AResource: string);
begin
  Client := TRESTClient.Create(BASE_URL);
  Client.RaiseExceptionOn500 := False;
  Response := TRESTResponse.Create(nil);
  Request := TRESTRequest.Create(nil);
  Request.Client := Client;
  Request.Response := Response;
  Request.Resource := AResource;
end;

destructor TAsyncCall.Destroy;
begin
  Request.Free;
  Response.Free;
  Client.Free;
  inherited;
end;

{ TMainForm }

constructor TMainForm.Create(AOwner: TComponent);
var
  B: TIdSocketHandle;
begin
  inherited CreateNew(AOwner);
  Caption := 'Order Desk';
  ClientWidth := 420;
  ClientHeight := 260;
  Left := 900;
  Top := 40;
  FLog := TListBox.Create(Self);
  FLog.Parent := Self;
  FLog.Align := alClient;
  FLines := TObjectList<TOrderLine>.Create;
  FPreviews := TList<TBitmap>.Create;
  FAsync := TObjectList<TAsyncCall>.Create;
  FServer := TIdHTTPServer.Create(nil);
  B := FServer.Bindings.Add;
  B.IP := '127.0.0.1';
  B.Port := 8765;
  FServer.OnCommandGet := Command;
  FServer.OnParseAuthentication := ParseAuth;
  FServer.Active := True;
  FConn := TFDConnection.Create(Self);
  FConn.Params.Values['DriverID'] := 'SQLite';
  FConn.Params.Values['Database'] := ':memory:';
  FConn.LoginPrompt := False;
  FConn.Connected := True;
  CreateDatabase;
  qryOrders := TFDQuery.Create(Self);
  qryOrders.Name := 'qryOrders';
  qryOrders.Connection := FConn;
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 1000;
  FTimer.OnTimer := Tick;
end;

destructor TMainForm.Destroy;
begin
  FTimer.Enabled := False;
  FServer.Active := False;
  FServer.Free;
  FAsync.Free;
  FPreviews.Free;
  FLines.Free;
  inherited;
end;

procedure TMainForm.CreateDatabase;
const
  NUMBERS = 'WITH RECURSIVE N(X) AS (SELECT 1 UNION ALL SELECT X + 1 FROM N WHERE X < 1000) ';
begin
  FConn.ExecSQL('CREATE TABLE CUSTOMER (ID INTEGER PRIMARY KEY, NAME TEXT, CITY TEXT, BALANCE REAL)');
  FConn.ExecSQL('CREATE TABLE PRODUCT (ID INTEGER PRIMARY KEY, NAME TEXT, PRICE REAL)');
  FConn.ExecSQL(NUMBERS + 'INSERT INTO CUSTOMER SELECT X, ''Customer '' || X, ' +
    'CASE X % 4 WHEN 0 THEN ''Lisbon'' WHEN 1 THEN ''Oslo'' WHEN 2 THEN ''Tokyo'' ELSE ''Denver'' END, ' +
    'X % 977 FROM N');
  FConn.ExecSQL(NUMBERS + 'INSERT INTO PRODUCT SELECT X, ''Product '' || X, 5 + (X % 37) * 1.5 FROM N');
end;

procedure TMainForm.ParseAuth(AContext: TIdContext; const AAuthType, AAuthData: string; var VUsername, VPassword: string; var VHandled: Boolean);
begin
  VHandled := True;
end;

{ Indy'nin kendi thread'lerinde calisir }
procedure TMainForm.Command(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo; AResponseInfo: TIdHTTPResponseInfo);
var
  Doc: string;
begin
  Doc := ARequestInfo.Document;
  AResponseInfo.ContentType := 'application/json';
  AResponseInfo.CharSet := 'utf-8';
  if Doc = '/api/orders/search' then
  begin
    Sleep(140);
    AResponseInfo.ContentText := '{"status":true,"code":200,"message":"Request completed.","data":{"source":"vOrders","total":3,"items":[' +
      '{"id":1042,"orderNo":"SO-2026-1042","customer":"Nordic Supply AS","city":"Oslo","status":"open","total":2621.5,"currency":"EUR","createdAt":"2026-12-15T09:12:40Z","shippedAt":null,"priority":true,"lines":[{"sku":"A-101","qty":4,"price":129.9},{"sku":"B-220","qty":1,"price":2101.9}]},' +
      '{"id":1043,"orderNo":"SO-2026-1043","customer":"Lisboa Mar Lda","city":"Lisbon","status":"open","total":480,"currency":"EUR","createdAt":"2026-12-16T14:03:11Z","shippedAt":null,"priority":false,"lines":[{"sku":"C-310","qty":12,"price":40}]},' +
      '{"id":1047,"orderNo":"SO-2026-1047","customer":"Atlas Trading","city":"Izmir","status":"open","total":915.75,"currency":"EUR","createdAt":"2026-12-18T08:45:02Z","shippedAt":null,"priority":false,"lines":[{"sku":"A-101","qty":3,"price":129.9},{"sku":"D-415","qty":5,"price":105.21}]}]}}';
  end
  else if Doc = '/api/customers' then
  begin
    Sleep(45);
    AResponseInfo.ContentText := '[{"id":1,"name":"Nordic Supply AS","city":"Oslo"},{"id":2,"name":"Lisboa Mar Lda","city":"Lisbon"},{"id":3,"name":"Atlas Trading","city":"Izmir"}]';
  end
  else if Doc = '/api/products' then
  begin
    Sleep(75);
    AResponseInfo.ContentText := '{"items":[{"sku":"A-101","name":"Valve 1/2\"","stock":140},{"sku":"B-220","name":"Pump P2","stock":7},{"sku":"C-310","name":"Gasket set","stock":900}]}';
  end
  else if Doc = '/api/stock/999' then
  begin
    Sleep(30);
    AResponseInfo.ResponseNo := 404;
    AResponseInfo.ContentText := '{"error":"Product 999 was not found"}';
  end
  else if Doc.StartsWith('/api/stock/') then
  begin
    Sleep(60 + Random(40));
    AResponseInfo.ContentText := Format('{"productId":%s,"warehouse":"MAIN","onHand":%d,"reserved":%d}', [Doc.Substring(11), 50 + Random(400), Random(30)]);
  end
  else if Doc = '/api/orders' then
  begin
    Sleep(135);
    AResponseInfo.ContentText := '{"page":1,"pageSize":20,"total":3,"items":[{"id":1042},{"id":1043},{"id":1047}]}';
  end
  else if Doc = '/api/reports/sales' then
  begin
    Sleep(1150);
    AResponseInfo.ContentText := '{"month":"2026-12","total":48210.75,"orders":312}';
  end
  else if Doc = '/api/sync' then
  begin
    Sleep(400);
    AResponseInfo.ResponseNo := 500;
    AResponseInfo.ContentText := '{"error":"Sync queue is not available"}';
  end
  else
  begin
    AResponseInfo.ResponseNo := 404;
    AResponseInfo.ContentText := '{"error":"Not found"}';
  end;
end;

procedure TMainForm.Send(const AResource: string; AMethod: TRESTRequestMethod; const ABody: string);
var
  Client: TRESTClient;
  Request: TRESTRequest;
  Response: TRESTResponse;
begin
  Client := TRESTClient.Create(BASE_URL);
  Request := TRESTRequest.Create(nil);
  Response := TRESTResponse.Create(nil);
  try
    Client.RaiseExceptionOn500 := False;
    Request.Client := Client;
    Request.Response := Response;
    Request.Method := AMethod;
    Request.Resource := AResource;
    Request.AddParameter('Authorization', 'Bearer eyJhbGciOiJIUzI1NiJ9.ZGVtbw.c2lnbmF0dXJl', pkHTTPHEADER, [poDoNotEncode]);
    if ABody <> '' then
      Request.AddBody(ABody, ctAPPLICATION_JSON);
    DiagExecute(Request);
    FLog.Items.Insert(0, Format('%s  %s -> %d', [FormatDateTime('hh:nn:ss', Now), AResource, Response.StatusCode]));
  finally
    Response.Free;
    Request.Free;
    Client.Free;
  end;
end;

procedure TMainForm.Get(const AResource: string);
begin
  Send(AResource, rmGET, '');
end;

procedure TMainForm.Post(const AResource, ABody: string);
begin
  Send(AResource, rmPOST, ABody);
end;

procedure TMainForm.InBackground(const AResource: string);
var
  Call: TAsyncCall;
begin
  while FAsync.Count > 6 do
    FAsync.Delete(0); // the old ones finished long ago
  Call := TAsyncCall.Create(AResource);
  FAsync.Add(Call);
  DiagExecuteAsync(Call.Request);
end;

{ Alti istek art arda: cizelgede merdiven }
procedure TMainForm.LoadDashboard;
begin
  Get('api/customers');
  Get('api/orders');
  Get('api/stock/101');
  Get('api/stock/102');
  Get('api/stock/103');
  Get('api/stock/104');
end;

procedure TMainForm.LoadCustomers(const ACity: string);
begin
  qryOrders.Open('SELECT ID, NAME, CITY FROM CUSTOMER WHERE CITY = :CITY ORDER BY NAME', [ACity]);
  qryOrders.Close;
end;

{ Dongu icinde sorgu }
procedure TMainForm.LoadPrices;
var
  Id: Integer;
begin
  for Id := 42 to 47 do
  begin
    qryOrders.Open('SELECT PRICE FROM PRODUCT WHERE ID = :ID', [Id]);
    FTotal := FTotal + qryOrders.Fields[0].AsFloat;
    qryOrders.Close;
  end;
end;

constructor TPriceRule.Create(ARate: Double);
begin
  inherited Create;
  FRate := ARate;
end;

function TPriceRule.Apply(AValue: Double): Double;
var
  i: Integer;
begin
  Result := AValue;
  for i := 1 to 40 do
    Result := Result + Sqrt(Abs(Sin(Result) * i)) * FRate;
end;

procedure TMainForm.ApplyDiscounts;
var
  Start: UInt64;
  Sum: Double;
  i: Integer;
  Rule: TPriceRule;
begin
  Start := GetTickCount64;
  Sum := 0;
  Rule := TSeasonalRule.Create(0.18);
  try
    while GetTickCount64 - Start < 1450 do
      for i := 1 to 2000 do
        Sum := Sum + Rule.Apply(i) * 0.97;
  finally
    Rule.Free;
  end;
  FTotal := Sum;
end;

procedure TMainForm.RecalculateTotals;
begin
  InBackground('api/reports/sales');
  InBackground('api/sync');
  ApplyDiscounts;
end;

procedure TMainForm.WaitForExport;
begin
  InBackground('api/reports/sales');
  InBackground('api/stock/105');
  Sleep(1300);
end;

{ Nesneler listede kalir, onizleme resimleri hic birakilmaz }
procedure TMainForm.AddOrderLines;
var
  i: Integer;
  Line: TOrderLine;
  Preview: TBitmap;
begin
  for i := 1 to 1250 do
  begin
    Line := TOrderLine.Create;
    Line.ProductId := i;
    Line.Qty := i mod 7 + 1;
    Line.Note := 'Order line ' + IntToStr(FLines.Count + 1);
    FLines.Add(Line);
  end;
  Preview := TBitmap.Create;
  Preview.SetSize(64, 64);
  Preview.Canvas.Font.Size := 8 + FPreviews.Count mod 9;
  Preview.Canvas.Brush.Color := RGB(40 + FPreviews.Count * 3 mod 200, 90, 160);
  Preview.Canvas.Pen.Color := RGB(200, 40 + FPreviews.Count * 5 mod 200, 60);
  Preview.Canvas.Rectangle(2, 2, 62, 62);
  Preview.Canvas.TextOut(8, 24, IntToStr(FLines.Count));
  FPreviews.Add(Preview);
end;

procedure TMainForm.CheckStock;
begin
  Get('api/stock/999');
end;

procedure TMainForm.Tick(Sender: TObject);
begin
  Inc(FStep);
  case FStep mod 15 of
    1: Get('api/customers');
    2: LoadDashboard;
    3: begin LoadCustomers('Oslo'); LoadPrices; end;
    4: Get('api/products');
    5: RecalculateTotals;
    7: Post('api/orders/search', '{"limit":50,"where":{"status":"open","createdAt":{"gte":"2026-12-15"}},"orderBy":"-createdAt"}');
    8: AddOrderLines;
    9: begin LoadCustomers('Lisbon'); LoadPrices; end;
    10: Get('api/customers');
    11: WaitForExport;
    13: CheckStock;
    14: AddOrderLines;
  end;
end;

end.
