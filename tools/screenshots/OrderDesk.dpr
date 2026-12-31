program OrderDesk;
uses
  DiagAgent.Alloc,
  DiagAgent.FireDac,
  Vcl.Forms,
  OrderDesk.Main in 'OrderDesk.Main.pas';
begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
end.
