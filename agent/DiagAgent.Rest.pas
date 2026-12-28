unit DiagAgent.Rest;

{ One-line instrumentation for TRESTRequest.
  In your central HTTP layer call `DiagExecute(RESTRequest)` instead of
  `RESTRequest.Execute`: request/response, duration and error go to the
  BarutAli Diagnostic Tool panel. When the panel is closed it behaves exactly
  like Execute (logging is skipped at no cost).
  This unit is added to the target APPLICATION, not to the IDE package. }

interface

uses
  System.SysUtils, REST.Client;

procedure DiagExecute(ARequest: TCustomRESTRequest);

{ ExecuteAsync karsiligi: handler'lari sararak sure/istek/yanit loglar.
  Parametre sirasi TRESTRequest.ExecuteAsync ile birebir aynidir:
    RESTRequest.ExecuteAsync(Tamamlanma, True, True, Hata)
  yerine
    DiagExecuteAsync(RESTRequest, Tamamlanma, True, True, Hata)  }
function DiagExecuteAsync(ARequest: TCustomRESTRequest;
  ACompletionHandler: TProc = nil;
  ASynchronized: Boolean = True;
  AFreeThread: Boolean = True;
  ACompletionHandlerWithError: TProc<TObject> = nil): TRESTExecutionThread;

implementation

uses
  System.Classes, System.TypInfo, System.Diagnostics,
  REST.Types, DiagAgent.Http;

function MethodToStr(ARequest: TCustomRESTRequest): string;
begin
  Result := GetEnumName(TypeInfo(TRESTRequestMethod), Ord(ARequest.Method));
  if Result.StartsWith('rm') then
    Delete(Result, 1, 2); // rmGET -> GET
end;

function FullUrl(ARequest: TCustomRESTRequest): string;
begin
  try
    Result := ARequest.GetFullRequestURL(True);
  except
    if ARequest.Client <> nil then
      Result := ARequest.Client.BaseURL + '/' + ARequest.Resource
    else
      Result := ARequest.Resource;
  end;
end;

function RequestBodyText(ARequest: TCustomRESTRequest): string;
var
  i: Integer;
  P: TRESTRequestParameter;
  SB: TStringBuilder;
begin
  SB := TStringBuilder.Create;
  try
    for i := 0 to ARequest.Params.Count - 1 do
    begin
      P := ARequest.Params[i];
      if SB.Length > 0 then
        SB.AppendLine;
      SB.Append('[').Append(GetEnumName(TypeInfo(TRESTRequestParameterKind),
        Ord(P.Kind))).Append('] ');
      if P.Name <> '' then
        SB.Append(P.Name).Append(' = ');
      SB.Append(P.Value);
    end;
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

procedure DiagExecute(ARequest: TCustomRESTRequest);
var
  SW: TStopwatch;
  Active: Boolean;
  Url, Method, ReqBody: string;
begin
  Active := DiagAgentActive;
  if Active then
  begin
    Url := FullUrl(ARequest);
    Method := MethodToStr(ARequest);
    ReqBody := RequestBodyText(ARequest);
  end;

  SW := TStopwatch.StartNew;
  try
    ARequest.Execute;
  except
    on E: Exception do
    begin
      if Active then
        DiagLogHttp(Method, Url, 0, Integer(SW.ElapsedMilliseconds),
          ReqBody, '', E.ClassName + ': ' + E.Message);
      raise;
    end;
  end;

  if Active then
    DiagLogHttp(Method, Url, ARequest.Response.StatusCode,
      Integer(SW.ElapsedMilliseconds), ReqBody, ARequest.Response.Content, '');
end;

function DiagExecuteAsync(ARequest: TCustomRESTRequest;
  ACompletionHandler: TProc;
  ASynchronized: Boolean;
  AFreeThread: Boolean;
  ACompletionHandlerWithError: TProc<TObject>): TRESTExecutionThread;
var
  SW: TStopwatch;
  Active: Boolean;
  Url, Method, ReqBody: string;
begin
  Active := DiagAgentActive;
  if Active then
  begin
    // istek bilgilerini cagiran thread'de topla (handler baska thread'de kosabilir)
    Url := FullUrl(ARequest);
    Method := MethodToStr(ARequest);
    ReqBody := RequestBodyText(ARequest);
  end;

  SW := TStopwatch.StartNew;
  Result := ARequest.ExecuteAsync(
    procedure
    begin
      if Active then
        DiagLogHttp(Method, Url, ARequest.Response.StatusCode,
          Integer(SW.ElapsedMilliseconds), ReqBody,
          ARequest.Response.Content, '');
      if Assigned(ACompletionHandler) then
        ACompletionHandler();
    end,
    ASynchronized, AFreeThread,
    procedure(AObject: TObject)
    var
      Err, Resp: string;
      Status: Integer;
    begin
      if Active then
      begin
        if AObject is Exception then
          Err := AObject.ClassName + ': ' + Exception(AObject).Message
        else if AObject <> nil then
          Err := AObject.ClassName
        else
          Err := 'Bilinmeyen hata';
        Status := 0;
        Resp := '';
        try
          Status := ARequest.Response.StatusCode;
          Resp := ARequest.Response.Content;
        except
          // yanit henuz olusmamis olabilir
        end;
        DiagLogHttp(Method, Url, Status, Integer(SW.ElapsedMilliseconds),
          ReqBody, Resp, Err);
      end;
      if Assigned(ACompletionHandlerWithError) then
        ACompletionHandlerWithError(AObject);
    end);
end;

end.
