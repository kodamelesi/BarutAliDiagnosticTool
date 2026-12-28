program SqlDemo;

{ The FireDAC agent is linked only into Debug builds. Its folder (..\..\agent)
  is on the project's search path. }

uses
  Vcl.Forms,
  {$IFDEF DEBUG} DiagAgent.FireDac, {$ENDIF}
  SqlDemo.Main in 'SqlDemo.Main.pas';

{$R *.res}

begin
  Randomize;
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
end.
