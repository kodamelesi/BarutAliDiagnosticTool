unit BarutAliDiag.Register;

{ IDE entegrasyonu: Tools menusune "BarutAli Diagnostic Tool" komutu ekler,
  dockable paneli desktop'a kaydeder ve debugger notifier'i kurar. }

interface

procedure Register;

implementation

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.UITypes,
  Vcl.Menus, Vcl.Forms, Vcl.Graphics, Vcl.Controls, Vcl.ImgList, Vcl.Themes,
  ToolsAPI, DeskUtil,
  BarutAliDiag.Form, BarutAliDiag.Notifier, BarutAliDiag.Lang;

const
  SPluginTitle = 'BarutAli Diagnostic Tool';
  SPluginDesc = 'Diagnostics for the process being debugged: CPU, memory, freezes, HTTP, SQL, object counts and profiling';

var
  GMenuItem: TMenuItem = nil;
  GHandler: TComponent = nil;
  GAboutIndex: Integer = -1;
  { Splash/about servisleri bitmap'in sahipligini almaz; paket omru boyunca
    canli tutulup finalization'da serbest birakilir. }
  GSplashBmp: TBitmap = nil;
  GAboutBmp24: TBitmap = nil;
  GAboutBmp48: TBitmap = nil;

{ Paketin surumu (dproj'daki FileVersion); okunamazsa bos }
function PluginVersion: string;
var
  FileName: array[0..MAX_PATH] of Char;
  InfoSize, Dummy: DWORD;
  Buffer: TBytes;
  FixedInfo: PVSFixedFileInfo;
  FixedLen: UINT;
begin
  Result := '';
  GetModuleFileName(HInstance, FileName, MAX_PATH);
  InfoSize := GetFileVersionInfoSize(FileName, Dummy);
  if InfoSize = 0 then
    Exit;
  SetLength(Buffer, InfoSize);
  if not GetFileVersionInfo(FileName, 0, InfoSize, Buffer) or
     not VerQueryValue(Buffer, '\', Pointer(FixedInfo), FixedLen) then
    Exit;
  Result := Format(' %d.%d.%d', [HiWord(FixedInfo.dwFileVersionMS),
    LoWord(FixedInfo.dwFileVersionMS), HiWord(FixedInfo.dwFileVersionLS)]);
end;

function LoadIconBmp(const AResName: string): TBitmap;
begin
  Result := TBitmap.Create;
  Result.LoadFromResourceName(HInstance, AResName);
end;

type
  TDiagMenuHandler = class(TComponent)
  public
    procedure Execute(Sender: TObject);
  end;

procedure TDiagMenuHandler.Execute(Sender: TObject);
begin
  ShowBarutAliDiagToolForm;
end;

{ IDE temasi koyuysa acik renkli, acik temada koyu renkli uygulama ikonu. }
function MenuIconName: string;
var
  Theming: IOTAIDEThemingServices;
  C: TColor;
begin
  Result := 'APP_LIGHT';
  if Supports(BorlandIDEServices, IOTAIDEThemingServices, Theming) and
     Theming.IDEThemingEnabled then
  begin
    C := ColorToRGB(Theming.StyleServices.GetSystemColor(clBtnFace));
    if GetRValue(C) * 299 + GetGValue(C) * 587 + GetBValue(C) * 114 < 128000 then
      Result := 'APP_DARK';
  end;
end;

{ 16x16 alpha kanalli ikonu IDE image list'e ekler. }
function AddMenuIcon(const AServices: INTAServices): Integer;
var
  IL: TImageList;
  Ico: TIcon;
begin
  Result := -1;
  IL := TImageList.Create(nil);
  Ico := TIcon.Create;
  try
    IL.ColorDepth := cd32Bit;
    IL.DrawingStyle := dsTransparent;
    IL.Width := 16;
    IL.Height := 16;
    Ico.Handle := LoadImage(HInstance, PChar(MenuIconName), IMAGE_ICON, 16, 16,
      LR_DEFAULTCOLOR);
    if Ico.Handle = 0 then
      Exit;
    IL.AddIcon(Ico);
    Result := AServices.AddImages(IL, 'BarutAliDiagToolMenu');
  finally
    Ico.Free;
    IL.Free;
  end;
end;

procedure AddIDEMenu;
var
  Services: INTAServices;
  ToolsMenu: TMenuItem;
  Handler: TDiagMenuHandler;
  i: Integer;
begin
  if not Supports(BorlandIDEServices, INTAServices, Services) then
    Exit;

  ToolsMenu := nil;
  for i := 0 to Services.MainMenu.Items.Count - 1 do
    if SameText(Services.MainMenu.Items[i].Name, 'ToolsMenu') then
    begin
      ToolsMenu := Services.MainMenu.Items[i];
      Break;
    end;
  if ToolsMenu = nil then
    Exit;

  Handler := TDiagMenuHandler.Create(nil);
  GHandler := Handler;
  GMenuItem := TMenuItem.Create(nil);
  GMenuItem.Name := 'miBarutAliDiagTool';
  GMenuItem.Caption := SPluginTitle;
  GMenuItem.OnClick := Handler.Execute;
  GMenuItem.ImageIndex := AddMenuIcon(Services);
  ToolsMenu.Insert(0, GMenuItem);
end;

procedure AddAboutBox;
var
  AboutSvc: IOTAAboutBoxServices;
begin
  if not Supports(BorlandIDEServices, IOTAAboutBoxServices, AboutSvc) then
    Exit;
  GAboutBmp24 := LoadIconBmp('APP_SPLASH24');
  GAboutBmp48 := LoadIconBmp('APP_ABOUT48');
  GAboutIndex := AboutSvc.AddPluginInfo(SPluginTitle, Tx(SPluginDesc),
    TGraphicArray.Create(GAboutBmp24, GAboutBmp48));
end;

procedure RemoveAboutBox;
var
  AboutSvc: IOTAAboutBoxServices;
begin
  if (GAboutIndex >= 0) and
    Supports(BorlandIDEServices, IOTAAboutBoxServices, AboutSvc) then
    AboutSvc.RemovePluginInfo(GAboutIndex);
  GAboutIndex := -1;
end;

procedure Register;
var
  ThemeSvc: IOTAIDEThemingServices;
begin
  { ListView/scrollbar gibi kontrollerin IDE temasiyla boyanmasi icin }
  if Supports(BorlandIDEServices, IOTAIDEThemingServices, ThemeSvc) then
    ThemeSvc.RegisterFormClass(TBarutAliDiagToolForm);
  { IDE, F9 ile Debug Layout'a gecerken ve acilista paneli kendisi olusturup
    yerine koyabilsin. Adlar ayni olmazsa panelin yeri bos kalir. }
  if Assigned(RegisterFieldAddress) then
    RegisterFieldAddress(DIAG_FORM_NAME, @BarutAliDiagToolForm);
  RegisterDesktopFormClass(TBarutAliDiagToolForm, DIAG_FORM_NAME, DIAG_FORM_NAME);
  AddIDEMenu;
  AddAboutBox;
  InstallDebugNotifier;
end;

initialization
  { Splash ekrani yalnizca paket yuklenirken (initialization) kayit kabul eder }
  if Assigned(SplashScreenServices) then
  begin
    GSplashBmp := LoadIconBmp('APP_SPLASH24');
    SplashScreenServices.AddPluginBitmap(SPluginTitle + PluginVersion,
      TGraphicArray.Create(GSplashBmp));
  end;

finalization
  if Assigned(UnregisterFieldAddress) then
    UnregisterFieldAddress(@BarutAliDiagToolForm);
  RemoveDebugNotifier;
  StopKeepPanelOpen;
  RemoveAboutBox;
  FreeAndNil(GMenuItem);
  FreeAndNil(GHandler);
  FreeAndNil(GSplashBmp);
  FreeAndNil(GAboutBmp24);
  FreeAndNil(GAboutBmp48);
  if BarutAliDiagToolForm <> nil then
    BarutAliDiagToolForm.Free;

end.
