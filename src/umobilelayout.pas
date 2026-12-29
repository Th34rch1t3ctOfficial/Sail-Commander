{
   Sail Commander
   -------------------------------------------------------------------------
   Main window layout for the mobile mode: the tool bar with the main menu
   button at the top, one file panel at a time with the side bar (switch
   panel, target equals source) and the main file commands at the bottom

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

unit uMobileLayout;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Graphics;

{en
   Applies mobile layout to the main window,
   should be called when the main window view has been updated.
}
procedure MobileApplyLayout;
{en
   Shows the selected file panel and hides the opposite one.
}
procedure MobileUpdatePanels;
{en
   Remembers what the panels show a moment later, the application
   can be stopped by the system at any time
}
procedure MobileStateChanged;
{en
   Both panels and the side bar between them are one wide strip, which is moved
   by a finger. @false when it can not be moved now.
}
function MobileSwipeStart: Boolean;
procedure MobileSwipeMove(ADelta: Integer);
{en
   The strip slides to the nearer panel, or to the one where the finger went
   @param(ASpeed Speed of the finger, pixels per second)
}
procedure MobileSwipeEnd(ASpeed: Integer);

implementation

uses
  Controls, ComCtrls, ButtonPanel, StdCtrls, EditBtn, GroupedEdit, Buttons, Forms, Menus, ExtCtrls, Math, LCLType, LMessages, uGlobs, uMobile, uFilePanelSelect,
  uPixMapManager, IntfGraphics, GraphType, FPImage, uTouchFileView,
  uOperationsManager, uFileSourceOperation, uFileSorting, uFileFunctions, uLng, KASToolBar, KASToolItems, uKASToolItemsExtended, uMobileUI, uTrash, uFileSystemFileSource, uSysFolders, uShowMsg, uMobileInput, uMobileProgress, uFileView, fMsg, fMain
{$IF DEFINED(LCLQT5)}
  , qtwidgets, qtobjects, qt5
{$ENDIF}
  ;

const
  // Commands which are shown at the bottom of the main window
  MOBILE_COMMANDS: array[0..4] of String = ('cm_Edit', 'cm_Copy', 'cm_Rename', 'cm_MakeDir', 'cm_Delete');

  KEYS_HEIGHT = 56;
  // The green line and the space around it
  PROGRESS_HEIGHT = 4;

  // Side bar buttons from the top to the bottom
  // (the signs above the arrows are those above the panels on a desktop, from
  // the bottom to the top). The arrows are used the most, so they are the last
  // ones, close to the thumb.
  // Commands behind the small arrow of the tool bar, their icons have the same names
  MOBILE_TOOLS: array[0..2] of String = ('cm_MultiRename', 'cm_SyncDirs', 'cm_CopyFullNamesToClip');

  SIDE_BUTTONS: array[0..7] of (sbSwitch, sbEqual, sbBookmarks, sbRoot, sbParent, sbHome) =
    (sbEqual, sbHome, sbParent, sbRoot, sbBookmarks, sbSwitch, sbSwitch, sbSwitch);

type

  { TMobileSideBar }

  {en
     Narrow bar next to the file panel: an arrow switches to the opposite
     panel, the sign above the arrows shows this directory in the opposite panel
  }
  TMobileSideBar = class(TCustomControl)
  private
    FPressed: Integer;
    function GetButtonAt(X, Y: Integer): Integer;
    function GetButtonRect(AIndex: Integer): TRect;
    procedure FolderClick(AIndex: Integer);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
  end;

  { TMobileSwipe }

  {en
     Pictures of the panels moved over them
  }
  TMobileSwipe = class(TCustomControl)
  private
    FPictures: array[0..2] of TBitmap;   // Left panel, side bar, right panel
{$IF DEFINED(LCLQT5)}
    // The same pictures in the format of the screen, they are only copied
    FPixmaps: array[0..2] of QPixmapH;
{$ENDIF}
    FOffset, FStart, FFrom, FTarget: Integer;
    FFinishTime: QWord;
    FTimer: TTimer;
    procedure Take(AControl: TWinControl; AIndex: Integer);
    procedure DrawPicture(X, AIndex: Integer);
    function GetPanelWidth: Integer;
    procedure TimerTimer(Sender: TObject);
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure TakePictures;
    procedure Start;
    procedure Move(ADelta: Integer);
    procedure Finish(ASpeed: Integer);
  end;

  { TMobileFreeWatch }

  {en
     Controls of a closed dialog must not stay in the lists
  }
  TMobileFreeWatch = class(TComponent)
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  end;

  { TMobileProgressStrip }

  {en
     Thin green line above the tool bar which shows the progress of the
     file operations, a tap shows the operations
  }
  TMobileProgressStrip = class(TCustomControl)
  private
    FActive: Boolean;
    FProgress: Double;
  protected
    procedure Paint; override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  end;

  { TMobileUndoBar }

  {en
     Shown for a while after files were deleted, a tap returns them
  }
  TMobileUndoBar = class(TCustomControl)
  private
    FItems: TTrashedItems;
    FTimer: TTimer;
    procedure TimerTick(Sender: TObject);
  protected
    procedure Paint; override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure ShowItems(const AItems: TTrashedItems);
  end;

  { TMobileOperationsView }

  {en
     Operations with their progress and pause and cancel buttons
  }
  TMobileOperationsView = class(TCustomControl)
  private
    FItems: array of TOperationsManagerItem;
    // The operation which is being stopped and since when
    FStopItem: TOperationsManagerItem;
    FStopTime: QWord;
    function GetRowHeight: Integer;
    function GetRowRect(ARow: Integer): TRect;
  protected
    procedure Paint; override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    procedure UpdateItems;
    function NeededHeight: Integer;
  end;

  { TMobileOperationsDialog }

  TMobileOperationsDialog = class
  private
    FShade: TCustomControl;
    FPanel: TPanel;
    FTitle: TLabel;
    FView: TMobileOperationsView;
    FClose: TButton;
    procedure CloseClick(Sender: TObject);
    procedure ShadeClick(Sender: TObject);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Refresh;
  end;

  { TLayoutHelper }

  TLayoutHelper = class
  private
    // Restores and remembers the state of the panels
    FStateTimer: TTimer;
    FRestored: Boolean;
    FRestoreCount: Integer;
    FTopSpace: TPanel;
    FTopPanel: TPanel;
    FMenuButton: TSpeedButton;
    FSortButton: TSpeedButton;
    // More tools are behind the edge of the tool bar, the small arrow at the
    // right side moves them in, the one at the left side moves them back
    FMoreButton, FLessButton: TSpeedButton;
    FToolButtons: array[0..2] of TSpeedButton;
    FToolsShown: Boolean;
    FToolTimer: TTimer;
    FSortMenu: TPopupMenu;
    FToolClip: TPanel;
    FProgress: TMobileProgressStrip;
    FProgressTimer: TTimer;
    FUndoBar: TMobileUndoBar;
    FOperations: TMobileOperationsDialog;
    FToolMax: Integer;
    // All the buttons of the tool bar have the same width, so exactly
    // the same number of them is visible before and behind the arrow
    FToolCell: Integer;
    FToolOffset, FToolDownX, FToolStartOffset: Integer;
    FToolTracking, FToolDragged: Boolean;
    FSideBar: TMobileSideBar;
    FSwipe: TMobileSwipe;
    procedure ProgressTimer(Sender: TObject);
    procedure OperationAdded(Item: TOperationsManagerItem; Event: TOperationManagerEvent);
    procedure KeyButtonClick(Sender: TObject);
    procedure MenuButtonClick(Sender: TObject);
    procedure ToolClipResize(Sender: TObject);
    procedure UpdateToolBarBounds;
    procedure MoreButtonClick(Sender: TObject);
    procedure ToolButtonClick(Sender: TObject);
    procedure ToolTimer(Sender: TObject);
    function GetToolsWidth: Integer;
    procedure SortButtonClick(Sender: TObject);
    procedure SortMenuClick(Sender: TObject);
    procedure CancelToolClick;
    procedure LateLeave(Data: PtrInt);
    procedure LateTopClick(Data: PtrInt);
    procedure UserInput(Sender: TObject; Msg: Cardinal);
    procedure MarkButtonClick(Sender: TObject);
    procedure ViewButtonClick(Sender: TObject);
    procedure TopPanelResize(Sender: TObject);
  public
    FMenuHidden: Boolean;
    procedure HideMainMenu(Data: PtrInt);
    procedure KeysResize(Sender: TObject);
    procedure CloseOperations(Data: PtrInt);
    procedure TopSpaceClick(Sender: TObject);
    procedure UpdateMainView(Data: PtrInt);
    procedure RunTestCommand(Data: PtrInt);
    procedure TestTimer(Sender: TObject);
    procedure UpdateTopPanel;
    procedure UpdateSideBar;
    procedure FormVisibleChanged(Sender: TObject; Form: TCustomForm);
    procedure FormAdded(Sender: TObject; Form: TCustomForm);
    procedure FormVisibleChanging(Sender: TObject);
    procedure StartState;
    procedure PrepareSwipe;
    procedure StateTimer(Sender: TObject);
    procedure BackButtonClick(Sender: TObject);
    procedure FormMenuClick(Sender: TObject);
    procedure CardResize(Sender: TObject);
    procedure LateCardResize(Data: PtrInt);
    procedure ShowAsCard(AForm: TCustomForm);
  end;

var
  AutoSizedCards: TFPList = nil;
  LateCards: TFPList = nil;
  ButtonGrids: TFPList = nil;
  FreeWatch: TMobileFreeWatch = nil;
  LayoutHelper: TLayoutHelper = nil;
  TestCommandQueued: Boolean = False;

{ Operations }

function GetOperations(AStopping: Boolean = False): TFPList;
var
  I, J: Integer;
  AItem: TOperationsManagerItem;
  AQueue: TOperationsManagerQueue;
begin
  Result:= TFPList.Create;
  if not Assigned(OperationsManager) then Exit;
  for I:= 0 to OperationsManager.QueuesCount - 1 do
  begin
    AQueue:= OperationsManager.QueueByIndex[I];
    for J:= 0 to AQueue.Count - 1 do
    begin
      AItem:= AQueue.Items[J];
      if Assigned(AItem) and Assigned(AItem.Operation) and
         (AItem.Operation.State <> fsosStopped) and
         (AStopping or (AItem.Operation.State <> fsosStopping)) then
        Result.Add(AItem);
    end;
  end;
end;

{ TMobileProgressStrip }

procedure TMobileProgressStrip.Paint;
var
  R: TRect;
  H: Integer;
begin
  Canvas.Brush.Style:= bsSolid;
  // The same color as the tool bar below it
  Canvas.Brush.Color:= clForm;
  Canvas.FillRect(ClientRect);
  if not FActive then Exit;
  H:= Max(2, MobilePx(4));
  R:= Classes.Rect(0, 0, ClientWidth, H);
  MobileDrawProgress(Canvas, R, FProgress, ColorToRGB(clForm), ColorToRGB(clBtnText));
end;

procedure TMobileProgressStrip.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button = mbLeft then LayoutHelper.TopSpaceClick(Self);
end;

{ TMobileUndoBar }

constructor TMobileUndoBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Visible:= False;
  DoubleBuffered:= True;
  FTimer:= TTimer.Create(Self);
  FTimer.Enabled:= False;
  FTimer.Interval:= 7000;
  FTimer.OnTimer:= @TimerTick;
end;

procedure TMobileUndoBar.ShowItems(const AItems: TTrashedItems);
var
  M, H: Integer;
begin
  FItems:= AItems;
  M:= MobilePx(8);
  H:= MobilePx(48);
  SetBounds(M, frmMain.ClientHeight - MobilePx(KEYS_HEIGHT) - H - M, frmMain.ClientWidth - M * 2, H);
  Visible:= True;
  BringToFront;
  Invalidate;
  // Count the time again
  FTimer.Enabled:= False;
  FTimer.Enabled:= True;
end;

procedure TMobileUndoBar.TimerTick(Sender: TObject);
begin
  FTimer.Enabled:= False;
  Visible:= False;
  FItems:= nil;
end;

procedure TMobileUndoBar.Paint;
var
  S: String;
  Y, M: Integer;
begin
  M:= MobilePx(16);
  Canvas.Font.Assign(Font);
  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= clBtnFace;
  Canvas.Pen.Color:= clHighlight;
  Canvas.Rectangle(ClientRect);
  Canvas.Brush.Style:= bsClear;
  Y:= (ClientHeight - Canvas.TextHeight('Wg')) div 2;
  if Length(FItems) = 1 then
    S:= rsMobileDeleted
  else
    S:= rsMobileDeleted + ' (' + IntToStr(Length(FItems)) + ')';
  Canvas.Font.Color:= clBtnText;
  Canvas.TextOut(M, Y, S);
  Canvas.Font.Color:= clHighlight;
  Canvas.Font.Style:= [fsBold];
  Canvas.TextOut(ClientWidth - M - Canvas.TextWidth(rsMobileUndo), Y, rsMobileUndo);
end;

procedure TMobileUndoBar.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  ACount, ARestored: Integer;
begin
  inherited MouseUp(Button, Shift, X, Y);
  // Only the right part with the caption
  if (Button <> mbLeft) or (X < ClientWidth div 2) then Exit;
  ACount:= Length(FItems);
  ARestored:= RestoreTrashedItems(FItems);
  TimerTick(nil);
  frmMain.FrameLeft.Reload(True);
  frmMain.FrameRight.Reload(True);
  if ARestored < ACount then msgWarning(rsMobileUndoFailed);
end;

{ TMobileOperationsView }

function TMobileOperationsView.GetRowHeight: Integer;
begin
  Canvas.Font:= Font;
  Result:= MobileOperationHeight(Canvas);
end;

function TMobileOperationsView.NeededHeight: Integer;
begin
  Result:= Max(1, Length(FItems)) * GetRowHeight;
end;

function TMobileOperationsView.GetRowRect(ARow: Integer): TRect;
begin
  Result:= Classes.Bounds(0, ARow * GetRowHeight, ClientWidth, GetRowHeight);
end;

procedure TMobileOperationsView.UpdateItems;
var
  I: Integer;
  AList: TFPList;
begin
  AList:= GetOperations(True);
  try
    if AList.IndexOf(FStopItem) < 0 then FStopItem:= nil;
    SetLength(FItems, AList.Count);
    for I:= 0 to AList.Count - 1 do
      FItems[I]:= TOperationsManagerItem(AList[I]);
  finally
    AList.Free;
  end;
  Invalidate;
end;

procedure TMobileOperationsView.Paint;
var
  I: Integer;
  R: TRect;
  AList: TFPList;
  AStopping: Int64;
begin
  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= ColorToRGB(Color);
  Canvas.FillRect(ClientRect);
  Canvas.Font:= Font;

  // Something could be finished since the last update
  AList:= GetOperations(True);
  try
    if AList.Count = 0 then
    begin
      Canvas.Font.Color:= ColorToRGB(clBtnText);
      Canvas.TextOut(MobilePx(16), MobilePx(12), rsMobileOperationsNone);
      Exit;
    end;
    for I:= 0 to High(FItems) do
    begin
      if AList.IndexOf(FItems[I]) < 0 then Continue;
      R:= GetRowRect(I);
      if I > 0 then
      begin
        Canvas.Pen.Style:= psSolid;
        Canvas.Pen.Color:= BlendColor(Color, clBtnText, 20);
        Canvas.Line(MobilePx(16), R.Top, ClientWidth - MobilePx(16), R.Top);
      end;
      AStopping:= -1;
      if FItems[I] = FStopItem then
        AStopping:= GetTickCount64 - FStopTime
      else if FItems[I].Operation.State = fsosStopping then
        AStopping:= 0;
      MobileDrawOperation(Canvas, R, FItems[I].Operation, Color, AStopping);
    end;
  finally
    AList.Free;
  end;
end;

procedure TMobileOperationsView.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
  R: TRect;
  AList: TFPList;
  AFound: Boolean;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  for I:= 0 to High(FItems) do
  begin
    R:= GetRowRect(I);
    if not PtInRect(R, Classes.Point(X, Y)) then Continue;
    // The operation could be finished meanwhile
    AList:= GetOperations(True);
    try
      AFound:= AList.IndexOf(FItems[I]) >= 0;
    finally
      AList.Free;
    end;
    if not AFound then Exit;
    if FItems[I] = FStopItem then
    begin
      if (GetTickCount64 - FStopTime >= STOP_TIMEOUT) and
         (Y >= MobileOperationButton(R, obCancel).Top) then MobileForceQuit;
    end
    else if FItems[I].Operation.State = fsosStopping then
    begin
      FStopItem:= FItems[I];
      FStopTime:= GetTickCount64;
    end
    else if PtInRect(MobileOperationButton(R, obPause), Classes.Point(X, Y)) then
      FItems[I].Operation.TogglePause
    else if PtInRect(MobileOperationButton(R, obCancel), Classes.Point(X, Y)) then
    begin
      FStopItem:= FItems[I];
      FStopTime:= GetTickCount64;
      FItems[I].Operation.Stop;
    end;
    UpdateItems;
    Exit;
  end;
end;

{ TMobileOperationsDialog }

constructor TMobileOperationsDialog.Create;
var
  W, M: Integer;
begin
  FShade:= MobileCreateShade(frmMain, frmMain);
  MobileSetShadeClick(FShade, @ShadeClick);
  M:= MobilePx(16);
  W:= frmMain.ClientWidth - MobilePx(24);

  FPanel:= TPanel.Create(frmMain);
  FPanel.BevelOuter:= bvNone;
  FPanel.Caption:= EmptyStr;
  FPanel.Color:= clForm;
  FPanel.Parent:= frmMain;

  FTitle:= TLabel.Create(FPanel);
  FTitle.AutoSize:= False;
  FTitle.SetBounds(M, M, W - M * 2, MobilePx(28));
  FTitle.Caption:= rsMobileOperationsTitle;
  FTitle.Font.Style:= [fsBold];
  FTitle.Parent:= FPanel;

  FView:= TMobileOperationsView.Create(FPanel);
  FView.Color:= clForm;
  FView.DoubleBuffered:= True;
  FView.Parent:= FPanel;

  FClose:= TButton.Create(FPanel);
  FClose.Caption:= rsMobileOperationsClose;
  FClose.OnClick:= @CloseClick;
  FClose.Parent:= FPanel;

  FPanel.Width:= W;
  Refresh;
  FPanel.BringToFront;
end;

destructor TMobileOperationsDialog.Destroy;
begin
  FPanel.Free;
  FShade.Free;
  inherited Destroy;
end;

procedure TMobileOperationsDialog.Refresh;
var
  M, Y, H: Integer;
begin
  M:= MobilePx(16);
  FView.UpdateItems;
  Y:= M + MobilePx(36);
  H:= Min(FView.NeededHeight, (frmMain.ClientHeight * 2) div 3);
  FView.SetBounds(0, Y, FPanel.Width, H);
  Inc(Y, H + M div 2);
  FClose.SetBounds(FPanel.Width - M - MobilePx(120), Y, MobilePx(120), MobilePx(44));
  Inc(Y, MobilePx(44) + M);
  FPanel.SetBounds((frmMain.ClientWidth - FPanel.Width) div 2,
                   Max(MobileTopMargin + MobilePx(8), (frmMain.ClientHeight - Y) div 4),
                   FPanel.Width, Y);
end;

procedure TMobileOperationsDialog.CloseClick(Sender: TObject);
begin
  Application.QueueAsyncCall(@LayoutHelper.CloseOperations, 0);
end;

procedure TMobileOperationsDialog.ShadeClick(Sender: TObject);
begin
  Application.QueueAsyncCall(@LayoutHelper.CloseOperations, 0);
end;

{ TLayoutHelper }

procedure TLayoutHelper.StartState;
begin
  if Assigned(FStateTimer) then Exit;
  FStateTimer:= TTimer.Create(frmMain);
  FStateTimer.Interval:= 100;
  FStateTimer.OnTimer:= @StateTimer;
end;

procedure TLayoutHelper.StateTimer(Sender: TObject);

  function Restore(AView: TFileView): Boolean;
  begin
    Result:= not (AView is TTouchFileView) or TTouchFileView(AView).RestoreSaved;
  end;

var
  ALeft, ARight: Boolean;
begin
  FStateTimer.Enabled:= False;
  if FRestored then
  begin
    frmMain.SaveTabs;
    // Icons of the hidden panel are read now, not during the next swipe
    PrepareSwipe;
    Exit;
  end;
  ALeft:= Restore(frmMain.FrameLeft);
  ARight:= Restore(frmMain.FrameRight);
  Inc(FRestoreCount);
  FRestored:= (ALeft and ARight) or (FRestoreCount > 50);
  FStateTimer.Enabled:= not FRestored;
  // The other panel was not shown yet, prepare it for the first swipe
  if FRestored then PrepareSwipe;
end;

procedure TLayoutHelper.PrepareSwipe;
begin
  if FSwipe = nil then
  begin
    FSwipe:= TMobileSwipe.Create(frmMain);
    FSwipe.Parent:= frmMain.pnlMain;
  end;
  if not FSwipe.Visible and frmMain.Visible then FSwipe.TakePictures;
end;

procedure MobileStateChanged;
begin
  if (LayoutHelper = nil) or not LayoutHelper.FRestored then Exit;
  with LayoutHelper.FStateTimer do
  begin
    Enabled:= False;
    Interval:= 2000;
    Enabled:= True;
  end;
end;

procedure TLayoutHelper.TestTimer(Sender: TObject);
begin
  TTimer(Sender).Enabled:= False;
  RunTestCommand(1);
end;

procedure TLayoutHelper.RunTestCommand(Data: PtrInt);
var
  ACommand: String;
begin
  // Only for testing: DC_MOBILE_RUN=cm_Command shows its window after the start
  ACommand:= GetEnvironmentVariable('DC_MOBILE_RUN');
  if (ACommand = EmptyStr) or not Assigned(frmMain) then Exit;
  if Data = 0 then
  begin
    // Time to select files
    with TTimer.Create(frmMain) do
    begin
      Interval:= StrToIntDef(GetEnvironmentVariable('DC_MOBILE_RUN_DELAY'), 100);
      OnTimer:= @TestTimer;
      Enabled:= True;
    end;
    Exit;
  end;
  if Pos(' ', ACommand) > 0 then
    frmMain.Commands.Commands.ExecuteCommand(Copy(ACommand, 1, Pos(' ', ACommand) - 1),
                                             [Copy(ACommand, Pos(' ', ACommand) + 1, MaxInt)])
  else
    frmMain.Commands.Commands.ExecuteCommand(ACommand, []);
end;

procedure TLayoutHelper.UpdateMainView(Data: PtrInt);
begin
  if Assigned(frmMain) then frmMain.UpdateWindowView;
end;

procedure TLayoutHelper.TopSpaceClick(Sender: TObject);
begin
  // The line is thin, so the whole space above the tool bar can be tapped
  if FProgress.FActive and not Assigned(FOperations) then
    FOperations:= TMobileOperationsDialog.Create;
end;

procedure TLayoutHelper.CloseOperations(Data: PtrInt);
begin
  FreeAndNil(FOperations);
end;

procedure TLayoutHelper.OperationAdded(Item: TOperationsManagerItem; Event: TOperationManagerEvent);
begin
  if Assigned(FProgressTimer) then FProgressTimer.Enabled:= True;
end;

procedure TLayoutHelper.ProgressTimer(Sender: TObject);
var
  I: Integer;
  AList: TFPList;
  AProgress: Double;
  ATrashed: TTrashedItems;
begin
  if not Assigned(FProgress) then Exit;
  AList:= GetOperations(True);
  try
    AProgress:= 0;
    for I:= 0 to AList.Count - 1 do
      AProgress:= AProgress + TOperationsManagerItem(AList[I]).Operation.Progress;
    if AList.Count > 0 then AProgress:= AProgress / AList.Count;
    if FProgress.FActive <> (AList.Count > 0) then
    begin
      FProgress.FActive:= (AList.Count > 0);
      FProgress.Invalidate;
    end;
    if AList.Count = 0 then
    begin
      FProgressTimer.Enabled:= False;
      ATrashed:= TakeTrashedItems;
      if Length(ATrashed) > 0 then
      begin
        if not Assigned(FUndoBar) then
        begin
          FUndoBar:= TMobileUndoBar.Create(frmMain);
          FUndoBar.Parent:= frmMain;
        end;
        FUndoBar.ShowItems(ATrashed);
      end;
    end;
    if FProgress.FProgress <> AProgress then
    begin
      FProgress.FProgress:= AProgress;
      FProgress.Invalidate;
    end;
    // Nothing more to show when all the operations are done
    if Assigned(FOperations) and (AList.Count = 0) then
    begin
      FreeAndNil(FOperations);
      Exit;
    end;
  finally
    AList.Free;
  end;
  if Assigned(FOperations) then FOperations.Refresh;
end;

{en
   The bottom buttons do their work at once, without asking first
}
procedure TLayoutHelper.KeyButtonClick(Sender: TObject);
var
  ACommand: String;
begin
  ACommand:= frmMain.GetFunctionButtonCommand(TControl(Sender).Tag);
  // There are no files in the places, bookmarks and trash
  if (frmMain.ActiveFrame is TTouchFileView) and TTouchFileView(frmMain.ActiveFrame).PlacesMode then
  begin
    MobileShowToast(rsMobileNotHere);
    Exit;
  end;
  with frmMain.Commands do
  begin
    if SameText(ACommand, 'cm_Copy') then
      cm_Copy(['confirmation=0'])
    else if SameText(ACommand, 'cm_Rename') then
      cm_Rename(['confirmation=0'])
    else if SameText(ACommand, 'cm_Delete') then
      cm_Delete(['confirmation=0'])
    else
      Commands.ExecuteCommand(ACommand, []);
  end;
end;

procedure TLayoutHelper.KeysResize(Sender: TObject);
begin
  // The height in the device pixels is stored in the Tag,
  // the form scaling should not change it
  with TControl(Sender) do
  begin
    if Height <> Tag then Height:= Tag;
  end;
end;

{ TMobileSideBar }

constructor TMobileSideBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Align:= alRight;
  TabStop:= False;
  DoubleBuffered:= True;
  ControlStyle:= ControlStyle + [csOpaque];
  FPressed:= -1;
end;

function TMobileSideBar.GetButtonRect(AIndex: Integer): TRect;
const
  SWITCH_FIRST = 5;
  SWITCH_COUNT = Length(SIDE_BUTTONS) - SWITCH_FIRST;
var
  AHeight, AOffset: Integer;
begin
  AHeight:= Min(MobilePx(44), ClientHeight div Length(SIDE_BUTTONS));
  Result:= Classes.Rect(0, AIndex * AHeight, ClientWidth, (AIndex + 1) * AHeight);
  // The arrows are in the middle of the screen, the other ones at the top
  if SIDE_BUTTONS[AIndex] = sbSwitch then
  begin
    AOffset:= (frmMain.ClientHeight div 2) - frmMain.ScreenToClient(ClientOrigin).Y - (SWITCH_COUNT * AHeight) div 2;
    AOffset:= Max(SWITCH_FIRST * AHeight, Min(AOffset, ClientHeight - SWITCH_COUNT * AHeight));
    OffsetRect(Result, 0, AOffset - SWITCH_FIRST * AHeight);
  end;
end;

function TMobileSideBar.GetButtonAt(X, Y: Integer): Integer;
var
  I: Integer;
begin
  for I:= Low(SIDE_BUTTONS) to High(SIDE_BUTTONS) do
  begin
    if PtInRect(GetButtonRect(I), Classes.Point(X, Y)) then Exit(I);
  end;
  Result:= -1;
end;

procedure TMobileSideBar.Paint;
var
  S: String;
  R: TRect;
  I, W, H, CX, CY, D: Integer;
  ABackColor, ATextColor: TColor;
begin
  ABackColor:= gColors.FilePanel^.BackColor;
  ATextColor:= gColors.FilePanel^.ForeColor;

  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= ABackColor;
  Canvas.FillRect(ClientRect);

  Canvas.AntialiasingMode:= amOn;
  Canvas.Pen.Style:= psSolid;
  Canvas.Pen.Color:= ATextColor;
  Canvas.Pen.Width:= Max(1, MobilePx(3) div 2);

  // Half of a symbol width and height
  W:= (ClientWidth * 3) div 8;
  H:= Max(3, (W * 2) div 3);

  for I:= Low(SIDE_BUTTONS) to High(SIDE_BUTTONS) do
  begin
    R:= GetButtonRect(I);
    // All the arrows are one button
    if (FPressed >= 0) and ((FPressed = I) or
       ((SIDE_BUTTONS[FPressed] = sbSwitch) and (SIDE_BUTTONS[I] = sbSwitch))) then
    begin
      Canvas.Brush.Color:= RGBToColor(
        (Red(ColorToRGB(ABackColor)) * 4 + Red(ColorToRGB(ATextColor))) div 5,
        (Green(ColorToRGB(ABackColor)) * 4 + Green(ColorToRGB(ATextColor))) div 5,
        (Blue(ColorToRGB(ABackColor)) * 4 + Blue(ColorToRGB(ATextColor))) div 5);
      Canvas.FillRect(R);
    end;
    CX:= (R.Left + R.Right) div 2;
    CY:= (R.Top + R.Bottom) div 2;
    case SIDE_BUTTONS[I] of
      sbSwitch:
        begin
          // Outlined arrow which points to the opposite panel
          if frmMain.SelectedPanel = fpLeft then D:= 1 else D:= -1;
          Canvas.Line(CX - D * W, CY, CX + D * (W - (H * 2) div 3), CY);
          Canvas.Polyline([Classes.Point(CX + D * W, CY),
                           Classes.Point(CX + D * (W - H), CY - H),
                           Classes.Point(CX + D * (W - (H * 2) div 3), CY),
                           Classes.Point(CX + D * (W - H), CY + H),
                           Classes.Point(CX + D * W, CY)]);
        end;
      sbEqual:
        begin
          // The same sign as on a desktop: the opposite panel gets this folder
          if frmMain.SelectedPanel = fpLeft then D:= 1 else D:= -1;
          Canvas.Pen.Width:= Max(2, MobilePx(5) div 2);
          Canvas.Polyline([Classes.Point(CX - D * (H div 2), CY - H),
                           Classes.Point(CX + D * (H div 2), CY),
                           Classes.Point(CX - D * (H div 2), CY + H)]);
          Canvas.Pen.Width:= Max(1, MobilePx(3) div 2);
        end;
      sbBookmarks:
        begin
          // Star
          D:= (W * 3) div 4;
          Canvas.Line(CX, CY - D, CX, CY + D);
          Canvas.Line(CX - (D * 7) div 8, CY - D div 2, CX + (D * 7) div 8, CY + D div 2);
          Canvas.Line(CX - (D * 7) div 8, CY + D div 2, CX + (D * 7) div 8, CY - D div 2);
        end;
      else begin
        case SIDE_BUTTONS[I] of
          sbRoot: S:= PathDelim;
          sbParent: S:= '..';
          else S:= '~';
        end;
        Canvas.Brush.Style:= bsClear;
        Canvas.Font.PixelsPerInch:= Screen.PixelsPerInch;
        Canvas.Font.Height:= -MobilePx(20);
        Canvas.Font.Style:= [fsBold];
        Canvas.Font.Color:= ATextColor;
        Canvas.TextOut(CX - Canvas.TextWidth(S) div 2, CY - Canvas.TextHeight(S) div 2, S);
        Canvas.Brush.Style:= bsSolid;
      end;
    end;
  end;
end;

procedure TMobileSideBar.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button = mbLeft then
  begin
    FPressed:= GetButtonAt(X, Y);
    Invalidate;
  end;
end;

procedure TMobileSideBar.FolderClick(AIndex: Integer);
var
  P: TPoint;
  R: TRect;
  AView: TTouchFileView;
begin
  AView:= TTouchFileView(frmMain.ActiveFrame);
  case SIDE_BUTTONS[AIndex] of
    sbBookmarks:
      begin
        R:= GetButtonRect(AIndex);
        if frmMain.SelectedPanel = fpLeft then
          P:= ClientToScreen(Classes.Point(R.Left, R.Top))
        else
          P:= ClientToScreen(Classes.Point(R.Right, R.Top));
        MobileShowBookmarkMenu(P.X, P.Y, True);
      end;
    sbRoot:
      if AView.PlacesMode or TFileSystemFileSource.ClassNameIs(AView.FileSource.ClassName) then
        AView.OpenFolder(PathDelim)
      else
        // Root of the archive or of the server
        AView.CurrentPath:= AView.FileSource.GetRootDir;
    sbHome:
      AView.OpenFolder(GetHomeDir);
    sbParent:
      if AView.PlacesMode then
        AView.HidePlaces
      else
        AView.ChangePathToParent(True);
  end;
end;

procedure TMobileSideBar.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  APressed, AReleased: Integer;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button = mbLeft then
  begin
    APressed:= FPressed;
    FPressed:= -1;
    Invalidate;
    AReleased:= GetButtonAt(X, Y);
    if (APressed >= 0) and (AReleased >= 0) and
       (SIDE_BUTTONS[APressed] = SIDE_BUTTONS[AReleased]) then
    begin
      case SIDE_BUTTONS[APressed] of
        sbSwitch: frmMain.Commands.cm_FocusSwap([]);
        sbEqual:
          // The list of places is shown there too, not the folder below it
          if (frmMain.ActiveFrame is TTouchFileView) and TTouchFileView(frmMain.ActiveFrame).PlacesMode and
             (frmMain.NotActiveFrame is TTouchFileView) then
            TTouchFileView(frmMain.NotActiveFrame).ShowPlaces
          else
            frmMain.Commands.cm_TargetEqualSource([]);
        else if frmMain.ActiveFrame is TTouchFileView then
          FolderClick(APressed);
      end;
    end;
  end;
end;

procedure TLayoutHelper.UpdateSideBar;
begin
  if not Assigned(FSideBar) then
  begin
    FSideBar:= TMobileSideBar.Create(frmMain);
    FSideBar.Parent:= frmMain.pnlMain;
  end;
  FSideBar.Width:= MulDiv(MobilePx(32), frmMain.PixelsPerInch, Screen.PixelsPerInch);
  FSideBar.Invalidate;
end;

{en
   Windows which are shown inside the main window
}
function IsEmbeddable(Form: TCustomForm): Boolean;
begin
  Result:= gMobileMode and Assigned(frmMain) and (Form <> frmMain) and
           (Form.Parent = nil) and not (Form is THintWindow) and
           (Form.BorderStyle <> bsNone) and
           not (Form.FormStyle in [fsSplash, fsStayOnTop, fsSystemStayOnTop, fsMDIChild]);
end;

procedure InvalidateAll(AControl: TWinControl);
var
  I: Integer;
begin
  AControl.Invalidate;
  for I:= 0 to AControl.ControlCount - 1 do
  begin
    if AControl.Controls[I] is TWinControl then
      InvalidateAll(TWinControl(AControl.Controls[I]))
    else
      AControl.Controls[I].Invalidate;
  end;
end;

procedure TLayoutHelper.FormAdded(Sender: TObject; Form: TCustomForm);
begin
  if gMobileMode and Assigned(Form) and (Form <> frmMain) then
    Form.AddHandlerOnVisibleChanging(@FormVisibleChanging);
end;

procedure TLayoutHelper.BackButtonClick(Sender: TObject);
var
  AForm: TCustomForm;
begin
  AForm:= GetParentForm(TControl(Sender), False);
  if Assigned(AForm) then AForm.Close;
end;

procedure TLayoutHelper.FormMenuClick(Sender: TObject);
var
  APoint: TPoint;
  AButton: TSpeedButton absolute Sender;
begin
  APoint:= AButton.ClientToScreen(Classes.Point(AButton.Width, AButton.Height));
  MobileShowMenuItems(TMainMenu(AButton.Tag).Items, APoint.X, APoint.Y);
end;

type

  {en
     A button sets the result of the top form, which is the main window when
     the dialog is inside it, so the button sets the result of its dialog
  }
  TButtonResultFix = class(TComponent)
  private
    FOnClick: TNotifyEvent;
    procedure ButtonClick(Sender: TObject);
  end;

procedure TButtonResultFix.ButtonClick(Sender: TObject);
var
  AForm: TCustomForm;
begin
  // The button has set the result of the main window already
  if Assigned(frmMain) and not (fsModal in frmMain.FormState) then
    frmMain.ModalResult:= mrNone;
  AForm:= GetParentForm(TControl(Sender), False);
  if Assigned(AForm) then AForm.ModalResult:= TCustomButton(Sender).ModalResult;
  if Assigned(FOnClick) then FOnClick(Sender);
end;

procedure FixButtonResults(AControl: TWinControl);
var
  I: Integer;
  AFix: TButtonResultFix;
  AButton: TCustomButton;
begin
  for I:= 0 to AControl.ControlCount - 1 do
  begin
    if AControl.Controls[I] is TCustomButton then
    begin
      AButton:= TCustomButton(AControl.Controls[I]);
      if (AButton.ModalResult <> mrNone) and
         not (TMethod(AButton.OnClick).Code = Pointer(@TButtonResultFix.ButtonClick)) then
      begin
        AFix:= TButtonResultFix.Create(AButton);
        AFix.FOnClick:= AButton.OnClick;
        AButton.OnClick:= @AFix.ButtonClick;
      end;
    end;
    if AControl.Controls[I] is TWinControl then
      FixButtonResults(TWinControl(AControl.Controls[I]));
  end;
end;

{en
   Operations queues are not useful on a phone and make the dialogs wider
   than the screen
}
procedure HideQueueButtons(AForm: TCustomForm);
var
  AControl: TComponent;
begin
  AControl:= AForm.FindComponent('btnAddToQueue');
  if AControl is TControl then TControl(AControl).Visible:= False;
  AControl:= AForm.FindComponent('btnCreateSpecialQueue');
  if AControl is TControl then TControl(AControl).Visible:= False;
end;

function FindOverlay(AForm: TCustomForm): TCustomControl;
var
  I: Integer;
begin
  for I:= 0 to AForm.ComponentCount - 1 do
    if AForm.Components[I].ClassNameIs('TMobileOverlay') then
      Exit(TCustomControl(AForm.Components[I]));
  Result:= nil;
end;

{en
   Controls of a dialog fit the width of a phone: long texts are wrapped
   and the minimal widths from the desktop are not kept
}
procedure FitControls(AControl: TWinControl);
var
  I: Integer;
  AChild: TControl;
begin
  for I:= 0 to AControl.ControlCount - 1 do
  begin
    AChild:= AControl.Controls[I];
    AChild.Constraints.MinWidth:= 0;
    if (AChild is TCustomLabel) and not (AChild is TCustomStaticText) then
      TLabel(AChild).WordWrap:= True;
    if AChild is TWinControl then
      FitControls(TWinControl(AChild));
  end;
end;

{en
   Controls which are wider than their parent (fixed widths of a desktop
   layout) are made as wide as the parent and follow its right edge
}
procedure FitWidths(AControl: TWinControl);
var
  I, AMargin: Integer;
  AChild: TControl;
begin
  AMargin:= MobilePx(6);
  for I:= 0 to AControl.ControlCount - 1 do
  begin
    AChild:= AControl.Controls[I];
    // Texts are not narrowed, a wrapped text would cover the next row,
    // buttons would cut their captions
    if not (AChild is TWinControl) or (AChild is TCustomButton) then Continue;
    // Panels which size themselves would grow with long texts, they keep
    // the width of the dialog instead
    if (AChild.Align = alNone) and AChild.AutoSize and
       ((AChild is TCustomPanel) or (AChild is TCustomGroupBox)) and
       not (akRight in AChild.Anchors) then
    begin
      AChild.AnchorSideRight.Control:= AControl;
      AChild.AnchorSideRight.Side:= asrBottom;
      AChild.BorderSpacing.Right:= AMargin;
      AChild.Anchors:= AChild.Anchors + [akRight];
    end
    else if (AChild.Align = alNone) and AChild.Visible and
       (AChild.Left + AChild.Width > AControl.ClientWidth) and
       (AChild.Left < AControl.ClientWidth - AMargin * 4) then
    begin
      AChild.AnchorSideRight.Control:= nil;
      AChild.Anchors:= AChild.Anchors + [akRight] - [akLeft] + [akLeft];
      AChild.Width:= AControl.ClientWidth - AChild.Left - AMargin;
    end;
    if AChild is TWinControl then
      FitWidths(TWinControl(AChild));
  end;
end;

{en
   An edit to the right of its label (a desktop row) is put below the label,
   so both have the whole width of a phone
}
procedure StackLabels(AControl: TWinControl);
var
  I, J: Integer;
  ALabel, AChild, ATopControl: TControl;
  ATopSide: TAnchorSideReference;
begin
  for I:= 0 to AControl.ControlCount - 1 do
  begin
    AChild:= AControl.Controls[I];
    if (AChild is TCustomEdit) or (AChild is TCustomComboBox) or
       (AChild is TCustomAbstractGroupedEdit) then
    begin
      // The label of the edit: the edit is next to it, or it is centered to the edit
      ALabel:= nil;
      if (AChild.AnchorSideLeft.Control is TCustomLabel) and
         (AChild.AnchorSideLeft.Side = asrBottom) and
         (AChild.AnchorSideLeft.Control.Parent = AControl) then
        ALabel:= AChild.AnchorSideLeft.Control
      else begin
        for J:= 0 to AControl.ControlCount - 1 do
          if (AControl.Controls[J] is TCustomLabel) and
             (AControl.Controls[J].AnchorSideTop.Control = AChild) and
             (AControl.Controls[J].AnchorSideTop.Side = asrCenter) and
             (AControl.Controls[J].Left < AChild.Left) then
          begin
            ALabel:= AControl.Controls[J];
            Break;
          end;
      end;
      if Assigned(ALabel) and (ALabel.AnchorSideTop.Control <> AChild.AnchorSideTop.Control) or
         (Assigned(ALabel) and (AChild.AnchorSideTop.Control <> ALabel)) then
      begin
        // What was below the label goes below the edit
        for J:= 0 to AControl.ControlCount - 1 do
          if (AControl.Controls[J] <> AChild) and
             (AControl.Controls[J].AnchorSideTop.Control = ALabel) and
             (AControl.Controls[J].AnchorSideTop.Side = asrBottom) then
            AControl.Controls[J].AnchorSideTop.Control:= AChild;
        // The label takes the place of the edit
        ATopControl:= AChild.AnchorSideTop.Control;
        ATopSide:= AChild.AnchorSideTop.Side;
        ALabel.AnchorSideTop.Control:= nil;
        if Assigned(ATopControl) and (ATopControl <> ALabel) then
        begin
          ALabel.AnchorSideTop.Control:= ATopControl;
          ALabel.AnchorSideTop.Side:= ATopSide;
        end
        else
          ALabel.Top:= AChild.Top;
        ALabel.BorderSpacing.Top:= MobilePx(6);
        ALabel.Anchors:= ALabel.Anchors + [akTop];
        // The edit is below the label, as wide as the dialog
        AChild.AnchorSideTop.Control:= ALabel;
        AChild.AnchorSideTop.Side:= asrBottom;
        AChild.AnchorSideLeft.Control:= ALabel;
        AChild.AnchorSideLeft.Side:= asrTop;
        AChild.BorderSpacing.Left:= 0;
        AChild.BorderSpacing.Top:= MobilePx(2);
        AChild.AnchorSideRight.Control:= AControl;
        AChild.AnchorSideRight.Side:= asrBottom;
        AChild.BorderSpacing.Right:= MobilePx(6);
        AChild.Anchors:= AChild.Anchors + [akLeft, akTop, akRight];
      end;
    end;
    if AChild is TWinControl then
      StackLabels(TWinControl(AChild));
  end;
end;

{en
   Buttons of a message in two columns with spaces between them
}
procedure LayoutButtonGrid(AControl: TWinControl);
var
  I, N, W, H, AGap, AWidth, AHeight: Integer;
  AButton: TControl;
  AFirst: TControl = nil;
  ASwapped: Boolean = False;
  ACount: Integer = 0;

  function IsConfirm(AControl: TControl): Boolean;
  begin
    Result:= (AControl is TCustomButton) and
             ((TCustomButton(AControl).ModalResult in [mrOK, mrYes]) or TCustomButton(AControl).Default) and
             not TCustomButton(AControl).Cancel;
  end;

  function NextVisible(AIndex: Integer): TControl;
  var
    J: Integer;
  begin
    for J:= AIndex + 1 to AControl.ControlCount - 1 do
      if AControl.Controls[J].Visible then Exit(AControl.Controls[J]);
    Result:= AControl.Controls[AIndex];
  end;

begin
  AGap:= MobilePx(8);
  H:= 0;
  for I:= 0 to AControl.ControlCount - 1 do
    if AControl.Controls[I].Visible then
    begin
      Inc(ACount);
      W:= 0;
      AHeight:= 0;
      AControl.Controls[I].GetPreferredSize(W, AHeight, True, False);
      H:= Max(H, AHeight);
    end;
  H:= Max(H, MobilePx(40));
  AWidth:= Max(1, (AControl.ClientWidth - AGap * 3) div 2);
  N:= 0;
  for I:= 0 to AControl.ControlCount - 1 do
  begin
    AButton:= AControl.Controls[I];
    if not AButton.Visible then Continue;
    // Cancel is always at the left side, the confirmation at the right one
    if (ACount = 2) and (AControl.Controls[I] is TCustomButton) then
    begin
      if (N = 0) and IsConfirm(AButton) then AButton:= NextVisible(I)
      else if (N = 1) and ASwapped then AButton:= AFirst;
      if N = 0 then
      begin
        AFirst:= AControl.Controls[I];
        ASwapped:= AButton <> AFirst;
      end;
    end;
    AButton.Align:= alNone;
    AButton.Anchors:= [akLeft, akTop];
    AButton.AutoSize:= False;
    AButton.Constraints.MinWidth:= 0;
    AButton.Constraints.MaxWidth:= 0;
    // The last one without a neighbour takes the whole line
    if (N = ACount - 1) and (N mod 2 = 0) then
      AWidth:= Max(1, AControl.ClientWidth - AGap * 2);
    AButton.SetBounds(AGap + (N mod 2) * (AWidth + AGap), AGap + (N div 2) * (H + AGap), AWidth, H);
    Inc(N);
  end;
end;

{en
   Panels with buttons grow with the buttons, which are bigger on a phone
}
procedure FitButtonPanels(AControl: TWinControl);
var
  I: Integer;
  AHasButtons: Boolean = False;
begin
  for I:= 0 to AControl.ControlCount - 1 do
  begin
    if AControl.Controls[I] is TCustomButton then AHasButtons:= True;
    if AControl.Controls[I] is TWinControl then
      FitButtonPanels(TWinControl(AControl.Controls[I]));
  end;
  if AHasButtons and (AControl is TCustomPanel) and (AControl.Align <> alClient) then
    AControl.AutoSize:= True;
  // Buttons in lines: two in a line, so their captions fit, and a space
  // between the lines, so they do not touch
  if AHasButtons and (AControl.ChildSizing.Layout = cclLeftToRightThenTopToBottom) then
  begin
    // The buttons are placed by LayoutButtonGrid
    AControl.ChildSizing.Layout:= cclNone;
    if ButtonGrids.IndexOf(AControl) < 0 then
    begin
      ButtonGrids.Add(AControl);
      AControl.FreeNotification(FreeWatch);
    end;
    LayoutButtonGrid(AControl);
  end;
end;

procedure FitCard(AForm: TCustomForm);
begin
  FitButtonPanels(AForm);
  FitControls(AForm);
  StackLabels(AForm);
  FitWidths(AForm);
end;

{en
   Height of controls which are arranged in lines (buttons of a message)
}
function GridHeight(AControl: TWinControl): Integer;
var
  I, ACount, ALines, AHeight, W, H: Integer;
begin
  ACount:= 0;
  AHeight:= 0;
  for I:= 0 to AControl.ControlCount - 1 do
    if AControl.Controls[I].Visible then
    begin
      Inc(ACount);
      W:= 0;
      H:= 0;
      AControl.Controls[I].GetPreferredSize(W, H, True, False);
      AHeight:= Max(AHeight, Max(H, AControl.Controls[I].Height) +
                        AControl.Controls[I].BorderSpacing.Around * 2);
    end;
  ALines:= (ACount + Max(1, AControl.ChildSizing.ControlsPerLine) - 1) div Max(1, AControl.ChildSizing.ControlsPerLine);
  Result:= ALines * AHeight + Max(0, ALines - 1) * AControl.ChildSizing.VerticalSpacing +
           AControl.ChildSizing.TopBottomSpacing * 2;
end;

{en
   Height which the controls of a dialog need after they are laid out
}
function ContentHeight(AControl: TWinControl): Integer;
var
  I, ABottom, W, H: Integer;
  AChild: TControl;
begin
  Result:= 0;
  for I:= 0 to AControl.ControlCount - 1 do
  begin
    AChild:= AControl.Controls[I];
    if not AChild.Visible then Continue;
    if AChild.Align in [alClient, alBottom, alLeft, alRight] then
    begin
      // It fills the rest of the dialog, its content decides
      W:= 0;
      H:= 0;
      if (AChild is TWinControl) and
         (TWinControl(AChild).ChildSizing.Layout <> cclNone) then
        H:= GridHeight(TWinControl(AChild))
      // A button or an edit has no content
      else if (AChild is TWinControl) and (TWinControl(AChild).ControlCount > 0) then
        H:= ContentHeight(TWinControl(AChild))
      else
        AChild.GetPreferredSize(W, H, True, False);
      ABottom:= AChild.Top + H;
    end
    else
      ABottom:= AChild.Top + AChild.Height;
    Result:= Max(Result, ABottom + AChild.BorderSpacing.Bottom + AChild.BorderSpacing.Around);
  end;
  Result:= Result + AControl.ChildSizing.TopBottomSpacing + MobilePx(10);
end;

{en
   Standard panels with buttons are never lower than their buttons
}
procedure FitStandardButtons(AControl: TWinControl);
var
  I, J, W, H, AHeight: Integer;
  APanel: TWinControl;
begin
  for I:= 0 to AControl.ControlCount - 1 do
  begin
    if not (AControl.Controls[I] is TWinControl) then Continue;
    APanel:= TWinControl(AControl.Controls[I]);
    if not (APanel is TCustomButtonPanel) then
    begin
      FitStandardButtons(APanel);
      Continue;
    end;
    AHeight:= 0;
    // The line above the buttons would take a place of a button
    for J:= 0 to APanel.ControlCount - 1 do
      if APanel.Controls[J] is TBevel then APanel.Controls[J].Visible:= False;
    for J:= 0 to APanel.ControlCount - 1 do
      if APanel.Controls[J].Visible and (APanel.Controls[J] is TCustomButton) then
      begin
        W:= 0;
        H:= 0;
        APanel.Controls[J].GetPreferredSize(W, H, False, False);
        AHeight:= Max(AHeight, Max(H, APanel.Controls[J].Height) +
                               APanel.Controls[J].BorderSpacing.Around * 2);
      end;
    if AHeight > 0 then
    begin
      // Two buttons of the same size in a line
      if ButtonGrids.IndexOf(APanel) < 0 then
      begin
        ButtonGrids.Add(APanel);
        APanel.FreeNotification(FreeWatch);
      end;
      APanel.AutoSize:= False;
      LayoutButtonGrid(APanel);
      AHeight:= 0;
      for J:= 0 to APanel.ControlCount - 1 do
        if APanel.Controls[J].Visible then
          AHeight:= Max(AHeight, APanel.Controls[J].Top + APanel.Controls[J].Height);
      APanel.Constraints.MinHeight:= AHeight + MobilePx(8);
      APanel.Height:= AHeight + MobilePx(8);
    end;
  end;
end;

{en
   Cancel at the left side and the confirmation at the right one, both of them
   as wide as a half of the dialog
}
procedure FitButtonPair(AControl: TWinControl);
var
  I, AGap, AWidth: Integer;
  AButton: TCustomButton;
  AConfirm: TCustomButton = nil;
  ACancel: TCustomButton = nil;

  procedure Place(AButton: TCustomButton; ALeft: Integer);
  begin
    AButton.AutoSize:= False;
    AButton.AnchorSideLeft.Control:= nil;
    AButton.AnchorSideRight.Control:= nil;
    AButton.BorderSpacing.Left:= 0;
    AButton.BorderSpacing.Right:= 0;
    if AButton.Align <> alNone then
    begin
      AButton.Align:= alNone;
      AButton.Anchors:= [akLeft, akTop];
      AButton.Top:= 0;
    end
    else
      AButton.Anchors:= AButton.Anchors - [akRight] + [akLeft];
    AButton.Constraints.MaxWidth:= 0;
    AButton.Constraints.MinHeight:= MobilePx(40);
    AButton.SetBounds(ALeft, AButton.Top, AWidth, Max(AButton.Height, MobilePx(40)));
  end;

begin
  for I:= 0 to AControl.ControlCount - 1 do
  begin
    if AControl.Controls[I] is TWinControl then FitButtonPair(TWinControl(AControl.Controls[I]));
    if not (AControl.Controls[I] is TCustomButton) or not AControl.Controls[I].Visible then Continue;
    AButton:= TCustomButton(AControl.Controls[I]);
    if AButton.Cancel or (AButton.ModalResult in [mrCancel, mrNo]) then
      ACancel:= AButton
    else if AButton.Default or (AButton.ModalResult in [mrOK, mrYes]) or SameText(AButton.Name, 'btnOK') then
      AConfirm:= AButton;
  end;
  if (AConfirm = nil) or (ACancel = nil) or (ButtonGrids.IndexOf(AControl) >= 0) then Exit;
  AGap:= MobilePx(8);
  AWidth:= Max(1, (AControl.ClientWidth - AGap * 3) div 2);
  Place(ACancel, AGap);
  Place(AConfirm, AGap * 2 + AWidth);
end;

{en
   Pages of a dialog are as high as their content
}
procedure FitPages(AControl: TWinControl; AMaxHeight: Integer);
var
  I, J, AHeight: Integer;
  APages: TPageControl;
begin
  for I:= 0 to AControl.ControlCount - 1 do
  begin
    if not (AControl.Controls[I] is TPageControl) then Continue;
    APages:= TPageControl(AControl.Controls[I]);
    if (APages.Align <> alNone) or (akBottom in APages.Anchors) or
       (APages.ActivePage = nil) then Continue;
    AHeight:= 0;
    for J:= 0 to APages.PageCount - 1 do
      if APages.Pages[J].TabVisible then
        AHeight:= Max(AHeight, ContentHeight(APages.Pages[J]));
    AHeight:= AHeight + APages.Height - APages.ActivePage.ClientHeight;
    APages.Height:= Min(AHeight, AMaxHeight);
  end;
end;

var
  CardResizing: Boolean = False;

procedure TMobileFreeWatch.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if Operation = opRemove then
  begin
    if Assigned(ButtonGrids) then ButtonGrids.Remove(AComponent);
    if Assigned(AutoSizedCards) then AutoSizedCards.Remove(AComponent);
  end;
end;

{en
   A dialog is shown at once in its final form, not while it is laid out
}
procedure HoldPainting(AForm: TCustomForm; AHold: Boolean);
begin
{$IF DEFINED(LCLQT5)}
  if AForm.HandleAllocated then
    QWidget_setUpdatesEnabled(TQtWidget(AForm.Handle).Widget, not AHold);
{$ENDIF}
end;

procedure TLayoutHelper.LateCardResize(Data: PtrInt);
var
  I: Integer;
  AForm: Pointer;
begin
  while LateCards.Count > 0 do
  begin
    AForm:= LateCards[0];
    LateCards.Delete(0);
    // The dialog could be closed meanwhile
    for I:= 0 to Screen.CustomFormCount - 1 do
      if Pointer(Screen.CustomForms[I]) = AForm then
      begin
        if Assigned(FindOverlay(TCustomForm(AForm))) then
          CardResize(TCustomForm(AForm))
        else
          FitStandardButtons(TCustomForm(AForm));
        HoldPainting(TCustomForm(AForm), False);
        Break;
      end;
  end;
end;

procedure TLayoutHelper.CardResize(Sender: TObject);
var
  I: Integer;
  AForm: TCustomForm absolute Sender;
  AHeight, AMaxHeight, APreferredWidth, APreferredHeight: Integer;
begin
  if (AForm.Parent <> frmMain) or CardResizing then Exit;
  CardResizing:= True;
  try
    // Never wider than the phone
    if AForm.Width <> frmMain.ClientWidth - MobilePx(24) then
      AForm.Width:= frmMain.ClientWidth - MobilePx(24);
    for I:= 0 to ButtonGrids.Count - 1 do
      if GetParentForm(TControl(ButtonGrids[I]), False) = AForm then
        LayoutButtonGrid(TWinControl(ButtonGrids[I]));
    FitStandardButtons(AForm);
    FitButtonPair(AForm);
    // The buttons are below the pages
    FitPages(AForm, frmMain.ClientHeight - MobileTopMargin - MobilePx(90));
    // The dialog is narrower than on a desktop, so its content can be higher
    AHeight:= AForm.Height;
    if not AForm.AutoSize then
    begin
      APreferredWidth:= 0;
      APreferredHeight:= 0;
      AForm.InvalidatePreferredSize;
      AForm.GetPreferredSize(APreferredWidth, APreferredHeight, True, False);
      // A dialog which sized itself gets the height of its content
      APreferredHeight:= Max(APreferredHeight, ContentHeight(AForm));
      if (AutoSizedCards.IndexOf(AForm) >= 0) and (APreferredHeight > 0) then
        AHeight:= APreferredHeight
      else
        AHeight:= Max(AHeight, APreferredHeight);
    end;
    if AForm.ClassNameIs('TfrmFileOp') then
    begin
      AForm.Canvas.Font.Assign(AForm.Font);
      AHeight:= MobileOperationHeight(AForm.Canvas);
    end;
    // In the middle of the upper part, the keyboard is below
    AMaxHeight:= frmMain.ClientHeight - MobileTopMargin - MobilePx(16);
    AHeight:= Min(AHeight, AMaxHeight);
    if AForm.Height <> AHeight then AForm.Height:= AHeight;
    // The panels have their final width now
    for I:= 0 to ButtonGrids.Count - 1 do
      if GetParentForm(TControl(ButtonGrids[I]), False) = AForm then
        LayoutButtonGrid(TWinControl(ButtonGrids[I]));
    AForm.Left:= Max(0, (frmMain.ClientWidth - AForm.Width) div 2);
    AForm.Top:= Max(MobileTopMargin + MobilePx(8), (frmMain.ClientHeight - AForm.Height) div 4);
  finally
    CardResizing:= False;
  end;
end;

{en
   Small dialogs are shown in the middle of the window, the files stay seen
   behind a shade
}
procedure TLayoutHelper.ShowAsCard(AForm: TCustomForm);
var
  AWidth: Integer;
  AOverlay: TCustomControl;
begin
  AOverlay:= FindOverlay(AForm);
  if AOverlay = nil then
  begin
    // Freed together with the dialog
    AOverlay:= MobileCreateShade(frmMain, AForm);
    AForm.AddHandlerOnResize(@CardResize);
  end;
  AOverlay.Visible:= True;
  AOverlay.BringToFront;

  AWidth:= frmMain.ClientWidth - MobilePx(24);
  AForm.Constraints.MinWidth:= AWidth;
  AForm.Constraints.MaxWidth:= AWidth;
  AForm.Constraints.MinHeight:= 0;
  AForm.Constraints.MaxHeight:= 0;
  AForm.BorderStyle:= bsNone;
  if AForm.Color = clDefault then AForm.Color:= clForm;
  AForm.Parent:= frmMain;
  AForm.Align:= alNone;
  AForm.Anchors:= [akLeft, akTop];
  // The size is computed for the width of the phone, not for the desktop
  if AForm.AutoSize and (AutoSizedCards.IndexOf(AForm) < 0) then
  begin
    AutoSizedCards.Add(AForm);
    AForm.FreeNotification(FreeWatch);
  end;
  AForm.AutoSize:= False;
  AForm.Width:= AWidth;
  // Moving the window into the main one closes its own window, which
  // a dialog takes as the cancel button
  AForm.ModalResult:= mrNone;
  FixButtonResults(AForm);
  HideQueueButtons(AForm);
  FitCard(AForm);
  CardResize(AForm);
  AForm.BringToFront;
end;

procedure RemoveToolTips(AControl: TWinControl);
var
  I: Integer;
begin
  if AControl is TCustomTreeView then
    with TTreeView(AControl) do Options:= Options - [tvoToolTips];
  for I:= 0 to AControl.ControlCount - 1 do
    if AControl.Controls[I] is TWinControl then RemoveToolTips(TWinControl(AControl.Controls[I]));
end;

procedure TLayoutHelper.FormVisibleChanging(Sender: TObject);
var
  AForm: TCustomForm;
  ABar: TPanel;
  AButton: TSpeedButton;
  AOverlay: TCustomControl;
begin
  AForm:= TCustomForm(Sender);
  if AForm.Visible then
  begin
    // The dialog is hidden, the shade too
    AOverlay:= FindOverlay(AForm);
    if Assigned(AOverlay) then AOverlay.Visible:= False;
    Exit;
  end;
  // A hint of a cut text would be another window of the application
  RemoveToolTips(AForm);
  // Only when the window is going to be shown
  if not (IsEmbeddable(AForm) or ((AForm.Parent = frmMain) and Assigned(FindOverlay(AForm)))) then Exit;

  // Dialogs are small windows in the middle
  if (fsModal in AForm.FormState) and not AForm.ClassNameIs('TfrmAbout') and
     not AForm.ClassNameIs('TMobileToolForm') and
     not AForm.ClassNameIs('TMobilePickerForm') and not AForm.ClassNameIs('TMobileIconForm') then
  begin
    ShowAsCard(AForm);
    Exit;
  end;
  if AForm.Parent <> nil then Exit;

  // A phone shows one window: every other window is shown inside the main
  // window instead of being a new application page
  AForm.AutoSize:= False;
  AForm.Constraints.MinWidth:= 0;
  AForm.Constraints.MinHeight:= 0;
  AForm.Constraints.MaxWidth:= 0;
  AForm.Constraints.MaxHeight:= 0;
  AForm.BorderStyle:= bsNone;
  if AForm.Color = clDefault then AForm.Color:= clForm;
  AForm.Parent:= frmMain;
  AForm.Align:= alNone;

  AForm.SetBounds(0, 0, frmMain.ClientWidth, frmMain.ClientHeight);
  if fsModal in AForm.FormState then
  begin
    AForm.ModalResult:= mrNone;
    FixButtonResults(AForm);
  end;

  // Space for the display cutout, the editor has its own
  if (MobileTopMargin > 0) and not AForm.ClassNameIs('TfrmEditor') then
  begin
    ABar:= TPanel.Create(AForm);
    ABar.BevelOuter:= bvNone;
    ABar.Caption:= EmptyStr;
    ABar.Height:= MobileTopMargin;
    ABar.Color:= clBlack;
    ABar.ParentBackground:= False;
    ABar.Top:= -2000;
    ABar.Align:= alTop;
    ABar.Parent:= AForm;
  end;
  AForm.Anchors:= [akLeft, akTop, akRight, akBottom];

  // Dialogs have their buttons, other windows get a back button
  if not (fsModal in AForm.FormState) and not AForm.ClassNameIs('TfrmEditor') then
  begin
    ABar:= TPanel.Create(AForm);
    ABar.BevelOuter:= bvNone;
    ABar.Caption:= EmptyStr;
    ABar.Height:= MobilePx(48);
    ABar.Top:= -1000;
    ABar.Align:= alTop;
    ABar.Parent:= AForm;
    AButton:= TSpeedButton.Create(ABar);
    AButton.Flat:= True;
    // The viewer shows the whole file name in the caption
    AButton.Caption:= '‹  ' + ExtractFileName(AForm.Caption);
    AButton.Layout:= blGlyphLeft;
    AButton.Margin:= MobilePx(12);
    AButton.Align:= alClient;
    AButton.Font.Style:= [fsBold];
    AButton.OnClick:= @BackButtonClick;
    AButton.Parent:= ABar;
    // The menu bar of the window is shown as a menu behind three dots
    if Assigned(AForm.Menu) then
    begin
      AButton:= TSpeedButton.Create(ABar);
      AButton.Flat:= True;
      AButton.Caption:= '⋮';
      AButton.Font.Style:= [fsBold];
      AButton.Width:= MobilePx(48);
      AButton.Left:= 10000;
      AButton.Align:= alRight;
      AButton.Tag:= PtrInt(AForm.Menu);
      AButton.OnClick:= @FormMenuClick;
      AButton.Parent:= ABar;
      AForm.Menu:= nil;
    end;
  end;
  AForm.BringToFront;
end;

procedure TLayoutHelper.FormVisibleChanged(Sender: TObject; Form: TCustomForm);
{$IF DEFINED(LCLQT5)}
var
  AWidget: QWidgetH;
{$ENDIF}
begin
  if gMobileMode and Assigned(Form) and Form.Visible and (Form.Parent = frmMain) then
  begin
    if Assigned(FindOverlay(Form)) then
    begin
      FindOverlay(Form).BringToFront;
      // The dialog is scaled when it is shown, so fit it again
      FitCard(Form);
      CardResize(Form);
      // Once more when the texts are wrapped to the new width
      HoldPainting(Form, True);
      LateCards.Add(Form);
      Application.QueueAsyncCall(@LateCardResize, 0);
    end;
    Form.BringToFront;
{$IF DEFINED(LCLQT5)}
    if Form.HandleAllocated then
    begin
      AWidget:= TQtWidget(Form.Handle).Widget;
      // A window inside another one does not paint its background by itself,
      // the main window would be seen through it
      QWidget_setAutoFillBackground(AWidget, True);
    end;
{$ENDIF}
    if FindOverlay(Form) = nil then
    begin
      // The final width is known later
      LateCards.Add(Form);
      Application.QueueAsyncCall(@LateCardResize, 0);
    end;
    InvalidateAll(Form);
    Exit;
  end;
  // Every window is a separate application page on a phone,
  // so dialogs and tool windows occupy the whole screen too
  if not (gMobileMode and Assigned(Form) and Form.Visible) then Exit;
  if (Form = frmMain) or (Form is THintWindow) or (Form.BorderStyle = bsNone) or
     (Form.FormStyle in [fsSplash, fsStayOnTop, fsSystemStayOnTop]) then Exit;
  if (Form.Left = 0) and (Form.Top = 0) and
     (Form.Width = Screen.Width) and (Form.Height = Screen.Height) then Exit;

  Form.AutoSize:= False;
  Form.Constraints.MaxWidth:= 0;
  Form.Constraints.MaxHeight:= 0;
  Form.SetBounds(0, 0, Screen.Width, Screen.Height);
end;

procedure TLayoutHelper.HideMainMenu(Data: PtrInt);
begin
  if not Assigned(frmMain) then Exit;
  if not frmMain.HandleAllocated then
  begin
    // Try again when the window is created
    Application.QueueAsyncCall(@HideMainMenu, 0);
    Exit;
  end;
  FMenuHidden:= True;
{$IF DEFINED(LCLQT5)}
  // The widgetset keeps the menu bar of the window visible
  if TQtWidget(frmMain.Handle) is TQtMainWindow then
  begin
    with TQtMainWindow(frmMain.Handle) do
    begin
      if Assigned(MenuBar) then MenuBar.setVisible(False);
    end;
  end;
{$ENDIF}
end;

procedure TLayoutHelper.MenuButtonClick(Sender: TObject);
begin
  // Show the menu below the button, aligned to the right edge of the screen
  with FMenuButton do
    MobileShowMainMenu(ClientToScreen(Classes.Point(Width, Height)));
end;

function TLayoutHelper.GetToolsWidth: Integer;
begin
  Result:= gToolBarButtonSize * Length(FToolButtons);
end;

procedure TLayoutHelper.MoreButtonClick(Sender: TObject);
var
  I: Integer;
begin
  FToolsShown:= not FToolsShown;
  if FToolsShown then
  begin
    for I:= Low(FToolButtons) to High(FToolButtons) do FToolButtons[I].Visible:= True;
  end;
  FMoreButton.Visible:= not FToolsShown;
  FLessButton.Visible:= FToolsShown;
  if FToolsShown then
  begin
    FToolClip.AnchorSideLeft.Side:= asrRight;
    FToolClip.AnchorSideLeft.Control:= FLessButton;
    FToolClip.AnchorSideRight.Control:= FMenuButton;
  end
  else begin
    FToolClip.AnchorSideLeft.Side:= asrLeft;
    FToolClip.AnchorSideLeft.Control:= FTopPanel;
    FToolClip.AnchorSideRight.Control:= FMoreButton;
  end;
  FToolTimer.Enabled:= True;
end;

procedure TLayoutHelper.ToolTimer(Sender: TObject);
var
  I, ATarget, AStep: Integer;
begin
  if FToolsShown then
    ATarget:= FToolMax
  else
    ATarget:= 0;
  AStep:= (ATarget - FToolOffset) div 3;
  if AStep = 0 then
  begin
    FToolTimer.Enabled:= False;
    FToolOffset:= ATarget;
    if not FToolsShown then
      for I:= Low(FToolButtons) to High(FToolButtons) do FToolButtons[I].Visible:= False;
  end
  else
    FToolOffset:= FToolOffset + AStep;
  UpdateToolBarBounds;
end;

procedure TLayoutHelper.ToolButtonClick(Sender: TObject);
begin
  frmMain.Commands.Commands.ExecuteCommand(MOBILE_TOOLS[TControl(Sender).Tag], []);
end;

{en
   Icons with a small space around them, close to the green line above them
}
function ToolRowHeight: Integer;
begin
  Result:= gToolBarIconSize + MobilePx(5);
end;

procedure TLayoutHelper.TopPanelResize(Sender: TObject);
begin
  if FMoreButton.Width <> (gToolBarButtonSize * 5) div 8 then
  begin
    FMoreButton.Width:= (gToolBarButtonSize * 5) div 8;
    FLessButton.Width:= FMoreButton.Width;
  end;
  FMoreButton.Height:= ToolRowHeight;
  FLessButton.Height:= ToolRowHeight;
  // The form scaling makes the button bigger, keep it the same as the tool
  // bar buttons, so the tool bar is not wrapped too early
  if (FMenuButton.Width <> gToolBarButtonSize) or (FMenuButton.Height <> ToolRowHeight) then
  begin
    FMenuButton.Width:= gToolBarButtonSize;
    FMenuButton.Height:= ToolRowHeight;
  end;
end;

procedure TLayoutHelper.MarkButtonClick(Sender: TObject);
begin
  MobileShowMarkDialog;
end;

{en
   Removes tool bar buttons which are not wanted in mobile mode: refresh is in
   the file panel header, three selection buttons are replaced by one which
   opens the mark files dialog, terminal, multi-rename, synchronize
   directories and copy names to clipboard are not useful on a phone.
}
procedure TLayoutHelper.ViewButtonClick(Sender: TObject);
begin
  // One button switches between the list and the big pictures
  if frmMain.ActiveFrame is TTouchFileView then
    with TTouchFileView(frmMain.ActiveFrame) do GridMode:= not GridMode;
end;

type
  TSortChoice = record
    SortFunction: TFileFunction;
    Direction: TSortDirection;
  end;

const
  SORT_CHOICES: array[0..6] of TSortChoice = (
    (SortFunction: fsfName; Direction: sdAscending),
    (SortFunction: fsfName; Direction: sdDescending),
    (SortFunction: fsfModificationTime; Direction: sdDescending),
    (SortFunction: fsfModificationTime; Direction: sdAscending),
    (SortFunction: fsfSize; Direction: sdDescending),
    (SortFunction: fsfSize; Direction: sdAscending),
    (SortFunction: fsfExtension; Direction: sdAscending));

procedure TLayoutHelper.SortButtonClick(Sender: TObject);

  procedure AddItem(const ACaption: String);
  var
    AItem: TMenuItem;
  begin
    AItem:= TMenuItem.Create(FSortMenu);
    AItem.Caption:= ACaption;
    AItem.Tag:= FSortMenu.Items.Count;
    AItem.OnClick:= @SortMenuClick;
    FSortMenu.Items.Add(AItem);
  end;

var
  I: Integer;
  APoint: TPoint;
  ASorting: TFileSortings;
begin
  if not Assigned(FSortMenu) then
  begin
    FSortMenu:= TPopupMenu.Create(FTopPanel);
    AddItem(rsMobileSortName);
    AddItem(rsMobileSortNameDesc);
    AddItem(rsMobileSortNewest);
    AddItem(rsMobileSortOldest);
    AddItem(rsMobileSortBiggest);
    AddItem(rsMobileSortSmallest);
    AddItem(rsMobileSortType);
  end;
  // Mark the current one
  ASorting:= frmMain.ActiveFrame.Sorting;
  for I:= 0 to High(SORT_CHOICES) do
    FSortMenu.Items[I].Checked:=
      (Length(ASorting) > 0) and (Length(ASorting[0].SortFunctions) > 0) and
      (ASorting[0].SortDirection = SORT_CHOICES[I].Direction) and
      ((ASorting[0].SortFunctions[0] = SORT_CHOICES[I].SortFunction) or
       ((ASorting[0].SortFunctions[0] = fsfNameNoExtension) and
        (SORT_CHOICES[I].SortFunction = fsfName)));
  APoint:= FSortButton.ClientToScreen(Classes.Point(FSortButton.Width, FSortButton.Height));
  MobileHookPopupMenus;
  FSortMenu.PopUp(APoint.X, APoint.Y);
end;

procedure TLayoutHelper.SortMenuClick(Sender: TObject);
var
  AFunctions: TFileFunctions = nil;
  ASorting: TFileSortings = nil;
begin
  with SORT_CHOICES[TMenuItem(Sender).Tag] do
  begin
    AddSortFunction(AFunctions, SortFunction);
    AddSorting(ASorting, AFunctions, Direction);
    // The same dates, sizes and types are sorted by the name
    if SortFunction <> fsfName then
    begin
      AFunctions:= nil;
      AddSortFunction(AFunctions, fsfName);
      AddSorting(ASorting, AFunctions, sdAscending);
    end;
  end;
  // One choice for both panels, it is kept for the next start
  frmMain.FrameLeft.Sorting:= ASorting;
  frmMain.FrameRight.Sorting:= ASorting;
  frmMain.ConfigSaveSettings(False);
end;

procedure UpdateToolBarButtons;
var
  I: Integer;
  ACommand: String;
  AItem: TKASToolItem;
  AViews: array[0..2] of TKASToolButton;
begin
  // The list, columns and thumbnails buttons become one button
  FillChar(AViews, SizeOf(AViews), 0);
  with frmMain.MainToolBar do
  begin
    for I:= 0 to ButtonCount - 1 do
    begin
      AItem:= Buttons[I].ToolItem;
      if not (AItem is TKASCommandItem) then Continue;
      ACommand:= TKASCommandItem(AItem).Command;
      if SameText(ACommand, 'cm_BriefView') then AViews[0]:= Buttons[I]
      else if SameText(ACommand, 'cm_ColumnsView') then AViews[1]:= Buttons[I]
      else if SameText(ACommand, 'cm_ThumbnailsView') then AViews[2]:= Buttons[I];
    end;
    if Assigned(AViews[0]) then
      AViews[0].OnClick:= @LayoutHelper.ViewButtonClick;
  end;

  with frmMain.MainToolBar do
  begin
    for I:= ButtonCount - 1 downto 0 do
    begin
      AItem:= Buttons[I].ToolItem;
      if not (AItem is TKASCommandItem) then Continue;
      ACommand:= TKASCommandItem(AItem).Command;
      if SameText(ACommand, 'cm_Refresh') or SameText(ACommand, 'cm_MarkPlus') or
         SameText(ACommand, 'cm_MarkMinus') or SameText(ACommand, 'cm_RunTerm') or
         SameText(ACommand, 'cm_Options') or
         SameText(ACommand, 'cm_MultiRename') or SameText(ACommand, 'cm_SyncDirs') or
         SameText(ACommand, 'cm_CopyFullNamesToClip') or
         // Servers are in the list of places
         SameText(ACommand, 'cm_NetworkConnect') or
         SameText(ACommand, 'cm_ColumnsView') or SameText(ACommand, 'cm_ThumbnailsView') then
        RemoveButton(I)
      else if SameText(ACommand, 'cm_MarkInvert') then
        Buttons[I].OnClick:= @LayoutHelper.MarkButtonClick;
    end;
  end;
end;

procedure TLayoutHelper.UpdateToolBarBounds;
var
  X: Integer;
  I, ACount, ACell, AHeight, AFirst, AWidth: Integer;
begin
  if not Assigned(FToolClip) then Exit;
  AHeight:= ToolRowHeight;
  ACount:= 1; // The sort button
  with frmMain.MainToolBar do
    for I:= 0 to ButtonCount - 1 do
    begin
      // Separators would move the icons away from the regular places
      if (Buttons[I].ToolItem is TKASSeparatorItem) then Buttons[I].Visible:= False;
      if Buttons[I].Visible then Inc(ACount);
    end;
  if FToolClip.Height <> AHeight then FToolClip.Height:= AHeight;
  AWidth:= FToolClip.ClientWidth;
  if AWidth <= 0 then Exit;
  // Everything fits when it is possible, otherwise only whole buttons are visible
  ACell:= AWidth div ACount;
  if ACell < gToolBarIconSize + 2 then
    ACell:= AWidth div Max(1, AWidth div (gToolBarIconSize + MobilePx(8)));
  if ACell > gToolBarButtonSize * 2 then ACell:= gToolBarButtonSize * 2;
  FToolCell:= ACell;
  // Behind the arrow the last buttons are exactly at the right edge
  FToolMax:= ACell * (ACount + Length(FToolButtons)) - AWidth;
  if not FToolsShown then FToolMax:= Max(0, ACell * ACount - AWidth);
  FToolMax:= Max(0, FToolMax);
  FToolOffset:= Max(0, Min(FToolOffset, FToolMax));
  with frmMain.MainToolBar do
  begin
    if (ButtonWidth <> ACell) or (ButtonHeight <> AHeight) then SetButtonSize(ACell, AHeight);
    X:= 0;
    for I:= 0 to ButtonCount - 1 do
      if Buttons[I].Visible then
      begin
        Buttons[I].SetBounds(X, 0, ACell, AHeight);
        Inc(X, ACell);
      end;
    SetBounds(-FToolOffset, 0, X, AHeight);
  end;
  // Just behind the last button (the binoculars)
  FSortButton.SetBounds(X - FToolOffset, 0, ACell, AHeight);
  for I:= Low(FToolButtons) to High(FToolButtons) do
    FToolButtons[I].SetBounds(X + (I + 1) * ACell - FToolOffset, 0, ACell, AHeight);
  // Nothing is cut at the left side: a button is visible whole or not at all
  if FToolsShown and not FToolTimer.Enabled and not FToolDragged then
  begin
    AFirst:= (FToolOffset + ACell - 1) div ACell;
    with frmMain.MainToolBar do
      for I:= 0 to ButtonCount - 1 do
        if Buttons[I].Visible and (Buttons[I].Left < AFirst * ACell) and
           (Buttons[I].Left + ACell > FToolOffset) then
          Buttons[I].Left:= FToolOffset - ACell;
  end;
end;

procedure TLayoutHelper.ToolClipResize(Sender: TObject);
begin
  UpdateToolBarBounds;
end;

procedure TLayoutHelper.CancelToolClick;
var
  I: Integer;
  APoint: TPoint;
  AControl: TControl;
begin
  // Moving the tool bar is not a click on the button under the finger
  APoint:= frmMain.MainToolBar.ScreenToClient(Mouse.CursorPos);
  AControl:= frmMain.MainToolBar.ControlAtPos(APoint, [capfAllowDisabled]);
  if Assigned(AControl) then
    AControl.ControlState:= AControl.ControlState - [csClicked];
  FSortButton.ControlState:= FSortButton.ControlState - [csClicked];
  for I:= Low(FToolButtons) to High(FToolButtons) do
    FToolButtons[I].ControlState:= FToolButtons[I].ControlState - [csClicked];
end;

procedure TLayoutHelper.LateTopClick(Data: PtrInt);
begin
  TopSpaceClick(nil);
end;

procedure TLayoutHelper.LateLeave(Data: PtrInt);

  procedure Leave(AControl: TWinControl);
  var
    I: Integer;
  begin
    for I:= 0 to AControl.ControlCount - 1 do
    begin
      if AControl.Controls[I] is TCustomSpeedButton then
        AControl.Controls[I].Perform(CM_MOUSELEAVE, 0, 0)
      else if (AControl.Controls[I] is TWinControl) and AControl.Controls[I].Visible and
              not (AControl.Controls[I] is TCustomForm) then
        Leave(TWinControl(AControl.Controls[I]));
    end;
  end;

begin
  Leave(frmMain);
end;

procedure TLayoutHelper.UserInput(Sender: TObject; Msg: Cardinal);
var
  APoint: TPoint;
begin
  // A finger is not over a button when it is lifted, a mouse would be
  if Msg = LM_LBUTTONUP then Application.QueueAsyncCall(@LateLeave, 0);

  if not Assigned(FToolClip) then Exit;
  if not ((Sender = frmMain.MainToolBar) or (Sender = FSortButton) or (Sender = FToolButtons[0]) or
          (Sender = FToolButtons[1]) or (Sender = FToolButtons[2]) or
          ((Sender is TControl) and (TControl(Sender).Parent = frmMain.MainToolBar))) then
  begin
    if Msg = LM_LBUTTONUP then FToolTracking:= False;
    Exit;
  end;

  case Msg of
    LM_LBUTTONDOWN:
      begin
        FToolTracking:= True;
        FToolDragged:= False;
        FToolDownX:= Mouse.CursorPos.X;
        FToolStartOffset:= FToolOffset;
      end;
    LM_MOUSEMOVE:
      if FToolTracking then
      begin
        APoint:= Mouse.CursorPos;
        if not FToolDragged then
          FToolDragged:= Abs(APoint.X - FToolDownX) > MobilePx(10);
        if FToolDragged then
        begin
          FToolOffset:= FToolStartOffset - (APoint.X - FToolDownX);
          UpdateToolBarBounds;
        end;
      end;
    LM_LBUTTONUP:
      begin
        if FToolTracking and FToolDragged then
        begin
          CancelToolClick;
          FToolDragged:= False;
          UpdateToolBarBounds;
        end
        // The line is thin, the top of the icons below it belongs to it too
        else if FToolTracking and FProgress.FActive and
                (FProgress.ScreenToClient(Mouse.CursorPos).Y < MobilePx(14)) then
        begin
          CancelToolClick;
          Application.QueueAsyncCall(@LateTopClick, 0);
        end;
        FToolTracking:= False;
      end;
  end;
end;

procedure TLayoutHelper.UpdateTopPanel;

  procedure LoadGlyph(AButton: TSpeedButton; const AName: String; ASize: Integer);
  var
    AGlyph: TBitmap;
  begin
    AGlyph:= PixMapManager.GetThemeIcon(AName, ASize);
    if AGlyph = nil then Exit;
    AButton.Glyph.Assign(AGlyph);
    AGlyph.Free;
  end;

var
  I: Integer;
  ABitmap: TBitmap;
begin
  with frmMain do
  begin
    if not Assigned(FTopSpace) then
    begin
      // Space for the display cutout (notch)
      FTopSpace:= TPanel.Create(frmMain);
      FTopSpace.Parent:= frmMain;
      FTopSpace.Align:= alTop;
      FTopSpace.BevelOuter:= bvNone;
      FTopSpace.Caption:= EmptyStr;
      // Black like the status bar of the Android applications
      FTopSpace.Color:= clBlack;
      FTopSpace.ParentBackground:= False;
      FTopSpace.OnResize:= @KeysResize;
    end;
    FTopSpace.Tag:= MobileTopMargin;
    FTopSpace.Height:= FTopSpace.Tag;
    FTopSpace.Visible:= FTopSpace.Tag > 0;

    if not Assigned(FTopPanel) then
    begin
      // The tool bar and the main menu button after it
      FTopPanel:= TPanel.Create(frmMain);
      FTopPanel.Parent:= frmMain;
      FTopPanel.Align:= alTop;
      FTopPanel.BevelOuter:= bvNone;
      FTopPanel.Caption:= EmptyStr;
      FTopPanel.AutoSize:= True;
      FTopPanel.OnResize:= @TopPanelResize;

      FMenuButton:= TSpeedButton.Create(FTopPanel);
      FMenuButton.Parent:= FTopPanel;
      FMenuButton.Flat:= True;
      FMenuButton.OnClick:= @MenuButtonClick;
      FMenuButton.Anchors:= [akTop, akRight];
      FMenuButton.AnchorSideTop.Control:= FTopPanel;
      FMenuButton.AnchorSideRight.Control:= FTopPanel;
      FMenuButton.AnchorSideRight.Side:= asrRight;

      // The tool bar is one row, wider than the screen, it is moved by a finger
      FToolClip:= TPanel.Create(FTopPanel);
      FToolClip.Parent:= FTopPanel;
      FToolClip.BevelOuter:= bvNone;
      FToolClip.Caption:= EmptyStr;
      FToolClip.Anchors:= [akTop, akLeft, akRight];
      FToolClip.AnchorSideTop.Control:= FTopPanel;
      FMoreButton:= TSpeedButton.Create(FTopPanel);
      FMoreButton.Parent:= FTopPanel;
      FMoreButton.Flat:= True;
      FMoreButton.OnClick:= @MoreButtonClick;
      FMoreButton.Anchors:= [akTop, akRight];
      FMoreButton.AnchorSideTop.Control:= FTopPanel;
      FMoreButton.AnchorSideRight.Control:= FMenuButton;
      FMoreButton.AnchorSideRight.Side:= asrLeft;

      FLessButton:= TSpeedButton.Create(FTopPanel);
      FLessButton.Parent:= FTopPanel;
      FLessButton.Flat:= True;
      FLessButton.OnClick:= @MoreButtonClick;
      FLessButton.Anchors:= [akTop, akLeft];
      FLessButton.AnchorSideTop.Control:= FTopPanel;
      FLessButton.AnchorSideLeft.Control:= FTopPanel;
      FLessButton.Visible:= False;

      FToolClip.AnchorSideLeft.Control:= FTopPanel;
      FToolClip.AnchorSideRight.Control:= FMoreButton;
      FToolClip.AnchorSideRight.Side:= asrLeft;
      FToolClip.OnResize:= @ToolClipResize;

      // Sorting, moves with the tool bar
      FSortButton:= TSpeedButton.Create(FTopPanel);
      FSortButton.Parent:= FToolClip;
      FSortButton.Flat:= True;
      FSortButton.OnClick:= @SortButtonClick;

      for I:= Low(FToolButtons) to High(FToolButtons) do
      begin
        FToolButtons[I]:= TSpeedButton.Create(FTopPanel);
        FToolButtons[I].Parent:= FToolClip;
        FToolButtons[I].Flat:= True;
        FToolButtons[I].Tag:= I;
        FToolButtons[I].Visible:= False;
        FToolButtons[I].OnClick:= @ToolButtonClick;
      end;
      FToolTimer:= TTimer.Create(FTopPanel);
      FToolTimer.Enabled:= False;
      FToolTimer.Interval:= 15;
      FToolTimer.OnTimer:= @ToolTimer;

      MainToolBar.Parent:= FToolClip;
      MainToolBar.Align:= alNone;
      MainToolBar.Anchors:= [akTop, akLeft];
      MainToolBar.AutoSize:= False;
      MainToolBar.Wrapable:= False;

      Application.AddOnUserInputHandler(@UserInput);
    end;

    // Main menu
    // The big gear with the small one, the icon has only one in the big sizes
    ABitmap:= PixMapManager.GetThemeIcon('cm_options', 32);
    if Assigned(ABitmap) and (ABitmap.Width <> gToolBarIconSize) then
      ABitmap:= StretchBitmap(ABitmap, gToolBarIconSize, clNone, True);
    if Assigned(ABitmap) then
    try
      FMenuButton.Glyph.Assign(ABitmap);
    finally
      ABitmap.Free;
    end;
    FMenuButton.Width:= gToolBarButtonSize;
    FMenuButton.Height:= ToolRowHeight;

    ABitmap:= PixMapManager.GetThemeIcon('cm_mobilesort', gToolBarIconSize);
    if Assigned(ABitmap) then
    try
      FSortButton.Glyph.Assign(ABitmap);
    finally
      ABitmap.Free;
    end;
    LoadGlyph(FMoreButton, 'mobile-more', gToolBarIconSize);
    LoadGlyph(FLessButton, 'mobile-less', gToolBarIconSize);
    for I:= Low(FToolButtons) to High(FToolButtons) do
      LoadGlyph(FToolButtons[I], LowerCase(MOBILE_TOOLS[I]), gToolBarIconSize);
    TopPanelResize(nil);

    UpdateToolBarButtons;
    MainToolBar.Visible:= True;
    UpdateToolBarBounds;
    if not Assigned(FProgress) then
    begin
      // Progress of the file operations between the cutout and the tool bar.
      // Its place is always there, so nothing moves when it appears.
      FProgress:= TMobileProgressStrip.Create(frmMain);
      FProgress.Align:= alTop;
      FProgress.Height:= MobilePx(PROGRESS_HEIGHT);
      FProgress.Tag:= FProgress.Height;
      FProgress.OnResize:= @KeysResize;
      FProgress.Parent:= frmMain;
      FTopSpace.OnClick:= @TopSpaceClick;
      // It runs only during the operations
      FProgressTimer:= TTimer.Create(frmMain);
      FProgressTimer.Enabled:= False;
      FProgressTimer.Interval:= 300;
      FProgressTimer.OnTimer:= @ProgressTimer;
      OperationsManager.AddEventsListener([omevOperationAdded], @OperationAdded);
    end;
    FTopPanel.Top:= -1;
    FProgress.Top:= -2;
    FTopSpace.Top:= -3;
  end;
end;

function IsMobileCommand(const ACommand: String): Boolean;
var
  I: Integer;
begin
  for I:= Low(MOBILE_COMMANDS) to High(MOBILE_COMMANDS) do
  begin
    if MOBILE_COMMANDS[I] = ACommand then Exit(True);
  end;
  Result:= False;
end;

{ TMobileSwipe }

constructor TMobileSwipe.Create(AOwner: TComponent);
var
  I: Integer;
begin
  inherited Create(AOwner);
  ControlStyle:= ControlStyle + [csOpaque];
  Visible:= False;
  for I:= 0 to High(FPictures) do FPictures[I]:= TBitmap.Create;
  FTimer:= TTimer.Create(Self);
  FTimer.Enabled:= False;
  FTimer.Interval:= 8;
  FTimer.OnTimer:= @TimerTimer;
end;

destructor TMobileSwipe.Destroy;
var
  I: Integer;
begin
  for I:= 0 to High(FPictures) do FPictures[I].Free;
{$IF DEFINED(LCLQT5)}
  for I:= 0 to High(FPixmaps) do
    if Assigned(FPixmaps[I]) then QPixmap_destroy(FPixmaps[I]);
{$ENDIF}
  inherited Destroy;
end;

function TMobileSwipe.GetPanelWidth: Integer;
begin
  Result:= ClientWidth - FPictures[1].Width;
end;

procedure TMobileSwipe.Take(AControl: TWinControl; AIndex: Integer);
begin
  if not AControl.HandleAllocated then Exit;
  if (FPictures[AIndex].Width <> AControl.Width) or (FPictures[AIndex].Height <> AControl.Height) then
    FPictures[AIndex].SetSize(AControl.Width, AControl.Height);
  AControl.PaintTo(FPictures[AIndex].Canvas, 0, 0);
{$IF DEFINED(LCLQT5)}
  if FPixmaps[AIndex] = nil then FPixmaps[AIndex]:= QPixmap_create();
  QPixmap_fromImage(FPixmaps[AIndex], TQtImage(FPictures[AIndex].Handle).Handle);
{$ENDIF}
end;

procedure TMobileSwipe.DrawPicture(X, AIndex: Integer);
{$IF DEFINED(LCLQT5)}
var
  APoint: TQtPoint;
{$ENDIF}
begin
  if (X >= ClientWidth) or (X + FPictures[AIndex].Width <= 0) then Exit;
{$IF DEFINED(LCLQT5)}
  if Assigned(FPixmaps[AIndex]) then
  begin
    APoint.X:= X;
    APoint.Y:= 0;
    QPainter_drawPixmap(TQtDeviceContext(Canvas.Handle).Widget, PQtPoint(@APoint), FPixmaps[AIndex]);
    Exit;
  end;
{$ENDIF}
  Canvas.Draw(X, 0, FPictures[AIndex]);
end;

{en
   All the pictures are made before the move, nothing is drawn again during it
}
procedure TMobileSwipe.TakePictures;
begin
  with frmMain do
  begin
    // The hidden panel gets the same place and is drawn to the picture only
    pnlLeft.Visible:= True;
    pnlRight.Visible:= True;
    Take(pnlLeft, 0);
    Take(LayoutHelper.FSideBar, 1);
    Take(pnlRight, 2);
    MobileUpdatePanels;
  end;
end;

procedure TMobileSwipe.Start;
begin
  TakePictures;
  with frmMain do
  begin
    Self.SetBounds(0, Min(pnlLeft.Top, pnlRight.Top), pnlMain.ClientWidth, LayoutHelper.FSideBar.Height);
    if SelectedPanel = fpLeft then FStart:= 0 else FStart:= GetPanelWidth;
  end;
  FOffset:= FStart;
{$IF DEFINED(LCLQT5)}
  // The pictures cover everything, otherwise Qt would draw the whole panels
  // under them again for every frame and the move would not be smooth
  HandleNeeded;
  QWidget_setAttribute(TQtWidget(Handle).Widget, QtWA_OpaquePaintEvent, True);
  QWidget_setAttribute(TQtWidget(Handle).GetContainerWidget, QtWA_OpaquePaintEvent, True);
{$ENDIF}
  Visible:= True;
  BringToFront;
end;

procedure TMobileSwipe.Paint;
begin
  DrawPicture(-FOffset, 0);
  DrawPicture(GetPanelWidth - FOffset, 1);
  DrawPicture(ClientWidth - FOffset, 2);
end;

procedure TMobileSwipe.Move(ADelta: Integer);
var
  AOffset: Integer;
begin
  AOffset:= EnsureRange(FStart - ADelta, 0, GetPanelWidth);
  if AOffset = FOffset then Exit;
  FOffset:= AOffset;
  // More moves of the finger are drawn as one frame
  Invalidate;
end;

procedure TMobileSwipe.Finish(ASpeed: Integer);
begin
  if Abs(ASpeed) > MobilePx(250) then
  begin
    if ASpeed < 0 then FTarget:= GetPanelWidth else FTarget:= 0;
  end
  // A quarter of the panel is enough
  else if Abs(FOffset - FStart) > GetPanelWidth div 4 then
    FTarget:= GetPanelWidth - FStart
  else
    FTarget:= FStart;
  FFrom:= FOffset;
  FFinishTime:= GetTickCount64;
  FTimer.Enabled:= True;
end;

procedure TMobileSwipe.TimerTimer(Sender: TObject);
const
  DURATION = 180;
var
  ATime: Double;
begin
  // By the time, not by the number of the frames, so it is always equally fast
  ATime:= (GetTickCount64 - FFinishTime) / DURATION;
  if (ATime < 1) and (FFrom <> FTarget) then
  begin
    FOffset:= FFrom + Round((FTarget - FFrom) * (1 - Sqr(1 - ATime) * (1 - ATime)));
    Invalidate;
    Exit;
  end;
  FTimer.Enabled:= False;
  FOffset:= FTarget;
  Repaint;
  // The real panel is prepared under the picture
  if FTarget <> FStart then frmMain.Commands.cm_FocusSwap([]);
  Visible:= False;
end;

function MobileSwipeStart: Boolean;
begin
  Result:= Assigned(LayoutHelper.FSideBar);
  if not Result then Exit;
  if LayoutHelper.FSwipe = nil then
  begin
    LayoutHelper.FSwipe:= TMobileSwipe.Create(frmMain);
    LayoutHelper.FSwipe.Parent:= frmMain.pnlMain;
  end;
  Result:= not LayoutHelper.FSwipe.Visible;
  if Result then LayoutHelper.FSwipe.Start;
end;

procedure MobileSwipeMove(ADelta: Integer);
begin
  LayoutHelper.FSwipe.Move(ADelta);
end;

procedure MobileSwipeEnd(ASpeed: Integer);
begin
  LayoutHelper.FSwipe.Finish(ASpeed);
end;

procedure MobileUpdatePanels;
begin
  if not Assigned(frmMain) then Exit;

  with frmMain do
  begin
    DisableAutoSizing;
    try
      if SelectedPanel = fpLeft then
      begin
        pnlRight.Visible:= False;
        pnlLeft.BorderSpacing.Right:= 0;
        pnlLeft.BorderSpacing.Bottom:= 0;
        pnlLeft.Align:= alClient;
        pnlLeft.Visible:= True;
      end
      else begin
        pnlLeft.Visible:= False;
        pnlRight.Visible:= True;
      end;
    finally
      EnableAutoSizing;
    end;
  end;

  // The side bar is at the side where the opposite panel is
  if Assigned(LayoutHelper.FSideBar) then
  begin
    if frmMain.SelectedPanel = fpLeft then
      LayoutHelper.FSideBar.Align:= alRight
    else begin
      LayoutHelper.FSideBar.Align:= alLeft;
    end;
    LayoutHelper.FSideBar.Invalidate;
  end;
end;

procedure UpdateFunctionButtons;
var
  I: Integer;
  ACommand: String;
  ABitmap: TBitmap;
  AButton: TSpeedButton;
begin
  with frmMain do
  begin
    for I:= 0 to pnlKeys.ControlCount - 1 do
    begin
      if not (pnlKeys.Controls[I] is TSpeedButton) then Continue;

      AButton:= TSpeedButton(pnlKeys.Controls[I]);
      ACommand:= GetFunctionButtonCommand(I);
      AButton.Visible:= IsMobileCommand(ACommand);

      if AButton.Visible then
      begin
        // There is no keyboard, so do not show a shortcut
        // The commands are run by the button itself, without the questions
        AButton.Action:= nil;
        AButton.Caption:= GetFunctionButtonCaption(I);
        AButton.Tag:= I;
        AButton.OnClick:= @LayoutHelper.KeyButtonClick;
        AButton.Flat:= True;
        AButton.Layout:= blGlyphTop;
        AButton.Spacing:= MobilePx(2);
        AButton.Margin:= MobilePx(4);
        ABitmap:= PixMapManager.GetThemeIcon(LowerCase(ACommand), MobilePx(24));
        if Assigned(ABitmap) then
        try
          AButton.Glyph.Assign(ABitmap);
        finally
          ABitmap.Free;
        end;
      end;
    end;
    // The form is scaled when it is shown for the first time,
    // so keep the height which is already in the device pixels
    pnlKeys.OnResize:= @LayoutHelper.KeysResize;
    pnlKeys.Tag:= MobilePx(KEYS_HEIGHT);
    pnlKeys.Height:= pnlKeys.Tag;
    pnlKeys.Top:= Height * 2;
    pnlKeys.Visible:= True;
  end;
end;

procedure MobileApplyLayout;
begin
  if not Assigned(frmMain) then Exit;

  with frmMain do
  begin
    // The main menu is shown as a popup menu by the button after the tool bar
    if Assigned(frmMain.Menu) then frmMain.Menu:= nil;
    // The menu bar can be hidden only when the window exists
    Application.QueueAsyncCall(@LayoutHelper.HideMainMenu, 0);

    // A phone application always occupies the whole screen
    if (Width <> Screen.Width) or (Height <> Screen.Height) then
      SetBounds(0, 0, Screen.Width, Screen.Height);

    // No place for these on a small screen
    MiddleToolbar.Visible:= False;
    MainSplitter.Visible:= False;
    pnlDisk.Visible:= False;
    pnlLeftTools.Visible:= False;
    pnlRightTools.Visible:= False;
    pnlCommand.Visible:= False;
    ConsoleSplitter.Visible:= False;
    seLogWindow.Visible:= False;
    LogSplitter.Visible:= False;

    // File operations show their progress above the tool bar, the panel of
    // the operations is kept hidden, it shows the questions of the operations
    gFileOperationsProgressKind:= fopkOperationsPanel;
    if not gPanelOfOp then
    begin
      gPanelOfOp:= True;
      Application.QueueAsyncCall(@LayoutHelper.UpdateMainView, 0);
    end;
    PanelAllProgress.Visible:= False;

    // A single tab does not need a header
    LeftTabs.ShowTabs:= (LeftTabs.PageCount > 1);
    RightTabs.ShowTabs:= (RightTabs.PageCount > 1);
  end;

  MobileHookPopupMenus;
  MobileHookInput;
  Application.ShowHint:= False;
  LayoutHelper.StartState;
  fMsg.OnCopied:= @MobileShowToast;
  if not TestCommandQueued then
  begin
    TestCommandQueued:= True;
    if GetEnvironmentVariable('DC_MOBILE_RUN') <> EmptyStr then
      Application.QueueAsyncCall(@LayoutHelper.RunTestCommand, 0);
  end;
  LayoutHelper.UpdateTopPanel;
  LayoutHelper.UpdateSideBar;
  UpdateFunctionButtons;
  MobileUpdatePanels;
end;

initialization
  AutoSizedCards:= TFPList.Create;
  LateCards:= TFPList.Create;
  ButtonGrids:= TFPList.Create;
  FreeWatch:= TMobileFreeWatch.Create(nil);
  LayoutHelper:= TLayoutHelper.Create;
  Screen.AddHandlerFormVisibleChanged(@LayoutHelper.FormVisibleChanged);
  Screen.AddHandlerFormAdded(@LayoutHelper.FormAdded);

finalization
  if Assigned(Screen) then
  begin
    Screen.RemoveHandlerFormVisibleChanged(@LayoutHelper.FormVisibleChanged);
    Screen.RemoveHandlerFormAdded(@LayoutHelper.FormAdded);
  end;
  FreeAndNil(LayoutHelper);
  FreeAndNil(FreeWatch);
  FreeAndNil(AutoSizedCards);
  FreeAndNil(LateCards);
  FreeAndNil(ButtonGrids);

end.
