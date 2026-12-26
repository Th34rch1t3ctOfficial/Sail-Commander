{
   Sail Commander
   -------------------------------------------------------------------------
   Touch user interface pieces for the mobile mode: menus drawn inside
   the window (popup windows do not work on Sailfish OS), the main menu,
   the settings page and the mark files dialog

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

unit uMobileUI;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Menus, Forms, ActnList, Controls, Graphics, SynEdit;

{en
   Shows a popup menu inside the window and waits until it is closed.
}
procedure MobileShowPopupMenu(APopupMenu: TPopupMenu; X, Y: Integer);
{en
   Shows the main menu (three dots) at the given screen position.
}
procedure MobileShowMainMenu(const APoint: TPoint);
{en
   Shows menu items inside the window and runs the chosen one.
}
procedure MobileShowMenuItems(ARoot: TMenuItem; X, Y: Integer);
{en
   Shows texts as a menu and waits for the choice, returns -1 without a choice
}
function MobileChooseItem(AItems: TStrings; AIndex, X, Y, AMinWidth: Integer): Integer;
{en
   Closes the opened menu, nothing is chosen
}
procedure MobileCloseMenu;
{en
   Shows a short text over the window for a while, nothing waits for it
}
procedure MobileShowToast(const AText: String);
{en
   Creates a shade over the window, it is freed with the owner.
}
function MobileCreateShade(AHost: TCustomForm; AOwner: TComponent): TCustomControl;
{en
   Sets what a tap on the shade does.
}
procedure MobileSetShadeClick(AShade: TCustomControl; AEvent: TNotifyEvent);
{en
   Mixes two colors, APercent of the second one.
}
function BlendColor(AColor, BColor: TColor; APercent: Integer): TColor;
{en
   Shows the settings page.
}
procedure MobileShowSettings;
{en
   Shows list of the bookmarks, APath is the folder which can be added
}
procedure MobileShowBookmarks(const APath: String);
{en
   Shows the mark/unmark files dialog.
}
procedure MobileShowMarkDialog;

{en
   Shows the find files dialog inside the main window
}
procedure MobileShowFindDialog;
{en
   Switches between the dark and the light appearance.
}
procedure MobileToggleTheme;
{en
   Shows all the popup menus inside the window. Should be called again when
   new menu classes are created, they reset the hook.
}
procedure MobileHookPopupMenus;
{en
   Measuring of the tab controls does not create windows. Every new window
   sends the application on Sailfish OS to the background for a moment.
}
procedure MobileHookTabControls;
{en
   Shows the bookmarks at the given screen position and opens the chosen one,
   AEdit adds commands which change them.
}
procedure MobileShowBookmarkMenu(X, Y: Integer; AEdit: Boolean);
{en
   Asks and empties the trash
}
procedure MobileEmptyTrash;
{en
   Shows what can be done with the whole trash
}
procedure MobileShowTrashMenu(X, Y: Integer);
{en
   Shows deleted files, they can be restored or deleted for good
}
procedure MobileShowTrash;

{en
   Hides the menu bar of a window, Qt keeps it visible otherwise.
}
procedure MobileHideMenuBar(AForm: TCustomForm);
{en
   Changes the editor window to look like a phone application: a header
   with the file name, save, find, find next and menu buttons, wrapped
   text without line numbers, no menu bar, tool bar and status bar.
}
procedure MobileSetupEditor(AForm: TForm; AEditor: TSynEdit;
  ASave, ASaveAs, AFind, AFindNext: TBasicAction; AToolBar, AStatusBar: TControl);

var
  {en
     Covers the window under the opened menu, @nil when there is no menu
  }
  MobileMenuOverlay: TWinControl = nil;
  {en
     When the last menu was closed
  }
  MobileMenuClosed: QWord = 0;

implementation

uses
  StdCtrls, ExtCtrls, ComCtrls, Buttons, LCLType, LCLIntf, LCLProc,
  SynEditWrappedView, SynEditMouseCmds, uPixMapManager, uMobileIcons,
  Math, GraphType, IntfGraphics, FPImage, LazUTF8, Process, uGlobsPaths, uGlobs, uLng, uMobile, uEarlyConfig,
  uShowMsg, uTouchFileView, fMain, fOptionsFrame, DateUtils, uFile, uFileView, uFileSource,
  uHotDir, uTrash, uDCUtils, uTypes,
  uFileSystemFileSource, uSearchResultFileSource, uFindFiles, uFindThread, uFileSourceProperty
{$IF DEFINED(LCLQT5)}
  , WSLCLClasses, QtWSMenus, QtWSComCtrls, qtwidgets, qtobjects, qt5, qtint, QtWSDialogs, InterfaceBase, Dialogs, DCOSUtils, uSysFolders, uXdg
{$ENDIF}
  ;

type

  { TMobileOverlay }

  {en
     Covers the whole window, shows the dimmed window content
     under the menus and dialogs, a tap outside closes them
  }
  TMobileOverlay = class(TCustomControl)
  private
    FImage: TBitmap;
    FDim: Boolean;
    FDown: Boolean;
    FOnOutsideClick: TNotifyEvent;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor CreateFor(AForm: TCustomForm; ADim: Boolean);
    destructor Destroy; override;
    property OnOutsideClick: TNotifyEvent read FOnOutsideClick write FOnOutsideClick;
  end;

  TMobileRowKind = (mrkItem, mrkCheck, mrkSection, mrkSeparator, mrkBack);

  TMobileRow = record
    Kind: TMobileRowKind;
    Title: String;
    Subtitle: String;
    Checked: Boolean;
    Enabled: Boolean;
    HasSubmenu: Boolean;
    Data: Pointer;
    Icon: TBitmap;      // Owned by the list
  end;

  TMobileRowEvent = procedure(Sender: TObject; AIndex: Integer) of object;

  { TMobileList }

  {en
     List of big rows controlled by a finger
  }
  TMobileList = class(TCustomControl)
  private
    FRows: array of TMobileRow;
    FOffset: Integer;
    FPressed: Integer;
    FDragging: Boolean;
    FDownY, FDownOffset: Integer;
    FCard: Boolean;
    FOnRowClick: TMobileRowEvent;
    FOnRowLongPress: TMobileRowEvent;
    tmLongPress: TTimer;
    procedure tmLongPressTimer(Sender: TObject);
    function RowHeight(AIndex: Integer): Integer;
    function RowTop(AIndex: Integer): Integer;
    function RowAt(Y: Integer): Integer;
    function ContentHeight: Integer;
    procedure SetOffset(AValue: Integer);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Clear;
    procedure SetIcon(AIndex: Integer; AIcon: TBitmap);
    function Add(AKind: TMobileRowKind; const ATitle: String; const ASubtitle: String = '';
                 AData: Pointer = nil): Integer;
    function PreferredWidth: Integer;
    property Card: Boolean read FCard write FCard;
    property OnRowClick: TMobileRowEvent read FOnRowClick write FOnRowClick;
    property OnRowLongPress: TMobileRowEvent read FOnRowLongPress write FOnRowLongPress;
  end;

  { TMobileMenu }

  {en
     Popup menu shown inside the window
  }
  TMobileMenu = class
  private
    FOverlay: TMobileOverlay;
    FList: TMobileList;
    FRoot, FCurrent: TMenuItem;
    FPoint: TPoint;
    FSelected: TMenuItem;
    FDone: Boolean;
    FLongPress: Boolean;
    FMinWidth: Integer;
    procedure RowLongPress(Sender: TObject; AIndex: Integer);
    procedure Fill;
    procedure Place;
    procedure OutsideClick(Sender: TObject);
    procedure RowClick(Sender: TObject; AIndex: Integer);
  public
    constructor Create(AForm: TCustomForm; ARoot: TMenuItem; const APoint: TPoint);
    destructor Destroy; override;
    function Execute: TMenuItem;
  end;

  TSettingAction = (saAbout, saHelp, saLanguage, saDateTime, saHidden, saIgnore,
                    saFontSize, saLog, saAdvanced);

  TSettingsPage = (spMain, spLanguage, spDateTime, spFontSize, spIgnore, spAdvanced);

  { TMobileSettings }

  {en
     Simple settings shown inside the main window
  }
  TMobileSettings = class
  private
    FOverlay: TMobileOverlay;
    FList: TMobileList;
    FMemo: TMemo;
    FPage: TSettingsPage;
    FValues: TStringList;
    procedure Fill;
    procedure FillMain;
    procedure FillLanguage;
    procedure FillDateTime;
    procedure FillFontSize;
    procedure FillIgnore;
    procedure FillAdvanced;
    procedure ShowPage(APage: TSettingsPage);
    procedure Back;
    procedure ChoiceClick(AIndex: Integer);
    procedure RowClick(Sender: TObject; AIndex: Integer);
    procedure Close(Data: PtrInt);
  public
    constructor Create;
    destructor Destroy; override;
  end;

  { TMobileFindDialog }

  {en
     List of the bookmarks (directory hotlist)
  }
  TMobileBookmarks = class
  private
    FOverlay: TMobileOverlay;
    FList: TMobileList;
    FPath: String;
    FMenu: TPopupMenu;
    FIndex: Integer;
    function Neighbour(AIndex, ADelta: Integer): Integer;
    procedure Fill;
    procedure Changed;
    procedure AddFolder(const AFolder: String);
    procedure RowClick(Sender: TObject; AIndex: Integer);
    procedure MenuClick(Sender: TObject);
    procedure Close(Data: PtrInt);
  public
    constructor Create(const APath: String);
    destructor Destroy; override;
  end;

  { TMobileTrash }

  {en
     List of the deleted files
  }
  TMobileTrash = class
  private
    FOverlay: TMobileOverlay;
    FList: TMobileList;
    FItems: TTrashedItems;
    procedure Fill;
    procedure RowClick(Sender: TObject; AIndex: Integer);
    procedure ItemMenu(AIndex: PtrInt);
    procedure Close(Data: PtrInt);
  public
    constructor Create;
    destructor Destroy; override;
  end;

  { TMobileFindDialog }

  TMobileFindDialog = class
  private
    FOverlay: TMobileOverlay;
    FPanel: TPanel;
    FMask, FText, FAge, FSize: TEdit;
    FRegEx, FSelected, FCase, FUnicode, FNotOlder, FOlder, FSizeCheck, FFolders: TCheckBox;
    FAgeUnit, FSizeOp, FSizeUnit: TComboBox;
    FStart: TButton;
    FStatus: TLabel;
    FThread: TThread;
    FFound: TStringList;
    FSearching, FClosing, FDone: Boolean;
    procedure ThreadDone(Sender: TObject);
    procedure StartClick(Sender: TObject);
    procedure OutsideClick(Sender: TObject);
    procedure Search(Data: PtrInt);
    procedure ShowResults;
    procedure Close(Data: PtrInt);
  public
    constructor Create;
    destructor Destroy; override;
  end;

  { TMobileMarkDialog }

  TMobileMarkDialog = class
  private
    FOverlay: TMobileOverlay;
    FPanel: TPanel;
    FMask: TEdit;
    FFiles, FFolders: TCheckBox;
    procedure ButtonClick(Sender: TObject);
    procedure OutsideClick(Sender: TObject);
    procedure Close(Data: PtrInt);
  public
    constructor Create;
    destructor Destroy; override;
  end;

var
  OpenedMenu: TMobileMenu = nil;
  MainMenu: TPopupMenu = nil;
  Settings: TMobileSettings = nil;
  Bookmarks: TMobileBookmarks = nil;
  Trash: TMobileTrash = nil;
  MarkDialog: TMobileMarkDialog = nil;
  FindDialog: TMobileFindDialog = nil;

function GetHostForm: TCustomForm;
begin
  Result:= Screen.ActiveCustomForm;
  if (Result = nil) or (not Result.Visible) or (Result.ClassName = 'TfrmHackForm') then
    Result:= frmMain;
end;

function BlendColor(AColor, BColor: TColor; APercent: Integer): TColor;
var
  A, B: LongInt;
begin
  A:= ColorToRGB(AColor);
  B:= ColorToRGB(BColor);
  Result:= RGBToColor(
    Red(A) + (Red(B) - Red(A)) * APercent div 100,
    Green(A) + (Green(B) - Green(A)) * APercent div 100,
    Blue(A) + (Blue(B) - Blue(A)) * APercent div 100);
end;

function FitText(const AText: String; ACanvas: TCanvas; AWidth: Integer): String;
var
  ALength: Integer;
begin
  Result:= AText;
  if ACanvas.TextWidth(Result) <= AWidth then Exit;
  ALength:= UTF8Length(AText);
  while (ALength > 1) and (ACanvas.TextWidth(Result) > AWidth) do
  begin
    Dec(ALength);
    Result:= UTF8Copy(AText, 1, ALength) + '…';
  end;
end;

{en
   Makes the picture darker, each color channel is halved.
}
procedure DarkenBitmap(ABitmap: TBitmap);
var
  I, ACount: PtrInt;
  AAlpha: Cardinal;
  APixel: PCardinal;
  AImage: TLazIntfImage;
begin
  // Change a copy of the picture, then load it back,
  // so the picture handle surely follows the change
  AImage:= ABitmap.CreateIntfImage;
  try
    with AImage.DataDescription do
    begin
      if BitsPerPixel <> 32 then Exit;
      if AlphaPrec > 0 then
        AAlpha:= Cardinal($FF) shl AlphaShift
      else
        AAlpha:= 0;
      ACount:= (PtrInt(BytesPerLine) * Height) div 4;
    end;
    APixel:= PCardinal(AImage.PixelData);
    for I:= 0 to ACount - 1 do
    begin
      APixel^:= ((APixel^ shr 1) and $7F7F7F7F) or AAlpha;
      Inc(APixel);
    end;
    ABitmap.LoadFromIntfImage(AImage);
  finally
    AImage.Free;
  end;
end;

{ TMobileOverlay }

constructor TMobileOverlay.CreateFor(AForm: TCustomForm; ADim: Boolean);
begin
  inherited Create(AForm);
  FDim:= ADim;
  // Not dimmed overlay covers the window completely
  if not FDim then ControlStyle:= ControlStyle + [csOpaque];
  Parent:= AForm;
  SetBounds(0, 0, AForm.ClientWidth, AForm.ClientHeight);
  Anchors:= [akLeft, akTop, akRight, akBottom];
  BringToFront;
end;

destructor TMobileOverlay.Destroy;
begin
  FImage.Free;
  inherited Destroy;
end;

procedure TMobileOverlay.Paint;
{$IF DEFINED(LCLQT5)}
var
  AColor: TQColor;
{$ENDIF}
begin
{$IF DEFINED(LCLQT5)}
  if FDim then
  begin
    // The window stays visible under a translucent shade
    QColor_fromRgb(@AColor, 0, 0, 0, 140);
    QPainter_fillRect(TQtDeviceContext(Canvas.Handle).Widget, 0, 0, Width, Height, @AColor);
    Exit;
  end;
{$ENDIF}
  begin
    if FDim then
      Canvas.Brush.Color:= BlendColor(clWindow, clBlack, 60)
    else
      Canvas.Brush.Color:= clWindow;
    Canvas.FillRect(ClientRect);
  end;
end;

procedure TMobileOverlay.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  FDown:= True;
end;

procedure TMobileOverlay.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  // The finger which opened a menu by a long press is only released
  if not FDown then Exit;
  FDown:= False;
  if Assigned(FOnOutsideClick) then FOnOutsideClick(Self);
end;

{ TMobileList }

constructor TMobileList.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle:= ControlStyle + [csOpaque];
  DoubleBuffered:= True;
  FPressed:= -1;
  tmLongPress:= TTimer.Create(Self);
  tmLongPress.Enabled:= False;
  tmLongPress.Interval:= 550;
  tmLongPress.OnTimer:= @tmLongPressTimer;
end;

destructor TMobileList.Destroy;
begin
  Clear;
  inherited Destroy;
end;

procedure TMobileList.SetIcon(AIndex: Integer; AIcon: TBitmap);
begin
  FRows[AIndex].Icon.Free;
  FRows[AIndex].Icon:= AIcon;
end;

procedure TMobileList.tmLongPressTimer(Sender: TObject);
var
  AIndex: Integer;
begin
  tmLongPress.Enabled:= False;
  AIndex:= FPressed;
  if AIndex < 0 then Exit;
  // Releasing of the finger does nothing then
  FPressed:= -1;
  Invalidate;
  if Assigned(FOnRowLongPress) then FOnRowLongPress(Self, AIndex);
end;

procedure TMobileList.Clear;
var
  I: Integer;
begin
  tmLongPress.Enabled:= False;
  for I:= 0 to High(FRows) do FRows[I].Icon.Free;
  SetLength(FRows, 0);
  FOffset:= 0;
  FPressed:= -1;
  Invalidate;
end;

function TMobileList.Add(AKind: TMobileRowKind; const ATitle: String;
  const ASubtitle: String; AData: Pointer): Integer;
begin
  Result:= Length(FRows);
  SetLength(FRows, Result + 1);
  FRows[Result].Kind:= AKind;
  FRows[Result].Title:= ATitle;
  FRows[Result].Subtitle:= ASubtitle;
  FRows[Result].Checked:= False;
  FRows[Result].Enabled:= True;
  FRows[Result].HasSubmenu:= False;
  FRows[Result].Data:= AData;
  FRows[Result].Icon:= nil;
  Invalidate;
end;

function TMobileList.RowHeight(AIndex: Integer): Integer;
begin
  case FRows[AIndex].Kind of
    mrkSeparator: Result:= MobilePx(9);
    mrkSection: Result:= MobilePx(40);
    else begin
      if Length(FRows[AIndex].Subtitle) > 0 then
        Result:= MobilePx(66)
      else
        Result:= MobilePx(48);
    end;
  end;
end;

function TMobileList.RowTop(AIndex: Integer): Integer;
var
  I: Integer;
begin
  // The title stays on the top
  if (AIndex = 0) and (FRows[0].Kind = mrkBack) then Exit(0);
  Result:= -FOffset;
  for I:= 0 to AIndex - 1 do Inc(Result, RowHeight(I));
end;

function TMobileList.RowAt(Y: Integer): Integer;
var
  I, ATop: Integer;
begin
  if (Length(FRows) > 0) and (FRows[0].Kind = mrkBack) and (Y >= 0) and (Y < RowHeight(0)) then Exit(0);
  ATop:= -FOffset;
  for I:= 0 to High(FRows) do
  begin
    if (Y >= ATop) and (Y < ATop + RowHeight(I)) then Exit(I);
    Inc(ATop, RowHeight(I));
  end;
  Result:= -1;
end;

function TMobileList.ContentHeight: Integer;
var
  I: Integer;
begin
  Result:= 0;
  for I:= 0 to High(FRows) do Inc(Result, RowHeight(I));
end;

procedure TMobileList.SetOffset(AValue: Integer);
begin
  AValue:= EnsureRange(AValue, 0, Max(0, ContentHeight - ClientHeight));
  if AValue <> FOffset then
  begin
    FOffset:= AValue;
    Invalidate;
  end;
end;

function TMobileList.PreferredWidth: Integer;
var
  I, W: Integer;
begin
  Canvas.Font.Assign(Font);
  Result:= MobilePx(160);
  for I:= 0 to High(FRows) do
  begin
    W:= Canvas.TextWidth(FRows[I].Title) + MobilePx(64);
    if Assigned(FRows[I].Icon) then W:= W + FRows[I].Icon.Width + MobilePx(12);
    if W > Result then Result:= W;
  end;
end;

procedure TMobileList.Paint;
var
  R: TRect;
  I, N, ATop, AHeight, AMargin, ABox, ALine: Integer;
  ABack, AText, AAccent, ADim: TColor;
begin
  if FCard then
  begin
    ABack:= clBtnFace;
    AText:= clBtnText;
  end
  else begin
    ABack:= clWindow;
    AText:= clWindowText;
  end;
  AAccent:= clHighlight;
  ADim:= BlendColor(ABack, AText, 55);
  AMargin:= MobilePx(16);

  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= ABack;
  Canvas.FillRect(ClientRect);
  Canvas.Font.Assign(Font);

  ALine:= Canvas.TextHeight('Wg');
  // The first row can be a title over the other rows, so it is the last one
  for N:= 1 to Length(FRows) do
  begin
    I:= N mod Length(FRows);
    ATop:= RowTop(I);
    AHeight:= RowHeight(I);
    if (ATop + AHeight > 0) and (ATop < ClientHeight) then
    with FRows[I] do
    begin
      R:= Classes.Rect(0, ATop, ClientWidth, ATop + AHeight);
      if Kind = mrkBack then Canvas.FillRect(R);
      if (I = FPressed) and not (Kind in [mrkSection, mrkSeparator]) then
      begin
        Canvas.Brush.Color:= BlendColor(ABack, AText, 15);
        Canvas.FillRect(R);
      end;
      Canvas.Brush.Style:= bsClear;
      case Kind of
        mrkSeparator:
          begin
            Canvas.Pen.Color:= BlendColor(ABack, AText, 25);
            Canvas.Line(AMargin, R.Top + AHeight div 2, R.Right - AMargin, R.Top + AHeight div 2);
          end;
        mrkSection:
          begin
            Canvas.Font.Color:= AAccent;
            Canvas.Font.Style:= [];
            Canvas.TextOut(AMargin, R.Bottom - Canvas.TextHeight('Wg') - MobilePx(6), Title);
          end;
        else
          begin
            if Enabled then
              Canvas.Font.Color:= AText
            else
              Canvas.Font.Color:= ADim;
            if Kind = mrkBack then
              Canvas.Font.Style:= [fsBold]
            else
              Canvas.Font.Style:= [];
            if Assigned(Icon) then
            begin
              Canvas.Draw(AMargin, R.Top + (AHeight - Icon.Height) div 2, Icon);
              AMargin:= AMargin + Icon.Width + MobilePx(12);
            end;
            if Length(Subtitle) = 0 then
              Canvas.TextOut(AMargin, R.Top + (AHeight - Canvas.TextHeight('Wg')) div 2, Title)
            else begin
              Canvas.TextOut(AMargin, R.Top + MobilePx(8), Title);
              Canvas.Font.Color:= ADim;
              Canvas.Font.Height:= -Max(8, (ALine * 2) div 3);
              Canvas.TextOut(AMargin, R.Bottom - Canvas.TextHeight('Wg') - MobilePx(8),
                             FitText(Subtitle, Canvas, R.Right - AMargin - MobilePx(IfThen(Kind = mrkCheck, 56, 16))));
              Canvas.Font.Assign(Font);
            end;
            AMargin:= MobilePx(16);
            // Check box
            if Kind = mrkCheck then
            begin
              ABox:= MobilePx(22);
              R.Left:= R.Right - AMargin - ABox;
              R.Top:= R.Top + (AHeight - ABox) div 2;
              R.Right:= R.Left + ABox;
              R.Bottom:= R.Top + ABox;
              Canvas.Pen.Width:= Max(1, MobilePx(2));
              if Checked then
              begin
                Canvas.Brush.Style:= bsSolid;
                Canvas.Brush.Color:= AAccent;
                Canvas.Pen.Color:= AAccent;
                Canvas.Rectangle(R);
                Canvas.Pen.Color:= clHighlightText;
                Canvas.Polyline([Classes.Point(R.Left + ABox div 5, R.Top + ABox div 2),
                                 Classes.Point(R.Left + ABox * 2 div 5, R.Bottom - ABox div 4),
                                 Classes.Point(R.Right - ABox div 5, R.Top + ABox div 4)]);
              end
              else begin
                Canvas.Pen.Color:= ADim;
                Canvas.Rectangle(R);
              end;
              Canvas.Pen.Width:= 1;
            end
            // Submenu
            else if HasSubmenu then
            begin
              Canvas.Font.Color:= ADim;
              Canvas.TextOut(R.Right - AMargin - Canvas.TextWidth('›'),
                             R.Top + (AHeight - Canvas.TextHeight('Wg')) div 2, '›');
            end;
          end;
      end;
      // Separator under the items of the settings page
      if (not FCard) and (Kind in [mrkItem, mrkCheck]) then
      begin
        Canvas.Pen.Color:= BlendColor(ABack, AText, 15);
        Canvas.Line(0, ATop + AHeight - 1, ClientWidth, ATop + AHeight - 1);
      end;
      Canvas.Brush.Style:= bsSolid;
    end;
  end;

  if FCard then
  begin
    Canvas.Brush.Style:= bsClear;
    Canvas.Pen.Color:= BlendColor(ABack, AText, 25);
    Canvas.Rectangle(ClientRect);
    Canvas.Brush.Style:= bsSolid;
  end;
end;

procedure TMobileList.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  FDragging:= False;
  FDownY:= Y;
  FDownOffset:= FOffset;
  FPressed:= RowAt(Y);
  if (FPressed >= 0) and ((FRows[FPressed].Kind in [mrkSection, mrkSeparator]) or
                          not FRows[FPressed].Enabled) then
    FPressed:= -1;
  tmLongPress.Enabled:= (FPressed >= 0) and Assigned(FOnRowLongPress);
  Invalidate;
end;

procedure TMobileList.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseMove(Shift, X, Y);
  if not (ssLeft in Shift) then Exit;
  if (not FDragging) and (Abs(Y - FDownY) > MobilePx(8)) then
  begin
    FDragging:= True;
    tmLongPress.Enabled:= False;
    FPressed:= -1;
    Invalidate;
  end;
  if FDragging then SetOffset(FDownOffset - (Y - FDownY));
end;

procedure TMobileList.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  AIndex: Integer;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  tmLongPress.Enabled:= False;
  AIndex:= FPressed;
  FPressed:= -1;
  Invalidate;
  if (not FDragging) and (AIndex >= 0) and (AIndex = RowAt(Y)) then
  begin
    if Assigned(FOnRowClick) then FOnRowClick(Self, AIndex);
  end;
  FDragging:= False;
end;

function TMobileList.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  SetOffset(FOffset - (WheelDelta * MobilePx(48)) div 120);
  Result:= True;
end;

{ TMobileMenu }

constructor TMobileMenu.Create(AForm: TCustomForm; ARoot: TMenuItem; const APoint: TPoint);
begin
  FRoot:= ARoot;
  FCurrent:= ARoot;
  FOverlay:= TMobileOverlay.CreateFor(AForm, True);
  FOverlay.OnOutsideClick:= @OutsideClick;
  FPoint:= FOverlay.ScreenToClient(APoint);
  FList:= TMobileList.Create(FOverlay);
  FList.Card:= True;
  FList.Parent:= FOverlay;
  FList.OnRowClick:= @RowClick;
  Fill;
end;

procedure TMobileMenu.RowLongPress(Sender: TObject; AIndex: Integer);
begin
  RowClick(Sender, AIndex);
  FLongPress:= FDone;
end;

destructor TMobileMenu.Destroy;
begin
  FOverlay.Free;
  inherited Destroy;
end;

procedure TMobileMenu.Fill;
var
  I: Integer;
  AItem: TMenuItem;
  ALastLine: Boolean;
  AIndex: Integer;
begin
  FList.Clear;
  if FCurrent <> FRoot then
    FList.Add(mrkBack, '‹  ' + StripHotkey(FCurrent.Caption));

  ALastLine:= True;
  for I:= 0 to FCurrent.Count - 1 do
  begin
    AItem:= FCurrent.Items[I];
    if not AItem.Visible then Continue;
    if AItem.IsLine then
    begin
      // No doubled separators
      if not ALastLine then FList.Add(mrkSeparator, EmptyStr);
      ALastLine:= True;
      Continue;
    end;
    ALastLine:= False;
    if AItem.Checked then
      AIndex:= FList.Add(mrkItem, '✓ ' + StripHotkey(AItem.Caption), EmptyStr, AItem)
    else
      AIndex:= FList.Add(mrkItem, StripHotkey(AItem.Caption), EmptyStr, AItem);
    FList.FRows[AIndex].Enabled:= AItem.Enabled;
    FList.FRows[AIndex].HasSubmenu:= AItem.Count > 0;
    if AItem.HasBitmap then
    begin
      FList.SetIcon(AIndex, TBitmap.Create);
      FList.FRows[AIndex].Icon.Assign(AItem.Bitmap);
    end;
  end;
  // No separator at the end
  if (Length(FList.FRows) > 0) and (FList.FRows[High(FList.FRows)].Kind = mrkSeparator) then
    SetLength(FList.FRows, Length(FList.FRows) - 1);
  Place;
end;

procedure TMobileMenu.Place;
var
  W, H, X, Y, AMargin: Integer;
begin
  AMargin:= MobilePx(8);
  W:= Min(Max(FList.PreferredWidth, FMinWidth), FOverlay.ClientWidth - AMargin * 2);
  H:= Min(FList.ContentHeight, FOverlay.ClientHeight - AMargin * 2);
  // Menus opened at the right side grow to the left
  if FPoint.X > FOverlay.ClientWidth div 2 then
    X:= FPoint.X - W
  else
    X:= FPoint.X;
  X:= EnsureRange(X, AMargin, FOverlay.ClientWidth - W - AMargin);
  Y:= EnsureRange(FPoint.Y, AMargin, FOverlay.ClientHeight - H - AMargin);
  FList.SetBounds(X, Y, W, H);
  FList.Invalidate;
end;

procedure TMobileMenu.OutsideClick(Sender: TObject);
begin
  FSelected:= nil;
  FDone:= True;
end;

procedure TMobileMenu.RowClick(Sender: TObject; AIndex: Integer);
var
  AItem: TMenuItem;
begin
  if FList.FRows[AIndex].Kind = mrkBack then
  begin
    FCurrent:= FCurrent.Parent;
    Fill;
    Exit;
  end;
  AItem:= TMenuItem(FList.FRows[AIndex].Data);
  if not Assigned(AItem) then Exit;
  if AItem.Count > 0 then
  begin
    FCurrent:= AItem;
    Fill;
  end
  else begin
    FSelected:= AItem;
    FDone:= True;
  end;
end;

function TMobileMenu.Execute: TMenuItem;
var
  APrevious: TMobileMenu;
begin
  FDone:= False;
  FOverlay.Show;
  FOverlay.BringToFront;
  // Popup menus are modal, the caller expects the menu to be closed
  APrevious:= OpenedMenu;
  OpenedMenu:= Self;
  MobileMenuOverlay:= FOverlay;
  try
    while not FDone do
    begin
      Application.HandleMessage;
      if Application.Terminated then Break;
    end;
  finally
    OpenedMenu:= APrevious;
    if Assigned(APrevious) then
      MobileMenuOverlay:= APrevious.FOverlay
    else
      MobileMenuOverlay:= nil;
    MobileMenuClosed:= GetTickCount64;
  end;
  FOverlay.Hide;
  Result:= FSelected;
end;

{en
   @param(ALongPress Set when the item was chosen by a long press)
}
function ShowMenuItems(ARoot: TMenuItem; X, Y: Integer; ALongPress: PBoolean = nil): TMenuItem;
var
  AMenu: TMobileMenu;
begin
  AMenu:= TMobileMenu.Create(GetHostForm, ARoot, Classes.Point(X, Y));
  try
    if Assigned(ALongPress) then AMenu.FList.OnRowLongPress:= @AMenu.RowLongPress;
    Result:= AMenu.Execute;
    if Assigned(ALongPress) then ALongPress^:= AMenu.FLongPress;
  finally
    AMenu.Free;
  end;
end;

function MobileChooseItem(AItems: TStrings; AIndex, X, Y, AMinWidth: Integer): Integer;
var
  I: Integer;
  AMenu: TMobileMenu;
  ARoot, AItem: TMenuItem;
begin
  Result:= -1;
  if AItems.Count = 0 then Exit;
  ARoot:= TMenuItem.Create(nil);
  try
    for I:= 0 to AItems.Count - 1 do
    begin
      AItem:= TMenuItem.Create(ARoot);
      // One "-" would be a line and "&" a shortcut
      if AItems[I] = '-' then
        AItem.Caption:= '- '
      else
        AItem.Caption:= StringReplace(AItems[I], '&', '&&', [rfReplaceAll]);
      AItem.Checked:= (I = AIndex);
      ARoot.Add(AItem);
    end;
    AMenu:= TMobileMenu.Create(GetHostForm, ARoot, Classes.Point(X, Y));
    try
      AMenu.FMinWidth:= AMinWidth;
      AMenu.Place;
      // The current one is seen in a long list
      if AIndex >= 0 then
        AMenu.FList.SetOffset(AMenu.FList.RowTop(AIndex) - AMenu.FList.ClientHeight div 2);
      AItem:= AMenu.Execute;
    finally
      AMenu.Free;
    end;
    if Assigned(AItem) then Result:= AItem.MenuIndex;
  finally
    ARoot.Free;
  end;
end;

procedure MobileCloseMenu;
begin
  if Assigned(OpenedMenu) then OpenedMenu.OutsideClick(nil);
end;

type

  { TMobileToast }

  TMobileToast = class(TCustomControl)
  private
    FTimer: TTimer;
    FText: String;
    procedure TimerTick(Sender: TObject);
  protected
    procedure Paint; override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  end;

var
  Toast: TMobileToast = nil;

procedure TMobileToast.TimerTick(Sender: TObject);
begin
  FTimer.Enabled:= False;
  Hide;
end;

procedure TMobileToast.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  TimerTick(nil);
end;

procedure TMobileToast.Paint;
var
  AStyle: TTextStyle;
begin
  Canvas.Font.Assign(Font);
  Canvas.Brush.Color:= BlendColor(clBtnFace, clBtnText, 12);
  Canvas.Pen.Color:= BlendColor(clBtnFace, clBtnText, 35);
  Canvas.Rectangle(ClientRect);
  Canvas.Font.Color:= clBtnText;
  AStyle:= Canvas.TextStyle;
  AStyle.Alignment:= taCenter;
  AStyle.Layout:= tlCenter;
  AStyle.EndEllipsis:= True;
  Canvas.Brush.Style:= bsClear;
  Canvas.TextRect(ClientRect, 0, 0, FText, AStyle);
end;

procedure MobileShowToast(const AText: String);
var
  W, H: Integer;
begin
  if not Assigned(Toast) then
  begin
    Toast:= TMobileToast.Create(frmMain);
    Toast.Visible:= False;
    Toast.Parent:= frmMain;
    Toast.FTimer:= TTimer.Create(Toast);
    Toast.FTimer.Enabled:= False;
    Toast.FTimer.Interval:= 2000;
    Toast.FTimer.OnTimer:= @Toast.TimerTick;
  end;
  Toast.FText:= AText;
  Toast.Canvas.Font.Assign(Toast.Font);
  H:= MobilePx(44);
  W:= Min(Toast.Canvas.TextWidth(AText) + H, frmMain.ClientWidth - MobilePx(24));
  Toast.SetBounds((frmMain.ClientWidth - W) div 2, frmMain.ClientHeight - MobilePx(130), W, H);
  Toast.Show;
  Toast.BringToFront;
  Toast.Invalidate;
  Toast.FTimer.Enabled:= False;
  Toast.FTimer.Enabled:= True;
end;

function MobileCreateShade(AHost: TCustomForm; AOwner: TComponent): TCustomControl;
begin
  Result:= TMobileOverlay.CreateFor(AHost, True);
  AHost.RemoveComponent(Result);
  AOwner.InsertComponent(Result);
end;

procedure MobileSetShadeClick(AShade: TCustomControl; AEvent: TNotifyEvent);
begin
  if AShade is TMobileOverlay then TMobileOverlay(AShade).OnOutsideClick:= AEvent;
end;

procedure MobileShowMenuItems(ARoot: TMenuItem; X, Y: Integer);
var
  AItem: TMenuItem;
begin
  AItem:= ShowMenuItems(ARoot, X, Y);
  if Assigned(AItem) then AItem.Click;
end;

procedure MobileShowPopupMenu(APopupMenu: TPopupMenu; X, Y: Integer);
var
  AItem: TMenuItem;
begin
  AItem:= ShowMenuItems(APopupMenu.Items, X, Y);
  if Assigned(AItem) then AItem.Click;
  APopupMenu.Close;
end;

{$IF DEFINED(LCLQT5)}
type

  { TMobileWSPopupMenu }

  TMobileWSPopupMenu = class(TQtWSPopupMenu)
  published
    class procedure Popup(const APopupMenu: TPopupMenu; const X, Y: Integer); override;
  end;

class procedure TMobileWSPopupMenu.Popup(const APopupMenu: TPopupMenu; const X, Y: Integer);
begin
  if gMobileMode then
    MobileShowPopupMenu(APopupMenu, X, Y)
  else
    inherited Popup(APopupMenu, X, Y);
end;

{en
   Popup windows do not work on Sailfish OS, so all the popup menus
   are shown inside the window. The widgetset class cannot be registered
   for the second time (its memory is freed twice at the exit), so only
   the popup method of the already registered class is replaced.
   Registration of a parent class (TMenu) copies the methods again.
}
procedure HookPopupMenus;
var
  I: Integer;
  AVmt: PPointer;
  AOld, ANew: Pointer;
  AClass: TWSLCLComponentClass;
begin
  // Do not register the class here, an early registration (before its
  // parent class) corrupts the memory, wait until LCL registers it
  AClass:= FindWSRegistered(TPopupMenu);
  if AClass = nil then Exit;
  AOld:= TQtWSPopupMenu.MethodAddress('Popup');
  ANew:= TMobileWSPopupMenu.MethodAddress('Popup');
  if (AOld = nil) or (ANew = nil) then Exit;
  AVmt:= PPointer(Pointer(AClass) + vmtMethodStart);
  for I:= 0 to 1023 do
  begin
    if AVmt[I] = nil then Break;
    if AVmt[I] = AOld then
    begin
      AVmt[I]:= ANew;
      Break;
    end;
  end;
end;

{ Dialogs of Qt }

type

  {en
     Messages and questions are LCL windows instead of the Qt ones, so they
     are shown inside the main window and not as a new application window
  }
  TMobileWidgetSetHook = class
    function PromptUser(const DialogCaption, DialogMessage: string; DialogType: LongInt;
      Buttons: PLongInt; ButtonCount, DefaultIndex, EscapeResult: LongInt): LongInt;
    function AskUser(const DialogCaption, DialogMessage: string; DialogType: LongInt;
      Buttons: TDialogButtons; HelpCtx: Longint): LongInt;
    function MessageBox(hWnd: HWND; lpText, lpCaption: PChar; uType: Cardinal): Integer;
  end;

  {en
     Choosing of a file or a folder, a window over the whole screen
  }
  TMobilePickerForm = class(TForm)
  private
    FList: TMobileList;
    FTitle: String;
    FDir: String;
    FPath: String;
    FFiles: Boolean;
    FNames: TStringList;
    procedure Fill;
    procedure RowClick(Sender: TObject; AIndex: Integer);
  public
    constructor CreatePicker(const ATitle, AStartDir: String; AFiles: Boolean);
    destructor Destroy; override;
    function Execute(out APath: String): Boolean;
  end;

  TMobileWSFileDialog = class(TQtWSFileDialog)
  published
    class procedure ShowModal(const ACommonDialog: TCommonDialog); override;
  end;

const
  PICK_PARENT = -1;
  PICK_THIS = -2;

function TMobileWidgetSetHook.PromptUser(const DialogCaption, DialogMessage: string;
  DialogType: LongInt; Buttons: PLongInt; ButtonCount, DefaultIndex, EscapeResult: LongInt): LongInt;
begin
  Result:= DefaultPromptDialog(DialogCaption, DialogMessage, DialogType, Buttons,
                               ButtonCount, DefaultIndex, EscapeResult, True, 0, 0);
end;

function TMobileWidgetSetHook.AskUser(const DialogCaption, DialogMessage: string;
  DialogType: LongInt; Buttons: TDialogButtons; HelpCtx: Longint): LongInt;
begin
  Result:= DefaultQuestionDialog(DialogCaption, DialogMessage, DialogType, Buttons, HelpCtx);
end;

function TMobileWidgetSetHook.MessageBox(hWnd: HWND; lpText, lpCaption: PChar; uType: Cardinal): Integer;
begin
  Result:= DefaultMessageBox(lpText, lpCaption, uType);
end;

{ TMobilePickerForm }

constructor TMobilePickerForm.CreatePicker(const ATitle, AStartDir: String; AFiles: Boolean);
begin
  inherited CreateNew(Application);
  FTitle:= ATitle;
  if FTitle = EmptyStr then
  begin
    if AFiles then FTitle:= rsMobilePickFile else FTitle:= rsMobilePickFolder;
  end;
  Caption:= FTitle;
  FFiles:= AFiles;
  FNames:= TStringList.Create;
  FDir:= ExcludeTrailingPathDelimiter(AStartDir);
  while (FDir <> EmptyStr) and not mbDirectoryExists(FDir) do
    FDir:= ExtractFileDir(FDir);
  if FDir = EmptyStr then FDir:= GetHomeDir;
  FList:= TMobileList.Create(Self);
  FList.Parent:= Self;
  FList.Align:= alClient;
  FList.OnRowClick:= @RowClick;
  Fill;
end;

destructor TMobilePickerForm.Destroy;
begin
  FNames.Free;
  inherited Destroy;
end;

procedure TMobilePickerForm.Fill;
var
  I: Integer;
  ASearch: TSearchRec;
  ADirs, AFiles: TStringList;
begin
  FList.Clear;
  FNames.Clear;
  FList.FOffset:= 0;
  FList.Add(mrkBack, '‹  ' + FTitle);
  FList.Add(mrkSection, IncludeTrailingPathDelimiter(FDir));
  if FDir <> EmptyStr then
    FList.Add(mrkItem, '..', EmptyStr, Pointer(PtrInt(PICK_PARENT)));
  if not FFiles then
    FList.Add(mrkItem, '✓  ' + rsMobilePickThisFolder, EmptyStr, Pointer(PtrInt(PICK_THIS)));
  ADirs:= TStringList.Create;
  AFiles:= TStringList.Create;
  try
    ADirs.Sorted:= True;
    AFiles.Sorted:= True;
    if FindFirst(IncludeTrailingPathDelimiter(FDir) + '*', faAnyFile, ASearch) = 0 then
    try
      repeat
        if (ASearch.Name = '.') or (ASearch.Name = '..') then Continue;
        if (not gShowSystemFiles) and (ASearch.Name[1] = '.') then Continue;
        if (ASearch.Attr and faDirectory) <> 0 then
          ADirs.Add(ASearch.Name)
        else if FFiles then
          AFiles.Add(ASearch.Name);
      until FindNext(ASearch) <> 0;
    finally
      FindClose(ASearch);
    end;
    for I:= 0 to ADirs.Count - 1 do
    begin
      FList.Add(mrkItem, ADirs[I] + PathDelim, EmptyStr, Pointer(PtrInt(FNames.Count)));
      FNames.AddObject(ADirs[I], TObject(PtrInt(1)));
    end;
    for I:= 0 to AFiles.Count - 1 do
    begin
      FList.Add(mrkItem, AFiles[I], EmptyStr, Pointer(PtrInt(FNames.Count)));
      FNames.AddObject(AFiles[I], TObject(PtrInt(2)));
    end;
  finally
    ADirs.Free;
    AFiles.Free;
  end;
  FList.Invalidate;
end;

procedure TMobilePickerForm.RowClick(Sender: TObject; AIndex: Integer);
var
  AData: PtrInt;
begin
  case FList.FRows[AIndex].Kind of
    mrkBack:
      begin
        ModalResult:= mrCancel;
        Exit;
      end;
    mrkItem: ;
    else Exit;
  end;
  AData:= PtrInt(FList.FRows[AIndex].Data);
  if AData = PICK_PARENT then
  begin
    FDir:= ExtractFileDir(FDir);
    if FDir = PathDelim then FDir:= EmptyStr;
    Fill;
  end
  else if AData = PICK_THIS then
  begin
    FPath:= IncludeTrailingPathDelimiter(FDir);
    ModalResult:= mrOK;
  end
  else if PtrInt(FNames.Objects[AData]) = 1 then
  begin
    FDir:= IncludeTrailingPathDelimiter(FDir) + FNames[AData];
    Fill;
  end
  else begin
    FPath:= IncludeTrailingPathDelimiter(FDir) + FNames[AData];
    ModalResult:= mrOK;
  end;
end;

function TMobilePickerForm.Execute(out APath: String): Boolean;
begin
  // The button which opened the choosing still holds the mouse
  SetCaptureControl(nil);
  Result:= (ShowModal = mrOK);
  APath:= FPath;
end;

{ TMobileWSFileDialog }

class procedure TMobileWSFileDialog.ShowModal(const ACommonDialog: TCommonDialog);
var
  APath, AStart: String;
  APicker: TMobilePickerForm;
  ADialog: TFileDialog absolute ACommonDialog;
begin
  AStart:= ADialog.InitialDir;
  if AStart = EmptyStr then AStart:= ExtractFileDir(ADialog.FileName);
  if (ADialog is TSelectDirectoryDialog) and (ADialog.FileName <> EmptyStr) then
    AStart:= ADialog.FileName;
  // A folder is chosen for a new file, the file keeps its name
  APicker:= TMobilePickerForm.CreatePicker(ADialog.Title, AStart,
              not ((ADialog is TSelectDirectoryDialog) or (ADialog is TSaveDialog)));
  try
    if APicker.Execute(APath) then
    begin
      if ADialog is TSelectDirectoryDialog then
        ADialog.FileName:= ExcludeTrailingPathDelimiter(APath)
      else if ADialog is TSaveDialog then
        ADialog.FileName:= IncludeTrailingPathDelimiter(APath) + ExtractFileName(ADialog.FileName)
      else begin
        ADialog.FileName:= APath;
        ADialog.Files.Clear;
        ADialog.Files.Add(APath);
      end;
      ADialog.UserChoice:= mrOK;
    end
    else
      ADialog.UserChoice:= mrCancel;
  finally
    APicker.Free;
  end;
end;

procedure PatchVmt(AClass: TClass; AOld, ANew: Pointer);
var
  I: Integer;
  AVmt: PPointer;
begin
  if (AClass = nil) or (AOld = nil) or (ANew = nil) or (AOld = ANew) then Exit;
  AVmt:= PPointer(Pointer(AClass) + vmtMethodStart);
  for I:= 0 to 1023 do
  begin
    if AVmt[I] = nil then Break;
    if AVmt[I] = AOld then AVmt[I]:= ANew;
  end;
end;

var
  FileDialogsRegistered: Boolean = False;
  WidgetSetHooked: Boolean = False;
  WidgetSetHook: TMobileWidgetSetHook = nil;

procedure HookDialogs;
var
  AWidgetSet: TQtWidgetSet;
  AHook: TMobileWidgetSetHook;
  AClass: TClass;
  ANew: Pointer;
  AOldPrompt, AOldAsk, AOldBox: TMethod;
begin
  // Messages and questions
  if (not WidgetSetHooked) and (WidgetSet is TQtWidgetSet) then
  begin
    WidgetSetHooked:= True;
    AWidgetSet:= TQtWidgetSet(WidgetSet);
    WidgetSetHook:= TMobileWidgetSetHook.Create;
    AHook:= WidgetSetHook;
    AOldPrompt:= TMethod(@AWidgetSet.PromptUser);
    AOldAsk:= TMethod(@AWidgetSet.AskUser);
    AOldBox:= TMethod(@AWidgetSet.MessageBox);
    PatchVmt(AWidgetSet.ClassType, AOldPrompt.Code, TMethod(@AHook.PromptUser).Code);
    PatchVmt(AWidgetSet.ClassType, AOldAsk.Code, TMethod(@AHook.AskUser).Code);
    PatchVmt(AWidgetSet.ClassType, AOldBox.Code, TMethod(@AHook.MessageBox).Code);
  end;
  // Choosing of files and folders; the classes are registered when the
  // first dialog is created, so the dialogs are created once before
  if not FileDialogsRegistered then
  begin
    FileDialogsRegistered:= True;
    TOpenDialog.Create(nil).Free;
    TSaveDialog.Create(nil).Free;
    TSelectDirectoryDialog.Create(nil).Free;
  end;
  ANew:= TMobileWSFileDialog.MethodAddress('ShowModal');
  for AClass in [TFileDialog, TOpenDialog, TSaveDialog, TSelectDirectoryDialog] do
  begin
    PatchVmt(FindWSRegistered(TComponentClass(AClass)), TQtWSFileDialog.MethodAddress('ShowModal'), ANew);
    PatchVmt(FindWSRegistered(TComponentClass(AClass)), TQtWSSelectDirectoryDialog.MethodAddress('ShowModal'), ANew);
  end;
end;
{$ENDIF}

{$IF DEFINED(LCLQT5)}
type

  { TMobileWSTabControl }

  TMobileWSTabControl = class(TQtWSCustomTabControl)
  published
    class function GetDefaultClientRect(const AWinControl: TWinControl;
      const aLeft, aTop, aWidth, aHeight: Integer; var aClientRect: TRect): Boolean; override;
  end;

class function TMobileWSTabControl.GetDefaultClientRect(const AWinControl: TWinControl;
  const aLeft, aTop, aWidth, aHeight: Integer; var aClientRect: TRect): Boolean;
var
  ASize: TSize;
  ATabs: TCustomTabControl;
  ABar: QTabBarH;
  AText: WideString = 'TabSheet1';
begin
  if not (AWinControl is TCustomTabControl) or (AWinControl is TTabControl) then
    Exit(inherited GetDefaultClientRect(AWinControl, aLeft, aTop, aWidth, aHeight, aClientRect));
  Result:= False;
  if AWinControl.HandleAllocated and
     not (TQtWidget(AWinControl.Handle).testAttribute(QtWA_PendingResizeEvent) or
          not TQtWidget(AWinControl.Handle).testAttribute(QtWA_Mapped)) then Exit;
  Result:= True;
  ATabs:= TCustomTabControl(AWinControl);
  aClientRect:= Classes.Rect(0, 0, ATabs.Width, ATabs.Height);
  if ATabs.ShowTabs then
  begin
    // The size of a tab bar is known without showing it
    ABar:= QTabBar_Create(nil);
    try
      QTabBar_addTab(ABar, @AText);
      ASize:= Default(TSize);
      QWidget_sizeHint(ABar, @ASize);
    finally
      QTabBar_Destroy(ABar);
    end;
    if ATabs.TabPosition in [tpTop, tpBottom] then
      aClientRect.Bottom:= Max(0, aClientRect.Bottom - ASize.cy)
    else
      aClientRect.Right:= Max(0, aClientRect.Right - ASize.cx);
  end;
end;
{$ENDIF}

procedure MobileHookTabControls;
{$IF DEFINED(LCLQT5)}
var
  AClass: TClass;
begin
  // The class is registered with its first instance, the constructor would
  // measure it already
  TPageControl.NewInstance.FreeInstance;
  for AClass in [TCustomTabControl, TPageControl] do
    PatchVmt(FindWSRegistered(TComponentClass(AClass)),
             TQtWSCustomTabControl.MethodAddress('GetDefaultClientRect'),
             TMobileWSTabControl.MethodAddress('GetDefaultClientRect'));
end;
{$ELSE}
begin
end;
{$ENDIF}

procedure MobileHookPopupMenus;
begin
{$IF DEFINED(LCLQT5)}
  if gMobileMode then
  begin
    HookPopupMenus;
    HookDialogs;
  end;
{$ENDIF}
end;

{ Main menu }

type
  TMainMenuHandler = class
    procedure ItemClick(Sender: TObject);
  end;

var
  MainMenuHandler: TMainMenuHandler = nil;

const
  MM_EXIT = 1;
  MM_SETTINGS = 2;
  MM_THEME = 3;
  MM_HELP = 4;

procedure TMainMenuHandler.ItemClick(Sender: TObject);
begin
  case TMenuItem(Sender).Tag of
    MM_EXIT:     frmMain.Commands.cm_Exit([]);
    MM_SETTINGS: MobileShowSettings;
    MM_THEME:    MobileToggleTheme;
    MM_HELP:     frmMain.Commands.cm_HelpIndex([]);
  end;
end;

procedure MobileShowMainMenu(const APoint: TPoint);

  procedure AddItem(const ACaption: String; ATag: Integer);
  var
    AItem: TMenuItem;
  begin
    AItem:= TMenuItem.Create(MainMenu);
    AItem.Caption:= ACaption;
    AItem.Tag:= ATag;
    AItem.OnClick:= @MainMenuHandler.ItemClick;
    MainMenu.Items.Add(AItem);
  end;

begin
  if not Assigned(MainMenuHandler) then MainMenuHandler:= TMainMenuHandler.Create;
  // Owned by the main window, so it is freed together with it
  if Assigned(MainMenu) then MainMenu.Items.Clear
  else MainMenu:= TPopupMenu.Create(frmMain);
  AddItem(rsMobileMenuExit, MM_EXIT);
  AddItem(rsMobileMenuSettings, MM_SETTINGS);
  if MobileDarkTheme then
    AddItem(rsMobileMenuDarkToLight, MM_THEME)
  else
    AddItem(rsMobileMenuLightToDark, MM_THEME);
  AddItem(rsMobileMenuHelp, MM_HELP);
  MobileHookPopupMenus;
  MainMenu.PopUp(APoint.X, APoint.Y);
end;

{ Theme }

{en
   Starts the application again, settings which are applied
   when the controls are created need it.
}
procedure MobileRestart;
var
  I: Integer;
  AProcess: TProcess;
begin
  AProcess:= TProcess.Create(nil);
  try
    AProcess.Executable:= '/bin/sh';
    AProcess.Parameters.Add('-c');
    AProcess.Parameters.Add('sleep 1; exec "$0" "$@"');
    for I:= 0 to ParamCount do
      AProcess.Parameters.Add(ParamStr(I));
    AProcess.Options:= [];
    AProcess.Execute;
  finally
    AProcess.Free;
  end;
  frmMain.Commands.cm_Exit([]);
end;

procedure MobileToggleTheme;
begin
  if MobileDarkTheme then
    gMobileTheme:= 2
  else
    gMobileTheme:= 1;
  SaveEarlyConfig;
  // Colors of every control are set when it is created, so the simplest
  // reliable way is to start again, the tabs are saved and restored
  MobileRestart;
end;

{ TMobileSettings }

const
  DATE_TIME_FORMATS: array[0..6] of String = (
    'dd.mm.yy hh:nn', 'dd.mm.yyyy hh:nn', 'dd.mm.yyyy hh:nn:ss', 'd.m.yyyy hh:nn',
    'yyyy-mm-dd hh:nn', 'yyyy-mm-dd hh:nn:ss', 'mm/dd/yy hh:nn');
  FONT_SIZES: array[0..7] of Integer = (8, 9, 10, 11, 12, 14, 16, 18);

constructor TMobileSettings.Create;
begin
  FValues:= TStringList.Create;
  FOverlay:= TMobileOverlay.CreateFor(frmMain, False);
  // Space for the display cutout
  with TPanel.Create(FOverlay) do
  begin
    BevelOuter:= bvNone;
    Color:= clBlack;
    ParentBackground:= False;
    Height:= MobileTopMargin;
    Top:= -1;
    Align:= alTop;
    Visible:= MobileTopMargin > 0;
    Parent:= FOverlay;
  end;
  FList:= TMobileList.Create(FOverlay);
  FList.Parent:= FOverlay;
  FList.Top:= MobileTopMargin;
  FList.Align:= alClient;
  FList.OnRowClick:= @RowClick;
  FMemo:= TMemo.Create(FOverlay);
  FMemo.Parent:= FOverlay;
  FMemo.Align:= alClient;
  FMemo.ScrollBars:= ssAutoVertical;
  FMemo.Visible:= False;
  ShowPage(spMain);
  FOverlay.Show;
  FOverlay.BringToFront;
end;

destructor TMobileSettings.Destroy;
begin
  FOverlay.Free;
  FValues.Free;
  inherited Destroy;
end;

procedure TMobileSettings.ShowPage(APage: TSettingsPage);
begin
  FPage:= APage;
  FList.FOffset:= 0;
  // The ignore list is a text, the other pages are lists
  if APage = spIgnore then
  begin
    FList.Top:= MobileTopMargin;
    FList.Align:= alTop;
    FList.Height:= MobilePx(48 + 66);
    FMemo.Visible:= True;
  end
  else begin
    FMemo.Visible:= False;
    FList.Align:= alClient;
  end;
  Fill;
end;

procedure TMobileSettings.Fill;
begin
  FList.Clear;
  FValues.Clear;
  case FPage of
    spMain:     FillMain;
    spLanguage: FillLanguage;
    spDateTime: FillDateTime;
    spFontSize: FillFontSize;
    spIgnore:   FillIgnore;
    spAdvanced: FillAdvanced;
  end;
end;

{en
   Mount points which can have their own trash
}
function TrashMounts: TStringList;
var
  I: Integer;
begin
  Result:= TStringList.Create;
  if Assigned(frmMain.Drives) then
    for I:= 0 to frmMain.Drives.Count - 1 do
      if frmMain.Drives[I]^.IsMounted and (frmMain.Drives[I]^.Path <> PathDelim) and
         (Length(frmMain.Drives[I]^.Path) > 0) then
        Result.Add(frmMain.Drives[I]^.Path);
end;

procedure MobileEmptyTrash;
var
  ASize: String;
  AMounts: TStringList;
begin
  AMounts:= TrashMounts;
  try
    ASize:= cnvFormatFileSize(GetTrashSize(AMounts), uoscHeader);
    if msgYesNo(rsMobileTrashAsk + ' (' + ASize + ')') then EmptyTrash(AMounts);
  finally
    AMounts.Free;
  end;
end;

procedure TMobileSettings.FillMain;

  procedure AddItem(const ATitle, ASubtitle: String; AAction: TSettingAction);
  begin
    FList.Add(mrkItem, ATitle, ASubtitle, Pointer(PtrInt(Ord(AAction))));
  end;

  procedure AddCheck(const ATitle, ASubtitle: String; AAction: TSettingAction; AChecked: Boolean);
  var
    AIndex: Integer;
  begin
    AIndex:= FList.Add(mrkCheck, ATitle, ASubtitle, Pointer(PtrInt(Ord(AAction))));
    FList.FRows[AIndex].Checked:= AChecked;
  end;

begin
  FList.Add(mrkBack, '‹  ' + rsMobileSettings);
  FList.Add(mrkSection, rsMobileSettingsAbout);
  AddItem(rsMobileSettingsAboutItem, EmptyStr, saAbout);
  AddItem(rsMobileMenuHelp, EmptyStr, saHelp);
  FList.Add(mrkSection, rsMobileSettingsGeneral);
  AddItem(rsMobileSettingsLanguage, GetLanguageName(gpLngDir + gPOFileName), saLanguage);
  AddItem(rsMobileSettingsDateTime,
          FormatDateTime(gDateTimeFormat, EncodeDate(1999, 12, 31) + EncodeTime(22, 33, 0, 0)),
          saDateTime);
  AddCheck(rsMobileSettingsHidden, rsMobileSettingsHiddenHint, saHidden, gShowSystemFiles);
  AddItem(rsMobileSettingsIgnore, rsMobileSettingsIgnoreHint, saIgnore);
  AddItem(rsMobileSettingsFontSize, IntToStr(gFonts[dcfMain].Size), saFontSize);
  AddCheck(rsMobileSettingsLog, rsMobileSettingsLogHint, saLog, gLogFile);
  FList.Add(mrkSection, rsMobileSettingsMore);
  AddItem(rsMobileSettingsAllOptions, rsMobileSettingsAllOptionsHint, saAdvanced);
end;

procedure TMobileSettings.FillLanguage;
var
  I, AIndex: Integer;
  ASearch: TSearchRec;
  ANames: TStringList;
begin
  FList.Add(mrkBack, '‹  ' + rsMobileSettingsLanguage);
  ANames:= TStringList.Create;
  try
    ANames.Sorted:= True;
    if FindFirst(gpLngDir + '*.po*', faAnyFile, ASearch) = 0 then
    try
      repeat
        ANames.Add(GetLanguageName(gpLngDir + ASearch.Name) + '=' + ASearch.Name);
      until FindNext(ASearch) <> 0;
    finally
      FindClose(ASearch);
    end;
    for I:= 0 to ANames.Count - 1 do
    begin
      AIndex:= FList.Add(mrkCheck, ANames.Names[I], EmptyStr, Pointer(PtrInt(FValues.Count)));
      FList.FRows[AIndex].Checked:= (ANames.ValueFromIndex[I] = gPOFileName);
      FValues.Add(ANames.ValueFromIndex[I]);
    end;
  finally
    ANames.Free;
  end;
end;

procedure TMobileSettings.FillDateTime;
var
  I, AIndex: Integer;
begin
  FList.Add(mrkBack, '‹  ' + rsMobileSettingsDateTime);
  for I:= Low(DATE_TIME_FORMATS) to High(DATE_TIME_FORMATS) do
  begin
    AIndex:= FList.Add(mrkCheck, FormatDateTime(DATE_TIME_FORMATS[I], Now), EmptyStr,
                       Pointer(PtrInt(FValues.Count)));
    FList.FRows[AIndex].Checked:= (DATE_TIME_FORMATS[I] = gDateTimeFormat);
    FValues.Add(DATE_TIME_FORMATS[I]);
  end;
end;

procedure TMobileSettings.FillFontSize;
var
  I, AIndex: Integer;
begin
  FList.Add(mrkBack, '‹  ' + rsMobileSettingsFontSize);
  for I:= Low(FONT_SIZES) to High(FONT_SIZES) do
  begin
    AIndex:= FList.Add(mrkCheck, IntToStr(FONT_SIZES[I]), EmptyStr, Pointer(PtrInt(FValues.Count)));
    FList.FRows[AIndex].Checked:= (FONT_SIZES[I] = gFonts[dcfMain].Size);
    FValues.Add(IntToStr(FONT_SIZES[I]));
  end;
end;

procedure TMobileSettings.FillIgnore;
begin
  FList.Add(mrkBack, '‹  ' + rsMobileSettingsIgnore);
  FList.Add(mrkItem, rsMobileSettingsIgnoreEdit, rsMobileSettingsIgnoreEditHint);
  FList.FRows[High(FList.FRows)].Enabled:= False;
  FMemo.Lines.Assign(glsIgnoreList);
end;

procedure TMobileSettings.FillAdvanced;

  procedure AddEditors(AList: TOptionsEditorClassList; const APrefix: String);
  var
    I: Integer;
    ATitle: String;
    ARec: TOptionsEditorRec;
  begin
    for I:= 0 to AList.Count - 1 do
    begin
      ARec:= AList[I];
      if ARec.HasChildren and (APrefix = EmptyStr) then
        FList.Add(mrkSection, ARec.EditorClass.GetTitle);
      // The section has the same name as its first page
      if ARec.HasChildren and (APrefix = EmptyStr) then
        ATitle:= rsMobileSettingsBasics
      else
        ATitle:= APrefix + ARec.EditorClass.GetTitle;
      FList.Add(mrkItem, ATitle, EmptyStr, Pointer(PtrInt(FValues.Count)));
      FValues.Add(ARec.EditorClass.ClassName);
      if ARec.HasChildren then
        AddEditors(ARec.Children, APrefix + '    ');
    end;
  end;

begin
  FList.Add(mrkBack, '‹  ' + rsMobileSettingsAllOptions);
  AddEditors(OptionsEditorClassList, EmptyStr);
end;

procedure TMobileSettings.Back;
begin
  if FPage = spMain then
  begin
    Application.QueueAsyncCall(@Close, 0);
    Exit;
  end;
  if FPage = spIgnore then
  begin
    // Files are hidden as soon as the list is not empty
    glsIgnoreList.Assign(FMemo.Lines);
    gIgnoreListFileEnabled:= Length(Trim(FMemo.Text)) > 0;
    SaveGlobs;
    frmMain.FrameLeft.Reload(True);
    frmMain.FrameRight.Reload(True);
  end;
  ShowPage(spMain);
end;

procedure TMobileSettings.ChoiceClick(AIndex: Integer);
var
  AValue: String;
begin
  AValue:= FValues[AIndex];
  case FPage of
    spLanguage:
      if AValue <> gPOFileName then
      begin
        // Captions are translated when the windows are created
        gPOFileName:= AValue;
        SaveGlobs;
        MobileRestart;
        Exit;
      end;
    spDateTime:
      begin
        gDateTimeFormat:= AValue;
        SaveGlobs;
        frmMain.UpdateWindowView;
      end;
    spFontSize:
      begin
        gFonts[dcfMain].Size:= StrToInt(AValue);
        SaveGlobs;
        frmMain.UpdateWindowView;
      end;
  end;
  ShowPage(spMain);
end;

procedure TMobileSettings.Close(Data: PtrInt);
begin
  if Settings = Self then Settings:= nil;
  Free;
end;

procedure TMobileSettings.RowClick(Sender: TObject; AIndex: Integer);
begin
  if FList.FRows[AIndex].Kind = mrkBack then
  begin
    Back;
    Exit;
  end;

  if FPage <> spMain then
  begin
    if (FPage = spAdvanced) and (FList.FRows[AIndex].Kind = mrkItem) then
      frmMain.Commands.cm_Options([FValues[PtrInt(FList.FRows[AIndex].Data)]])
    else if FList.FRows[AIndex].Kind = mrkCheck then
      ChoiceClick(PtrInt(FList.FRows[AIndex].Data));
    Exit;
  end;

  with frmMain.Commands do
  case TSettingAction(PtrInt(FList.FRows[AIndex].Data)) of
    saAbout:    cm_About([]);
    saHelp:     cm_HelpIndex([]);
    saLanguage: ShowPage(spLanguage);
    saDateTime: ShowPage(spDateTime);
    saFontSize: ShowPage(spFontSize);
    saIgnore:   ShowPage(spIgnore);
    saHidden:
      begin
        cm_ShowSysFiles([]);
        SaveGlobs;
        Fill;
      end;
    saLog:
      begin
        gLogFile:= not gLogFile;
        SaveGlobs;
        Fill;
      end;
    saAdvanced: ShowPage(spAdvanced);
  end;
end;

procedure MobileShowSettings;
begin
  if Assigned(Settings) then Exit;
  Settings:= TMobileSettings.Create;
end;

{ TMobileBookmarks }

function AddBookmark(const AFolder: String): Boolean; forward;
function EditBookmark(AIndex: Integer): Boolean; forward;

const
  BOOKMARK_ADD = -1;
  BOOKMARK_CHOOSE = -2;
  BOOKMARK_ICON = 32;

constructor TMobileBookmarks.Create(const APath: String);

  procedure AddItem(const ACaption: String; ATag: Integer);
  var
    AItem: TMenuItem;
  begin
    AItem:= TMenuItem.Create(FMenu);
    AItem.Caption:= ACaption;
    AItem.Tag:= ATag;
    AItem.OnClick:= @MenuClick;
    FMenu.Items.Add(AItem);
  end;

var
  ASpace: TPanel;
begin
  FPath:= APath;
  FOverlay:= TMobileOverlay.CreateFor(frmMain, False);
  // Space for the display cutout
  ASpace:= TPanel.Create(FOverlay);
  ASpace.BevelOuter:= bvNone;
  ASpace.Color:= clBlack;
  ASpace.ParentBackground:= False;
  ASpace.Height:= MobileTopMargin;
  ASpace.Align:= alTop;
  ASpace.Visible:= MobileTopMargin > 0;
  ASpace.Parent:= FOverlay;
  FList:= TMobileList.Create(FOverlay);
  FList.Parent:= FOverlay;
  FList.Align:= alClient;
  FList.OnRowClick:= @RowClick;
  FMenu:= TPopupMenu.Create(FOverlay);
  AddItem(rsMobileBookmarkEdit, 1);
  AddItem(rsMobileBookmarkUp, 2);
  AddItem(rsMobileBookmarkDown, 3);
  AddItem(rsMobileBookmarkDelete, 4);
  Fill;
  FOverlay.Show;
  FOverlay.BringToFront;
end;

destructor TMobileBookmarks.Destroy;
begin
  FOverlay.Free;
  inherited Destroy;
end;

procedure TMobileBookmarks.Fill;
var
  I, AOffset: Integer;
begin
  AOffset:= FList.FOffset;
  FList.Clear;
  FList.Add(mrkBack, '‹  ' + rsMobileBookmarks);
  if Length(FPath) > 0 then
    FList.Add(mrkItem, '+  ' + rsMobileBookmarkAdd, FPath, Pointer(PtrInt(BOOKMARK_ADD)));
  FList.Add(mrkItem, '+  ' + rsMobileBookmarkChoose, EmptyStr, Pointer(PtrInt(BOOKMARK_CHOOSE)));
  FList.Add(mrkSection, rsMobileBookmarks);
  // Submenus and separators, which can be made on a desktop, are left alone
  for I:= 0 to gDirectoryHotlist.Count - 1 do
    with gDirectoryHotlist.HotDir[I] do
      if Dispatcher = hd_CHANGEPATH then
        FList.SetIcon(FList.Add(mrkItem, HotDirName, HotDirPath, Pointer(PtrInt(I))),
                      MobileNamedIcon(Icon, MobilePx(BOOKMARK_ICON)));
  FList.SetOffset(AOffset);
end;

procedure TMobileBookmarks.Changed;
begin
  SaveGlobs;
  Fill;
end;

procedure TMobileBookmarks.AddFolder(const AFolder: String);
begin
  if AddBookmark(AFolder) then Changed;
end;

function AddBookmark(const AFolder: String): Boolean;
var
  ADir: THotDir;
  AName: String;
begin
  AName:= ExtractFileName(ExcludeTrailingPathDelimiter(AFolder));
  if AName = EmptyStr then AName:= AFolder;
  Result:= ShowInputQuery(rsMobileBookmarks, rsMobileBookmarkName, AName) and (Trim(AName) <> EmptyStr);
  if not Result then Exit;
  ADir:= THotDir.Create;
  ADir.Dispatcher:= hd_CHANGEPATH;
  ADir.HotDirName:= Trim(AName);
  ADir.HotDirPath:= AFolder;
  gDirectoryHotlist.Add(ADir);
  SaveGlobs;
end;

function EditBookmark(AIndex: Integer): Boolean;
var
  AName, AIcon: String;
begin
  with gDirectoryHotlist.HotDir[AIndex] do
  begin
    AName:= HotDirName;
    AIcon:= Icon;
    Result:= MobileEditBookmark(AName, AIcon);
    if not Result then Exit;
    HotDirName:= AName;
    Icon:= AIcon;
  end;
end;

function TMobileBookmarks.Neighbour(AIndex, ADelta: Integer): Integer;
begin
  Result:= AIndex + ADelta;
  while (Result >= 0) and (Result < gDirectoryHotlist.Count) do
  begin
    // Do not move it out of its submenu
    if gDirectoryHotlist.HotDir[Result].Dispatcher in [hd_STARTMENU, hd_ENDMENU] then Exit(-1);
    if gDirectoryHotlist.HotDir[Result].Dispatcher = hd_CHANGEPATH then Exit;
    Inc(Result, ADelta);
  end;
  Result:= -1;
end;

procedure TMobileBookmarks.RowClick(Sender: TObject; AIndex: Integer);
var
  AFolder: String;
  APoint: TPoint;
begin
  if FList.FRows[AIndex].Kind = mrkBack then
  begin
    Application.QueueAsyncCall(@Close, 0);
    Exit;
  end;
  FIndex:= PtrInt(FList.FRows[AIndex].Data);
  case FIndex of
    BOOKMARK_ADD: AddFolder(FPath);
    BOOKMARK_CHOOSE:
      begin
        AFolder:= GetHomeDir;
        if SelectDirectory(rsMobileBookmarkChoose, AFolder, AFolder) then AddFolder(AFolder);
      end;
    else begin
      FMenu.Items[1].Enabled:= Neighbour(FIndex, -1) >= 0;
      FMenu.Items[2].Enabled:= Neighbour(FIndex, 1) >= 0;
      APoint:= FList.ClientToScreen(Classes.Point(MobilePx(48), FList.RowTop(AIndex) + FList.RowHeight(AIndex)));
      MobileHookPopupMenus;
      FMenu.PopUp(APoint.X, APoint.Y);
    end;
  end;
end;

procedure TMobileBookmarks.MenuClick(Sender: TObject);
var
  AOther: Integer;
begin
  if (FIndex < 0) or (FIndex >= gDirectoryHotlist.Count) then Exit;
  case TMenuItem(Sender).Tag of
    1: if not EditBookmark(FIndex) then Exit;
    2, 3:
       begin
         if TMenuItem(Sender).Tag = 2 then
           AOther:= Neighbour(FIndex, -1)
         else
           AOther:= Neighbour(FIndex, 1);
         if AOther < 0 then Exit;
         gDirectoryHotlist.Exchange(FIndex, AOther);
       end;
    4: gDirectoryHotlist.DeleteHotDir(FIndex);
  end;
  Changed;
end;

procedure TMobileBookmarks.Close(Data: PtrInt);
begin
  if Bookmarks = Self then Bookmarks:= nil;
  Free;
end;

procedure MobileShowBookmarks(const APath: String);
begin
  if Assigned(Bookmarks) then Exit;
  Bookmarks:= TMobileBookmarks.Create(APath);
end;

procedure MobileShowBookmarkMenu(X, Y: Integer; AEdit: Boolean);
var
  AMenu: TPopupMenu;
  AItem: TMenuItem;
  APath: String = '';
  I, AIndex: Integer;
  ASame: Integer = -1;

  function AddItem(const ACaption: String; ATag: Integer): TMenuItem;
  begin
    Result:= TMenuItem.Create(AMenu);
    Result.Caption:= StringReplace(ACaption, '&', '&&', [rfReplaceAll]);
    Result.Tag:= ATag;
    AMenu.Items.Add(Result);
  end;

var
  AView: TTouchFileView;
  ALongPress: Boolean;
  AIcon: TBitmap;
begin
  if not (frmMain.ActiveFrame is TTouchFileView) then Exit;
  AView:= TTouchFileView(frmMain.ActiveFrame);
  if TFileSystemFileSource.ClassNameIs(AView.FileSource.ClassName) and not AView.PlacesMode then
    APath:= AView.CurrentPath;
  AMenu:= TPopupMenu.Create(nil);
  try
    for I:= 0 to gDirectoryHotlist.Count - 1 do
      with gDirectoryHotlist.HotDir[I] do
        if (Dispatcher = hd_CHANGEPATH) and (Length(HotDirPath) > 0) then
        begin
          if (Length(APath) > 0) and
             (IncludeTrailingPathDelimiter(mbExpandFileName(HotDirPath)) = APath) then ASame:= I;
          // The bookmarks themselves are only in the list of places
          if AEdit then Continue;
          AItem:= AddItem(HotDirName, I);
          AIcon:= MobileNamedIcon(Icon, MobilePx(BOOKMARK_ICON));
          if Assigned(AIcon) then
          begin
            AItem.Bitmap:= AIcon;
            AIcon.Free;
          end;
        end;
    if not AEdit and (AMenu.Items.Count = 0) then AddItem(rsMobileBookmarkNone, -4).Enabled:= False;
    if AEdit then
    begin
      if ASame >= 0 then
        AddItem(rsMobileBookmarkRemove, -2)
      else
        AddItem(rsMobileBookmarkAdd, -1).Enabled:= Length(APath) > 0;
      AddItem(rsMobilePlaceBookmarks, -3);
    end;
    AItem:= ShowMenuItems(AMenu.Items, X, Y, @ALongPress);
    if AItem = nil then Exit;
    AIndex:= AItem.Tag;
    if ALongPress and (AIndex >= 0) then
    begin
      // The name and the icon of the bookmark, its menu is shown again then
      AMenu.Items.Clear;
      AddItem(rsMobileBookmarkEdit, 1);
      if Assigned(ShowMenuItems(AMenu.Items, X, Y)) and EditBookmark(AIndex) then SaveGlobs;
      MobileShowBookmarkMenu(X, Y, AEdit);
      Exit;
    end;
  finally
    AMenu.Free;
  end;
  case AIndex of
    -1: AddBookmark(APath);
    -2: begin
          gDirectoryHotlist.DeleteHotDir(ASame);
          SaveGlobs;
        end;
    -3: MobileShowBookmarks(APath);
    else if AIndex >= 0 then
      AView.OpenFolder(mbExpandFileName(gDirectoryHotlist.HotDir[AIndex].HotDirPath));
  end;
end;

procedure MobileShowTrashMenu(X, Y: Integer);
var
  AMenu: TPopupMenu;
  AItem: TMenuItem;
begin
  AMenu:= TPopupMenu.Create(nil);
  try
    AItem:= TMenuItem.Create(AMenu);
    AItem.Caption:= rsMobileTrashEmpty;
    AMenu.Items.Add(AItem);
    AItem:= ShowMenuItems(AMenu.Items, X, Y);
  finally
    AMenu.Free;
  end;
  if Assigned(AItem) then MobileEmptyTrash;
end;

{ TMobileTrash }

constructor TMobileTrash.Create;
var
  ASpace: TPanel;
begin
  FOverlay:= TMobileOverlay.CreateFor(frmMain, False);
  // Space for the display cutout
  ASpace:= TPanel.Create(FOverlay);
  ASpace.BevelOuter:= bvNone;
  ASpace.Color:= clBlack;
  ASpace.ParentBackground:= False;
  ASpace.Height:= MobileTopMargin;
  ASpace.Align:= alTop;
  ASpace.Visible:= MobileTopMargin > 0;
  ASpace.Parent:= FOverlay;
  FList:= TMobileList.Create(FOverlay);
  FList.Parent:= FOverlay;
  FList.Align:= alClient;
  FList.OnRowClick:= @RowClick;
  FList.OnRowLongPress:= @RowClick;
  Fill;
  FOverlay.Show;
  FOverlay.BringToFront;
end;

destructor TMobileTrash.Destroy;
begin
  FOverlay.Free;
  inherited Destroy;
end;

procedure TMobileTrash.Fill;
var
  AFile: TFile;
  AMounts: TStringList;
  AName, AFolder: String;
  I, AIndex, AOffset: Integer;
begin
  AMounts:= TrashMounts;
  try
    FItems:= ListTrash(AMounts);
  finally
    AMounts.Free;
  end;
  AOffset:= FList.FOffset;
  FList.Clear;
  FList.Add(mrkBack, '‹  ' + rsMobilePlaceTrash);
  if Length(FItems) = 0 then
    FList.FRows[FList.Add(mrkItem, rsMobileTrashNone)].Enabled:= False;
  for I:= 0 to High(FItems) do
  begin
    AName:= ExtractFileName(FItems[I].Original);
    if Length(AName) = 0 then AName:= ExtractFileName(FItems[I].Data);
    AFolder:= ExtractFileDir(FItems[I].Original);
    if Length(FItems[I].Deleted) > 0 then
      AFolder:= Copy(FItems[I].Deleted, 1, 16) + '  ' + AFolder;
    AIndex:= FList.Add(mrkItem, AName, AFolder, Pointer(PtrInt(I)));
    try
      AFile:= TFileSystemFileSource.CreateFileFromFile(FItems[I].Data);
      try
        FList.SetIcon(AIndex, PixMapManager.GetBitmap(
          PixMapManager.GetIconByFile(AFile, True, True, sim_all_and_exe)));
      finally
        AFile.Free;
      end;
    except
      // Deleted meanwhile
      on EFileNotFound do ;
    end;
  end;
  FList.SetOffset(AOffset);
end;

procedure TMobileTrash.RowClick(Sender: TObject; AIndex: Integer);
begin
  if FList.FRows[AIndex].Kind = mrkBack then
    Application.QueueAsyncCall(@Close, 0)
  else
    // The list is filled again, so not from its own event
    Application.QueueAsyncCall(@ItemMenu, AIndex);
end;

procedure TMobileTrash.ItemMenu(AIndex: PtrInt);
var
  P: TPoint;
  AMenu: TPopupMenu;
  AItem: TMenuItem;
  AFiles: TTrashedItems;
  AChoice: Integer = -1;
begin
  P:= FList.ClientToScreen(Classes.Point(MobilePx(48), FList.RowTop(AIndex) + FList.RowHeight(AIndex)));
  AMenu:= TPopupMenu.Create(nil);
  try
    AItem:= TMenuItem.Create(AMenu);
    AItem.Caption:= rsMobileTrashRestore;
    AMenu.Items.Add(AItem);
    AItem:= TMenuItem.Create(AMenu);
    AItem.Caption:= rsMobileTrashDelete;
    AMenu.Items.Add(AItem);
    SetLength(AFiles, 1);
    AFiles[0]:= FItems[PtrInt(FList.FRows[AIndex].Data)];
    AMenu.Items[0].Enabled:= Length(AFiles[0].Original) > 0;
    AItem:= ShowMenuItems(AMenu.Items, P.X, P.Y);
    if Assigned(AItem) then AChoice:= AItem.MenuIndex;
  finally
    AMenu.Free;
  end;
  case AChoice of
    0: if RestoreTrashedItems(AFiles) = 0 then msgError(rsMobileUndoFailed);
    1: begin
         if not msgYesNo(Format(rsMobileTrashDeleteAsk, [FList.FRows[AIndex].Title])) then Exit;
         DeleteTrashedItem(AFiles[0]);
       end;
    else Exit;
  end;
  Fill;
end;

procedure TMobileTrash.Close(Data: PtrInt);
begin
  if Trash = Self then Trash:= nil;
  Free;
end;

procedure MobileShowTrash;
begin
  if Trash = nil then Trash:= TMobileTrash.Create;
end;

{ TMobileMarkDialog }

constructor TMobileMarkDialog.Create;
var
  Y, W, AMargin: Integer;
  ALabel: TLabel;

  function AddButton(const ACaption: String; ATag: Integer): TButton;
  begin
    Result:= TButton.Create(FPanel);
    Result.Parent:= FPanel;
    Result.Caption:= ACaption;
    Result.Tag:= ATag;
    Result.OnClick:= @ButtonClick;
  end;

begin
  FOverlay:= TMobileOverlay.CreateFor(frmMain, True);
  FOverlay.OnOutsideClick:= @OutsideClick;

  AMargin:= MobilePx(16);
  W:= Min(FOverlay.ClientWidth - MobilePx(24), MobilePx(420));

  FPanel:= TPanel.Create(FOverlay);
  FPanel.Parent:= FOverlay;
  FPanel.BevelOuter:= bvNone;
  FPanel.BorderStyle:= bsSingle;
  FPanel.Color:= clBtnFace;

  Y:= AMargin;
  ALabel:= TLabel.Create(FPanel);
  ALabel.AutoSize:= False;
  ALabel.SetBounds(AMargin, Y, W - AMargin * 2, MobilePx(28));
  ALabel.Caption:= rsMobileMarkTitle;
  ALabel.Font.Style:= [fsBold];
  ALabel.Parent:= FPanel;
  Inc(Y, MobilePx(34));

  ALabel:= TLabel.Create(FPanel);
  ALabel.AutoSize:= False;
  ALabel.WordWrap:= True;
  ALabel.SetBounds(AMargin, Y, W - AMargin * 2, MobilePx(44));
  ALabel.Caption:= rsMobileMarkHint;
  ALabel.Parent:= FPanel;
  Inc(Y, MobilePx(52));

  FMask:= TEdit.Create(FPanel);
  FMask.Parent:= FPanel;
  FMask.Text:= '*';
  FMask.SetBounds(AMargin, Y, W - AMargin * 2, MobilePx(40));
  Inc(Y, MobilePx(52));

  FFiles:= TCheckBox.Create(FPanel);
  FFiles.Parent:= FPanel;
  FFiles.Caption:= rsMobileMarkFiles;
  FFiles.Checked:= True;
  FFiles.SetBounds(AMargin, Y, (W - AMargin * 2) div 2, MobilePx(36));

  FFolders:= TCheckBox.Create(FPanel);
  FFolders.Parent:= FPanel;
  FFolders.Caption:= rsMobileMarkFolders;
  FFolders.Checked:= True;
  FFolders.SetBounds(W div 2, Y, (W - AMargin * 2) div 2, MobilePx(36));
  Inc(Y, MobilePx(48));

  AddButton(rsMobileMarkSelect, Ord(mmSelect)).SetBounds(AMargin, Y, (W - AMargin * 3) div 2, MobilePx(44));
  AddButton(rsMobileMarkUnselect, Ord(mmUnselect)).SetBounds(W div 2 + AMargin div 2, Y, (W - AMargin * 3) div 2, MobilePx(44));
  Inc(Y, MobilePx(52));
  AddButton(rsMobileMarkInvert, Ord(mmInvert)).SetBounds(AMargin, Y, W - AMargin * 2, MobilePx(44));
  Inc(Y, MobilePx(44) + AMargin);

  FPanel.SetBounds((FOverlay.ClientWidth - W) div 2, (FOverlay.ClientHeight - Y) div 3, W, Y);

  FOverlay.Show;
  FOverlay.BringToFront;
end;

destructor TMobileMarkDialog.Destroy;
begin
  FOverlay.Free;
  inherited Destroy;
end;

procedure TMobileMarkDialog.Close(Data: PtrInt);
begin
  if MarkDialog = Self then MarkDialog:= nil;
  Free;
end;

procedure TMobileMarkDialog.OutsideClick(Sender: TObject);
begin
  Application.QueueAsyncCall(@Close, 0);
end;

procedure TMobileMarkDialog.ButtonClick(Sender: TObject);
var
  AView: TObject;
begin
  AView:= frmMain.ActiveFrame;
  if AView is TTouchFileView then
  begin
    TTouchFileView(AView).MarkByMask(FMask.Text, FFiles.Checked, FFolders.Checked,
                                     TMarkMode(TButton(Sender).Tag));
  end;
  Application.QueueAsyncCall(@Close, 0);
end;

procedure MobileShowMarkDialog;
begin
  if Assigned(MarkDialog) then Exit;
  MarkDialog:= TMobileMarkDialog.Create;
end;

{ TMobileFindDialog }

constructor TMobileFindDialog.Create;
var
  AFiles: TFiles;
  Y, W, H, AMargin, AHalf: Integer;

  procedure AddLabel(const ACaption: String; AHeight: Integer; ABold: Boolean = False);
  var
    ALabel: TLabel;
  begin
    ALabel:= TLabel.Create(FPanel);
    ALabel.AutoSize:= False;
    ALabel.SetBounds(AMargin, Y, W - AMargin * 2, AHeight);
    ALabel.Caption:= ACaption;
    if ABold then ALabel.Font.Style:= [fsBold];
    ALabel.Parent:= FPanel;
    Inc(Y, AHeight + MobilePx(4));
  end;

  function AddEdit(const AText: String; ALeft, AWidth: Integer): TEdit;
  begin
    Result:= TEdit.Create(FPanel);
    Result.Parent:= FPanel;
    Result.Text:= AText;
    Result.SetBounds(ALeft, Y, AWidth, H);
  end;

  function AddCheck(const ACaption: String; ALeft, AWidth: Integer): TCheckBox;
  begin
    Result:= TCheckBox.Create(FPanel);
    Result.Parent:= FPanel;
    Result.Caption:= ACaption;
    Result.SetBounds(ALeft, Y, AWidth, H);
  end;

  function AddCombo(const AItems: array of String; AIndex, ALeft, AWidth: Integer): TComboBox;
  var
    I: Integer;
  begin
    Result:= TComboBox.Create(FPanel);
    Result.Parent:= FPanel;
    Result.Style:= csDropDownList;
    for I:= Low(AItems) to High(AItems) do Result.Items.Add(AItems[I]);
    Result.ItemIndex:= AIndex;
    Result.SetBounds(ALeft, Y, AWidth, H);
  end;

begin
  FFound:= TStringList.Create;
  FOverlay:= TMobileOverlay.CreateFor(frmMain, True);
  FOverlay.OnOutsideClick:= @OutsideClick;

  AMargin:= MobilePx(16);
  H:= MobilePx(40);
  W:= Min(FOverlay.ClientWidth - MobilePx(24), MobilePx(440));
  AHalf:= (W - AMargin * 2) div 2;

  FPanel:= TPanel.Create(FOverlay);
  FPanel.Parent:= FOverlay;
  FPanel.BevelOuter:= bvNone;
  FPanel.BorderStyle:= bsSingle;
  FPanel.Color:= clBtnFace;

  Y:= AMargin;
  AddLabel(rsMobileFindTitle, MobilePx(28), True);
  AddLabel(rsMobileFindMask, MobilePx(22));
  FMask:= AddEdit('*', AMargin, W - AMargin * 2);
  Inc(Y, H + MobilePx(6));
  FRegEx:= AddCheck(rsMobileFindRegEx, AMargin, MobilePx(110));
  FSelected:= AddCheck(rsMobileFindSelected, AMargin + MobilePx(110), W - AMargin * 2 - MobilePx(110));
  AFiles:= frmMain.ActiveFrame.CloneSelectedFiles;
  try
    FSelected.Enabled:= AFiles.Count > 0;
  finally
    AFiles.Free;
  end;
  Inc(Y, H + MobilePx(8));

  FStart:= TButton.Create(FPanel);
  FStart.Parent:= FPanel;
  FStart.Caption:= rsMobileFindStart;
  FStart.Default:= True;
  FStart.OnClick:= @StartClick;
  FStart.SetBounds(AMargin, Y, W - AMargin * 2, MobilePx(44));
  Inc(Y, MobilePx(48));

  FStatus:= TLabel.Create(FPanel);
  FStatus.AutoSize:= False;
  FStatus.Alignment:= taCenter;
  FStatus.SetBounds(AMargin, Y, W - AMargin * 2, MobilePx(22));
  FStatus.Parent:= FPanel;
  Inc(Y, MobilePx(26));

  AddLabel(rsMobileFindText, MobilePx(22));
  FText:= AddEdit(EmptyStr, AMargin, W - AMargin * 2);
  Inc(Y, H + MobilePx(6));
  FCase:= AddCheck(rsMobileFindCase, AMargin, AHalf + MobilePx(30));
  FUnicode:= AddCheck(rsMobileFindUnicode, AMargin + AHalf + MobilePx(30), AHalf - MobilePx(30));
  Inc(Y, H + MobilePx(4));
  FNotOlder:= AddCheck(rsMobileFindNotOlder, AMargin, AHalf);
  FOlder:= AddCheck(rsMobileFindOlder, AMargin + AHalf, AHalf);
  Inc(Y, H + MobilePx(4));
  FAge:= AddEdit('1', AMargin, AHalf - MobilePx(8));
  FAgeUnit:= AddCombo([rsTimeUnitSecond, rsTimeUnitMinute, rsTimeUnitHour, rsTimeUnitDay,
                       rsTimeUnitWeek, rsTimeUnitMonth, rsTimeUnitYear], 2, AMargin + AHalf, AHalf);
  Inc(Y, H + MobilePx(8));
  FSizeCheck:= AddCheck(rsMobileFindSize, AMargin, AHalf);
  FFolders:= AddCheck(rsMobileFindFolders, AMargin + AHalf, AHalf);
  FFolders.Checked:= True;
  Inc(Y, H + MobilePx(4));
  FSizeOp:= AddCombo(['>', '<', '='], 0, AMargin, MobilePx(70));
  FSize:= AddEdit('64', AMargin + MobilePx(78), W - AMargin * 2 - MobilePx(78 + 88));
  FSizeUnit:= AddCombo(['B', 'k', 'M', 'G', 'T'], 1, W - AMargin - MobilePx(80), MobilePx(80));
  Inc(Y, H + AMargin);

  FPanel.SetBounds((FOverlay.ClientWidth - W) div 2,
                   Max(MobileTopMargin, (FOverlay.ClientHeight - Y) div 3), W, Y);

  FOverlay.Show;
  FOverlay.BringToFront;
  FMask.SetFocus;
  FMask.SelectAll;
end;

destructor TMobileFindDialog.Destroy;
begin
  FOverlay.Free;
  FFound.Free;
  inherited Destroy;
end;

procedure TMobileFindDialog.Close(Data: PtrInt);
begin
  if FindDialog = Self then FindDialog:= nil;
  Free;
end;

procedure TMobileFindDialog.OutsideClick(Sender: TObject);
begin
  if FSearching then
  begin
    FClosing:= True;
    if Assigned(FThread) then FThread.Terminate;
  end
  else
    Application.QueueAsyncCall(@Close, 0);
end;

procedure TMobileFindDialog.ThreadDone(Sender: TObject);
begin
  FDone:= True;
end;

procedure TMobileFindDialog.StartClick(Sender: TObject);
begin
  if FSearching then
  begin
    if Assigned(FThread) then FThread.Terminate;
  end
  else
    // The search waits in a loop, so it does not run inside the click
    Application.QueueAsyncCall(@Search, 0);
end;

procedure TMobileFindDialog.Search(Data: PtrInt);
const
  SIZE_UNITS: array[0..4] of TFileSizeUnit = (suBytes, suKilo, suMega, suGiga, suTera);
  TIME_UNITS: array[0..6] of TTimeUnit = (tuSecond, tuMinute, tuHour, tuDay, tuWeek, tuMonth, tuYear);
var
  AValue: Int64;
  AAge: Integer;
  ATemplate: TSearchTemplateRec;
  AFiles: TFiles;
  ASelected: TStringList = nil;
  I: Integer;
begin
  ATemplate:= Default(TSearchTemplateRec);
  with ATemplate do
  begin
    StartPath:= frmMain.ActiveFrame.CurrentPath;
    FilesMasks:= Trim(FMask.Text);
    if FilesMasks = EmptyStr then FilesMasks:= '*';
    SearchDepth:= -1;
    RegExp:= FRegEx.Checked;
    // Like the competition, a plain word finds every name containing it
    IsPartialNameSearch:= not RegExp;
    if not FFolders.Checked then AttributesPattern:= 'd-';
    AAge:= Max(0, StrToIntDef(FAge.Text, 1));
    if FNotOlder.Checked then
    begin
      IsNotOlderThan:= True;
      NotOlderThan:= AAge;
      NotOlderThanUnit:= TIME_UNITS[Max(0, FAgeUnit.ItemIndex)];
    end;
    if FOlder.Checked then
    begin
      IsDateTo:= True;
      IsTimeTo:= True;
      case FAgeUnit.ItemIndex of
        0: DateTimeTo:= Now - AAge / SecsPerDay;
        1: DateTimeTo:= Now - AAge / MinsPerDay;
        2: DateTimeTo:= Now - AAge / HoursPerDay;
        3: DateTimeTo:= Now - AAge;
        4: DateTimeTo:= Now - AAge * 7;
        5: DateTimeTo:= IncMonth(Now, -AAge);
        else DateTimeTo:= IncMonth(Now, -AAge * 12);
      end;
    end;
    if FSizeCheck.Checked then
    begin
      AValue:= StrToInt64Def(FSize.Text, 0);
      FileSizeUnit:= SIZE_UNITS[Max(0, FSizeUnit.ItemIndex)];
      IsFileSizeFrom:= FSizeOp.ItemIndex in [0, 2];
      IsFileSizeTo:= FSizeOp.ItemIndex in [1, 2];
      FileSizeFrom:= AValue;
      FileSizeTo:= AValue;
    end;
    FindText:= FText.Text;
    IsFindText:= FindText <> EmptyStr;
    CaseSensitive:= FCase.Checked;
    if FUnicode.Checked then
      TextEncoding:= 'Default|UTF-16LE'
    else
      TextEncoding:= 'Default';
  end;

  if FSelected.Checked then
  begin
    ASelected:= TStringList.Create;
    AFiles:= frmMain.ActiveFrame.CloneSelectedFiles;
    try
      for I:= 0 to AFiles.Count - 1 do
        ASelected.Add(AFiles[I].FullPath);
    finally
      AFiles.Free;
    end;
  end;

  FFound.Clear;
  FSearching:= True;
  FStart.Caption:= rsMobileFindStop;
  try
    // The thread frees itself, OnTerminate tells it has finished
    FDone:= False;
    FThread:= TFindThread.Create(ATemplate, ASelected);
    TFindThread(FThread).Items:= FFound;
    FThread.OnTerminate:= @ThreadDone;
    FThread.Start;
    // Found files are added by the thread through Synchronize
    while not FDone do
    begin
      Application.ProcessMessages;
      CheckSynchronize(20);
      FStatus.Caption:= Format(rsMobileFindProgress, [FFound.Count]);
    end;
    FThread:= nil;
  finally
    ASelected.Free;
    FSearching:= False;
  end;

  if FClosing then
  begin
    Application.QueueAsyncCall(@Close, 0);
    Exit;
  end;
  FStart.Caption:= rsMobileFindStart;
  if FFound.Count = 0 then
  begin
    FStatus.Caption:= rsMobileFindNothing;
    Exit;
  end;
  ShowResults;
  Application.QueueAsyncCall(@Close, 0);
end;

procedure TMobileFindDialog.ShowResults;
var
  I: Integer;
  AFile: TFile;
  AFileList: TFileTree;
  AView: TFileView;
  ASource: TSearchResultFileSource;
begin
  AView:= frmMain.ActiveFrame;
  AFileList:= TFileTree.Create;
  for I:= 0 to FFound.Count - 1 do
  try
    AFile:= TFileSystemFileSource.CreateFileFromFile(FFound[I]);
    AFileList.AddSubNode(AFile);
  except
    on EFileNotFound do ;
  end;
  ASource:= TSearchResultFileSource.Create(rsSearchResult);
  ASource.AddList(AFileList, AView.FileSource);
  AView.AddFileSource(ASource, ASource.GetRootDir);
  AView.FlatView:= True;
  AView.SetFocus;
end;

procedure MobileShowFindDialog;
begin
  if Assigned(FindDialog) then Exit;
  if not (fspSearchable in frmMain.ActiveFrame.FileSource.GetProperties) then
  begin
    msgWarning(rsMobileFindNotHere);
    Exit;
  end;
  FindDialog:= TMobileFindDialog.Create;
end;

{ Menu bar }

type
  TMenuBarHider = class
    procedure Hide(Data: PtrInt);
  end;

var
  MenuBarHider: TMenuBarHider = nil;

procedure TMenuBarHider.Hide(Data: PtrInt);
var
  AForm: TCustomForm absolute Data;
  I: Integer;
  AFound: Boolean;
begin
  // The window could be closed in the meantime
  AFound:= False;
  for I:= 0 to Screen.CustomFormCount - 1 do
    if Screen.CustomForms[I] = AForm then AFound:= True;
  if not AFound then Exit;
  if not AForm.HandleAllocated then
  begin
    Application.QueueAsyncCall(@Hide, Data);
    Exit;
  end;
{$IF DEFINED(LCLQT5)}
  if TQtWidget(AForm.Handle) is TQtMainWindow then
  begin
    with TQtMainWindow(AForm.Handle) do
      if Assigned(MenuBar) then MenuBar.setVisible(False);
  end;
{$ENDIF}
end;

procedure MobileHideMenuBar(AForm: TCustomForm);
begin
  if not Assigned(MenuBarHider) then MenuBarHider:= TMenuBarHider.Create;
  if Assigned(AForm.Menu) then AForm.Menu:= nil;
  Application.QueueAsyncCall(@MenuBarHider.Hide, PtrInt(AForm));
end;

{ TMobileEditorHeader }

type
  TMobileEditorHeader = class(TComponent)
  private
    FForm: TForm;
    FEditor: TSynEdit;
    FSpace, FPanel: TPanel;
    FTitle: TLabel;
    FButtons: array[0..3] of TSpeedButton;
    FSaveAs: TBasicAction;
    FMenu: TPopupMenu;
    // Touches: a tap places the caret, a finger moves the text, a long
    // press selects a word and the finger then extends the selection
    FDownX, FDownY, FDownTop: Integer;
    FMoved, FSelecting: Boolean;
    FAnchor: TPoint;
    FPressTimer: TTimer;
    FEditMenu: TPopupMenu;
    procedure PressTimerTick(Sender: TObject);
    procedure ClearMouseActions(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure ShowKeyboard;
    procedure ShowEditMenu(X, Y: Integer);
    procedure EditItemClick(Sender: TObject);
    procedure EditorMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure EditorMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure EditorMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure PanelResize(Sender: TObject);
    procedure SpaceResize(Sender: TObject);
    procedure IdleHandler(Sender: TObject; var Done: Boolean);
    procedure UpdateTitle;
    procedure MenuClick(Sender: TObject);
    procedure ItemClick(Sender: TObject);
  public
    constructor CreateFor(AForm: TForm; AEditor: TSynEdit;
      ASave, ASaveAs, AFind, AFindNext: TBasicAction);
    destructor Destroy; override;
  end;

  // Access to the view position, it counts wrapped lines
  TSynEditAccess = class(TSynEdit);

const
  EM_SAVE_AS = 1;
  EM_CLOSE = 2;
  EM_SETTINGS = 3;

  EE_COPY = 1;
  EE_CUT = 2;
  EE_PASTE = 3;
  EE_SELECT_ALL = 4;

function CreateFindNextIcon(ASize: Integer): TBitmap;
var
  ABase, AArrow: TBitmap;
begin
  // There is no find next icon, so the arrow is drawn over the find icon
  Result:= TBitmap.Create;
  Result.SetSize(ASize, ASize);
  Result.Transparent:= True;
  Result.TransparentColor:= clFuchsia;
  Result.Canvas.Brush.Color:= clFuchsia;
  Result.Canvas.FillRect(0, 0, ASize, ASize);
  ABase:= PixMapManager.GetThemeIcon('edit-find', ASize);
  AArrow:= PixMapManager.GetThemeIcon('go-next', ASize div 2);
  try
    if Assigned(ABase) then Result.Canvas.Draw(0, 0, ABase);
    if Assigned(AArrow) then Result.Canvas.Draw(ASize - AArrow.Width, ASize - AArrow.Height, AArrow);
  finally
    ABase.Free;
    AArrow.Free;
  end;
end;

constructor TMobileEditorHeader.CreateFor(AForm: TForm; AEditor: TSynEdit;
  ASave, ASaveAs, AFind, AFindNext: TBasicAction);

  function AddItem(const ACaption: String; ATag: Integer): TMenuItem;
  begin
    Result:= TMenuItem.Create(FMenu);
    Result.Caption:= ACaption;
    Result.Tag:= ATag;
    Result.OnClick:= @ItemClick;
    FMenu.Items.Add(Result);
  end;

const
  ICONS: array[0..2] of String = ('document-save', 'edit-find', '');
var
  I, ASize: Integer;
  ABitmap: TBitmap;
  AMenuItem: TMenuItem;
begin
  inherited Create(AForm);
  FForm:= AForm;
  FEditor:= AEditor;
  FSaveAs:= ASaveAs;
  ASize:= MobileIconSize(24);

  // Space for the display cutout
  FSpace:= TPanel.Create(Self);
  FSpace.Parent:= AForm;
  FSpace.Align:= alTop;
  FSpace.BevelOuter:= bvNone;
  FSpace.Caption:= EmptyStr;
  FSpace.Color:= clBlack;
  FSpace.ParentBackground:= False;
  FSpace.OnResize:= @SpaceResize;
  FSpace.Height:= MobileTopMargin;
  FSpace.Visible:= MobileTopMargin > 0;

  FPanel:= TPanel.Create(Self);
  FPanel.Parent:= AForm;
  FPanel.Align:= alTop;
  FPanel.BevelOuter:= bvNone;
  FPanel.Caption:= EmptyStr;
  FPanel.OnResize:= @PanelResize;
  FPanel.Top:= FSpace.Top + FSpace.Height;

  FTitle:= TLabel.Create(Self);
  FTitle.Parent:= FPanel;
  FTitle.AutoSize:= False;
  FTitle.Layout:= tlCenter;
  FTitle.Font.Style:= [fsBold];

  for I:= 0 to High(FButtons) do
  begin
    FButtons[I]:= TSpeedButton.Create(Self);
    FButtons[I].Parent:= FPanel;
    FButtons[I].Flat:= True;
  end;
  FButtons[0].Action:= ASave;
  FButtons[1].Action:= AFind;
  FButtons[2].Action:= AFindNext;
  FButtons[3].OnClick:= @MenuClick;
  for I:= 0 to High(FButtons) do
  begin
    FButtons[I].Caption:= EmptyStr;
    FButtons[I].ShowCaption:= False;
  end;

  // Icons of Double Commander
  for I:= 0 to 1 do
  begin
    ABitmap:= PixMapManager.GetThemeIcon(ICONS[I], ASize);
    if Assigned(ABitmap) then
    try
      FButtons[I].Glyph.Assign(ABitmap);
    finally
      ABitmap.Free;
    end;
  end;
  ABitmap:= CreateFindNextIcon(ASize);
  try
    FButtons[2].Glyph.Assign(ABitmap);
  finally
    ABitmap.Free;
  end;
  // Three dots
  ABitmap:= TBitmap.Create;
  try
    ABitmap.SetSize(ASize, ASize);
    ABitmap.Canvas.Brush.Color:= clFuchsia;
    ABitmap.Canvas.FillRect(0, 0, ASize, ASize);
    ABitmap.Canvas.Pen.Style:= psClear;
    ABitmap.Canvas.Brush.Color:= ColorToRGB(clBtnText);
    for I:= -1 to 1 do
      ABitmap.Canvas.Ellipse(ASize div 2 - ASize div 12, ASize div 2 + I * (ASize div 3) - ASize div 12,
                             ASize div 2 + ASize div 12 + 1, ASize div 2 + I * (ASize div 3) + ASize div 12 + 1);
    ABitmap.TransparentColor:= clFuchsia;
    ABitmap.Transparent:= True;
    FButtons[3].Glyph.Assign(ABitmap);
  finally
    ABitmap.Free;
  end;

  FMenu:= TPopupMenu.Create(Self);
  AddItem(rsMobileEditorSaveAs, EM_SAVE_AS);
  AddItem(rsMobileEditorCloseNoSave, EM_CLOSE);
  AddItem(rsMobileMenuSettings, EM_SETTINGS);

  // The desktop mouse actions (selection by dragging) do not suit a finger,
  // the touches are handled here
  FEditor:= AEditor;
  ClearMouseActions(AEditor, mbLeft, [], 0, 0);
  // The options of the editor reset the actions, so they are cleared before
  // every touch too
  AEditor.RegisterBeforeMouseDownHandler(@ClearMouseActions);
  AEditor.OnMouseDown:= @EditorMouseDown;
  AEditor.OnMouseMove:= @EditorMouseMove;
  AEditor.OnMouseUp:= @EditorMouseUp;

  FPressTimer:= TTimer.Create(Self);
  FPressTimer.Enabled:= False;
  FPressTimer.Interval:= 550;
  FPressTimer.OnTimer:= @PressTimerTick;

  FEditMenu:= TPopupMenu.Create(Self);
  for I:= EE_COPY to EE_SELECT_ALL do
  begin
    AMenuItem:= TMenuItem.Create(FEditMenu);
    AMenuItem.Tag:= I;
    AMenuItem.OnClick:= @EditItemClick;
    FEditMenu.Items.Add(AMenuItem);
  end;
  FEditMenu.Items[0].Caption:= rsMobileEditCopy;
  FEditMenu.Items[1].Caption:= rsMobileEditCut;
  FEditMenu.Items[2].Caption:= rsMobileEditPaste;
  FEditMenu.Items[3].Caption:= rsMobileEditSelectAll;

  // The title is checked after the user did something, not all the time
  Application.AddOnIdleHandler(@IdleHandler);
  UpdateTitle;

  PanelResize(FPanel);
end;

procedure TMobileEditorHeader.ClearMouseActions(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  // Without this option the editor uses its built-in actions, not these
  if not (emUseMouseActions in FEditor.MouseOptions) then
    FEditor.MouseOptions:= FEditor.MouseOptions + [emUseMouseActions];
  FEditor.MouseActions.Clear;
  FEditor.MouseTextActions.Clear;
  FEditor.MouseSelActions.Clear;
end;

procedure TMobileEditorHeader.EditorMouseDown(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if Button <> mbLeft then Exit;
  FDownX:= X;
  FDownY:= Y;
  FDownTop:= TSynEditAccess(FEditor).TopView;
  FMoved:= False;
  FSelecting:= False;
  FPressTimer.Enabled:= False;
  FPressTimer.Enabled:= True;
end;

procedure TMobileEditorHeader.EditorMouseMove(Sender: TObject;
  Shift: TShiftState; X, Y: Integer);
var
  APos: TPoint;
begin
  if not (ssLeft in Shift) then Exit;
  if FSelecting then
  begin
    // The selection goes from the long pressed word to the finger
    APos:= FEditor.PixelsToLogicalPos(Classes.Point(X, Y));
    FEditor.LogicalCaretXY:= APos;
    FEditor.BlockBegin:= FAnchor;
    FEditor.BlockEnd:= APos;
    Exit;
  end;
  if (not FMoved) and ((Abs(Y - FDownY) > MobilePx(10)) or (Abs(X - FDownX) > MobilePx(10))) then
  begin
    FMoved:= True;
    FPressTimer.Enabled:= False;
  end;
  // A finger moves the text
  if FMoved then
    TSynEditAccess(FEditor).TopView:= Max(1, FDownTop - (Y - FDownY) div Max(1, FEditor.LineHeight));
end;

procedure TMobileEditorHeader.EditorMouseUp(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if Button <> mbLeft then Exit;
  FPressTimer.Enabled:= False;
  if FSelecting then
  begin
    FSelecting:= False;
    ShowEditMenu(X, Y);
  end
  else if not FMoved then
  begin
    // A tap places the caret and shows the keyboard
    FEditor.LogicalCaretXY:= FEditor.PixelsToLogicalPos(Classes.Point(X, Y));
    FEditor.BlockBegin:= FEditor.LogicalCaretXY;
    if FEditor.CanSetFocus then FEditor.SetFocus;
    ShowKeyboard;
  end;
  FMoved:= False;
end;

procedure TMobileEditorHeader.PressTimerTick(Sender: TObject);
begin
  FPressTimer.Enabled:= False;
  if FMoved then Exit;
  // A long press selects the word under the finger
  FEditor.LogicalCaretXY:= FEditor.PixelsToLogicalPos(Classes.Point(FDownX, FDownY));
  FEditor.SelectWord;
  FAnchor:= FEditor.BlockBegin;
  if not FEditor.SelAvail then FAnchor:= FEditor.LogicalCaretXY;
  FSelecting:= True;
  if FEditor.CanSetFocus then FEditor.SetFocus;
end;

procedure TMobileEditorHeader.ShowKeyboard;
{$IF DEFINED(LCLQT5)}
var
  AEvent: QEventH;
  AWidget: QWidgetH;
begin
  if not FEditor.HandleAllocated then Exit;
  // The editor is drawn by itself, Qt does not know that it takes text,
  // so the virtual keyboard is asked for; whole words are typed at once
  // only after they are finished, so every letter is sent at once instead
  AWidget:= TQtWidget(FEditor.Handle).GetContainerWidget;
  QWidget_setAttribute(AWidget, QtWA_InputMethodEnabled);
  QWidget_setInputMethodHints(AWidget, QtImhNoPredictiveText);
  AEvent:= QEvent_Create(QEventRequestSoftwareInputPanel);
  try
    QCoreApplication_sendEvent(AWidget, AEvent);
  finally
    QEvent_Destroy(AEvent);
  end;
end;
{$ELSE}
begin
end;
{$ENDIF}

procedure TMobileEditorHeader.ShowEditMenu(X, Y: Integer);
var
  P: TPoint;
begin
  FEditMenu.Items[0].Visible:= FEditor.SelAvail;
  FEditMenu.Items[1].Visible:= FEditor.SelAvail and not FEditor.ReadOnly;
  FEditMenu.Items[2].Visible:= not FEditor.ReadOnly;
  P:= FEditor.ClientToScreen(Classes.Point(X, Y));
  MobileShowMenuItems(FEditMenu.Items, P.X, P.Y);
end;

procedure TMobileEditorHeader.EditItemClick(Sender: TObject);
begin
  case TMenuItem(Sender).Tag of
    EE_COPY: FEditor.CopyToClipboard;
    EE_CUT: FEditor.CutToClipboard;
    EE_PASTE: FEditor.PasteFromClipboard;
    EE_SELECT_ALL: FEditor.SelectAll;
  end;
  if TMenuItem(Sender).Tag in [EE_CUT, EE_PASTE] then ShowKeyboard;
end;

procedure TMobileEditorHeader.SpaceResize(Sender: TObject);
begin
  // Size in the device pixels, the form scaling should not change it
  if FSpace.Height <> MobileTopMargin then FSpace.Height:= MobileTopMargin;
end;

procedure TMobileEditorHeader.PanelResize(Sender: TObject);
var
  I, H, X: Integer;
begin
  H:= MobilePx(56);
  if FPanel.Height <> H then
  begin
    FPanel.Height:= H;
    Exit;
  end;
  X:= FPanel.ClientWidth;
  for I:= High(FButtons) downto 0 do
  begin
    Dec(X, H);
    FButtons[I].SetBounds(X, 0, H, H);
  end;
  FTitle.SetBounds(MobilePx(12), 0, Max(0, X - MobilePx(16)), H);
end;

destructor TMobileEditorHeader.Destroy;
begin
  Application.RemoveAllHandlersOfObject(Self);
  inherited Destroy;
end;

procedure TMobileEditorHeader.IdleHandler(Sender: TObject; var Done: Boolean);
begin
  UpdateTitle;
end;

procedure TMobileEditorHeader.UpdateTitle;
var
  S: String;
begin
  // The editor shows the file name in the window caption
  S:= ExtractFileName(FForm.Caption);
  if Length(S) = 0 then S:= FForm.Caption;
  if FEditor.Modified then S:= '* ' + S;
  if FTitle.Caption <> S then FTitle.Caption:= S;
end;

procedure TMobileEditorHeader.MenuClick(Sender: TObject);
var
  P: TPoint;
begin
  P:= FButtons[3].ClientToScreen(Classes.Point(FButtons[3].Width, FButtons[3].Height));
  MobileHookPopupMenus;
  FMenu.PopUp(P.X, P.Y);
end;

procedure TMobileEditorHeader.ItemClick(Sender: TObject);
begin
  case TMenuItem(Sender).Tag of
    EM_SAVE_AS: FSaveAs.Execute;
    EM_CLOSE:
      begin
        // Do not ask to save the changes
        FEditor.Modified:= False;
        FForm.Close;
      end;
    EM_SETTINGS: frmMain.Commands.cm_Options(['TfrmOptionsEditor']);
  end;
end;

procedure MobileSetupEditor(AForm: TForm; AEditor: TSynEdit;
  ASave, ASaveAs, AFind, AFindNext: TBasicAction; AToolBar, AStatusBar: TControl);
begin
  if not gMobileMode then Exit;
  MobileHideMenuBar(AForm);
  AToolBar.Visible:= False;
  AStatusBar.Visible:= False;
  // Like a phone notepad: no line numbers, wrapped lines
  AEditor.Gutter.Visible:= False;
  AEditor.RightEdge:= -1;
  TLazSynEditLineWrapPlugin.Create(AEditor);
  TMobileEditorHeader.CreateFor(AForm, AEditor, ASave, ASaveAs, AFind, AFindNext);
end;

finalization
  FreeAndNil(MenuBarHider);
  FreeAndNil(MainMenuHandler);

end.
