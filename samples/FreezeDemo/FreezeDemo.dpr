program FreezeDemo;

{ Needs no agent: freezes, CPU, memory, GDI and exceptions are read from
  outside by the panel. }

uses
  Vcl.Forms,
  FreezeDemo.Main in 'FreezeDemo.Main.pas';

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
end.
