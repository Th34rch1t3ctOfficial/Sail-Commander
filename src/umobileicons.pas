{
   Double Commander
   -------------------------------------------------------------------------
   Icons which can be chosen for a bookmark: the icons of Double Commander
   and, on a phone, the icons of Sailfish OS

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.

   This program is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
   GNU General Public License for more details.

   You should have received a copy of the GNU General Public License
   along with this program. If not, see <http://www.gnu.org/licenses/>.
}

unit uMobileIcons;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Graphics;

const
  MOBILE_BOOKMARK_ICON = 'mobile-bookmarks';

{en
   Loads an icon by its name in the theme or by its path,
   the common icon of the bookmarks is used when it does not exist.
}
function MobileNamedIcon(const AIcon: String; ASize: Integer): TBitmap;
{en
   Lets the user choose an icon.
   @param(AIcon Chosen icon, empty for the common one)
}
function MobileChooseIcon(var AIcon: String): Boolean;
{en
   Changes the name and the icon of a bookmark in a small window
}
function MobileEditBookmark(var AName, AIcon: String): Boolean;
{en
   Finds an icon of an application, Sailfish OS keeps some of them in its own theme
}
function MobileAppIconFile(const AName: String): String;

implementation

uses
  Controls, Forms, ExtCtrls, StdCtrls, Buttons, ButtonPanel, Math, GraphType, IntfGraphics, FPImage,
  uPixMapManager, uGraphics, uGlobsPaths, uGlobs, uLng, uMobile, DCOSUtils;

const
  SILICA_THEMES = '/usr/share/themes/';
  HICOLOR_ICONS = '/usr/share/icons/hicolor/';
  SILICA_SCALES: array[0..5] of String = ('z2.0', 'z1.75', 'z1.5', 'z1.5-large', 'z1.25', 'z1.0');
  // Icons of the tool bar are drawn in the color of a text
  SILICA_MONO = 'icon-m-';

type

  { TMobileIconGrid }

  TMobileIconGrid = class(TCustomControl)
  private
    FNames: TStringList;     // Objects are loaded icons
    FOffset, FDownY, FDownOffset: Integer;
    FLastY, FSpeed: Integer;
    FDown, FDragging: Boolean;
    FCurrent: String;
    FOnChoose: TNotifyEvent;
    tmMove: TTimer;
    function Columns: Integer;
    function CellSize: Integer;
    procedure SetOffset(AValue: Integer);
    procedure tmMoveTimer(Sender: TObject);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Assign(AList: TStrings); reintroduce;
  end;

  { TMobileIconForm }

  TMobileIconForm = class(TForm)
  private
    FTop: TPaintBox;
    FGrid: TMobileIconGrid;
    FLists: array[0..1] of TStringList;
    FPage: Integer;
    procedure TopPaint(Sender: TObject);
    procedure TopMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure GridChoose(Sender: TObject);
  public
    constructor CreateChooser(const AIcon: String);
    procedure AutoAdjustLayout(AMode: TLayoutAdjustmentPolicy; const AFromPPI, AToPPI,
      AOldFormWidth, ANewFormWidth: Integer); override;
    destructor Destroy; override;
  end;

  { TMobileBookmarkForm }

  TMobileBookmarkForm = class(TForm)
  private
    FPanel: TPanel;
    FButton: TSpeedButton;
    FEdit: TEdit;
    FButtons: TButtonPanel;
    FIcon: String;
    procedure ShowIcon;
    procedure IconClick(Sender: TObject);
  public
    constructor CreateEditor(const AName, AIcon: String);
    procedure AutoAdjustLayout(AMode: TLayoutAdjustmentPolicy; const AFromPPI, AToPPI,
      AOldFormWidth, ANewFormWidth: Integer); override;
  end;

procedure PaintMono(ABitmap: TBitmap; AColor: TColor);
var
  X, Y: Integer;
  AImage: TLazIntfImage;
  APixel, AText: TFPColor;
begin
  AText:= TColorToFPColor(ColorToRGB(AColor));
  AImage:= ABitmap.CreateIntfImage;
  try
    for Y:= 0 to AImage.Height - 1 do
      for X:= 0 to AImage.Width - 1 do
      begin
        APixel:= AImage.Colors[X, Y];
        AText.Alpha:= APixel.Alpha;
        AImage.Colors[X, Y]:= AText;
      end;
    ABitmap.LoadFromIntfImage(AImage);
  finally
    AImage.Free;
  end;
end;

function LoadIcon(const AIcon: String; ASize: Integer): TBitmap;
begin
  Result:= nil;
  if Length(AIcon) = 0 then Exit;
  if AIcon[1] = PathDelim then
  begin
    if mbFileExists(AIcon) and PixMapManager.LoadBitmapFromFile(AIcon, Result) and
       (Pos(SILICA_MONO, ExtractFileName(AIcon)) = 1) then PaintMono(Result, clWindowText);
  end
  else
    Result:= PixMapManager.GetThemeIcon(AIcon, 96);
  if Assigned(Result) and ((Result.Width <> ASize) or (Result.Height <> ASize)) then
    Result:= StretchBitmap(Result, ASize, clNone, True);
end;

function MobileNamedIcon(const AIcon: String; ASize: Integer): TBitmap;
begin
  Result:= LoadIcon(AIcon, ASize);
  if Result = nil then Result:= LoadIcon(MOBILE_BOOKMARK_ICON, ASize);
end;

procedure AddFiles(AList: TStrings; const AFolder, AMask: String; AFull: Boolean);
var
  I: Integer;
  ASearch: TSearchRec;
  AFound: TStringList;
begin
  AFound:= TStringList.Create;
  try
    AFound.Sorted:= True;
    AFound.Duplicates:= dupIgnore;
    if FindFirst(AFolder + AMask, faAnyFile, ASearch) = 0 then
    begin
      repeat
        if (ASearch.Attr and faDirectory) <> 0 then Continue;
        if AFull then
          AFound.Add(AFolder + ASearch.Name)
        else
          AFound.Add(ChangeFileExt(ASearch.Name, EmptyStr));
      until FindNext(ASearch) <> 0;
    end;
    FindClose(ASearch);
    for I:= 0 to AFound.Count - 1 do
      if AList.IndexOf(AFound[I]) < 0 then AList.Add(AFound[I]);
  finally
    AFound.Free;
  end;
end;

procedure ListDoubleCommander(AList: TStrings);
const
  FOLDERS: array[0..6] of String = ('places', 'devices', 'mimetypes', 'dirhotlist', 'apps', 'emblems', 'actions');
var
  I: Integer;
  AFolder: String;
begin
  AList.Add(MOBILE_BOOKMARK_ICON);
  AFolder:= gpPixmapPath + 'dctheme' + PathDelim;
  for I:= Low(FOLDERS) to High(FOLDERS) do
  begin
    AddFiles(AList, AFolder + '32x32' + PathDelim + FOLDERS[I] + PathDelim, '*.png', False);
    AddFiles(AList, AFolder + '96x96' + PathDelim + FOLDERS[I] + PathDelim, '*.png', False);
  end;
end;

procedure ListSailfish(AList: TStrings);
const
  SIZES: array[0..3] of String = ('172x172', '128x128', '108x108', '86x86');
var
  I: Integer;
  AFolder: String;
  ASearch: TSearchRec;
  AKnown: TStringList;

  // The same icon in another size is not offered again
  procedure AddNew(const APath, AMask: String);
  var
    J: Integer;
    AFound: TStringList;
  begin
    AFound:= TStringList.Create;
    try
      AddFiles(AFound, APath, AMask, True);
      for J:= 0 to AFound.Count - 1 do
        if AKnown.IndexOf(ExtractFileName(AFound[J])) < 0 then
        begin
          AKnown.Add(ExtractFileName(AFound[J]));
          AList.Add(AFound[J]);
        end;
    finally
      AFound.Free;
    end;
  end;

begin
  AKnown:= TStringList.Create;
  try
    AKnown.Sorted:= True;
    AKnown.CaseSensitive:= True;
    // Applications
    for I:= Low(SIZES) to High(SIZES) do
      AddNew(HICOLOR_ICONS + SIZES[I] + '/apps/', '*.png');
    // System
    if FindFirst(SILICA_THEMES + '*', faDirectory, ASearch) = 0 then
    begin
      repeat
        if (ASearch.Name = '.') or (ASearch.Name = '..') then Continue;
        AFolder:= SILICA_THEMES + ASearch.Name + '/silica/';
        for I:= Low(SILICA_SCALES) to High(SILICA_SCALES) do
          AddNew(AFolder + SILICA_SCALES[I] + '/icons/', 'icon-launcher-*.png');
        for I:= Low(SILICA_SCALES) to High(SILICA_SCALES) do
          AddNew(AFolder + SILICA_SCALES[I] + '/icons/', SILICA_MONO + '*.png');
      until FindNext(ASearch) <> 0;
    end;
    FindClose(ASearch);
  finally
    AKnown.Free;
  end;
end;

{ TMobileIconGrid }

constructor TMobileIconGrid.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle:= ControlStyle + [csOpaque];
  DoubleBuffered:= True;
  FNames:= TStringList.Create;
  FNames.OwnsObjects:= True;
  tmMove:= TTimer.Create(Self);
  tmMove.Enabled:= False;
  tmMove.Interval:= 15;
  tmMove.OnTimer:= @tmMoveTimer;
end;

destructor TMobileIconGrid.Destroy;
begin
  FNames.Free;
  inherited Destroy;
end;

procedure TMobileIconGrid.Assign(AList: TStrings);
begin
  tmMove.Enabled:= False;
  FNames.Clear;
  FNames.AddStrings(AList);
  FOffset:= 0;
  Invalidate;
end;

function TMobileIconGrid.Columns: Integer;
begin
  Result:= Max(1, ClientWidth div MobilePx(64));
end;

function TMobileIconGrid.CellSize: Integer;
begin
  Result:= Max(1, ClientWidth div Columns);
end;

procedure TMobileIconGrid.SetOffset(AValue: Integer);
begin
  AValue:= EnsureRange(AValue, 0, Max(0, Ceil(FNames.Count / Columns) * CellSize - ClientHeight));
  if AValue = FOffset then
    tmMove.Enabled:= False
  else begin
    FOffset:= AValue;
    Invalidate;
  end;
end;

procedure TMobileIconGrid.tmMoveTimer(Sender: TObject);
begin
  FSpeed:= (FSpeed * 95) div 100;
  if Abs(FSpeed) < 1 then
    tmMove.Enabled:= False
  else
    SetOffset(FOffset - FSpeed);
end;

procedure TMobileIconGrid.Paint;
var
  I, X, Y, ACell, AColumns, ASize: Integer;
begin
  ACell:= CellSize;
  AColumns:= Columns;
  ASize:= MobilePx(40);
  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= clWindow;
  Canvas.FillRect(ClientRect);
  // Only the visible icons are loaded
  for I:= (FOffset div ACell) * AColumns to FNames.Count - 1 do
  begin
    X:= (I mod AColumns) * ACell;
    Y:= (I div AColumns) * ACell - FOffset;
    if Y >= ClientHeight then Break;
    if FNames.Objects[I] = nil then
      FNames.Objects[I]:= MobileNamedIcon(FNames[I], ASize);
    if FNames[I] = FCurrent then
    begin
      Canvas.Pen.Color:= clHighlight;
      Canvas.Pen.Width:= Max(1, MobilePx(2));
      Canvas.Brush.Style:= bsClear;
      Canvas.Rectangle(X + MobilePx(4), Y + MobilePx(4), X + ACell - MobilePx(4), Y + ACell - MobilePx(4));
      Canvas.Pen.Width:= 1;
    end;
    if Assigned(FNames.Objects[I]) then
      Canvas.Draw(X + (ACell - ASize) div 2, Y + (ACell - ASize) div 2, TBitmap(FNames.Objects[I]));
  end;
end;

procedure TMobileIconGrid.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  FDown:= True;
  // A tap stops the moving list
  FDragging:= tmMove.Enabled;
  tmMove.Enabled:= False;
  FSpeed:= 0;
  FDownY:= Y;
  FLastY:= Y;
  FDownOffset:= FOffset;
end;

procedure TMobileIconGrid.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseMove(Shift, X, Y);
  if not FDown then Exit;
  if Abs(Y - FDownY) > MobilePx(8) then FDragging:= True;
  if FDragging then
  begin
    FSpeed:= (FSpeed + (Y - FLastY)) div 2;
    FLastY:= Y;
    SetOffset(FDownOffset - (Y - FDownY));
  end;
end;

procedure TMobileIconGrid.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  AIndex: Integer;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if (Button <> mbLeft) or not FDown then Exit;
  FDown:= False;
  if FDragging then
  begin
    tmMove.Enabled:= Abs(FSpeed) > 1;
    Exit;
  end;
  if X >= CellSize * Columns then Exit;
  AIndex:= ((Y + FOffset) div CellSize) * Columns + X div CellSize;
  if (AIndex < 0) or (AIndex >= FNames.Count) then Exit;
  FCurrent:= FNames[AIndex];
  Invalidate;
  if Assigned(FOnChoose) then FOnChoose(Self);
end;

function TMobileIconGrid.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  SetOffset(FOffset - WheelDelta);
  Result:= True;
end;

{ TMobileIconForm }

constructor TMobileIconForm.CreateChooser(const AIcon: String);
begin
  inherited CreateNew(Application);
  Caption:= rsMobileBookmarkIcon;
  FLists[0]:= TStringList.Create;
  FLists[1]:= TStringList.Create;
  ListDoubleCommander(FLists[0]);
  ListSailfish(FLists[1]);
  if (Length(AIcon) > 0) and (AIcon[1] = PathDelim) and (FLists[1].Count > 0) then FPage:= 1;

  FTop:= TPaintBox.Create(Self);
  FTop.Height:= MobilePx(48);
  // Pages are needed only when there are icons of Sailfish OS
  if FLists[1].Count > 0 then FTop.Height:= FTop.Height + MobilePx(48);
  FTop.Align:= alTop;
  FTop.Parent:= Self;
  FTop.OnPaint:= @TopPaint;
  FTop.OnMouseUp:= @TopMouseUp;

  FGrid:= TMobileIconGrid.Create(Self);
  FGrid.Align:= alClient;
  FGrid.Parent:= Self;
  FGrid.FOnChoose:= @GridChoose;
  FGrid.FCurrent:= AIcon;
  if Length(AIcon) = 0 then FGrid.FCurrent:= MOBILE_BOOKMARK_ICON;
  FGrid.Assign(FLists[FPage]);
end;

destructor TMobileIconForm.Destroy;
begin
  FLists[0].Free;
  FLists[1].Free;
  inherited Destroy;
end;

procedure TMobileIconForm.TopPaint(Sender: TObject);
const
  PAGES: array[0..1] of String = ('Double Commander', 'Sailfish OS');
var
  I, ARow, AHalf, H: Integer;
begin
  with FTop.Canvas do
  begin
    ARow:= MobilePx(48);
    AHalf:= FTop.Width div 2;
    Font.Assign(Self.Font);
    H:= TextHeight('Wg');
    Brush.Style:= bsSolid;
    Brush.Color:= clWindow;
    FillRect(FTop.ClientRect);
    Brush.Style:= bsClear;
    Font.Color:= clWindowText;
    Font.Style:= [fsBold];
    TextOut(MobilePx(16), (ARow - H) div 2, '‹  ' + rsMobileBookmarkIcon);
    if FTop.Height <= ARow then Exit;
    for I:= 0 to 1 do
    begin
      if I = FPage then Font.Style:= [fsBold] else Font.Style:= [];
      TextOut(AHalf * I + (AHalf - TextWidth(PAGES[I])) div 2, ARow + (ARow - H) div 2, PAGES[I]);
    end;
    Brush.Style:= bsSolid;
    Brush.Color:= clHighlight;
    FillRect(AHalf * FPage, FTop.Height - MobilePx(3), AHalf * (FPage + 1), FTop.Height);
  end;
end;

procedure TMobileIconForm.TopMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  APage: Integer;
begin
  if Button <> mbLeft then Exit;
  if Y < MobilePx(48) then
  begin
    ModalResult:= mrCancel;
    Exit;
  end;
  APage:= Ord(X >= FTop.Width div 2);
  if APage = FPage then Exit;
  FPage:= APage;
  FTop.Invalidate;
  FGrid.Assign(FLists[FPage]);
end;

procedure TMobileIconForm.GridChoose(Sender: TObject);
begin
  ModalResult:= mrOK;
end;

function MobileChooseIcon(var AIcon: String): Boolean;
var
  AForm: TMobileIconForm;
begin
  // The control which opened the choosing still holds the mouse
  SetCaptureControl(nil);
  AForm:= TMobileIconForm.CreateChooser(AIcon);
  try
    Result:= AForm.ShowModal = mrOK;
    if Result then
    begin
      AIcon:= AForm.FGrid.FCurrent;
      if AIcon = MOBILE_BOOKMARK_ICON then AIcon:= EmptyStr;
    end;
  finally
    AForm.Free;
  end;
end;

procedure TMobileIconForm.AutoAdjustLayout(AMode: TLayoutAdjustmentPolicy; const AFromPPI, AToPPI,
  AOldFormWidth, ANewFormWidth: Integer);
begin
  // The sizes are computed for the screen already
end;

{ TMobileBookmarkForm }

procedure TMobileBookmarkForm.AutoAdjustLayout(AMode: TLayoutAdjustmentPolicy; const AFromPPI, AToPPI,
  AOldFormWidth, ANewFormWidth: Integer);
begin
  // The sizes are computed for the screen already
end;

constructor TMobileBookmarkForm.CreateEditor(const AName, AIcon: String);
var
  ASize: Integer;
begin
  inherited CreateNew(Application);
  Caption:= rsMobileBookmarkEdit;
  FIcon:= AIcon;
  ASize:= MobilePx(56);

  FPanel:= TPanel.Create(Self);
  FPanel.BevelOuter:= bvNone;
  FPanel.Caption:= EmptyStr;
  FPanel.Height:= ASize;
  FPanel.Align:= alTop;
  FPanel.BorderSpacing.Around:= MobilePx(12);
  FPanel.Parent:= Self;

  FButton:= TSpeedButton.Create(Self);
  FButton.Width:= ASize;
  FButton.Align:= alLeft;
  FButton.OnClick:= @IconClick;
  FButton.Parent:= FPanel;

  FEdit:= TEdit.Create(Self);
  FEdit.Parent:= FPanel;
  FEdit.AnchorSideLeft.Control:= FButton;
  FEdit.AnchorSideLeft.Side:= asrRight;
  FEdit.AnchorSideRight.Control:= FPanel;
  FEdit.AnchorSideRight.Side:= asrRight;
  FEdit.AnchorSideTop.Control:= FPanel;
  FEdit.AnchorSideTop.Side:= asrTop;
  FEdit.AnchorSideBottom.Control:= FPanel;
  FEdit.AnchorSideBottom.Side:= asrBottom;
  // The same height as the button with the icon
  FEdit.AutoSize:= False;
  FEdit.Anchors:= [akLeft, akTop, akRight, akBottom];
  FEdit.BorderSpacing.Left:= MobilePx(12);
  FEdit.Text:= AName;

  FButtons:= TButtonPanel.Create(Self);
  FButtons.ShowButtons:= [pbOK, pbCancel];
  FButtons.Align:= alTop;
  FButtons.Top:= ASize * 2;
  FButtons.Parent:= Self;

  AutoSize:= True;
  ShowIcon;
end;

procedure TMobileBookmarkForm.ShowIcon;
var
  ABitmap: TBitmap;
begin
  ABitmap:= MobileNamedIcon(FIcon, MobilePx(40));
  try
    FButton.Glyph.Assign(ABitmap);
  finally
    ABitmap.Free;
  end;
end;

procedure TMobileBookmarkForm.IconClick(Sender: TObject);
begin
  if MobileChooseIcon(FIcon) then ShowIcon;
end;

function MobileEditBookmark(var AName, AIcon: String): Boolean;
var
  AForm: TMobileBookmarkForm;
begin
  SetCaptureControl(nil);
  AForm:= TMobileBookmarkForm.CreateEditor(AName, AIcon);
  try
    Result:= (AForm.ShowModal = mrOK) and (Length(Trim(AForm.FEdit.Text)) > 0);
    if Result then
    begin
      AName:= Trim(AForm.FEdit.Text);
      AIcon:= AForm.FIcon;
    end;
  finally
    AForm.Free;
  end;
end;

function MobileAppIconFile(const AName: String): String;
var
  I: Integer;
  ASearch: TSearchRec;
begin
  Result:= EmptyStr;
  if (Length(AName) = 0) or (AName[1] = PathDelim) then Exit(AName);
  if FindFirst(SILICA_THEMES + '*', faDirectory, ASearch) = 0 then
  begin
    repeat
      if (ASearch.Name = '.') or (ASearch.Name = '..') then Continue;
      for I:= Low(SILICA_SCALES) to High(SILICA_SCALES) do
      begin
        Result:= SILICA_THEMES + ASearch.Name + '/silica/' + SILICA_SCALES[I] + '/icons/' + AName + '.png';
        if mbFileExists(Result) then Break;
        Result:= EmptyStr;
      end;
    until (Length(Result) > 0) or (FindNext(ASearch) <> 0);
  end;
  FindClose(ASearch);
end;

end.
