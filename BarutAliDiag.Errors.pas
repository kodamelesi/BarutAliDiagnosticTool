unit BarutAliDiag.Errors;

{ Debugger programi bir exception'da durdurdugunda hatanin sinifini, mesajini ve
  cagri yiginini okur.

  Yigin ToolsAPI'den gelir. ToolsAPI sinif ve mesaji vermez; bunlar IDE'nin
  Event Log penceresinden, o yoksa hata bildirim penceresinden okunur. Delphi'nin
  durmadigi hatalar (yok sayilan turler, 'Notify on language exceptions' kapali)
  hicbirinde gorunmez, dolayisiyla burada da yoktur. }

interface

uses
  ToolsAPI;

type
  TStackFrame = record
    Name: string;
    FileName: string; // kaynak bilgisi yoksa bos
    Line: Integer;
  end;

  TCaughtError = record
    ErrorClass: string;
    Message: string;
    ThreadId: Cardinal;
    Frames: TArray<TStackFrame>;
    Source: Integer; // Frames icinde programin kendi kodundaki ilk satir; -1: yok
    function Location: string;
  end;

  TErrorCatcher = class
  private
    FActive: Boolean;     // durus suruyor
    FReported: Boolean;   // bu durus icin kayit verildi
    FHaveStack: Boolean;
    FCurrent: TCaughtError;
    FLogIndex: Integer;   // Event Log'da kullanilan son satir
    FRtlSource: string;
    function ReadStack(const AProcess: IOTAProcess): Boolean;
    function ReadMessage(APid: Cardinal): Boolean;
    procedure Parse(const AText: string);
  public
    constructor Create;
    { Debugger durumuna bakar; yeni bir hata tamamlandiysa True }
    function Poll(out AError: TCaughtError): Boolean;
  end;

implementation

uses
  System.SysUtils, System.StrUtils, System.Rtti, System.RegularExpressions,
  Vcl.Forms, Vcl.StdCtrls, Winapi.Windows;

const
  MAX_FRAMES = 20;

function FindForm(const AClassName: string): TCustomForm;
var
  i: Integer;
begin
  for i := 0 to Screen.CustomFormCount - 1 do
    if Screen.CustomForms[i].ClassNameIs(AClassName) then
      Exit(Screen.CustomForms[i]);
  Result := nil;
end;

{ '#$D' ve parametre degerlerini atar: 'Work.Derin('x')' -> 'Work.Derin',
  ':001e67c9 StrToInt + $31' -> 'StrToInt' }
function CleanFrame(const AHeader: string): string;
var
  P: Integer;
begin
  Result := Trim(AHeader);
  if StartsText(':', Result) then
  begin
    P := Pos(' ', Result);
    if P > 0 then
      Result := Trim(Copy(Result, P + 1, MaxInt));
  end;
  P := Pos('(', Result);
  if P > 1 then
    SetLength(Result, P - 1);
  P := Pos(' + ', Result);
  if P > 1 then
    SetLength(Result, P - 1);
  if StartsStr('; ', Result) then
    Result := ExtractFileName(Copy(Result, 3, MaxInt));
end;

{ 'raise' deyiminin kendi ic cagrilari; yiginda bilgi vermez }
function IsRaiseFrame(const AName: string): Boolean;
begin
  Result := EndsText('RaiseException', AName) or MatchText(AName,
    ['@InternalRaiseAtExcept', '@RaiseExcept', '@RaiseAtExcept']);
end;

{ TCaughtError }

function TCaughtError.Location: string;
begin
  if Source < 0 then
    Result := ''
  else
    Result := Format('%s:%d', [ExtractFileName(Frames[Source].FileName),
      Frames[Source].Line]);
end;

{ TErrorCatcher }

constructor TErrorCatcher.Create;
begin
  inherited;
  FLogIndex := -1;
  FRtlSource := IncludeTrailingPathDelimiter(
    (BorlandIDEServices as IOTAServices).GetRootDirectory) + 'source\';
end;

function TErrorCatcher.ReadStack(const AProcess: IOTAProcess): Boolean;
var
  T: IOTAThread;
  i, N: Integer;
  F: TStackFrame;
begin
  Result := False;
  T := AProcess.CurrentThread;
  if (T = nil) or (T.StartCallStackAccess <> csAccessible) then
    Exit;
  try
    FCurrent.ThreadId := T.OSThreadID;
    N := T.CallCount;
    if N > MAX_FRAMES then
      N := MAX_FRAMES;
    for i := 1 to N do
    begin
      T.GetCallPos(i, F.FileName, F.Line);
      F.Name := CleanFrame(T.CallHeaders[i]);
      if (F.FileName = '') and ((F.Name = '') or (F.Name = ';') or
         IsRaiseFrame(F.Name)) then
        Continue;
      if (FCurrent.Source < 0) and (F.FileName <> '') and (F.Line > 0) and
         not StartsText(FRtlSource, F.FileName) then
        FCurrent.Source := Length(FCurrent.Frames);
      FCurrent.Frames := FCurrent.Frames + [F];
    end;
    Result := True;
  finally
    T.EndCallStackAccess;
  end;
end;

procedure TErrorCatcher.Parse(const AText: string);
const
  CODES: array[0..5, 0..1] of string = (
    ('$C0000005', 'EAccessViolation'), ('$C0000094', 'EDivByZero'),
    ('$C0000095', 'EIntOverflow'), ('$C00000FD', 'EStackOverflow'),
    ('$C000008E', 'EZeroDivide'), ('$C0000096', 'EPrivilege'));
var
  M: TMatch;
  i: Integer;
begin
  M := TRegEx.Match(AText, 'exception class (\S+) with message\s+''(.*)''\.',
    [roIgnoreCase, roSingleLine]);
  if not M.Success then
  begin
    FCurrent.Message := Trim(AText);
    Exit;
  end;
  FCurrent.ErrorClass := M.Groups[1].Value;
  if StartsText('0x', FCurrent.ErrorClass) then // 64 bit debugger
    FCurrent.ErrorClass := '$' + Copy(FCurrent.ErrorClass, 3, MaxInt);
  FCurrent.Message := M.Groups[2].Value;
  for i := 0 to High(CODES) do
    if SameText(FCurrent.ErrorClass, CODES[i, 0]) then
      FCurrent.ErrorClass := CODES[i, 1];
end;

{ Event Log formunun uyeleri belgelenmemistir; RTTI ile ada gore bulunur, biri
  yoksa bildirim penceresine dusulur. }
function TErrorCatcher.ReadMessage(APid: Cardinal): Boolean;
var
  Form: TCustomForm;
  Ctx: TRttiContext;
  Prop: TRttiProperty;
  Method: TRttiMethod;
  i, Count: Integer;
  Text: string;
begin
  Form := FindForm('TDebugLogView');
  if Form <> nil then
  begin
    Prop := Ctx.GetType(Form.ClassType).GetProperty('EventCount');
    Method := Ctx.GetType(Form.ClassType).GetMethod('GetEvent');
    if (Prop <> nil) and (Method <> nil) then
    begin
      Count := Prop.GetValue(Form).AsInteger;
      if Count <= FLogIndex then
        FLogIndex := -1; // liste temizlenmis
      for i := Count - 1 downto FLogIndex + 1 do
      begin
        if i < Count - 50 then
          Break;
        Text := Method.Invoke(Form, [i]).AsString;
        if ContainsText(Text, 'exception class ') and
           ContainsStr(Text, Format('(%d)', [APid])) then
        begin
          FLogIndex := i;
          Parse(Text);
          Exit(True);
        end;
      end;
    end;
  end;

  Form := FindForm('TExceptionNotificationDlg');
  if (Form <> nil) and Form.Visible and
     (Form.FindComponent('MeExceptionMessage') is TCustomMemo) then
  begin
    Text := TCustomMemo(Form.FindComponent('MeExceptionMessage')).Lines.Text;
    if Trim(Text) <> '' then
    begin
      Parse(Text);
      Exit(True);
    end;
  end;
  Result := False;
end;

function TErrorCatcher.Poll(out AError: TCaughtError): Boolean;
var
  DebugSvc: IOTADebuggerServices;
  Proc: IOTAProcess;
  Stopped, HaveMessage: Boolean;
begin
  Result := False;
  if not Supports(BorlandIDEServices, IOTADebuggerServices, DebugSvc) then
    Exit;
  Stopped := False;
  try
    Proc := DebugSvc.CurrentProcess;
    Stopped := (Proc <> nil) and (Proc.ProcessState = psException);
    if Stopped and not FActive then
    begin
      FActive := True;
      FReported := False;
      FHaveStack := False;
      FCurrent := Default(TCaughtError);
      FCurrent.Source := -1;
    end;
    if Stopped and not FReported then
    begin
      if not FHaveStack then
        FHaveStack := ReadStack(Proc);
      HaveMessage := (FCurrent.Message <> '') or (FCurrent.ErrorClass <> '') or
        ReadMessage(Proc.OSProcessId);
      Result := FHaveStack and HaveMessage;
    end;
  except
    // surec o anda bitiyor olabilir; elde ne varsa asagida yazilir
  end;
  if not Stopped and FActive then
  begin
    FActive := False;
    Result := not FReported and (FHaveStack or (FCurrent.Message <> '') or
      (FCurrent.ErrorClass <> ''));
  end;
  if Result then
  begin
    FReported := True;
    if FCurrent.ErrorClass = '' then
      FCurrent.ErrorClass := 'Exception';
    AError := FCurrent;
  end;
end;

end.
