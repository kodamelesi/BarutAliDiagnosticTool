program RestDemo;

{ RestDemo.Main calls DiagExecute from DiagAgent.Rest, so the agent is used in
  every build; when the panel is not open it simply runs the request. Its
  folder (..\..\agent) is on the project's search path. }

uses
  Vcl.Forms,
  RestDemo.Main in 'RestDemo.Main.pas';

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
end.
