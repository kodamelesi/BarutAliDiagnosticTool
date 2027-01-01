unit ShotDriver.Main;
{ Screenshot driver. A design-time package that update-screenshots.ps1 loads
  into a temporary IDE profile only. It opens the panel, runs the OrderDesk
  demo under the debugger, takes measurements and heap counts, asks who holds and who creates the
  growing class, saves a picture
  of every tab and the HTML report, then closes the IDE.
  Settings come from driver.cfg next to the package (Out, Exe, Wait). }
interface
procedure Register;
implementation
uses
  Winapi.Windows, Winapi.Messages, Winapi.DwmApi, System.SysUtils, System.Classes, System.Math, System.Types,
  Vcl.Forms, Vcl.Controls, Vcl.ActnList, Vcl.Graphics, Vcl.ExtCtrls, Vcl.ComCtrls, Vcl.StdCtrls,
  Vcl.Imaging.pngimage, ToolsAPI, BarutAliDiag.Form;

type
  TDriver = class
  private
    FTimer: TTimer;
    FState, FWait, FTicks, FPhase: Integer;
    FRunTick, NextAt, FWaitUntil: UInt64;
    FBusy: Boolean;
    FOut, FExe: string;
    procedure Tick(Sender: TObject);
    procedure Show(ATab: TTabSheet);
    procedure Step;
    procedure Log(const S: string);
    function Capture(const AName: string): Boolean;
  public
    constructor Create;
  end;

var
  GDriver: TDriver;

function ConfigFile: string;
begin
  Result := ExtractFilePath(GetModuleName(HInstance)) + 'driver.cfg';
end;

function PrintWindow(AWnd: HWND; ADC: HDC; AFlags: UINT): BOOL; stdcall; external user32;

constructor TDriver.Create;
begin
  // environment variables do not reach an elevated IDE; settings come from a file
  with TStringList.Create do
    try
      LoadFromFile(ConfigFile);
      FOut := Values['Out'];
      FExe := Values['Exe'];
      FWait := StrToIntDef(Values['Wait'], 75);
    finally
      Free;
    end;
  FTimer := TTimer.Create(nil);
  FTimer.Interval := 500;
  FTimer.OnTimer := Tick;
  NextAt := 20;
  if FWait < 60 then
  begin
    FPhase := 10; // quick run: pictures only, no measurements or heap counts
    NextAt := FWait;
  end;
  Log('driver loaded');
end;

procedure TDriver.Log(const S: string);
var L: TStringList; F: string;
begin
  F := FOut + '\driver.log';
  L := TStringList.Create;
  try
    if FileExists(F) then L.LoadFromFile(F);
    L.Add(FormatDateTime('hh:nn:ss.zzz ', Now) + S);
    L.SaveToFile(F);
  finally
    L.Free;
  end;
end;

{ The window's own content (PrintWindow): what is in front of it on screen does
  not matter. A TBitmap canvas does not work here; a plain GDI bitmap does. }
function TDriver.Capture(const AName: string): Boolean;
var
  Wnd: HWND; R, FR: TRect; Scr, DC, DC2: HDC; Bm, Bm2, Old, Old2: HBITMAP; Ok: Boolean;
  B: TBitmap; Png: TPngImage;
begin
  Result := True;
  if not BarutAliDiagToolForm.Visible then
    ShowBarutAliDiagToolForm;
  Wnd := GetAncestor(BarutAliDiagToolForm.Handle, GA_ROOT);
  RedrawWindow(Wnd, nil, 0, RDW_INVALIDATE or RDW_ALLCHILDREN or RDW_UPDATENOW or RDW_FRAME);
  Application.ProcessMessages;
  Sleep(300);
  Application.ProcessMessages;
  GetWindowRect(Wnd, R);
  FR := R;
  DwmGetWindowAttribute(Wnd, DWMWA_EXTENDED_FRAME_BOUNDS, @FR, SizeOf(FR));
  Scr := GetDC(0);
  DC := CreateCompatibleDC(Scr);
  Bm := CreateCompatibleBitmap(Scr, R.Width, R.Height);
  DC2 := CreateCompatibleDC(Scr);
  Bm2 := CreateCompatibleBitmap(Scr, FR.Width, FR.Height);
  ReleaseDC(0, Scr);
  Old := SelectObject(DC, Bm);
  Old2 := SelectObject(DC2, Bm2);
  Ok := PrintWindow(Wnd, DC, 2);
  BitBlt(DC2, 0, 0, FR.Width, FR.Height, DC, FR.Left - R.Left, FR.Top - R.Top, SRCCOPY);
  SelectObject(DC, Old);
  SelectObject(DC2, Old2);
  DeleteDC(DC);
  DeleteDC(DC2);
  DeleteObject(Bm);
  B := TBitmap.Create; Png := TPngImage.Create;
  try
    B.Handle := Bm2; // takes ownership
    B.PixelFormat := pf24bit;
    Png.Assign(B);
    if Ok then
      Png.SaveToFile(FOut + '\' + AName);
  finally
    Png.Free; B.Free;
  end;
  Log(Format('captured %s ok=%s %dx%d', [AName, BoolToStr(Ok, True), FR.Width, FR.Height]));
end;

procedure ClickAt(AControl: TControl; Y: Integer);
var
  P: LPARAM;
begin
  P := MakeLParam(MulDiv(200, AControl.CurrentPPI, 96), MulDiv(Y, AControl.CurrentPPI, 96));
  AControl.Perform(WM_LBUTTONDOWN, MK_LBUTTON, P);
  AControl.Perform(WM_LBUTTONUP, 0, P);
end;

function SelectClass(F: TBarutAliDiagToolForm; const AName: string): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 0 to F.lvHeap.Items.Count - 1 do
    if F.lvHeap.Items[i].Caption = AName then
    begin
      F.lvHeap.Items[i].Selected := True;
      F.lvHeap.Items[i].Focused := True;
      F.lvHeap.Items[i].MakeVisible(False);
      Exit(True);
    end;
end;

procedure TDriver.Show(ATab: TTabSheet);
begin
  BarutAliDiagToolForm.pcTabs.ActivePage := ATab;
  if Assigned(BarutAliDiagToolForm.pcTabs.OnChange) then
    BarutAliDiagToolForm.pcTabs.OnChange(BarutAliDiagToolForm.pcTabs);
end;

procedure TDriver.Tick(Sender: TObject);
begin
  if FBusy then
    Exit;
  FBusy := True; // Capture pumps messages
  try
    try
      Step;
    finally
      FBusy := False;
    end;
  except
    on E: Exception do
    begin
      Log('ERROR ' + E.ClassName + ': ' + E.Message + ' state=' + IntToStr(FState));
      FState := 90;
      FTicks := 0;
    end;
  end;
end;

procedure TDriver.Step;
var
  F: TBarutAliDiagToolForm; Dbg: IOTADebuggerServices; P: IOTAProcess; i, Found: Integer; C: TComponent; Sec: UInt64;
begin
  Inc(FTicks);
  F := BarutAliDiagToolForm;
  Dbg := BorlandIDEServices as IOTADebuggerServices;
  case FState of
    0: // wait for the IDE
      if (Application.MainForm <> nil) and Application.MainForm.Visible and (FTicks > 24) then
      begin
        ShowBarutAliDiagToolForm;
        F := BarutAliDiagToolForm;
        Log(Format('panel shown floating=%s ppi=%d', [BoolToStr(F.Floating, True), F.CurrentPPI]));
        if not F.Floating then
          F.ManualFloat(Rect(60, 20, 60 + 766, 20 + 993));
        F.SetBounds(60, 20, MulDiv(780, F.CurrentPPI, 96), MulDiv(1000, F.CurrentPPI, 96));
        FState := 1; FTicks := 0;
      end;
    1:
      if FTicks > 4 then
      begin
        Log('open project ' + BoolToStr((BorlandIDEServices as IOTAActionServices).OpenProject(FExe, True), True));
{$IFDEF WIN64}
        // the 64-bit IDE debugs 64-bit programs; the demo opens on Win32
        if GetActiveProject <> nil then
        begin
          GetActiveProject.CurrentPlatform := 'Win64';
          Log('platform ' + GetActiveProject.CurrentPlatform);
        end;
{$ENDIF}
        FState := 2; FTicks := 0;
      end;
    2: // F9
      if FTicks > 12 then
      begin
        C := Application.MainForm.FindComponent('RunRunCommand');
        Log('run action ' + BoolToStr(C is TCustomAction, True));
        FState := 3; FTicks := 0; // Execute takes long; keep the timer out
        if C is TCustomAction then
          TCustomAction(C).Execute
        else
          PostMessage(Application.MainForm.Handle, WM_KEYDOWN, VK_F9, 0);
        FState := 3; FTicks := 0;
      end;
    3:
      begin
        if FRunTick = 0 then
          FRunTick := GetTickCount64;
        Sec := (GetTickCount64 - FRunTick) div 1000;
        if Sec < NextAt then
          Exit;
        Log(Format('phase %d at %d s', [FPhase, Sec]));
        case FPhase of
          0: begin F.btnMark.Click; NextAt := 55; end;   // measurement 1 starts
          1: begin F.btnMark.Click; NextAt := 60; end;   // measurement 1 ends
          2: begin Show(F.tsHeap); F.btnHeap.Click; NextAt := 85; end;
          3: begin F.btnMark.Click; NextAt := 100; end;  // measurement 2 starts
          4: begin F.btnHeap.Click; NextAt := 116; end;
          5: // watch who creates TOrderLine, then search who holds it
            begin
              Show(F.tsHeap);
              Log('heap rows ' + IntToStr(F.lvHeap.Items.Count) + ' ' + F.lvHeap.Parent.ClassName);
              Log('class selected ' + BoolToStr(SelectClass(F, 'TOrderLine'), True));
              F.btnCreators.Click;
              F.btnHolders.Click;
              NextAt := 118;
            end;
          6:
            begin
              if (F.lvHolders.Items.Count = 0) and (Sec < 140) then Exit;
              Log('holder rows ' + IntToStr(F.lvHolders.Items.Count));
              if not Capture('memory.png') then Exit;
              NextAt := 150;
            end;
          7: begin F.btnMark.Click; NextAt := 156; end;  // measurement 2 ends
          8: // the lines that created the TOrderLine objects since phase 5; graphs folded
            begin
              Show(F.tsHeap);
              SelectClass(F, 'TOrderLine');
              F.btnCreators.Click;
              F.btnFold.Click;
              F.pnlCreators.Height := MulDiv(300, F.CurrentPPI, 96);
              NextAt := Sec + 3;
              FWaitUntil := Sec + 20;
            end;
          9:
            begin
              if (F.lvCreators.Items.Count = 0) and (Sec < FWaitUntil) then Exit;
              Log('creator rows ' + IntToStr(F.lvCreators.Items.Count));
              if not Capture('creators.png') then Exit;
              F.btnFold.Click;
              NextAt := Sec + 1;
            end;
          10:
            begin
              Show(F.tsEvents);
              Found := -1;
              for i := 0 to F.lvEvents.Items.Count - 1 do
                if (F.lvEvents.Items[i].SubItems.Count > 1) and (Pos('CPU', F.lvEvents.Items[i].SubItems[1]) > 0)
                  and (Pos('CPU 0%', F.lvEvents.Items[i].SubItems[1]) = 0) and (i >= 3) then
                begin
                  Found := i;
                  Break;
                end;
              Log(Format('events=%d busy freeze=%d', [F.lvEvents.Items.Count, Found]));

              if Found >= 0 then
              begin
                F.lvEvents.Items[Found].Selected := True;
                F.lvEvents.Items[Found].Focused := True;
                F.lvEvents.Items[Max(0, Found - 3)].MakeVisible(False);
              end;
              NextAt := Sec + 4;
            end;
          11: begin Log('hot rows ' + IntToStr(F.lvHot.Items.Count)); if not Capture('overview.png') then Exit; NextAt := Sec + 1; end;
          12:
            begin
              Show(F.tsBackend);
              F.pnlDetail.Height := MulDiv(330, F.CurrentPPI, 96);
              Found := -1;
              for i := 0 to F.lvBackend.Items.Count - 1 do
                if (F.lvBackend.Items[i].SubItems.Count > 0) and (F.lvBackend.Items[i].SubItems[0] = 'POST') then
                begin
                  Found := i;
                  Break;
                end;
              Log(Format('backend rows=%d post=%d', [F.lvBackend.Items.Count, Found]));
              if Found >= 0 then
              begin
                F.lvBackend.Items[Found].Selected := True;
                F.lvBackend.Items[Max(0, Found - 4)].MakeVisible(False);
                F.lvBackend.Items[Found].MakeVisible(False);
              end;
              F.chkTree.Checked := True;
              for i := 0 to F.pnlDetail.ControlCount - 1 do
                if F.pnlDetail.Controls[i].ClassName = 'TDiagJsonView' then
                begin
                  ClickAt(F.pnlDetail.Controls[i], 66 + 0 * 22 + 11);
                  ClickAt(F.pnlDetail.Controls[i], 66 + 8 * 22 + 11);
                end;
              NextAt := Sec + 2;
            end;
          13: begin if not Capture('backend.png') then Exit; NextAt := Sec + 1; end;
          14:
            begin
              Show(F.tsSql);
              Found := -1;
              for i := 0 to F.lvSql.Items.Count - 1 do
                if (F.lvSql.Items[i].SubItems.Count > 2) and (Pos('6', F.lvSql.Items[i].SubItems[2]) > 0) then
                begin
                  Found := i;
                  Break;
                end;
              Log(Format('sql rows=%d x6=%d', [F.lvSql.Items.Count, Found]));
              if Found >= 0 then
              begin
                F.lvSql.Items[Found].Selected := True;
                F.lvSql.Items[Found].Focused := True;
              end;
              NextAt := Sec + 2;
            end;
          15: begin if not Capture('sql.png') then Exit; NextAt := Sec + 1; end;
          16: begin Show(F.tsTimeline); NextAt := Sec + 2; end;
          17: begin if not Capture('timeline.png') then Exit; NextAt := Sec + 1; end;
          18:
            begin
              Show(F.tsMeasure);
              Log('measure rows ' + IntToStr(F.lvMeasure.Items.Count));
              for i := 0 to Min(1, F.lvMeasure.Items.Count - 1) do
                F.lvMeasure.Items[i].Selected := True;
              NextAt := Sec + 2;
            end;
          19: begin if not Capture('measurements.png') then Exit; NextAt := Sec + 1; end;
          20: // the profile of the longer measurement alone
            begin
              F.lvMeasure.ClearSelection;
              if F.lvMeasure.Items.Count > 0 then
              begin
                F.lvMeasure.Items[0].Selected := True;
                F.lvMeasure.Items[0].Focused := True;
              end;
              NextAt := Sec + 2;
              FWaitUntil := Sec + 60;
            end;
          21: // lines are resolved in the background
            begin
              if (F.lvProfile.Items.Count < 2) and (Sec < FWaitUntil) then Exit;
              Log('profile rows ' + IntToStr(F.lvProfile.Items.Count));
              F.pnlProfile.Height := MulDiv(330, F.CurrentPPI, 96); // room for the tree
              // a line below the root, so the call chain under the list has something to show
              Found := -1;
              for i := 1 to F.lvProfile.Items.Count - 1 do
                if Pos('.pas:', F.lvProfile.Items[i].SubItems.Text) > 0 then
                begin
                  Found := i;
                  Break;
                end;
              if Found >= 0 then
              begin
                F.lvProfile.Items[Found].Selected := True;
                F.lvProfile.Items[Found].Focused := True;
              end;
              if F.lvProfile.Items.Count > 0 then
                F.lvProfile.Items[0].MakeVisible(False);
              NextAt := Sec + 3;
            end;
          22: begin if not Capture('profile.png') then Exit; NextAt := Sec + 1; end;
          23:
            begin
              F.SaveReport(FOut + '\report.html');
              Log('report saved');
              FState := 90; FTicks := 0;
            end;
        end;
        Inc(FPhase);
      end;
    90: // finish
      begin
        FState := 91; FTicks := 0; // Terminate pumps messages
        P := Dbg.CurrentProcess;
        if P <> nil then
        begin
          P.Terminate;
          Log('process terminated');
        end;
      end;
    91:
      if FTicks > 6 then
      begin
        Log('closing IDE');
        FState := 92;
        PostMessage(Application.MainForm.Handle, WM_CLOSE, 0, 0);
      end;
    92:
      if FTicks > 40 then
      begin
        Log('IDE did not close; terminating');
        FState := 93;
        TerminateProcess(GetCurrentProcess, 0);
      end;
  end;
end;

procedure Register;
begin
  if (GDriver = nil) and FileExists(ConfigFile) then
    GDriver := TDriver.Create;
end;

end.
