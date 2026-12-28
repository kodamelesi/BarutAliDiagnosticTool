unit BarutAliDiag.Icons;

{ Dugme ikonlari. Kaynak SVG'ler icons\buttons altindadir ve pakete gomulur;
  ekran olceginde, dugmenin o durumdaki yazi rengiyle cizilir. }

interface

uses
  System.Classes, Vcl.Controls, Vcl.StdCtrls, Vcl.Themes;

type
  TButtonIcon = (biStart, biStop, biPause, biResume, biClear, biReport, biCount, biReset);

  TButtonIcons = class(TComponent)
  private
    FList: TImageList;
  public
    constructor Create(AOwner: TComponent); override;
    { Tema veya olcek degisince yeniden cagrilir; dugmeler kendiliginden yenilenir }
    procedure Build(AStyle: TCustomStyleServices; ASize: Integer);
    procedure Assign(AButton: TButton; AIcon: TButtonIcon); reintroduce;
  end;

implementation

uses
  Winapi.Windows, System.SysUtils, System.Types, System.UITypes, System.Skia,
  System.RegularExpressions, Vcl.Graphics, Vcl.ImgList;

type
  TIconState = (isNormal, isHot, isPressed, isDefault, isDisabled);

const
  NAMES: array[TButtonIcon] of string = ('START', 'STOP', 'PAUSE', 'RESUME', 'CLEAR',
    'REPORT', 'COUNT', 'RESET');
  DETAILS: array[TIconState] of TThemedButton = (tbPushButtonNormal, tbPushButtonHot,
    tbPushButtonPressed, tbPushButtonDefaulted, tbPushButtonDisabled);

function LoadSvg(AIcon: TButtonIcon): string;
var
  R: TResourceStream;
  B: TBytes;
begin
  R := TResourceStream.Create(HInstance, 'BTN_' + NAMES[AIcon], RT_RCDATA);
  try
    SetLength(B, R.Size);
    R.ReadBuffer(B, Length(B));
    Result := TEncoding.UTF8.GetString(B);
  finally
    R.Free;
  end;
end;

procedure RenderSvg(const ASvg: string; ABitmap: TBitmap);
var
  Surface: ISkSurface;
  Dom: ISkSVGDOM;
  Pixels: TBytes;
  y, Size: Integer;
begin
  Size := ABitmap.Width;
  Surface := TSkSurface.MakeRaster(Size, Size);
  Surface.Canvas.Clear(TAlphaColors.Null);
  Dom := TSkSVGDOM.Make(ASvg);
  if Dom <> nil then
  begin
    Surface.Canvas.Scale(Size / 16, Size / 16);
    Dom.SetContainerSize(TSizeF.Create(16, 16));
    Dom.Render(Surface.Canvas);
  end;
  SetLength(Pixels, Size * Size * 4);
  // resim listesi rengi alfayla carpilmamis ister
  Surface.ReadPixels(TSkImageInfo.Create(Size, Size, TSkColorType.BGRA8888,
    TSkAlphaType.Unpremul), Pixels, Size * 4);
  for y := 0 to Size - 1 do
    Move(Pixels[y * Size * 4], ABitmap.ScanLine[y]^, Size * 4);
end;

constructor TButtonIcons.Create(AOwner: TComponent);
begin
  inherited;
  FList := TImageList.Create(Self);
  FList.ColorDepth := cd32Bit;
end;

procedure TButtonIcons.Build(AStyle: TCustomStyleServices; ASize: Integer);
var
  Icon: TButtonIcon;
  State: TIconState;
  Colors: array[TIconState] of string;
  C: TColor;
  Svg, Colored: string;
  B: TBitmap;
begin
  for State := Low(TIconState) to High(TIconState) do
  begin
    if (AStyle = nil) or
       not AStyle.GetElementColor(AStyle.GetElementDetails(DETAILS[State]), ecTextColor, C) then
      if State = isDisabled then
        C := clGrayText
      else
        C := clBtnText;
    C := ColorToRGB(C);
    Colors[State] := Format('#%.2x%.2x%.2x', [GetRValue(C), GetGValue(C), GetBValue(C)]);
  end;

  FList.BeginUpdate;
  B := TBitmap.Create;
  try
    FList.Clear;
    FList.SetSize(ASize, ASize);
    B.PixelFormat := pf32bit;
    B.SetSize(ASize, ASize);
    for Icon := Low(TButtonIcon) to High(TButtonIcon) do
    begin
      Svg := LoadSvg(Icon);
      for State := Low(TIconState) to High(TIconState) do
      begin
        Colored := Svg.Replace('currentColor', Colors[State]);
        // yesil ve kirmizi, renkli veya soluk dugme zemininde okunmaz
        if State in [isPressed, isDefault, isDisabled] then
          Colored := TRegEx.Replace(Colored, '#(2FA860|E0504A)', Colors[State]);
        RenderSvg(Colored, B);
        FList.Add(B, nil);
      end;
    end;
  finally
    B.Free;
    FList.EndUpdate;
  end;
end;

procedure TButtonIcons.Assign(AButton: TButton; AIcon: TButtonIcon);
var
  First: Integer;
begin
  First := Ord(AIcon) * (Ord(High(TIconState)) + 1);
  if (AButton.Images = FList) and (AButton.ImageIndex = First) then
    Exit;
  AButton.Images := FList;
  AButton.ImageMargins.Left := MulDiv(5, AButton.CurrentPPI, 96);
  AButton.HotImageIndex := First + Ord(isHot);
  AButton.PressedImageIndex := First + Ord(isPressed);
  AButton.SelectedImageIndex := First + Ord(isDefault);
  AButton.DisabledImageIndex := First + Ord(isDisabled);
  AButton.ImageIndex := First;
end;

end.
