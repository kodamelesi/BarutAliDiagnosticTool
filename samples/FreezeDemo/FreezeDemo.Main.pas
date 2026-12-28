unit FreezeDemo.Main;

{ BarutAli Diagnostic Tool sample: UI freezes, leaks and exceptions.

  Run it with F9 while the panel is open and press the buttons:
  - Busy loop: the main thread computes for 2.5 s. The panel marks a freeze
    with high CPU; select it to see the code lines that took the time
    (CalculateInvoices > ApplyDiscounts > ComputeTax).
  - Sleep: the main thread waits 3 s with no CPU. The freeze shows where it
    waited (Sleep inside LoadSettings).
  - Wait for a thread: the main thread waits for a worker thread.
  - Create objects: TCustomerRecord objects that are kept in a list. Take a
    measurement before and after on the Measurements tab, or look at the
    Memory tab, to see the class that grows.
  - Leak GDI bitmaps: the GDI counter grows and does not come back.
  - Raise exceptions: caught exceptions still appear on the Errors tab.
  - Free everything: objects and bitmaps are released again.

  The form is built in code so that the whole sample is in this file. }

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Math,
  System.Generics.Collections, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls,
  Vcl.ExtCtrls, Vcl.Graphics;

type
  TCustomerRecord = class
    Id: Integer;
    Name: string;
    City: string;
    Balance: Currency;
  end;

  TMainForm = class(TForm)
  private
    FButtons: TPanel;
    FLog: TListBox;
    FRecords: TObjectList<TCustomerRecord>;
    FBitmaps: TObjectList<TBitmap>;
    procedure AddButton(const ACaption: string; AOnClick: TNotifyEvent);
    procedure Log(const AText: string);
    procedure ShowCounts;
    procedure BusyLoopClick(Sender: TObject);
    procedure SleepClick(Sender: TObject);
    procedure WaitThreadClick(Sender: TObject);
    procedure CreateObjectsClick(Sender: TObject);
    procedure LeakBitmapsClick(Sender: TObject);
    procedure ExceptionsClick(Sender: TObject);
    procedure FreeAllClick(Sender: TObject);
    function CalculateInvoices(AMilliseconds: Cardinal): Integer;
    function ApplyDiscounts(AInvoice: Integer): Double;
    function ComputeTax(AAmount: Double): Double;
    procedure LoadSettings;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  MainForm: TMainForm;

implementation

const
  CITIES: array[0..3] of string = ('Lisbon', 'Oslo', 'Tokyo', 'Denver');

constructor TMainForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Caption := 'Freeze demo - BarutAli Diagnostic Tool sample';
  ClientWidth := 640;
  ClientHeight := 420;
  Position := poScreenCenter;

  FButtons := TPanel.Create(Self);
  FButtons.Parent := Self;
  FButtons.Align := alLeft;
  FButtons.Width := 230;
  FButtons.BevelOuter := bvNone;
  FButtons.Padding.SetBounds(8, 8, 8, 8);

  FLog := TListBox.Create(Self);
  FLog.Parent := Self;
  FLog.Align := alClient;

  // Added bottom-up because each button is aligned to the top
  AddButton('Free everything', FreeAllClick);
  AddButton('Raise exceptions', ExceptionsClick);
  AddButton('Leak 50 GDI bitmaps', LeakBitmapsClick);
  AddButton('Create 20,000 objects', CreateObjectsClick);
  AddButton('Wait for a thread (2 s)', WaitThreadClick);
  AddButton('Sleep (3 s)', SleepClick);
  AddButton('Busy loop (2.5 s)', BusyLoopClick);

  FRecords := TObjectList<TCustomerRecord>.Create(True);
  FBitmaps := TObjectList<TBitmap>.Create(True);
  Log('Start debugging with F9 and open Tools > BarutAli Diagnostic Tool.');
end;

destructor TMainForm.Destroy;
begin
  FRecords.Free;
  FBitmaps.Free;
  inherited;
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

procedure TMainForm.ShowCounts;
begin
  Log(Format('%d objects, %d bitmaps kept', [FRecords.Count, FBitmaps.Count]));
end;

{ Busy loop: three levels of calls so the panel can show a tree of code lines }

function TMainForm.ComputeTax(AAmount: Double): Double;
var
  i: Integer;
begin
  Result := 0;
  for i := 1 to 2000 do
    Result := Result + Sqrt(AAmount * i) * 0.0001;
end;

function TMainForm.ApplyDiscounts(AInvoice: Integer): Double;
var
  i: Integer;
begin
  Result := 0;
  for i := 1 to 300 do
    Result := Result + ComputeTax(AInvoice + i) * Power(0.99, i mod 10);
end;

function TMainForm.CalculateInvoices(AMilliseconds: Cardinal): Integer;
var
  Start: Cardinal;
  Total: Double;
begin
  Result := 0;
  Total := 0;
  Start := GetTickCount;
  while GetTickCount - Start < AMilliseconds do
  begin
    Inc(Result);
    Total := Total + ApplyDiscounts(Result);
  end;
  if Total < 0 then
    Result := -1; // keeps the compiler from dropping the loop
end;

procedure TMainForm.BusyLoopClick(Sender: TObject);
begin
  Log(Format('Busy loop: %d invoices calculated', [CalculateInvoices(2500)]));
end;

{ Sleep: a freeze with no CPU use }

procedure TMainForm.LoadSettings;
begin
  Sleep(3000); // stands for a slow network share, a lock, a modal wait...
end;

procedure TMainForm.SleepClick(Sender: TObject);
begin
  LoadSettings;
  Log('Settings loaded after 3 s');
end;

procedure TMainForm.WaitThreadClick(Sender: TObject);
var
  Worker: TThread;
begin
  Worker := TThread.CreateAnonymousThread(
    procedure
    begin
      Sleep(2000);
    end);
  Worker.FreeOnTerminate := False;
  try
    Worker.Start;
    Worker.WaitFor; // the main thread is blocked here
  finally
    Worker.Free;
  end;
  Log('Worker thread finished');
end;

{ Objects kept in a list: the Memory tab shows TCustomerRecord growing }

procedure TMainForm.CreateObjectsClick(Sender: TObject);
var
  i: Integer;
  R: TCustomerRecord;
begin
  for i := 1 to 20000 do
  begin
    R := TCustomerRecord.Create;
    R.Id := FRecords.Count + 1;
    R.Name := 'Customer ' + IntToStr(R.Id);
    R.City := CITIES[R.Id mod Length(CITIES)];
    R.Balance := R.Id mod 977;
    FRecords.Add(R);
  end;
  ShowCounts;
end;

procedure TMainForm.LeakBitmapsClick(Sender: TObject);
var
  i: Integer;
  B: TBitmap;
begin
  for i := 1 to 50 do
  begin
    B := TBitmap.Create;
    B.SetSize(64, 64);
    B.Canvas.Ellipse(0, 0, 64, 64); // creates the GDI handles
    FBitmaps.Add(B);
  end;
  ShowCounts;
end;

procedure TMainForm.ExceptionsClick(Sender: TObject);
var
  Qty: Integer;
  List: TStringList;
begin
  try
    Qty := StrToInt('12a');
    Log(IntToStr(Qty));
  except
    on E: Exception do
      Log('Caught ' + E.ClassName + ': ' + E.Message);
  end;

  List := TStringList.Create;
  try
    try
      Log(List[3]);
    except
      on E: Exception do
        Log('Caught ' + E.ClassName + ': ' + E.Message);
    end;
  finally
    List.Free;
  end;
end;

procedure TMainForm.FreeAllClick(Sender: TObject);
begin
  FRecords.Clear;
  FBitmaps.Clear;
  ShowCounts;
end;

end.
