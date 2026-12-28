unit SqlDemo.Main;

{ BarutAli Diagnostic Tool sample: FireDAC queries on the SQL tab.

  The database is SQLite in memory and is filled when the program starts, so
  nothing has to be installed. The FireDAC agent (DiagAgent.FireDac, added in
  SqlDemo.dpr) sends every query to the SQL tab with its duration, parameters
  and errors. Run it with F9 while the panel is open and press the buttons:
  - Customers by city: a fast query with a parameter.
  - N+1: one small query per order line; look at the count on the SQL tab.
  - Slow query: about two seconds in SQLite (more on a slower computer);
    it runs on the main thread, so the panel also marks a freeze.
  - Failing query: a duplicate key; the error is on the SQL tab.
  - Edit and Post: FireDAC writes the change itself; it arrives as
    CUSTOMER (Update).
  - Insert 500 rows: many inserts inside one transaction. }

interface

uses
  System.SysUtils, System.Classes, System.Variants, Vcl.Forms, Vcl.Controls,
  Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Grids, Vcl.DBGrids, Data.DB,
  FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Error, FireDAC.Stan.Def,
  FireDAC.Stan.Pool, FireDAC.Stan.Async, FireDAC.Stan.Param, FireDAC.Stan.ExprFuncs,
  FireDAC.Phys.Intf, FireDAC.Phys, FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef,
  FireDAC.Phys.SQLiteWrapper.Stat, FireDAC.DatS, FireDAC.DApt.Intf, FireDAC.DApt,
  FireDAC.UI.Intf, FireDAC.VCLUI.Wait, FireDAC.Comp.Client, FireDAC.Comp.DataSet;

type
  TMainForm = class(TForm)
  private
    FButtons: TPanel;
    FLog: TListBox;
    FGrid: TDBGrid;
    FSource: TDataSource;
    FConn: TFDConnection;
    FCustomers: TFDQuery;
    FNextOrder: Integer;
    procedure AddButton(const ACaption: string; AOnClick: TNotifyEvent);
    procedure Log(const AText: string);
    procedure CreateDatabase;
    function ScalarQuery(const ASql: string; const AParams: array of Variant): Variant;
    procedure CustomersClick(Sender: TObject);
    procedure NPlusOneClick(Sender: TObject);
    procedure SlowQueryClick(Sender: TObject);
    procedure FailingQueryClick(Sender: TObject);
    procedure EditPostClick(Sender: TObject);
    procedure InsertRowsClick(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
  end;

var
  MainForm: TMainForm;

implementation

const
  CITIES: array[0..3] of string = ('Lisbon', 'Oslo', 'Tokyo', 'Denver');

constructor TMainForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Caption := 'SQL demo (FireDAC + SQLite) - BarutAli Diagnostic Tool sample';
  ClientWidth := 820;
  ClientHeight := 480;
  Position := poScreenCenter;

  FButtons := TPanel.Create(Self);
  FButtons.Parent := Self;
  FButtons.Align := alLeft;
  FButtons.Width := 230;
  FButtons.BevelOuter := bvNone;
  FButtons.Padding.SetBounds(8, 8, 8, 8);

  FLog := TListBox.Create(Self);
  FLog.Parent := Self;
  FLog.Align := alBottom;
  FLog.Height := 130;

  FGrid := TDBGrid.Create(Self);
  FGrid.Parent := Self;
  FGrid.Align := alClient;

  AddButton('Insert 500 rows', InsertRowsClick);
  AddButton('Edit and Post', EditPostClick);
  AddButton('Failing query (duplicate key)', FailingQueryClick);
  AddButton('Slow query (~2 s)', SlowQueryClick);
  AddButton('N+1: price per order line', NPlusOneClick);
  AddButton('Customers by city', CustomersClick);

  FConn := TFDConnection.Create(Self);
  FConn.DriverName := 'SQLite';
  FConn.Params.Values['Database'] := ':memory:';
  FConn.LoginPrompt := False;
  FConn.Connected := True;
  CreateDatabase;

  FCustomers := TFDQuery.Create(Self);
  FCustomers.Name := 'qryCustomers';
  FCustomers.Connection := FConn;
  FCustomers.UpdateOptions.UpdateTableName := 'CUSTOMER';
  FCustomers.UpdateOptions.KeyFields := 'ID';
  FSource := TDataSource.Create(Self);
  FSource.DataSet := FCustomers;
  FGrid.DataSource := FSource;

  Log('Start debugging with F9 and open Tools > BarutAli Diagnostic Tool.');
end;

procedure TMainForm.AddButton(const ACaption: string; AOnClick: TNotifyEvent);
var
  Button: TButton;
begin
  Button := TButton.Create(Self);
  Button.Parent := FButtons;
  Button.Align := alTop;
  Button.Height := 34;
  Button.AlignWithMargins := True;
  Button.Caption := ACaption;
  Button.OnClick := AOnClick;
end;

procedure TMainForm.Log(const AText: string);
begin
  FLog.Items.Insert(0, FormatDateTime('hh:nn:ss  ', Now) + AText);
end;

{ Each table is filled by one statement, so the start of the program adds only
  a few rows to the SQL tab }
procedure TMainForm.CreateDatabase;
const
  NUMBERS = 'WITH RECURSIVE N(X) AS (SELECT 1 UNION ALL SELECT X + 1 FROM N WHERE X < 1000) ';
begin
  FConn.ExecSQL('CREATE TABLE CUSTOMER (ID INTEGER PRIMARY KEY, NAME TEXT, CITY TEXT, BALANCE REAL)');
  FConn.ExecSQL('CREATE TABLE PRODUCT (ID INTEGER PRIMARY KEY, NAME TEXT, PRICE REAL)');
  FConn.ExecSQL('CREATE TABLE ORDER_LINE (ID INTEGER PRIMARY KEY, CUSTOMER_ID INTEGER, ' +
    'PRODUCT_ID INTEGER, QTY REAL)');
  FConn.ExecSQL(NUMBERS + 'INSERT INTO CUSTOMER SELECT X, ''Customer '' || X, ' +
    'CASE X % 4 WHEN 0 THEN ''Lisbon'' WHEN 1 THEN ''Oslo'' WHEN 2 THEN ''Tokyo'' ELSE ''Denver'' END, ' +
    'X % 977 FROM N');
  FConn.ExecSQL(NUMBERS + 'INSERT INTO PRODUCT SELECT X, ''Product '' || X, 5 + (X % 37) * 1.5 FROM N');
  FConn.ExecSQL(NUMBERS + 'INSERT INTO ORDER_LINE SELECT X, 1 + X % 50, 1 + (X * 7) % 1000, ' +
    '1 + X % 7 FROM N');
  FNextOrder := 1001;
end;

function TMainForm.ScalarQuery(const ASql: string; const AParams: array of Variant): Variant;
var
  Q: TFDQuery;
begin
  Q := TFDQuery.Create(nil);
  try
    Q.Connection := FConn;
    Q.Open(ASql, AParams);
    Result := Q.Fields[0].Value;
  finally
    Q.Free;
  end;
end;

procedure TMainForm.CustomersClick(Sender: TObject);
var
  City: string;
begin
  City := CITIES[Random(Length(CITIES))];
  FCustomers.Open('SELECT ID, NAME, CITY, BALANCE FROM CUSTOMER WHERE CITY = :CITY ORDER BY NAME',
    [City]);
  Log(Format('%d customers in %s', [FCustomers.RecordCount, City]));
end;

{ The classic N+1: the lines are read once, then every price on its own.
  A single JOIN would do the same work in one query. }
procedure TMainForm.NPlusOneClick(Sender: TObject);
var
  Lines: TFDQuery;
  Total: Double;
begin
  Total := 0;
  Lines := TFDQuery.Create(nil);
  try
    Lines.Connection := FConn;
    Lines.Open('SELECT PRODUCT_ID, QTY FROM ORDER_LINE WHERE CUSTOMER_ID = :C', [1 + Random(50)]);
    while not Lines.Eof do
    begin
      Total := Total + Lines.FieldByName('QTY').AsFloat *
        ScalarQuery('SELECT PRICE FROM PRODUCT WHERE ID = :ID', [Lines.FieldByName('PRODUCT_ID').AsInteger]);
      Lines.Next;
    end;
    Log(Format('N+1: %d order lines, 1 + %d queries, total %.2f',
      [Lines.RecordCount, Lines.RecordCount, Total]));
  finally
    Lines.Free;
  end;
end;

procedure TMainForm.SlowQueryClick(Sender: TObject);
var
  Count: Variant;
begin
  Count := ScalarQuery('WITH RECURSIVE N(X) AS (SELECT 1 UNION ALL SELECT X + 1 FROM N ' +
    'WHERE X < 16000000) SELECT COUNT(*) FROM N WHERE X % 7 = 0', []);
  Log('Slow query returned ' + VarToStr(Count));
end;

{ Customer 1 already exists, so SQLite rejects the row while running the
  statement and the error appears on the SQL tab next to the query }
procedure TMainForm.FailingQueryClick(Sender: TObject);
begin
  try
    FConn.ExecSQL('INSERT INTO CUSTOMER (ID, NAME, CITY) VALUES (:ID, :NAME, :CITY)',
      [1, 'Customer 1 again', 'Oslo']);
  except
    on E: Exception do
      Log('SQL error: ' + E.Message);
  end;
end;

procedure TMainForm.EditPostClick(Sender: TObject);
begin
  if not FCustomers.Active or FCustomers.IsEmpty then
    CustomersClick(nil);
  FCustomers.Edit;
  FCustomers.FieldByName('BALANCE').AsFloat := FCustomers.FieldByName('BALANCE').AsFloat + 10;
  FCustomers.Post;
  Log('Balance of ' + FCustomers.FieldByName('NAME').AsString + ' raised by 10');
end;

procedure TMainForm.InsertRowsClick(Sender: TObject);
var
  i: Integer;
begin
  FConn.StartTransaction;
  try
    for i := 1 to 500 do
    begin
      FConn.ExecSQL('INSERT INTO ORDER_LINE VALUES (:ID, :C, :P, :Q)',
        [FNextOrder, 1 + Random(50), 1 + Random(1000), 1 + Random(9)]);
      Inc(FNextOrder);
    end;
    FConn.Commit;
  except
    FConn.Rollback;
    raise;
  end;
  Log('500 order lines inserted');
end;

end.
