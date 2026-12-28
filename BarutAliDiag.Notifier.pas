unit BarutAliDiag.Notifier;

{ IDE debugger olaylarini dinler ve tanilama paneline iletir:
  surec baslama/bitme (PID yakalama) + breakpoint ekleme/silme. }

interface

procedure InstallDebugNotifier;
procedure RemoveDebugNotifier;

implementation

uses
  System.SysUtils, ToolsAPI, BarutAliDiag.Form, BarutAliDiag.Lang;

type
  TDiagDebugNotifier = class(TNotifierObject, IOTANotifier, IOTADebuggerNotifier,
    IOTADebuggerNotifier90)
  public
    procedure ProcessCreated(const Process: IOTAProcess);
    procedure ProcessDestroyed(const Process: IOTAProcess);
    procedure BreakpointAdded(const Breakpoint: IOTABreakpoint);
    procedure BreakpointDeleted(const Breakpoint: IOTABreakpoint);
    { IOTADebuggerNotifier90 }
    procedure BreakpointChanged(const Breakpoint: IOTABreakpoint);
    procedure CurrentProcessChanged(const Process: IOTAProcess);
    procedure ProcessStateChanged(const Process: IOTAProcess);
    function BeforeProgramLaunch(const Project: IOTAProject): Boolean;
    procedure ProcessMemoryChanged;
  end;

var
  GNotifierIndex: Integer = -1;

procedure TDiagDebugNotifier.ProcessCreated(const Process: IOTAProcess);
begin
  KeepPanelOpen;
  if (BarutAliDiagToolForm <> nil) and (Process <> nil) then
    BarutAliDiagToolForm.AttachProcess(SafeProcessId(Process));
end;

procedure TDiagDebugNotifier.ProcessDestroyed(const Process: IOTAProcess);
var
  Pid: Cardinal;
begin
  KeepPanelOpen;
  if BarutAliDiagToolForm <> nil then
    if Process <> nil then
    begin
      { PID okunamazsa panel, surecin bittigini zamanlayicisinda gorur }
      Pid := SafeProcessId(Process);
      if Pid <> 0 then
        BarutAliDiagToolForm.DetachProcess(Pid);
    end
    else
      BarutAliDiagToolForm.DetachProcess(0);
end;

procedure TDiagDebugNotifier.BreakpointAdded(const Breakpoint: IOTABreakpoint);
begin
  if (BarutAliDiagToolForm <> nil) and (Breakpoint <> nil) then
    BarutAliDiagToolForm.AddEvent(Tx('Breakpoint added'),
      Format('%s:%d', [ExtractFileName(Breakpoint.FileName),
        Breakpoint.LineNumber]));
end;

procedure TDiagDebugNotifier.BreakpointDeleted(const Breakpoint: IOTABreakpoint);
begin
  if (BarutAliDiagToolForm <> nil) and (Breakpoint <> nil) then
    BarutAliDiagToolForm.AddEvent(Tx('Breakpoint deleted'),
      Format('%s:%d', [ExtractFileName(Breakpoint.FileName),
        Breakpoint.LineNumber]));
end;

procedure TDiagDebugNotifier.BreakpointChanged(const Breakpoint: IOTABreakpoint);
begin
end;

procedure TDiagDebugNotifier.CurrentProcessChanged(const Process: IOTAProcess);
begin
end;

{ Breakpoint, adimlama ve exception duruslari donma sayilmasin }
procedure TDiagDebugNotifier.ProcessStateChanged(const Process: IOTAProcess);
begin
  if BarutAliDiagToolForm <> nil then
  begin
    BarutAliDiagToolForm.CheckDebuggerStop;
    BarutAliDiagToolForm.CheckError;
  end;
end;

function TDiagDebugNotifier.BeforeProgramLaunch(const Project: IOTAProject): Boolean;
begin
  Result := True;
end;

procedure TDiagDebugNotifier.ProcessMemoryChanged;
begin
end;

procedure InstallDebugNotifier;
var
  DebugSvc: IOTADebuggerServices;
begin
  if (GNotifierIndex < 0) and
     Supports(BorlandIDEServices, IOTADebuggerServices, DebugSvc) then
    GNotifierIndex := DebugSvc.AddNotifier(TDiagDebugNotifier.Create);
end;

procedure RemoveDebugNotifier;
var
  DebugSvc: IOTADebuggerServices;
begin
  if (GNotifierIndex >= 0) and
     Supports(BorlandIDEServices, IOTADebuggerServices, DebugSvc) then
  begin
    DebugSvc.RemoveNotifier(GNotifierIndex);
    GNotifierIndex := -1;
  end;
end;

end.
