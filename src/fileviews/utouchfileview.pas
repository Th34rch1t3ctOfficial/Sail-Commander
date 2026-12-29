{
   Sail Commander
   -------------------------------------------------------------------------
   Touch file view - single column list with two-line items which
   is controlled by a finger (tap, long press, flick), used in mobile mode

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

unit uTouchFileView;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, Graphics, ExtCtrls, LMessages, LCLType, Types, Menus,
  uDisplayFile, DCXmlConfig, uTypes, uFileView, uFileViewWithMainCtrl,
  uFile, uFileSource, uFileProperty, uThumbnails, uTrash;

type

  TTouchFileView = class;

  THeaderZone = (hzNone, hzPath, hzCount, hzParent, hzHome, hzRefresh);

  TPlaceKind = (pkFolder, pkNetwork, pkShares, pkBookmarks, pkTrash, pkBookmark, pkTrashed, pkInfo);

  {en
     Lists shown in the panel instead of files
  }
  TPlacePage = (ppPlaces, ppBookmarks, ppTrash);

  TMarkMode = (mmSelect, mmUnselect, mmInvert);

  {en
     Item of the places list which is shown above the root directory
  }
  TPlace = record
    Name: String;
    Path: String;
    Space: String;
    Kind: TPlaceKind;
    Index: Integer;    // Of the bookmark or of the deleted item
    Icon: TBitmap;
    Emblem: String;
  end;

  {en
     Where the shown folder was opened from, the arrow up leads back there
  }
  TOrigin = record
    IsSearch: Boolean;
    Page: TPlacePage;
    Search: IFileSource;
    SearchFile: String;
    Source: IFileSource;
    Path: String;
  end;

  { TTouchHeader }

  {en
     Current path, selection counter and navigation buttons
  }
  TTouchHeader = class(TCustomControl)
  private
    FFileView: TTouchFileView;
    FPressed: THeaderZone;
    function GetZone(X, Y: Integer): THeaderZone;
    function GetButtonRect(AZone: THeaderZone): TRect;
    function GetPathHeight: Integer;
  protected
    procedure DoAutoAdjustLayout(const AMode: TLayoutAdjustmentPolicy;
                const AXProportion, AYProportion: Double); override;
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent; AFileView: TTouchFileView); reintroduce;
    procedure UpdateView;
  end;

  { TTouchList }

  {en
     File list with pixel precise kinetic scrolling
  }
  TTouchList = class(TCustomControl)
  private
    FFileView: TTouchFileView;
    FBuffer: TBitmap;
    // Joins many requests to repaint into one
    tmRepaint: TTimer;
    FLastPaint: QWord;
    FLoadStart: QWord;
    FMoving: Boolean;
    FOffset: Integer;
    // Finger tracking
    FPressed: Boolean;
    FPressedRow: Integer;
    FScrolling: Boolean;
    // The finger moves to the opposite panel
    FSwiping: Boolean;
    // Speed of the finger in pixels per second
    FSwipeSpeed: Double;
    FSwipeX, FSwipeStart: Integer;
    FSwipeTime: QWord;
    FLongPress: Boolean;
    FDownPoint: TPoint;
    FDownOffset: Integer;
    FLastY: Integer;
    FLastTime: QWord;
    FVelocity: Double; // pixels per millisecond
    FKineticTime: QWord;
    FKineticOffset: Double;
    tmKinetic: TTimer;
    tmLongPress: TTimer;
    procedure tmRepaintTimer(Sender: TObject);
    procedure RepaintLater(ADelay: Integer);
    function GetMaxOffset: Integer;
    function GetRowCount: Integer;
    function GetRowRect(ARow: Integer): TRect;
    function GetRowAt(X, Y: Integer): Integer;
    function GetColumns: Integer;
    function GetLineCount: Integer;
    procedure SetOffset(AValue: Integer);
    procedure StopKinetic;
    procedure tmKineticTimer(Sender: TObject);
    procedure tmLongPressTimer(Sender: TObject);
    procedure DrawRow(ARow: Integer; const ARect: TRect);
    procedure DrawTile(ARow: Integer; const ARect: TRect);
    procedure DrawPlace(ARow: Integer; const ARect: TRect);
    procedure DrawContent;
    function GetBufferCanvas: TCanvas;
    {en
       The list is drawn in the memory and shown by one operation
    }
    property Canvas: TCanvas read GetBufferCanvas;
    procedure WMGetDlgCode(var Msg: TLMNoParams); message LM_GETDLGCODE;
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    constructor Create(AOwner: TComponent; AFileView: TTouchFileView); reintroduce;
    procedure MakeVisible(ARow: Integer);
    procedure UpdateScroll;
    procedure DetachMouseHandlers;
    destructor Destroy; override;
    procedure Invalidate; override;
    property Offset: Integer read FOffset write SetOffset;
    property RowCount: Integer read GetRowCount;
  end;

  { TTouchFileView }

  TTouchFileView = class(TFileViewWithMainCtrl)
  private
    FHeader: TTouchHeader;
    FList: TTouchList;
    FActiveIndex: PtrInt;
    {en
       Index of the first file shown in the list. Parent directory item ('..')
       is not shown in the list, the header has a button for it instead.
    }
    FFirstIndex: Integer;
    FTotalCount: Integer;
    // Free space
    FFreeSize, FTotalSize: Int64;
    FFreeSpaceKnown: Boolean;
    // Metrics in pixels
    FMargin: Integer;
    FRowHeight: Integer;
    // Height of a list row, the header has the same height in the grid too
    FListRowHeight: Integer;
    FIconColumn: Integer;
    FNameHeight: Integer;
    FDetailHeight: Integer;
    // Double Commander icons of the header buttons
    FIcons: array[THeaderZone] of TBitmap;
    // Places
    FPlaces: array of TPlace;
    FPlacesMode: Boolean;
    FPage: TPlacePage;
    FTrash: TTrashedItems;
    FFilter: String;
    FOrigins: array of TOrigin;
    // The active file is shown only when it is used, a tap has its own highlight
    FShowActive: Boolean;
    FRenameClosed: QWord;
    // The list and the server which were shown when the application was closed
    FSavedPage: Integer;
    FSavedServer, FSavedPath: String;
    // Grid of big pictures (thumbnails) instead of the list
    FGridMode: Boolean;
    FColumns: Integer;
    FTileWidth: Integer;
    FThumbSize: Integer;
    FBitmapList: TBitmapList;
    FThumbnailManager: TThumbnailManager;
    procedure SetGridMode(AValue: Boolean);
    procedure UpdateGrid;
    procedure ClearThumbnails;
    procedure ThumbnailsRetrieverOnUpdate(const UpdatedFile: TDisplayFile; const UserData: Pointer);
    procedure ThumbnailsRetrieverOnAbort(AStart: Integer; AList: TFPList);
    procedure ClearPlaces;
    procedure LoadPlaces;
    procedure LoadBookmarks;
    procedure LoadTrash;
    function AddPlace(const AName, APath: String; AKind: TPlaceKind; AIcon: TBitmap): Integer;
    procedure OpenServer(const AName, APath: String);
    procedure OpenPlace(AIndex: Integer);
    procedure AddOrigin(AIsSearch: Boolean; APage: TPlacePage; const ASearch: IFileSource; const AFile: String);
    function GoToOrigin: Boolean;
    function IsPlugin(const AName: String): Boolean;
    procedure RenameExit(Sender: TObject);
    {en
       The tap which only closes the edit with a name
    }
    function RenameJustClosed: Boolean;
    procedure ClearIcons;
    procedure LoadIcons;
    procedure DrawIcon(ACanvas: TCanvas; const ARect: TRect; AIcon: TBitmap);
    procedure SetNameFont(AFont: TFont);
    procedure SetDetailFont(AFont: TFont);
    function GetDetails(AFile: TDisplayFile): String;
    function GetSeparatorColor: TColor;
    function IndexToRow(AIndex: PtrInt): Integer; inline;
    {en
       Height of a list row or a grid line, the places are always a list
    }
    function ItemHeight: Integer;
    function RowToIndex(ARow: Integer): PtrInt; inline;
    procedure SetFilesDisplayItems;
    procedure MoveActiveFile(ADelta: Integer);
    procedure UpdateMetrics;
    procedure UpdateFreeSpace;
    // Finger actions
    procedure TapFile(AIndex: PtrInt; AtIcon: Boolean);
    function IsHomeFolder(const APath: String): Boolean;
    function IsTextFile(AFile: TDisplayFile): Boolean;
    procedure LongPressPlace(AIndex: Integer);
    procedure LongPressFile(AIndex: PtrInt; const APoint: TPoint);
    procedure HeaderClick(AZone: THeaderZone);
  protected
    procedure CreateDefault(AOwner: TWinControl); override;
    procedure AfterChangePath; override;
    procedure DisplayFileListChanged; override;
    procedure DoFileUpdated(AFile: TDisplayFile; UpdatedProperties: TFilePropertiesTypes = []); override;
    procedure DoHandleKeyDown(var Key: Word; Shift: TShiftState); override;
    procedure DoUpdateView; override;
    procedure EnsureDisplayProperties; override;
    procedure FileSourceFileListLoaded; override;
    function GetActiveFileIndex: PtrInt; override;
    function GetFileIndexFromCursor(X, Y: Integer; out AtFileList: Boolean): PtrInt; override;
    function GetFileRect(FileIndex: PtrInt): TRect; override;
    function GetIconRect(FileIndex: PtrInt): TRect; override;
    function GetVisibleFilesIndexes: TRange; override;
    procedure MouseScrollTimer(Sender: TObject); override;
    procedure RedrawFile(FileIndex: PtrInt); override;
    procedure RedrawFile(DisplayFile: TDisplayFile); override;
    procedure RedrawFiles; override;
    procedure SetActiveFile(FileIndex: PtrInt; ScrollTo: Boolean; aLastTopRowIndex: PtrInt = -1); override;
    procedure ShowRenameFileEdit(var aFile: TFile; const withExt: Boolean); override;
    procedure ChooseFile(const AFile: TDisplayFile; FolderMode: Boolean = False); override;
    function ListInThread: Boolean; override;
    procedure UpdateRenameFileEditPosition(const withExt: Boolean); override;
    procedure UpdateInfoPanel; override;
  public
    destructor Destroy; override;
    function Clone(NewParent: TWinControl): TTouchFileView; override;
    procedure ChangePathToParent(AllowChangingFileSource: Boolean); override;
    procedure ReloadPlaces;
    procedure ShowPlaces;
    procedure ShowPage(APage: TPlacePage);
    procedure HidePlaces;
    {en
       Looks for a name in the list which is shown, @false when it is
       not possible to search in it this way
    }
    function FindInPage: Boolean;
    {en
       Shows what was shown when the application was closed,
       @false when it should be tried again later
    }
    function RestoreSaved: Boolean;
    {en
       Shows a folder of the phone, also from the places, a server or an archive
    }
    procedure OpenFolder(const APath: String);
    property PlacesMode: Boolean read FPlacesMode;
    {en
       Marks files and/or directories which match the mask.
    }
    procedure MarkByMask(const AMask: String; AFiles, AFolders: Boolean; AMode: TMarkMode);
    procedure LoadConfiguration(AConfig: TXmlConfig; ANode: TXmlNode); override;
    procedure SaveConfiguration(AConfig: TXmlConfig; ANode: TXmlNode; ASaveHistory: Boolean); override;
    procedure UpdateColor; override;
    {en
       Big pictures (thumbnails) in a grid instead of the list
    }
    property GridMode: Boolean read FGridMode write SetGridMode;
  end;

implementation

uses
  LCLIntf, LCLProc, Forms, Math, StdCtrls,
  DCOSUtils, DCStrUtils, uGlobs, uLng, uPixmapManager, uDCUtils, uFileFunctions,
  uFileSourceProperty, uFileViewWithGrid, uOrderedFileView, uMobile, uDrive,
  uOSUtils, uSysFolders, uKeyboard, uHotDir, uMasks, uMobileUI, uMobileLayout, uOSForms, fMain,
  uFileViewWorker, uThumbFileView, uFileSourceUtil, uFileSourceManager,
  uFileSystemFileSource, uFilePanelSelect, uMobileIcons, uShowForm, uFindEx, LazUTF8, uShowMsg, uWfxPluginFileSource, uVfsFileSource, uArchiveFileSource,
  uSearchResultFileSource, uMobileRemote, uArchiveFileSourceUtil
  {$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN) AND NOT DEFINED(HAIKU)}, uMobileOpen, uMobilePlayer{$ENDIF}
{$IF DEFINED(UNIX)}
  , uMimeType
{$ENDIF}
  ;

const
  // Name of the plugin which connects to servers (FTP, FTPS and SFTP)
  FTP_PLUGIN = 'FTP';
  SHARES_PLUGIN = 'SMB';

var
  EmblemCache: TStringList = nil;

{en
   Small picture shown over the folder icon of well known user folders
}
function FolderEmblemKey(const AName: String): String;
var
  AValue: String;
begin
  AValue:= LowerCase(AName);
  if (AValue = 'pictures') or (AValue = 'dcim') or (AValue = 'camera') or (AValue = 'photos') then
    Result:= 'camera-photo'
  else if (AValue = 'downloads') or (AValue = 'download') then
    Result:= 'go-down'
  else if (AValue = 'documents') then
    Result:= 'x-office-document'
  else if (AValue = 'music') then
    Result:= 'audio-x-generic'
  else if (AValue = 'videos') or (AValue = 'movies') then
    Result:= 'video-x-generic'
  else if (AValue = 'android_storage') then
    Result:= '@phone'
  else
    Result:= EmptyStr;
end;

{en
   A phone: storage of the Android applications
}
function CreatePhoneBitmap(ASize: Integer): TBitmap;
var
  W, H, X, Y, R: Integer;
begin
  Result:= TBitmap.Create;
  Result.SetSize(ASize, ASize);
  with Result.Canvas do
  begin
    Brush.Color:= clFuchsia;
    FillRect(0, 0, ASize, ASize);
    H:= ASize * 15 div 16;
    W:= H * 5 div 9;
    X:= (ASize - W) div 2;
    Y:= (ASize - H) div 2;
    R:= Max(2, W div 4);
    Pen.Style:= psClear;
    // Body
    Brush.Color:= RGBToColor(76, 175, 80);
    RoundRect(X, Y, X + W + 1, Y + H + 1, R, R);
    // Screen
    Brush.Color:= RGBToColor(33, 33, 33);
    Rectangle(X + W div 8, Y + H div 8, X + W - W div 8 + 1, Y + H - H div 6 + 1);
    // Button
    Brush.Color:= clWhite;
    R:= Max(1, W div 10);
    Ellipse(X + W div 2 - R, Y + H - H div 12 - R, X + W div 2 + R + 1, Y + H - H div 12 + R + 1);
  end;
  Result.TransparentColor:= clFuchsia;
  Result.Transparent:= True;
end;

function GetFolderEmblem(const AKey: String; ASize: Integer): TBitmap;
var
  AIndex: Integer;
  AName: String;
begin
  Result:= nil;
  if AKey = EmptyStr then Exit;
  if EmblemCache = nil then
  begin
    EmblemCache:= TStringList.Create;
    EmblemCache.OwnsObjects:= True;
    EmblemCache.Sorted:= True;
  end;
  AName:= AKey + '/' + IntToStr(ASize);
  AIndex:= EmblemCache.IndexOf(AName);
  if AIndex >= 0 then Exit(TBitmap(EmblemCache.Objects[AIndex]));
  if AKey = '@phone' then
    Result:= CreatePhoneBitmap(ASize)
  else begin
    Result:= PixMapManager.GetThemeIcon(AKey, ASize);
    if Assigned(Result) and ((Result.Width <> ASize) or (Result.Height <> ASize)) then
      Result:= StretchBitmap(Result, ASize, clNone, True);
  end;
  EmblemCache.AddObject(AName, Result);
end;

{en
   Draws the emblem in the bottom right corner of an icon
}
procedure DrawFolderEmblem(ACanvas: TCanvas; X, Y, AIconSize: Integer; const AKey: String);
var
  ASize: Integer;
  AEmblem: TBitmap;
begin
  ASize:= AIconSize * 11 div 20;
  AEmblem:= GetFolderEmblem(AKey, ASize);
  if Assigned(AEmblem) then
    ACanvas.Draw(X + AIconSize - ASize, Y + AIconSize - ASize, AEmblem);
end;

const
  // Names of the Double Commander theme icons
  HEADER_ICONS: array[THeaderZone] of String =
    ('', '', '', 'go-up', 'cm_visithomepage', 'cm_refresh');

  REPAINT_INTERVAL = 50;    // milliseconds
  LOADING_DELAY    = 200;   // milliseconds
  KINETIC_INTERVAL = 15;    // milliseconds
  KINETIC_FRICTION = 0.0025; // velocity loss per millisecond
  KINETIC_MINIMUM  = 0.03;  // pixels per millisecond
  KINETIC_MAXIMUM  = 6.0;   // pixels per millisecond
  LONG_PRESS_TIME  = 550;   // milliseconds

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

{ TTouchHeader }

constructor TTouchHeader.Create(AOwner: TComponent; AFileView: TTouchFileView);
begin
  FFileView:= AFileView;
  inherited Create(AOwner);
  Parent:= AFileView;
  Align:= alTop;
  TabStop:= False;
  DoubleBuffered:= True;
  ControlStyle:= ControlStyle + [csOpaque];
end;

procedure TTouchHeader.DoAutoAdjustLayout(const AMode: TLayoutAdjustmentPolicy;
  const AXProportion, AYProportion: Double);
begin
  // Height is calculated from the font size, so it is already scaled
end;

function TTouchHeader.GetPathHeight: Integer;
begin
  Result:= FFileView.FNameHeight + FFileView.FMargin;
end;

function TTouchHeader.GetButtonRect(AZone: THeaderZone): TRect;
var
  V: TTouchFileView;
  AWidth: Integer;
begin
  V:= FFileView;
  AWidth:= gIconsSize + V.FMargin * 2;
  Result.Top:= GetPathHeight;
  Result.Bottom:= Result.Top + V.FListRowHeight;
  case AZone of
    hzRefresh:
      Result.Right:= ClientWidth - V.FMargin;
    hzHome:
      Result.Right:= ClientWidth - V.FMargin - AWidth;
    else
      begin
        // Parent directory button occupies all the remaining space
        Result.Left:= 0;
        Result.Right:= ClientWidth - V.FMargin - AWidth * 2;
        Exit;
      end;
  end;
  Result.Left:= Result.Right - AWidth;
end;

function TTouchHeader.GetZone(X, Y: Integer): THeaderZone;
var
  AZone: THeaderZone;
begin
  if Y < GetPathHeight then
  begin
    // The right quarter is the selection counter
    if X > (ClientWidth * 3) div 4 then
      Result:= hzCount
    else
      Result:= hzPath;
  end
  else begin
    Result:= hzNone;
    for AZone:= hzParent to hzRefresh do
    begin
      if PtInRect(GetButtonRect(AZone), Classes.Point(X, Y)) then
        Exit(AZone);
    end;
  end;
end;

procedure TTouchHeader.Paint;
var
  S: String;
  ARect: TRect;
  AWidth: Integer;
  V: TTouchFileView;
  AZone: THeaderZone;
  ATextColor, ABackColor: TColor;
begin
  V:= FFileView;
  ABackColor:= V.DimColor(gColors.FilePanel^.BackColor);
  ATextColor:= gColors.FilePanel^.ForeColor;

  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= ABackColor;
  Canvas.FillRect(ClientRect);

  // Feedback for a finger
  Canvas.Brush.Color:= BlendColor(ABackColor, ATextColor, 18);
  case FPressed of
    hzPath, hzCount:
      Canvas.FillRect(Classes.Rect(0, 0, ClientWidth, GetPathHeight));
    hzParent, hzHome, hzRefresh:
      Canvas.FillRect(GetButtonRect(FPressed));
  end;

  Canvas.Brush.Style:= bsClear;
  V.SetNameFont(Canvas.Font);
  Canvas.Font.Color:= ATextColor;

  // Selection counter
  if V.FPlacesMode then
    S:= EmptyStr
  else
    S:= IntToStr(V.FSelectedCount) + '/' + IntToStr(V.FTotalCount);
  AWidth:= Canvas.TextWidth(S);
  Canvas.TextOut(ClientWidth - V.FMargin - AWidth, V.FMargin div 2, S);

  // Current path, the places list has a title
  if V.FPlacesMode then
  begin
    case V.FPage of
      ppBookmarks: S:= rsMobileBookmarks;
      ppTrash:
        begin
          S:= rsMobilePlaceTrash;
          if Length(V.FFilter) > 0 then S:= S + ': ' + V.FFilter;
        end;
      else S:= rsMobilePlacesTitle;
    end;
    Canvas.TextOut(V.FMargin, V.FMargin div 2, S);
  end
  else if V.FileSourcesCount > 0 then
  begin
    S:= V.CurrentPath;
    // Name of the archive or of the plugin
    if V.FileSource.IsClass(TArchiveFileSource) then
      S:= ExtractFileName(V.FileSource.CurrentAddress) + S
    else if V.FileSource.IsClass(TWfxPluginFileSource) then
    begin
      if V.FileSource.CurrentAddress = 'wfx://' + SHARES_PLUGIN then
        S:= rsMobilePlaceShares + S
      else
        S:= StringReplace(V.FileSource.CurrentAddress, 'wfx://', '', []) + S;
    end;
    S:= MinimizeFilePath(S, Canvas, ClientWidth - AWidth - V.FMargin * 4);
    Canvas.TextOut(V.FMargin, V.FMargin div 2, S);
  end;

  // Parent directory
  ARect:= GetButtonRect(hzParent);
  ARect.Right:= V.FIconColumn;
  V.DrawIcon(Canvas, ARect, V.FIcons[hzParent]);
  Canvas.Brush.Style:= bsClear;
  Canvas.TextOut(V.FIconColumn, ARect.Top + V.FMargin div 4, '..');

  // Free space
  if V.IsLoadingFileList and not V.FPlacesMode and V.IsPlugin(SHARES_PLUGIN) and (V.CurrentPath = PathDelim) then
  begin
    V.SetDetailFont(Canvas.Font);
    Canvas.Font.Color:= ATextColor;
    ARect:= GetButtonRect(hzParent);
    Canvas.TextOut(V.FIconColumn, ARect.Bottom - V.FDetailHeight - V.FMargin div 2, rsMobileSharesSearch);
  end
  else if V.FFreeSpaceKnown and not V.FPlacesMode then
  begin
    V.SetDetailFont(Canvas.Font);
    Canvas.Font.Color:= ATextColor;
    S:= cnvFormatFileSize(V.FFreeSize, uoscHeader) + ' / ' +
        cnvFormatFileSize(V.FTotalSize, uoscHeader);
    ARect:= GetButtonRect(hzParent);
    Canvas.TextOut(ARect.Right - V.FMargin - Canvas.TextWidth(S),
                   ARect.Bottom - V.FDetailHeight - V.FMargin div 2, S);
  end;

  // Buttons
  for AZone:= hzHome to hzRefresh do
    V.DrawIcon(Canvas, GetButtonRect(AZone), V.FIcons[AZone]);

  // Separator
  Canvas.Pen.Style:= psSolid;
  Canvas.Pen.Width:= Max(1, MobilePx(1));
  Canvas.Pen.Color:= V.GetSeparatorColor;
  Canvas.Line(V.FMargin, ClientHeight - 1, ClientWidth - V.FMargin, ClientHeight - 1);
end;

procedure TTouchHeader.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button = mbLeft then
  begin
    FPressed:= GetZone(X, Y);
    Invalidate;
  end;
end;

procedure TTouchHeader.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  AZone: THeaderZone;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button = mbLeft then
  begin
    AZone:= FPressed;
    FPressed:= hzNone;
    Invalidate;
    if (AZone <> hzNone) and (AZone = GetZone(X, Y)) then
      FFileView.HeaderClick(AZone);
  end;
end;

procedure TTouchHeader.UpdateView;
begin
  Height:= GetPathHeight + FFileView.FListRowHeight + 1;
  Invalidate;
end;

{ TTouchList }

destructor TTouchList.Destroy;
begin
  inherited Destroy;
  FBuffer.Free;
end;

constructor TTouchList.Create(AOwner: TComponent; AFileView: TTouchFileView);
begin
  FBuffer:= TBitmap.Create;
  FFileView:= AFileView;
  inherited Create(AOwner);
  Parent:= AFileView;
  Align:= alClient;
  TabStop:= False;
  DoubleBuffered:= True;
  ControlStyle:= ControlStyle + [csOpaque];
  FPressedRow:= -1;

  tmRepaint:= TTimer.Create(Self);
  tmRepaint.Enabled:= False;
  tmRepaint.OnTimer:= @tmRepaintTimer;

  tmKinetic:= TTimer.Create(Self);
  tmKinetic.Enabled:= False;
  tmKinetic.Interval:= KINETIC_INTERVAL;
  tmKinetic.OnTimer:= @tmKineticTimer;

  tmLongPress:= TTimer.Create(Self);
  tmLongPress.Enabled:= False;
  tmLongPress.Interval:= LONG_PRESS_TIME;
  tmLongPress.OnTimer:= @tmLongPressTimer;
end;

procedure TTouchList.WMGetDlgCode(var Msg: TLMNoParams);
begin
  Msg.Result:= DLGC_WANTARROWS or DLGC_WANTCHARS or DLGC_WANTTAB;
end;

function TTouchList.GetRowCount: Integer;
begin
  if FFileView.FPlacesMode then
    Result:= Length(FFileView.FPlaces)
  else if Assigned(FFileView.FFiles) then
    Result:= Max(0, FFileView.FFiles.Count - FFileView.FFirstIndex)
  else
    Result:= 0;
end;

{en
   Number of items in one line: the list has one, the grid more
}
function TTouchList.GetColumns: Integer;
begin
  if FFileView.FGridMode and not FFileView.FPlacesMode then
    Result:= Max(1, FFileView.FColumns)
  else
    Result:= 1;
end;

function TTouchList.GetLineCount: Integer;
begin
  Result:= (GetRowCount + GetColumns - 1) div GetColumns;
end;

function TTouchList.GetMaxOffset: Integer;
begin
  Result:= Max(0, GetLineCount * FFileView.ItemHeight - ClientHeight);
end;

{en
   Rectangle of an item (a row of the list or a tile of the grid)
}
function TTouchList.GetRowRect(ARow: Integer): TRect;
var
  AColumns: Integer;
begin
  AColumns:= GetColumns;
  if AColumns = 1 then
  begin
    Result.Left:= 0;
    Result.Right:= ClientWidth;
  end
  else begin
    Result.Left:= (ARow mod AColumns) * FFileView.FTileWidth;
    Result.Right:= Result.Left + FFileView.FTileWidth;
  end;
  Result.Top:= (ARow div AColumns) * FFileView.ItemHeight - FOffset;
  Result.Bottom:= Result.Top + FFileView.ItemHeight;
end;

function TTouchList.GetRowAt(X, Y: Integer): Integer;
var
  AColumn: Integer;
begin
  if (Y < 0) or (FFileView.ItemHeight <= 0) then Exit(-1);
  Result:= (Y + FOffset) div FFileView.ItemHeight;
  if GetColumns > 1 then
  begin
    AColumn:= X div Max(1, FFileView.FTileWidth);
    if (AColumn < 0) or (AColumn >= GetColumns) then Exit(-1);
    Result:= Result * GetColumns + AColumn;
  end;
  if Result >= GetRowCount then Result:= -1;
end;

procedure TTouchList.SetOffset(AValue: Integer);
var
  V: TTouchFileView;
begin
  V:= FFileView;
  AValue:= EnsureRange(AValue, 0, GetMaxOffset);
  if FOffset <> AValue then
  begin
    FOffset:= AValue;
    // Moving by a finger is drawn at once
    FMoving:= True;
    Invalidate;
    FMoving:= False;
    if not V.FUpdatingActiveFile then
      V.FLastTopRowIndex:= FOffset div Max(1, V.ItemHeight);
    if V.edtRename.Visible then
      V.UpdateRenameFileEditPosition(V.FRenFile.WithExt);
    V.Notify([fvnVisibleFilePropertiesChanged]);
  end;
end;

procedure TTouchList.DetachMouseHandlers;
begin
  OnMouseDown:= nil;
  OnMouseMove:= nil;
  OnMouseUp:= nil;
  OnDblClick:= nil;
  OnQuadClick:= nil;
end;

procedure TTouchList.UpdateScroll;
begin
  if FOffset > GetMaxOffset then
    SetOffset(GetMaxOffset)
  else
    Invalidate;
end;

procedure TTouchList.MakeVisible(ARow: Integer);
var
  ARect: TRect;
begin
  if (ARow < 0) or (ARow >= GetRowCount) then Exit;
  ARect:= GetRowRect(ARow);
  if ARect.Top < 0 then
    SetOffset(FOffset + ARect.Top)
  else if ARect.Bottom > ClientHeight then
    SetOffset(FOffset + ARect.Bottom - ClientHeight);
end;

procedure TTouchList.StopKinetic;
begin
  tmKinetic.Enabled:= False;
  FVelocity:= 0;
end;

procedure TTouchList.tmKineticTimer(Sender: TObject);
var
  ATime: QWord;
  AElapsed: Integer;
begin
  ATime:= GetTickCount64;
  AElapsed:= EnsureRange(Integer(ATime - FKineticTime), 1, 100);
  FKineticTime:= ATime;

  FKineticOffset:= FKineticOffset + FVelocity * AElapsed;
  FVelocity:= FVelocity * Max(0.0, 1.0 - KINETIC_FRICTION * AElapsed);
  SetOffset(Round(FKineticOffset));

  // Stop at the edge or when slow enough
  if (Abs(FVelocity) < KINETIC_MINIMUM) or (FOffset <> Round(FKineticOffset)) then
    StopKinetic;
end;

procedure TTouchList.tmLongPressTimer(Sender: TObject);
var
  ARow: Integer;
begin
  tmLongPress.Enabled:= False;
  if FPressed and not FScrolling then
  begin
    ARow:= FPressedRow;
    FLongPress:= True;
    FPressed:= False;
    FPressedRow:= -1;
    Invalidate;
    if GetCaptureControl = Self then SetCaptureControl(nil);
    if FFileView.FPlacesMode then
    begin
      if ARow >= 0 then FFileView.LongPressPlace(ARow);
      Exit;
    end;
    if ARow < 0 then
      FFileView.LongPressFile(InvalidFileIndex, FDownPoint)
    else
      FFileView.LongPressFile(FFileView.RowToIndex(ARow), FDownPoint);
  end;
end;

procedure TTouchList.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  AClosing: Boolean;
begin
  AClosing:= FFileView.edtRename.Visible;
  StopKinetic;

  if CanSetFocus and not Focused then SetFocus;

  // Only the edit with a name is closed
  if FFileView.edtRename.Visible then FFileView.edtRename.Visible:= False;
  if FFileView.RenameJustClosed or AClosing then Exit;

  if FFileView.IsLoadingFileList and not FFileView.FPlacesMode then Exit;

  FFileView.FShowActive:= False;

  case Button of
    mbLeft:
      begin
        FPressed:= True;
        FScrolling:= False;
        FSwiping:= False;
        FSwipeSpeed:= 0;
        FLongPress:= False;
        FDownPoint:= Classes.Point(X, Y);
        FDownOffset:= FOffset;
        FPressedRow:= GetRowAt(X, Y);
        FLastY:= Y;
        FLastTime:= GetTickCount64;
        FVelocity:= 0;
        tmLongPress.Enabled:= False;
        tmLongPress.Enabled:= True;
        Invalidate;
      end;
    mbRight:
      begin
        // A mouse is connected, behave like a desktop application
        FDownPoint:= Classes.Point(X, Y);
        if FFileView.FPlacesMode then
          Exit;
        if GetRowAt(X, Y) < 0 then
          FFileView.LongPressFile(InvalidFileIndex, FDownPoint)
        else
          FFileView.LongPressFile(FFileView.RowToIndex(GetRowAt(X, Y)), FDownPoint);
      end;
  end;
end;

procedure TTouchList.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  ATime: QWord;
  AElapsed: Integer;
begin
  if not FPressed then Exit;

  if FSwiping then
  begin
    ATime:= GetTickCount64;
    AElapsed:= Integer(ATime - FSwipeTime);
    if AElapsed > 0 then
    begin
      FSwipeSpeed:= 600 * (X - FSwipeX) / AElapsed + 0.4 * FSwipeSpeed;
      FSwipeTime:= ATime;
      FSwipeX:= X;
    end;
    MobileSwipeMove(X - FSwipeStart);
    Exit;
  end;

  if not FScrolling then
  begin
    if (Abs(Y - FDownPoint.Y) > MobilePx(8)) or (Abs(X - FDownPoint.X) > MobilePx(16)) then
    begin
      // The finger moved too far, it is not a tap anymore
      tmLongPress.Enabled:= False;
      FSwiping:= Abs(X - FDownPoint.X) > Abs(Y - FDownPoint.Y) * 3 div 2;
      FScrolling:= not FSwiping;
      FPressedRow:= -1;
      if FSwiping then
      begin
        // The picture of the panel is without the pressed row
        FSwiping:= MobileSwipeStart;
        if not FSwiping then
        begin
          FPressed:= False;
          Exit;
        end;
        // No jump at the start
        FSwipeStart:= X;
        FSwipeX:= X;
        FSwipeTime:= GetTickCount64;
        Exit;
      end;
      Invalidate;
    end;
  end;

  if FScrolling then
  begin
    ATime:= GetTickCount64;
    AElapsed:= Integer(ATime - FLastTime);
    if AElapsed > 0 then
    begin
      // Low-pass filter makes flick velocity stable
      FVelocity:= 0.6 * ((FLastY - Y) / AElapsed) + 0.4 * FVelocity;
      FLastTime:= ATime;
      FLastY:= Y;
    end;
    SetOffset(FDownOffset - (Y - FDownPoint.Y));
  end;
end;

procedure TTouchList.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  ARow: Integer;
begin
  if Button <> mbLeft then Exit;

  tmLongPress.Enabled:= False;

  if not FPressed then Exit;

  FPressed:= False;
  ARow:= FPressedRow;
  FPressedRow:= -1;

  if FSwiping then
  begin
    FSwiping:= False;
    // The finger rested before it was lifted
    if GetTickCount64 - FSwipeTime > 120 then FSwipeSpeed:= 0;
    MobileSwipeEnd(Round(FSwipeSpeed));
    Exit;
  end;

  Invalidate;

  if FScrolling then
  begin
    FScrolling:= False;
    // The finger rested before it was lifted
    if GetTickCount64 - FLastTime > 120 then FVelocity:= 0;
    FVelocity:= EnsureRange(FVelocity, -KINETIC_MAXIMUM, KINETIC_MAXIMUM);
    if Abs(FVelocity) > KINETIC_MINIMUM * 4 then
    begin
      FKineticOffset:= FOffset;
      FKineticTime:= GetTickCount64;
      tmKinetic.Enabled:= True;
    end;
  end
  else if (ARow >= 0) and (ARow = GetRowAt(X, Y)) then
  begin
    if FFileView.FPlacesMode then
      FFileView.OpenPlace(ARow)
    else
    begin
      if GetColumns > 1 then
        // The circle in the corner of a tile selects the file
        FFileView.TapFile(FFileView.RowToIndex(ARow),
          (X - GetRowRect(ARow).Left < FFileView.FMargin * 5) and
          (Y - GetRowRect(ARow).Top < FFileView.FMargin * 5))
      else
        FFileView.TapFile(FFileView.RowToIndex(ARow), X < FFileView.FIconColumn);
    end;
  end;
end;

function TTouchList.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  StopKinetic;
  SetOffset(FOffset - (WheelDelta * FFileView.ItemHeight) div 120);
  Result:= True;
end;

procedure TTouchList.Resize;
begin
  inherited Resize;
  FFileView.UpdateGrid;
  if FOffset > GetMaxOffset then SetOffset(GetMaxOffset);
  FFileView.Notify([fvnVisibleFilePropertiesChanged]);
end;

procedure TTouchList.DrawTile(ARow: Integer; const ARect: TRect);

  // The name from its beginning in two lines, the rest is replaced by dots
  procedure SplitName(const AName: String; AWidth: Integer; out ALine1, ALine2: String);
  var
    I, ALast, ACut: Integer;
  begin
    ALine1:= AName;
    ALine2:= EmptyStr;
    if Canvas.TextWidth(AName) <= AWidth then Exit;
    ALast:= UTF8Length(AName);
    while (ALast > 1) and (Canvas.TextWidth(UTF8Copy(AName, 1, ALast)) > AWidth) do Dec(ALast);
    // Between words when it does not make the line too short
    ACut:= ALast;
    for I:= ALast downto Max(1, ALast * 2 div 3) do
      if Pos(UTF8Copy(AName, I, 1), ' _-.') > 0 then
      begin
        ACut:= I;
        Break;
      end;
    ALine1:= Trim(UTF8Copy(AName, 1, ACut));
    ALine2:= Trim(UTF8Copy(AName, ACut + 1, MaxInt));
    if Canvas.TextWidth(ALine2) <= AWidth then Exit;
    ALast:= UTF8Length(ALine2);
    while (ALast > 1) and (Canvas.TextWidth(UTF8Copy(ALine2, 1, ALast) + '…') > AWidth) do Dec(ALast);
    ALine2:= UTF8Copy(ALine2, 1, ALast) + '…';
  end;

var
  R: TRect;
  AIndex: PtrInt;
  ABitmap: TBitmap;
  V: TTouchFileView;
  AFile: TDisplayFile;
  ALine1, ALine2: String;
  ASize, X, Y, W, H, D: Integer;
  ATextColor, ABackColor: TColor;
begin
  V:= FFileView;
  AIndex:= V.RowToIndex(ARow);
  AFile:= V.FFiles[AIndex];

  with gColors.FilePanel^ do
  begin
    ABackColor:= V.DimColor(BackColor);
    ATextColor:= AFile.TextColor;
    if (ATextColor = clDefault) or (ATextColor = clNone) then
      ATextColor:= ForeColor;
    Canvas.Brush.Style:= bsSolid;
    Canvas.Brush.Color:= ABackColor;
    Canvas.FillRect(ARect);
    if AFile.Selected then
    begin
      ATextColor:= MarkColor;
      ABackColor:= BlendColor(ABackColor, MarkColor, 22);
    end
    else begin
      ABackColor:= BlendColor(ABackColor, ForeColor, 6);
    end;
    if (AIndex = V.FActiveIndex) and V.FShowActive and (FPressedRow < 0) and V.Active and Focused then
      ABackColor:= BlendColor(ABackColor, ForeColor, 10);
    if (ARow = FPressedRow) then
      ABackColor:= BlendColor(ABackColor, ForeColor, 18);
  end;

  // Card
  R:= ARect;
  InflateRect(R, -V.FMargin div 2, -V.FMargin div 2);
  Canvas.Brush.Color:= ABackColor;
  Canvas.Pen.Style:= psClear;
  Canvas.RoundRect(R, V.FMargin * 2, V.FMargin * 2);

  // Picture: thumbnail or a big icon
  ASize:= V.FThumbSize;
  X:= R.Left + (R.Width - ASize) div 2;
  // Below the line with the selection circle
  Y:= R.Top + V.FMargin * 4;
  ABitmap:= nil;
  if InRange(AFile.Tag, 0, V.FBitmapList.Count - 1) then
    ABitmap:= V.FBitmapList[AFile.Tag];
  if Assigned(ABitmap) and (ABitmap.Width > 0) and (ABitmap.Height > 0) then
  begin
    W:= ABitmap.Width;
    H:= ABitmap.Height;
    if (W > ASize) or (H > ASize) then
    begin
      if W >= H then
      begin
        H:= H * ASize div W;
        W:= ASize;
      end
      else begin
        W:= W * ASize div H;
        H:= ASize;
      end;
    end;
    Canvas.StretchDraw(Classes.Rect(X + (ASize - W) div 2, Y + (ASize - H) div 2,
                                    X + (ASize - W) div 2 + W, Y + (ASize - H) div 2 + H), ABitmap);
  end
  else if gShowIcons <> sim_none then
  begin
    // The icon in the middle of the picture place
    D:= ASize * 2 div 3;
    PixMapManager.DrawBitmap(AFile, Canvas, X + (ASize - D) div 2, Y + (ASize - D) div 2, D, D);
    if AFile.FSFile.IsDirectory and V.IsHomeFolder(AFile.FSFile.Path) then
      DrawFolderEmblem(Canvas, X + (ASize - D) div 2, Y + (ASize - D) div 2, D,
                       FolderEmblemKey(AFile.FSFile.Name));
  end;

  // Selection circle in the corner
  D:= V.FMargin * 5 div 2;
  X:= R.Left + V.FMargin;
  Y:= R.Top + V.FMargin;
  Canvas.Pen.Style:= psSolid;
  Canvas.Pen.Width:= Max(1, MobilePx(2));
  Canvas.Pen.Color:= BlendColor(ABackColor, ATextColor, 70);
  if AFile.Selected then
  begin
    Canvas.Brush.Color:= gColors.FilePanel^.MarkColor;
    Canvas.Ellipse(X, Y, X + D, Y + D);
  end
  else if AFile.FSFile.Name <> '..' then
  begin
    Canvas.Brush.Style:= bsClear;
    Canvas.Ellipse(X, Y, X + D, Y + D);
  end;

  // Name, at most two lines
  V.SetDetailFont(Canvas.Font);
  Canvas.Font.Color:= ATextColor;
  Canvas.Brush.Style:= bsClear;
  R.Top:= R.Top + V.FMargin * 5 + V.FThumbSize;
  InflateRect(R, -V.FMargin div 2, 0);
  SplitName(AFile.FSFile.Name, R.Width, ALine1, ALine2);
  Canvas.TextOut(R.Left + (R.Width - Canvas.TextWidth(ALine1)) div 2, R.Top, ALine1);
  if Length(ALine2) > 0 then
    Canvas.TextOut(R.Left + (R.Width - Canvas.TextWidth(ALine2)) div 2, R.Top + V.FDetailHeight, ALine2);
end;

procedure TTouchList.DrawRow(ARow: Integer; const ARect: TRect);
var
  S: String;
  AIndex: PtrInt;
  AWidth, X, Y: Integer;
  V: TTouchFileView;
  AFile: TDisplayFile;
  ATextColor, ABackColor: TColor;
begin
  V:= FFileView;
  AIndex:= V.RowToIndex(ARow);
  AFile:= V.FFiles[AIndex];

  // Colors
  with gColors.FilePanel^ do
  begin
    ABackColor:= V.DimColor(BackColor);
    ATextColor:= AFile.TextColor;
    if (ATextColor = clDefault) or (ATextColor = clNone) then
      ATextColor:= ForeColor;
    if AFile.Selected then
    begin
      ATextColor:= MarkColor;
      ABackColor:= BlendColor(ABackColor, MarkColor, 22);
    end;
    if (AIndex = V.FActiveIndex) and V.FShowActive and (FPressedRow < 0) and V.Active and Focused then
      ABackColor:= BlendColor(ABackColor, ForeColor, 10);
    if (ARow = FPressedRow) then
      ABackColor:= BlendColor(ABackColor, ForeColor, 18);
  end;

  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= ABackColor;
  Canvas.FillRect(ARect);

  // Icon
  if gShowIcons <> sim_none then
  begin
    X:= ARect.Left + (V.FIconColumn - gIconsSize) div 2;
    Y:= ARect.Top + (V.ItemHeight - gIconsSize) div 2;
    if gShowHiddenDimmed and V.FileSource.IsHiddenFile(AFile.FSFile) then
      PixMapManager.DrawBitmapAlpha(AFile, Canvas, X, Y)
    else begin
      PixMapManager.DrawBitmap(AFile, Canvas, X, Y);
    end;
    PixMapManager.DrawBitmapOverlay(AFile, fspDirectAccess in V.FileSource.Properties,
                                    Canvas, X, Y);
    // Well known folders in the home directory have their own picture
    if AFile.FSFile.IsDirectory and V.IsHomeFolder(AFile.FSFile.Path) then
      DrawFolderEmblem(Canvas, X, Y, gIconsSize, FolderEmblemKey(AFile.FSFile.Name));
  end;

  AWidth:= ARect.Right - V.FIconColumn - V.FMargin * 2;
  Canvas.Brush.Style:= bsClear;

  // File name
  V.SetNameFont(Canvas.Font);
  Canvas.Font.Color:= ATextColor;
  S:= FitFileName(AFile.DisplayName, Canvas, AFile.FSFile, AWidth);
  Canvas.TextOut(V.FIconColumn, ARect.Top + V.FMargin div 4, S);

  // File size and modification time
  S:= V.GetDetails(AFile);
  if Length(S) > 0 then
  begin
    V.SetDetailFont(Canvas.Font);
    Canvas.Font.Color:= ATextColor;
    Canvas.TextOut(ARect.Right - V.FMargin * 2 - Canvas.TextWidth(S),
                   ARect.Bottom - V.FDetailHeight - V.FMargin div 2, S);
  end;

  // Separator
  Canvas.Pen.Style:= psSolid;
  Canvas.Pen.Width:= Max(1, MobilePx(1));
  Canvas.Pen.Color:= V.GetSeparatorColor;
  Canvas.Line(V.FMargin, ARect.Bottom - 1, ARect.Right - V.FMargin, ARect.Bottom - 1);
end;

procedure TTouchList.DrawPlace(ARow: Integer; const ARect: TRect);
var
  S: String;
  AWidth: Integer;
  V: TTouchFileView;
  ATextColor, ABackColor: TColor;
begin
  V:= FFileView;
  ABackColor:= V.DimColor(gColors.FilePanel^.BackColor);
  ATextColor:= gColors.FilePanel^.ForeColor;
  if (ARow = FPressedRow) then
    ABackColor:= BlendColor(ABackColor, ATextColor, 18);

  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= ABackColor;
  Canvas.FillRect(ARect);

  with V.FPlaces[ARow] do
  begin
    V.DrawIcon(Canvas, Classes.Rect(ARect.Left, ARect.Top, V.FIconColumn, ARect.Bottom), Icon);
    if Assigned(Icon) and (Emblem <> EmptyStr) then
      DrawFolderEmblem(Canvas, ARect.Left + (V.FIconColumn - Icon.Width) div 2,
                       ARect.Top + (ARect.Height - Icon.Height) div 2, Icon.Width, Emblem);

    Canvas.Brush.Style:= bsClear;

    V.SetNameFont(Canvas.Font);
    Canvas.Font.Color:= ATextColor;
    S:= Name;
    AWidth:= ARect.Right - V.FIconColumn - V.FMargin;
    if Canvas.TextWidth(S) > AWidth then
    begin
      while (Length(S) > 1) and (Canvas.TextWidth(S + '…') > AWidth) do
        UTF8Delete(S, UTF8Length(S), 1);
      S:= S + '…';
    end;
    Canvas.TextOut(V.FIconColumn, ARect.Top + V.FMargin div 4, S);

    V.SetDetailFont(Canvas.Font);
    Canvas.Font.Color:= ATextColor;
    // Free and total space on the left
    AWidth:= ARect.Right - V.FIconColumn - V.FMargin * 3;
    if Length(Space) > 0 then
    begin
      Canvas.TextOut(V.FIconColumn + V.FMargin div 2,
                     ARect.Bottom - V.FDetailHeight - V.FMargin div 2, Space);
      AWidth:= AWidth - Canvas.TextWidth(Space) - V.FMargin * 2;
    end;
    // Path on the right
    if Length(Path) > 0 then
    begin
      S:= MinimizeFilePath(Path, Canvas, AWidth);
      Canvas.TextOut(ARect.Right - V.FMargin * 2 - Canvas.TextWidth(S),
                     ARect.Bottom - V.FDetailHeight - V.FMargin div 2, S);
    end;
  end;

  // Separator
  Canvas.Pen.Style:= psSolid;
  Canvas.Pen.Width:= Max(1, MobilePx(1));
  Canvas.Pen.Color:= V.GetSeparatorColor;
  Canvas.Line(V.FMargin, ARect.Bottom - 1, ARect.Right - V.FMargin, ARect.Bottom - 1);
end;

function TTouchList.GetBufferCanvas: TCanvas;
begin
  Result:= FBuffer.Canvas;
end;

procedure TTouchList.tmRepaintTimer(Sender: TObject);
begin
  tmRepaint.Enabled:= False;
  inherited Invalidate;
end;

procedure TTouchList.RepaintLater(ADelay: Integer);
begin
  // The earlier time wins
  if tmRepaint.Enabled and (Integer(tmRepaint.Interval) <= ADelay) then Exit;
  tmRepaint.Interval:= Max(1, ADelay);
  tmRepaint.Enabled:= True;
end;

procedure TTouchList.Invalidate;
var
  AElapsed: QWord;
begin
  // Workers announce every change of a file, the whole list
  // would be drawn about ten times after a folder is opened
  AElapsed:= GetTickCount64 - FLastPaint;
  if FMoving or (tmRepaint = nil) or (AElapsed >= REPAINT_INTERVAL) then
    inherited Invalidate
  else
    RepaintLater(REPAINT_INTERVAL - AElapsed);
end;

procedure TTouchList.Paint;
var
  ASameSize: Boolean;
begin
  ASameSize:= (FBuffer.Width = ClientWidth) and (FBuffer.Height = ClientHeight);
  if not ASameSize then FBuffer.SetSize(ClientWidth, ClientHeight);
  FLastPaint:= GetTickCount64;
  // The previous folder stays on the screen when the new one is read
  // quickly, an empty list would only blink
  if FFileView.IsLoadingFileList and not FFileView.FPlacesMode then
  begin
    if FLoadStart = 0 then FLoadStart:= FLastPaint;
    if ASameSize and (FLastPaint - FLoadStart < LOADING_DELAY) then
    begin
      RepaintLater(LOADING_DELAY);
      // The new files are shown at once when they are known
      FLastPaint:= 0;
      inherited Canvas.Draw(0, 0, FBuffer);
      Exit;
    end;
  end
  else
    FLoadStart:= 0;
  DrawContent;
  inherited Canvas.Draw(0, 0, FBuffer);
end;

procedure TTouchList.DrawContent;
var
  S: String;
  ARect: TRect;
  V: TTouchFileView;
  ARow, AFirst, ALast: Integer;
  AHeight, AContent: Integer;
  AStyle: TTextStyle;
  ABackColor, ATextColor: TColor;
begin
  V:= FFileView;
  ABackColor:= V.DimColor(gColors.FilePanel^.BackColor);
  ATextColor:= gColors.FilePanel^.ForeColor;

  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= ABackColor;
  Canvas.FillRect(ClientRect);

  if (GetRowCount = 0) or (V.ItemHeight <= 0) then
  begin
    // Explain why the list is empty
    if V.IsPlugin(SHARES_PLUGIN) and (V.CurrentPath = PathDelim) then
    begin
      if V.IsLoadingFileList then S:= rsMobileSharesSearch else S:= rsMobileSharesNone;
    end
    else if V.IsLoadingFileList then
      S:= rsMsgLoadingFileList
    else begin
      S:= rsMsgNoFiles;
    end;
    V.SetDetailFont(Canvas.Font);
    Canvas.Font.Color:= BlendColor(ABackColor, ATextColor, 60);
    Canvas.Brush.Style:= bsClear;
    AStyle:= Canvas.TextStyle;
    AStyle.Alignment:= taCenter;
    AStyle.Layout:= tlTop;
    AStyle.SingleLine:= False;
    AStyle.Wordbreak:= True;
    ARect:= Classes.Rect(V.FMargin * 2, V.ItemHeight div 2, ClientWidth - V.FMargin * 2, ClientHeight);
    Canvas.TextRect(ARect, ARect.Left, ARect.Top, S, AStyle);
    Exit;
  end;

  AFirst:= (FOffset div V.ItemHeight) * GetColumns;
  ALast:= Min(GetRowCount - 1, ((FOffset + ClientHeight - 1) div V.ItemHeight + 1) * GetColumns - 1);

  for ARow:= AFirst to ALast do
  begin
    if V.FPlacesMode then
      DrawPlace(ARow, GetRowRect(ARow))
    else if GetColumns > 1 then
      DrawTile(ARow, GetRowRect(ARow))
    else
      DrawRow(ARow, GetRowRect(ARow));
  end;

  // Scroll position indicator
  AContent:= GetLineCount * V.ItemHeight;
  if AContent > ClientHeight then
  begin
    AHeight:= Max(MobilePx(24), Int64(ClientHeight) * ClientHeight div AContent);
    ARect.Right:= ClientWidth;
    ARect.Left:= ARect.Right - Max(2, MobilePx(3));
    ARect.Top:= Int64(ClientHeight - AHeight) * FOffset div GetMaxOffset;
    ARect.Bottom:= ARect.Top + AHeight;
    Canvas.Brush.Style:= bsSolid;
    Canvas.Brush.Color:= BlendColor(ABackColor, ATextColor, 40);
    Canvas.FillRect(ARect);
  end;
end;

{ TTouchFileView }

procedure TTouchFileView.CreateDefault(AOwner: TWinControl);
begin
  inherited CreateDefault(AOwner);

  FActiveIndex:= InvalidFileIndex;

  FList:= TTouchList.Create(Self, Self);
  MainControl:= FList;
  // Taps, scrolling and the long press are handled by the list itself,
  // the mouse handlers of the file view would start dragging of files
  FList.DetachMouseHandlers;

  FHeader:= TTouchHeader.Create(Self, Self);

  edtRename.OnExit:= @RenameExit;

  FColumns:= 1;
  FBitmapList:= TBitmapList.Create(True);
  FThumbnailManager:= TThumbnailManager.Create(Self, gColors.FilePanel^.BackColor);

  // By default always use some properties.
  FilePropertiesNeeded:= [fpName,
                          fpSize,            // For info panel (total size, selected size)
                          fpAttributes,      // For distinguishing directories
                          fpLink,            // For distinguishing directories (link to dir) and link icons
                          fpModificationTime // For selecting/coloring files (by SearchTemplate)
                         ];

  UpdateMetrics;
end;

destructor TTouchFileView.Destroy;
begin
  ClearPlaces;
  ClearIcons;
  inherited Destroy;
  FreeAndNil(FBitmapList);
end;

procedure TTouchFileView.ClearIcons;
var
  AZone: THeaderZone;
begin
  for AZone:= Low(THeaderZone) to High(THeaderZone) do
    FreeAndNil(FIcons[AZone]);
end;

procedure TTouchFileView.LoadIcons;
var
  AZone: THeaderZone;
begin
  ClearIcons;
  for AZone:= Low(THeaderZone) to High(THeaderZone) do
  begin
    if Length(HEADER_ICONS[AZone]) > 0 then
      FIcons[AZone]:= PixMapManager.GetThemeIcon(HEADER_ICONS[AZone], gIconsSize);
  end;
  // The refresh icon has a different look in the big sizes,
  // use the green one which is on the tool bar of a desktop
  FreeAndNil(FIcons[hzRefresh]);
  FIcons[hzRefresh]:= PixMapManager.GetThemeIcon(HEADER_ICONS[hzRefresh], 24);
  if Assigned(FIcons[hzRefresh]) and (gIconsSize > 24) then
    FIcons[hzRefresh]:= StretchBitmap(FIcons[hzRefresh], gIconsSize,
                                      DimColor(gColors.FilePanel^.BackColor), True);
end;

procedure TTouchFileView.DrawIcon(ACanvas: TCanvas; const ARect: TRect; AIcon: TBitmap);
begin
  if not Assigned(AIcon) then Exit;
  // Not all the icons are available in a big size, such an icon
  // is shown in its original size, so it is as sharp as on a desktop
  ACanvas.Draw(ARect.Left + (ARect.Width - AIcon.Width) div 2,
               ARect.Top + (ARect.Height - AIcon.Height) div 2, AIcon);
end;

procedure TTouchFileView.ClearPlaces;
var
  I: Integer;
begin
  for I:= 0 to High(FPlaces) do
    FreeAndNil(FPlaces[I].Icon);
  SetLength(FPlaces, 0);
end;

function TTouchFileView.IsHomeFolder(const APath: String): Boolean;
var
  AHome: String;
begin
  AHome:= IncludeTrailingPathDelimiter(GetHomeDir);
  Result:= (APath = AHome) or (APath = AHome + 'android_storage' + PathDelim);
end;

function TTouchFileView.AddPlace(const AName, APath: String; AKind: TPlaceKind; AIcon: TBitmap): Integer;
begin
  Result:= Length(FPlaces);
  SetLength(FPlaces, Result + 1);
  FPlaces[Result].Name:= AName;
  FPlaces[Result].Path:= APath;
  FPlaces[Result].Kind:= AKind;
  FPlaces[Result].Index:= -1;
  FPlaces[Result].Icon:= AIcon;
  FPlaces[Result].Emblem:= EmptyStr;
  FPlaces[Result].Space:= EmptyStr;
end;

procedure TTouchFileView.LoadBookmarks;
var
  I, K: Integer;
  AIcon: TBitmap;
begin
  // Submenus and separators, which can be made on a desktop, are left alone
  for I:= 0 to gDirectoryHotlist.Count - 1 do
    with gDirectoryHotlist.HotDir[I] do
      if (Dispatcher = hd_CHANGEPATH) and (Length(HotDirPath) > 0) then
      begin
        if Length(Icon) = 0 then
          AIcon:= PixMapManager.GetFolderIcon(gIconsSize, DimColor(gColors.FilePanel^.BackColor))
        else
          AIcon:= MobileNamedIcon(Icon, gIconsSize);
        // The list is moved by the call, so not in one expression
        K:= AddPlace(HotDirName, HotDirPath, pkBookmark, AIcon);
        FPlaces[K].Index:= I;
      end;
  if Length(FPlaces) = 0 then AddPlace(rsMobileBookmarkNone, EmptyStr, pkInfo, nil);
end;

procedure TTouchFileView.LoadTrash;
var
  AFile: TFile;
  AIcon: TBitmap;
  I, J: Integer;
  AMounts: TStringList;
  AName, AFilter: String;
begin
  AMounts:= MobileTrashMounts;
  try
    FTrash:= ListTrash(AMounts);
  finally
    AMounts.Free;
  end;
  AFilter:= UTF8LowerCase(FFilter);
  for I:= 0 to High(FTrash) do
  begin
    AName:= ExtractFileName(FTrash[I].Original);
    if Length(AName) = 0 then AName:= ExtractFileName(FTrash[I].Data);
    if (Length(AFilter) > 0) and (Pos(AFilter, UTF8LowerCase(AName)) = 0) then Continue;
    AIcon:= nil;
    try
      AFile:= TFileSystemFileSource.CreateFileFromFile(FTrash[I].Data);
      try
        AIcon:= PixMapManager.GetBitmap(PixMapManager.GetIconByFile(AFile, True, True, sim_all_and_exe));
      finally
        AFile.Free;
      end;
    except
      // Deleted meanwhile
      on EFileNotFound do Continue;
    end;
    J:= AddPlace(AName, ExtractFileDir(FTrash[I].Original), pkTrashed, AIcon);
    FPlaces[J].Index:= I;
    FPlaces[J].Space:= Copy(FTrash[I].Deleted, 1, 16);
  end;
  if Length(FPlaces) = 0 then
  begin
    if Length(FFilter) > 0 then AName:= rsMobileFindNothing else AName:= rsMobileTrashNone;
    AddPlace(AName, EmptyStr, pkInfo, nil);
  end;
end;

procedure TTouchFileView.LoadPlaces;
var
  AHome: String;
  ABackColor: TColor;

  function GetSpace(const APath: String): String;
  var
    AFree, ATotal: Int64;
  begin
    Result:= EmptyStr;
    try
      if GetDiskFreeSpace(APath, AFree, ATotal) then
        Result:= cnvFormatFileSize(AFree, uoscHeader) + ' / ' +
                 cnvFormatFileSize(ATotal, uoscHeader);
    except
      // Not available
    end;
  end;

  procedure Add(const AName, APath: String; AKind: TPlaceKind; AIcon: TBitmap; ASpace: Boolean);
  var
    I: Integer;
  begin
    I:= AddPlace(AName, APath, AKind, AIcon);
    if ASpace then FPlaces[I].Space:= GetSpace(APath);
  end;

  function BigIcon(const AName: String): TBitmap;
  begin
    // Sharp versions of the icons which are only small in the theme
    Result:= PixMapManager.GetThemeIcon(AName, 96);
    if Assigned(Result) and (Result.Width <> gIconsSize) then
      Result:= StretchBitmap(Result, gIconsSize, clNone, True);
  end;

  procedure AddUserFolder(const AName, AFolder: String);
  var
    APath: String;
  begin
    APath:= AHome + AFolder;
    if mbDirectoryExists(APath) then
    begin
      Add(AName, APath, pkFolder, PixMapManager.GetFolderIcon(gIconsSize, ABackColor), False);
      FPlaces[High(FPlaces)].Emblem:= FolderEmblemKey(AFolder);
    end;
  end;

var
  I: Integer;
  AValue: String;
  ABitmap: TBitmap;
  ADrive: PDrive;
begin
  ClearPlaces;

  case FPage of
    ppBookmarks: begin LoadBookmarks; Exit; end;
    ppTrash: begin LoadTrash; Exit; end;
  end;

  ABackColor:= DimColor(gColors.FilePanel^.BackColor);
  AHome:= IncludeTrailingPathDelimiter(GetHomeDir);

  // Device memory
  Add(rsMobilePlaceDevice, ExcludeTrailingPathDelimiter(AHome), pkFolder,
      PixMapManager.GetThemeIcon('media-flash', gIconsSize), True);

  // Memory cards, USB drives and other mounted file systems
  if Assigned(frmMain) and Assigned(frmMain.Drives) then
  begin
    for I:= 0 to frmMain.Drives.Count - 1 do
    begin
      ADrive:= frmMain.Drives[I];
      if ADrive^.IsMounted and (ADrive^.DriveType <> dtVirtual) and
         StrBegins(ADrive^.Path, PathDelim) and (ADrive^.Path <> PathDelim) and
         (IncludeTrailingPathDelimiter(ADrive^.Path) <> AHome) and
         // Only memory cards and USB drives, not the system mounts
         ((not IsSailfishOS) or StrBegins(ADrive^.Path, '/media/') or
          StrBegins(ADrive^.Path, '/run/media/')) then
      begin
        // Disks of Windows
        if StrBegins(LowerCase(ADrive^.FileSystem), 'ntfs') or SameText(ADrive^.FileSystem, 'fuseblk') then
          ABitmap:= PixMapManager.GetThemeIcon('drive-windows', gIconsSize)
        else
          ABitmap:= PixMapManager.GetDriveIcon(ADrive, gIconsSize, ABackColor);
        Add(ADrive^.DisplayName, ADrive^.Path, pkFolder, ABitmap, True);
      end;
    end;
  end;

  // Well known user directories
  AddUserFolder(rsMobilePlacePictures, 'Pictures');
  AddUserFolder(rsMobilePlaceDownloads, 'Downloads');
  AddUserFolder(rsMobilePlaceDocuments, 'Documents');
  AddUserFolder(rsMobilePlaceMusic, 'Music');
  AddUserFolder(rsMobilePlaceVideos, 'Videos');
  if mbDirectoryExists(AHome + 'android_storage') then
    Add(rsMobilePlaceAndroid, AHome + 'android_storage', pkFolder, CreatePhoneBitmap(gIconsSize), True);

  // File system root
  Add(rsMobilePlaceRoot, PathDelim, pkFolder,
      PixMapManager.GetThemeIcon('drive-harddisk', gIconsSize), True);

  // Computers in the local network
  if gWFXPlugins.FindFirstEnabledByName(SHARES_PLUGIN) >= 0 then
    Add(rsMobilePlaceShares, EmptyStr, pkShares,
        BigIcon('cm_mapnetworkdrive'), False);

  // Servers
  if gWFXPlugins.FindFirstEnabledByName(FTP_PLUGIN) >= 0 then
    Add(rsMobilePlaceNetwork, EmptyStr, pkNetwork,
        BigIcon('mobile-server'), False);

  Add(rsMobileBookmarks, EmptyStr, pkBookmarks,
      BigIcon('mobile-bookmarks'), False);

  // Always the last one
  Add(rsMobilePlaceTrash, EmptyStr, pkTrash,
      PixMapManager.GetThemeIcon('edit-delete', gIconsSize), False);
end;

procedure TTouchFileView.ReloadPlaces;
begin
  if not FPlacesMode then Exit;
  LoadPlaces;
  FHeader.Invalidate;
  FList.UpdateScroll;
end;

procedure TTouchFileView.ShowPlaces;
begin
  ShowPage(ppPlaces);
end;

function TTouchFileView.FindInPage: Boolean;
var
  AName: String;
begin
  Result:= FPlacesMode and (FPage = ppTrash);
  if not Result then Exit;
  AName:= FFilter;
  if not ShowInputQuery(rsMobileFindTitle, rsMobileTrashFind, AName) then Exit;
  FFilter:= Trim(AName);
  ReloadPlaces;
end;

procedure TTouchFileView.ShowPage(APage: TPlacePage);
begin
  // Searching in the network can take long, nobody has to wait for it
  if (IsLoadingFileList and not FileSource.IsClass(TWfxPluginFileSource)) or
     (FPlacesMode and (FPage = APage)) then Exit;
  FPage:= APage;
  FFilter:= EmptyStr;

  // File commands should not find anything to work with
  MarkFiles(False);

  LoadPlaces;
  FPlacesMode:= True;
  // The header stays, its buttons lead back to the folder
  FHeader.Invalidate;

  FUpdatingActiveFile:= True;
  FList.StopKinetic;
  FList.Offset:= 0;
  FUpdatingActiveFile:= False;
  FList.Invalidate;
  MobileStateChanged;
end;

procedure TTouchFileView.HidePlaces;
begin
  if not FPlacesMode then Exit;

  FPlacesMode:= False;
  FHeader.Invalidate;
  ClearPlaces;

  FUpdatingActiveFile:= True;
  FList.StopKinetic;
  FList.Offset:= 0;
  FUpdatingActiveFile:= False;
  FList.Invalidate;

  Notify([fvnVisibleFilePropertiesChanged]);
end;

procedure TTouchFileView.OpenFolder(const APath: String);
var
  AFolder: String;
begin
  AFolder:= IncludeTrailingPathDelimiter(APath);
  HidePlaces;
  // A server or an archive can be shown, the folder is in the phone
  if not TFileSystemFileSource.ClassNameIs(FileSource.ClassName) then
    SetFileSystemPath(Self, AFolder)
  else if AFolder <> CurrentPath then
    CurrentPath:= AFolder;
end;

procedure TTouchFileView.LongPressPlace(AIndex: Integer);
var
  P: TPoint;
begin
  if AIndex > High(FPlaces) then Exit;
  P:= FList.ClientToScreen(Classes.Point(FIconColumn, FList.GetRowRect(AIndex).Bottom));
  with FPlaces[AIndex] do
    case Kind of
      pkTrash: MobileShowTrashMenu(P.X, P.Y);
      pkBookmark: if MobileBookmarkItemMenu(Index, P.X, P.Y) then ReloadPlaces;
      pkTrashed: if MobileTrashItemMenu(FTrash[Index], P.X, P.Y) then ReloadPlaces;
    end;
end;

procedure TTouchFileView.OpenServer(const AName, APath: String);
var
  ASource: IFileSource;
begin
  HidePlaces;
  ASource:= FileSourceManager.Find(TWfxPluginFileSource, 'wfx://' + AName);
  if ASource = nil then
    ASource:= TWfxPluginFileSource.CreateByRootName(AName);
  if Assigned(ASource) then
  begin
    if FileSource.Equals(ASource) then
      CurrentPath:= APath
    else
      AddFileSource(ASource, APath);
  end;
end;

function TTouchFileView.RestoreSaved: Boolean;
begin
  if IsLoadingFileList then Exit(False);
  Result:= True;
  if Length(FSavedServer) > 0 then OpenServer(FSavedServer, FSavedPath);
  if FSavedPage > 0 then ShowPage(TPlacePage(FSavedPage - 1));
  FSavedServer:= EmptyStr;
  FSavedPage:= 0;
end;

procedure TTouchFileView.AddOrigin(AIsSearch: Boolean; APage: TPlacePage;
  const ASearch: IFileSource; const AFile: String);
var
  I: Integer;
begin
  I:= Length(FOrigins);
  SetLength(FOrigins, I + 1);
  with FOrigins[I] do
  begin
    IsSearch:= AIsSearch;
    Page:= APage;
    Search:= ASearch;
    SearchFile:= AFile;
    Source:= FileSource;
    Path:= CurrentPath;
  end;
end;

function TTouchFileView.GoToOrigin: Boolean;
var
  I: Integer;
  AOrigin: TOrigin;
begin
  I:= High(FOrigins);
  Result:= (I >= 0) and FileSource.Equals(FOrigins[I].Source) and (CurrentPath = FOrigins[I].Path);
  if not Result then Exit;
  AOrigin:= FOrigins[I];
  SetLength(FOrigins, I);
  if not AOrigin.IsSearch then
  begin
    ShowPage(AOrigin.Page);
    Exit;
  end;
  for I:= History.Count - 1 downto 0 do
    if History.FileSource[I].Equals(AOrigin.Search) then
    begin
      GoToHistoryIndex(I, History.PathsCount[I] - 1);
      Break;
    end;
  if not FileSource.Equals(AOrigin.Search) then
    AddFileSource(AOrigin.Search, AOrigin.Search.GetRootDir);
  FlatView:= True;
  Reload;
  SetActiveFile(AOrigin.SearchFile);
end;

function TTouchFileView.IsPlugin(const AName: String): Boolean;
begin
  Result:= (FileSourcesCount > 0) and FileSource.IsClass(TWfxPluginFileSource) and
           (FileSource.CurrentAddress = 'wfx://' + AName);
end;

function TTouchFileView.ListInThread: Boolean;
begin
  // The search for computers does not ask anything, unlike the other lists
  // of plugins, and nobody has to wait for it
  Result:= inherited ListInThread or (IsPlugin(SHARES_PLUGIN) and (CurrentPath = PathDelim));
end;

procedure TTouchFileView.ChooseFile(const AFile: TDisplayFile; FolderMode: Boolean);
var
  AName: String;
  ASource: IFileSource;
begin
  if (AFile = nil) or (FileSourcesCount = 0) or IsLoadingFileList then Exit;
  ASource:= FileSource;
  AName:= AFile.FSFile.FullPath;
  inherited ChooseFile(AFile, FolderMode);
  // The arrow up leads back to the found files
  if ASource.IsClass(TSearchResultFileSource) and not ASource.Equals(FileSource) then
  begin
    SetLength(FOrigins, 0);
    AddOrigin(True, ppPlaces, ASource, AName);
  end;
end;

procedure TTouchFileView.RenameExit(Sender: TObject);
begin
  FRenameClosed:= GetTickCount64;
  edtRenameExit(Sender);
end;

function TTouchFileView.RenameJustClosed: Boolean;
begin
  Result:= (FRenameClosed > 0) and (GetTickCount64 - FRenameClosed < 300);
  FRenameClosed:= 0;
end;

procedure TTouchFileView.OpenPlace(AIndex: Integer);
var
  APage: TPlacePage;
  AKind: TPlaceKind;
begin
  if (AIndex < 0) or (AIndex > High(FPlaces)) then Exit;

  APage:= FPage;
  AKind:= FPlaces[AIndex].Kind;
  if AKind in [pkFolder, pkBookmark, pkNetwork, pkShares] then SetLength(FOrigins, 0);

  case FPlaces[AIndex].Kind of
    pkBookmarks:
      ShowPage(ppBookmarks);
    pkTrash:
      ShowPage(ppTrash);
    pkTrashed:
      MobileShowToast(rsMobileTrashHold);
    pkFolder:
      OpenFolder(FPlaces[AIndex].Path);
    pkBookmark:
      OpenFolder(mbExpandFileName(FPlaces[AIndex].Path));
    pkNetwork:
      OpenServer(FTP_PLUGIN, PathDelim);
    pkShares:
      OpenServer(SHARES_PLUGIN, PathDelim);
  end;
  if (AKind in [pkFolder, pkBookmark, pkNetwork, pkShares]) and not FPlacesMode then
    AddOrigin(False, APage, nil, EmptyStr);
end;

procedure TTouchFileView.ChangePathToParent(AllowChangingFileSource: Boolean);
var
  APath: String;
begin
  if FPlacesMode then
  begin
    if FPage <> ppPlaces then ShowPlaces else HidePlaces;
    Exit;
  end;

  if GoToOrigin then Exit;

  // There is a list of places above the root directory and above the servers
  if (TFileSystemFileSource.ClassNameIs(FileSource.ClassName) or
      FileSource.IsClass(TWfxPluginFileSource)) and FileSource.IsPathAtRoot(CurrentPath) then
    ShowPlaces
  else begin
    APath:= CurrentPath;
    inherited ChangePathToParent(AllowChangingFileSource);
    // The server does not answer anymore, back to the list of servers
    if (CurrentPath = APath) and FileSource.IsClass(TWfxPluginFileSource) and
       not FileSource.IsPathAtRoot(APath) then CurrentPath:= PathDelim;
  end;
end;

procedure TTouchFileView.SetNameFont(AFont: TFont);
begin
  // Metrics are calculated before the control is scaled
  AFont.PixelsPerInch:= Screen.PixelsPerInch;
  FontOptionsToFont(gFonts[dcfMain], AFont);
end;

procedure TTouchFileView.SetDetailFont(AFont: TFont);
begin
  AFont.PixelsPerInch:= Screen.PixelsPerInch;
  FontOptionsToFont(gFonts[dcfMain], AFont);
  AFont.Size:= Max(6, (gFonts[dcfMain].Size * 3 + 2) div 4);
end;

function TTouchFileView.GetSeparatorColor: TColor;
begin
  with gColors.FilePanel^ do
    Result:= BlendColor(DimColor(BackColor), ForeColor, 22);
end;

function TTouchFileView.GetDetails(AFile: TDisplayFile): String;
var
  S: String;
  AShowSize: Boolean;
begin
  // Formatted details are cached in the display strings
  if AFile.DisplayStrings.Count > 0 then
    Exit(AFile.DisplayStrings[0]);

  Result:= EmptyStr;

  with AFile.FSFile do
  begin
    if fpSize in AssignedProperties then
    begin
      // Show size of a directory only when it has been calculated
      AShowSize:= not (IsDirectory or IsLinkToDirectory) or (Size > 0);
      if AShowSize then
        Result:= Trim(FormatFileFunction('DC().GETFILESIZE{}', AFile, Self.FileSource));
    end;
    if fpModificationTime in AssignedProperties then
    begin
      S:= Trim(FormatFileFunction('DC().GETFILETIME{}', AFile, Self.FileSource));
      if Length(S) > 0 then
      begin
        if Length(Result) > 0 then Result:= Result + '  ';
        Result:= Result + S;
      end;
    end;
  end;

  AFile.DisplayStrings.Add(Result);
end;

function TTouchFileView.ItemHeight: Integer;
begin
  if FPlacesMode then
    Result:= FListRowHeight
  else
    Result:= FRowHeight;
end;

function TTouchFileView.IndexToRow(AIndex: PtrInt): Integer;
begin
  Result:= AIndex - FFirstIndex;
end;

function TTouchFileView.RowToIndex(ARow: Integer): PtrInt;
begin
  Result:= ARow + FFirstIndex;
end;

procedure TTouchFileView.SetFilesDisplayItems;
var
  I: Integer;
begin
  for I:= 0 to FFiles.Count - 1 do
    FFiles[I].DisplayItem:= Pointer(PtrInt(I));
end;

procedure TTouchFileView.UpdateMetrics;
var
  AFont: TFont;
  ACanvas: TCanvas;
begin
  FMargin:= MobilePx(8);

  ACanvas:= FList.Canvas;
  AFont:= TFont.Create;
  try
    AFont.Assign(ACanvas.Font);

    SetNameFont(ACanvas.Font);
    FNameHeight:= ACanvas.TextHeight('Wg');
    SetDetailFont(ACanvas.Font);
    FDetailHeight:= ACanvas.TextHeight('Wg');

    ACanvas.Font:= AFont;
  finally
    AFont.Free;
  end;

  FRowHeight:= FNameHeight + FDetailHeight + FMargin + FMargin div 2;
  if gShowIcons <> sim_none then
  begin
    FRowHeight:= Max(FRowHeight, gIconsSize + FMargin);
    FIconColumn:= gIconsSize + FMargin * 3;
  end
  else begin
    FIconColumn:= FMargin * 2;
  end;
  FRowHeight:= FRowHeight + gExtraLineSpan;
  FListRowHeight:= FRowHeight;
  UpdateGrid;
end;

procedure TTouchFileView.UpdateGrid;
var
  AWidth: Integer;
begin
  if not FGridMode then
  begin
    FColumns:= 1;
    Exit;
  end;
  // Tiles about as big as on a phone gallery, at least three in a line
  AWidth:= Max(1, FList.ClientWidth);
  FColumns:= Max(3, AWidth div MobilePx(120));
  FTileWidth:= AWidth div FColumns;
  FThumbSize:= Max(16, FTileWidth - FMargin * 3);
  FRowHeight:= FThumbSize + FMargin * 6 + FDetailHeight * 2 + FMargin div 2;
end;

procedure TTouchFileView.SetGridMode(AValue: Boolean);
var
  AIndex: PtrInt;
begin
  if FGridMode = AValue then Exit;
  AIndex:= FActiveIndex;
  FGridMode:= AValue;
  if not FGridMode then ClearThumbnails;
  UpdateMetrics;
  FHeader.UpdateView;
  FList.StopKinetic;
  FList.Offset:= 0;
  FList.UpdateScroll;
  if IsFileIndexInRange(AIndex) then
    FList.MakeVisible(IndexToRow(AIndex));
  FList.Invalidate;
  Notify([fvnVisibleFilePropertiesChanged]);
end;

procedure TTouchFileView.ClearThumbnails;
var
  I: Integer;
begin
  FBitmapList.Clear;
  if Assigned(FFiles) then
    for I:= 0 to FFiles.Count - 1 do FFiles[I].Tag:= -1;
end;

procedure TTouchFileView.ThumbnailsRetrieverOnAbort(AStart: Integer; AList: TFPList);
var
  ADisplayFile: TDisplayFile;
begin
  while AStart < AList.Count do
  begin
    ADisplayFile:= TDisplayFile(AList[AStart]);
    if IsReferenceValid(ADisplayFile) then
      ADisplayFile.Busy:= ADisplayFile.Busy - [bsTag];
    Inc(AStart);
  end;
end;

procedure TTouchFileView.ThumbnailsRetrieverOnUpdate(const UpdatedFile: TDisplayFile; const UserData: Pointer);
var
  OrigDisplayFile: TDisplayFile absolute UserData;
begin
  if not IsReferenceValid(OrigDisplayFile) then Exit;
  OrigDisplayFile.Busy:= OrigDisplayFile.Busy - [bsTag];
  if (UpdatedFile.Tag <> -1) and (OrigDisplayFile.Tag = -1) then
  begin
    OrigDisplayFile.Tag:= UpdatedFile.Tag;
    FList.Invalidate;
  end;
end;

procedure TTouchFileView.EnsureDisplayProperties;
var
  I: Integer;
  AFile: TDisplayFile;
  AVisible: TRange;
  AWorker: TFileViewWorker;
  AFileList: TFVWorkerFileList = nil;
begin
  if FGridMode and not FPlacesMode and not (csDestroying in ComponentState) and
     (GetCurrentWorkType <> fvwtCreate) and not IsEmpty and
     (fspDirectAccess in FileSource.Properties) then
  begin
    // Pictures are made in the background, like in the thumbnails view
    gThumbSize.cx:= FThumbSize;
    gThumbSize.cy:= FThumbSize;
    AVisible:= GetVisibleFilesIndexes;
    try
      for I:= AVisible.First to AVisible.Last do
      begin
        AFile:= FFiles[I];
        if (AFile.Tag < 0) and AFile.FSFile.IsNameValid and (AFile.Busy * [bsTag] = []) and
           not AFile.FSFile.IsDirectory then
        begin
          if not Assigned(AFileList) then AFileList:= TFVWorkerFileList.Create;
          AFileList.AddClone(AFile, AFile);
          AFile.Busy:= AFile.Busy + [bsTag];
        end;
      end;
      if Assigned(AFileList) and (AFileList.Count > 0) then
      begin
        AWorker:= TFileThumbnailsRetriever.Create(FileSource, WorkersThread, FBitmapList,
                    @ThumbnailsRetrieverOnUpdate, @ThumbnailsRetrieverOnAbort,
                    FThumbnailManager, AFileList);
        AddWorker(AWorker, True);
        WorkersThread.QueueFunction(@AWorker.StartParam);
      end;
    finally
      AFileList.Free;
    end;
  end;
  inherited EnsureDisplayProperties;
end;

procedure TTouchFileView.UpdateFreeSpace;
begin
  FFreeSpaceKnown:= False;
  if (FileSourcesCount > 0) and (fspDirectAccess in FileSource.Properties) then
  try
    FFreeSpaceKnown:= FileSource.GetFreeSpace(CurrentPath, FFreeSize, FTotalSize);
  except
    FFreeSpaceKnown:= False;
  end;
end;

procedure TTouchFileView.TapFile(AIndex: PtrInt; AtIcon: Boolean);
var
  AFile: TDisplayFile;
begin
  if IsLoadingFileList or not IsFileIndexInRange(AIndex) then Exit;

  AFile:= FFiles[AIndex];
  SetActiveFile(AIndex, False);

  if AtIcon then
  begin
    // Tap on the icon selects a file
    if IsItemValid(AFile) then
    begin
      InvertFileSelection(AFile, False);
      DoSelectionChanged(AIndex);
    end;
  end
  else if IsTextFile(AFile) then
  begin
    // Text files are opened by the editor of Double Commander
    frmMain.Commands.cm_Edit([]);
  end
  else if FileSource.IsClass(TWfxPluginFileSource) and (CurrentPath <> PathDelim) and
          not (AFile.FSFile.IsDirectory or AFile.FSFile.IsLinkToDirectory) and
          (IsPlugin(FTP_PLUGIN) or IsPlugin(SHARES_PLUGIN)) and
          not FileIsArchive(AFile.FSFile.Name) then
    // The file is downloaded in the background
    MobileOpenRemote(FileSource, AFile.FSFile)
  else begin
{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN) AND NOT DEFINED(HAIKU)}
    // A sound is played at once, without waiting for another application
    if (fspDirectAccess in FileSource.Properties) and not AFile.FSFile.IsDirectory and
       StrBegins(MobileFileType(AFile.FSFile.FullPath), 'audio/') and
       MobilePlay(AFile.FSFile.FullPath) then Exit;
{$ENDIF}
    // Other applications are in the menu of a long press
    ChooseFile(AFile);
  end;
end;

{en
   MPEG transport stream: every packet of 188 bytes starts with $47
}
function IsTransportStream(const AFileName: String): Boolean;
var
  AHandle: THandle;
  ABuffer: array[0..188] of Byte;
begin
  Result:= False;
  AHandle:= mbFileOpen(AFileName, fmOpenRead or fmShareDenyNone);
  if AHandle = feInvalidHandle then Exit;
  try
    Result:= (FileRead(AHandle, ABuffer, SizeOf(ABuffer)) = SizeOf(ABuffer)) and
             (ABuffer[0] = $47) and (ABuffer[188] = $47);
  finally
    FileClose(AHandle);
  end;
end;

function TTouchFileView.IsTextFile(AFile: TDisplayFile): Boolean;
const
  TEXT_EXTENSIONS = ';txt;log;ini;conf;cfg;md;json;xml;csv;tsv;sh;py;pl;pas;pp;inc;lpr;' +
                    'c;h;cpp;hpp;js;ts;css;qml;yml;yaml;toml;desktop;spec;srt;nfo;lua;' +
                    'm3u;m3u8;sql;diff;patch;rst;tex;properties;';
var
  AMime: String;
begin
  Result:= False;
  with AFile.FSFile do
  begin
    if IsDirectory or IsLinkToDirectory then Exit;
    if not (fspDirectAccess in FileSource.Properties) then Exit;
    // The same extension have TypeScript sources and MPEG videos
    if SameText(Extension, 'ts') and IsTransportStream(FullPath) then Exit;
    if Pos(';' + LowerCase(Extension) + ';', TEXT_EXTENSIONS) > 0 then Exit(True);
{$IF DEFINED(UNIX)}
    try
      AMime:= GetFileMimeType(FullPath);
      Result:= StrBegins(AMime, 'text/');
    except
      Result:= False;
    end;
{$ENDIF}
  end;
end;

procedure TTouchFileView.MarkByMask(const AMask: String; AFiles, AFolders: Boolean; AMode: TMarkMode);
var
  I: Integer;
  AFile: TDisplayFile;
  AFolder: Boolean;
begin
  if FPlacesMode or IsLoadingFileList then Exit;
  for I:= 0 to FFiles.Count - 1 do
  begin
    AFile:= FFiles[I];
    if not IsItemValid(AFile) then Continue;
    AFolder:= AFile.FSFile.IsDirectory or AFile.FSFile.IsLinkToDirectory;
    if AFolder and not AFolders then Continue;
    if (not AFolder) and not AFiles then Continue;
    if not MatchesMaskList(AFile.FSFile.Name, AMask, ';,') then Continue;
    case AMode of
      mmSelect:   MarkFile(AFile, True, False);
      mmUnselect: MarkFile(AFile, False, False);
      mmInvert:   InvertFileSelection(AFile, False);
    end;
  end;
  DoSelectionChanged;
end;

procedure TTouchFileView.LongPressFile(AIndex: PtrInt; const APoint: TPoint);
var
  P: TPoint;
  ABackground: Boolean;
begin
  if IsLoadingFileList then Exit;

  ABackground:= not IsFileIndexInRange(AIndex);

  P:= FList.ClientToScreen(APoint);
  // A saved connection is not a file
  if IsPlugin(FTP_PLUGIN) and (CurrentPath = PathDelim) then
  begin
    if ABackground or (Copy(FFiles[AIndex].FSFile.Name, 1, 1) = '<') then Exit;
    SetActiveFile(AIndex, False);
    FShowActive:= True;
    if MobileServerItemMenu(FileSource, FFiles[AIndex].FSFile, P.X, P.Y) then Reload(True);
    FShowActive:= False;
    FList.Invalidate;
    Exit;
  end;

  if not ABackground then
  begin
    SetActiveFile(AIndex, False);
    FShowActive:= True;
  end;

  MobileHookPopupMenus;
  frmMain.Commands.DoContextMenu(Self, P.X, P.Y, ABackground);
end;

procedure TTouchFileView.HeaderClick(AZone: THeaderZone);
begin
  if edtRename.Visible then
  begin
    if FList.CanSetFocus then FList.SetFocus;
    edtRename.Visible:= False;
    FRenameClosed:= 0;
    Exit;
  end;
  if RenameJustClosed then Exit;
  if FList.CanSetFocus then FList.SetFocus;

  if FPlacesMode then
  begin
    case AZone of
      // Back to the folder or to the places
      hzParent:
        ChangePathToParent(True);
      hzHome:
        ShowPlaces;
      hzRefresh:
        begin
          FFilter:= EmptyStr;
          ReloadPlaces;
        end;
    end;
    Exit;
  end;

  case AZone of
    hzPath:
      frmMain.Commands.cm_DirHotList([]);
    hzCount:
      begin
        if IsLoadingFileList then Exit;
        // Select all files or clear the selection
        MarkFiles(FSelectedCount = 0);
      end;
    hzParent:
      ChangePathToParent(True);
    hzHome:
      // Device memory, memory cards and favorites
      ShowPlaces;
    hzRefresh:
      begin
        frmMain.Commands.cm_Refresh([]);
        FHeader.Invalidate;
        FList.Invalidate;
      end;
  end;
end;

procedure TTouchFileView.AfterChangePath;
begin
  FBitmapList.Clear;
  inherited AfterChangePath;

  HidePlaces;

  FShowActive:= False;
  // Left by another way than by the arrow up
  while (Length(FOrigins) > 0) and FileSource.Equals(FOrigins[High(FOrigins)].Source) and
        not StrBegins(CurrentPath, FOrigins[High(FOrigins)].Path) do
    SetLength(FOrigins, High(FOrigins));

  if not IsLoadingFileList then
  begin
    FUpdatingActiveFile:= True;
    FList.StopKinetic;
    FList.Offset:= 0;
    FUpdatingActiveFile:= False;
  end;

  UpdateFreeSpace;
  FHeader.Invalidate;
  MobileStateChanged;
end;

procedure TTouchFileView.FileSourceFileListLoaded;
begin
  inherited FileSourceFileListLoaded;

  FUpdatingActiveFile:= True;
  FList.StopKinetic;
  FList.Offset:= 0;
  FUpdatingActiveFile:= False;
end;

procedure TTouchFileView.DisplayFileListChanged;
var
  ScrollTo: Boolean;
begin
  ScrollTo:= IsActiveFileVisible;

  // Parent directory item is replaced by the header button
  if (FFiles.Count > 0) and (FFiles[0].FSFile.Name = '..') then
    FFirstIndex:= 1
  else begin
    FFirstIndex:= 0;
  end;

  SetFilesDisplayItems;

  if FFiles.Count = 0 then
    FActiveIndex:= InvalidFileIndex
  else begin
    FActiveIndex:= EnsureRange(FActiveIndex, 0, FFiles.Count - 1);
  end;

  FList.UpdateScroll;

  if SetActiveFileNow(RequestedActiveFile, True, FLastTopRowIndex) then
    RequestedActiveFile:= ''
  else
    // Requested file was not found, restore position to last active file.
    SetActiveFileNow(LastActiveFile, ScrollTo, FLastTopRowIndex);

  Notify([fvnVisibleFilePropertiesChanged]);

  inherited DisplayFileListChanged;

  UpdateFreeSpace;
  FHeader.Invalidate;
end;

procedure TTouchFileView.DoFileUpdated(AFile: TDisplayFile; UpdatedProperties: TFilePropertiesTypes);
begin
  // Details should be formatted again
  AFile.DisplayStrings.Clear;
  inherited DoFileUpdated(AFile, UpdatedProperties);
end;

procedure TTouchFileView.MoveActiveFile(ADelta: Integer);
var
  AIndex: PtrInt;
begin
  if FPlacesMode or (FList.RowCount = 0) then Exit;
  AIndex:= EnsureRange(Max(FActiveIndex, FFirstIndex - 1) + ADelta,
                       FFirstIndex, FFiles.Count - 1);
  SetActiveFile(AIndex, True);
end;

procedure TTouchFileView.DoHandleKeyDown(var Key: Word; Shift: TShiftState);
var
  AFile: TDisplayFile;
  APage: Integer;
begin
  APage:= Max(1, FList.ClientHeight div Max(1, FRowHeight) - 1);
  if Key in [VK_UP, VK_DOWN, VK_PRIOR, VK_NEXT, VK_HOME, VK_END] then FShowActive:= True;

  case Key of
    VK_UP:
      begin
        MoveActiveFile(-1);
        Key:= 0;
      end;
    VK_DOWN:
      begin
        MoveActiveFile(1);
        Key:= 0;
      end;
    VK_PRIOR:
      begin
        MoveActiveFile(-APage);
        Key:= 0;
      end;
    VK_NEXT:
      begin
        MoveActiveFile(APage);
        Key:= 0;
      end;
    VK_HOME:
      begin
        MoveActiveFile(-MaxInt div 2);
        Key:= 0;
      end;
    VK_END:
      begin
        MoveActiveFile(MaxInt div 2);
        Key:= 0;
      end;
    VK_INSERT:
      begin
        AFile:= GetActiveDisplayFile;
        if IsItemValid(AFile) then
        begin
          InvertFileSelection(AFile, False);
          DoSelectionChanged(FActiveIndex);
        end;
        MoveActiveFile(1);
        Key:= 0;
      end;
    VK_SPACE:
      if Shift * KeyModifiersShortcut = [] then
      begin
        AFile:= GetActiveDisplayFile;
        if IsItemValid(AFile) then
        begin
          if (AFile.FSFile.IsDirectory or AFile.FSFile.IsLinkToDirectory) and
             not AFile.Selected then
          begin
            CalculateSpace(AFile);
          end;
          InvertFileSelection(AFile, False);
          DoSelectionChanged(FActiveIndex);
        end;
        if gSpaceMovesDown then MoveActiveFile(1);
        Key:= 0;
      end;
  end;

  inherited DoHandleKeyDown(Key, Shift);
end;

procedure TTouchFileView.DoUpdateView;
var
  I: Integer;
begin
  inherited DoUpdateView;

  // Size and date format could be changed
  if Assigned(FFiles) then
    for I:= 0 to FFiles.Count - 1 do FFiles[I].DisplayStrings.Clear;

  // The header of this view shows all the information
  pnlHeader.Visible:= False;
  pnlFooter.Visible:= False;

  UpdateMetrics;
  LoadIcons;
  if FPlacesMode then LoadPlaces;
  FHeader.UpdateView;
  FList.UpdateScroll;

  Notify([fvnVisibleFilePropertiesChanged]);
end;

function TTouchFileView.GetActiveFileIndex: PtrInt;
begin
  if (not FPlacesMode) and Assigned(FFiles) and InRange(FActiveIndex, 0, FFiles.Count - 1) then
    Result:= FActiveIndex
  else
    Result:= InvalidFileIndex;
end;

function TTouchFileView.GetFileIndexFromCursor(X, Y: Integer; out AtFileList: Boolean): PtrInt;
var
  ARow: Integer;
begin
  AtFileList:= True;
  ARow:= FList.GetRowAt(X, Y);
  if (ARow < 0) or FPlacesMode then
    Result:= InvalidFileIndex
  else
    Result:= RowToIndex(ARow);
end;

function TTouchFileView.GetFileRect(FileIndex: PtrInt): TRect;
begin
  Result:= FList.GetRowRect(IndexToRow(FileIndex));
end;

function TTouchFileView.GetIconRect(FileIndex: PtrInt): TRect;
begin
  Result:= GetFileRect(FileIndex);
  if FGridMode then
  begin
    Result.Left:= Result.Left + (Result.Width - FThumbSize) div 2;
    Result.Top:= Result.Top + FMargin * 3 div 2;
    Result.Right:= Result.Left + FThumbSize;
    Result.Bottom:= Result.Top + FThumbSize;
    Exit;
  end;
  Result.Left:= Result.Left + (FIconColumn - gIconsSize) div 2;
  Result.Top:= Result.Top + (FRowHeight - gIconsSize) div 2;
  Result.Right:= Result.Left + gIconsSize;
  Result.Bottom:= Result.Top + gIconsSize;
end;

function TTouchFileView.GetVisibleFilesIndexes: TRange;
begin
  if FPlacesMode or (FRowHeight <= 0) or (FList.RowCount = 0) or (csLoading in ComponentState) then
  begin
    Result.First:= 0;
    Result.Last:= -1;
  end
  else begin
    Result.First:= RowToIndex((FList.Offset div FRowHeight) * FList.GetColumns);
    Result.Last:= RowToIndex(((FList.Offset + FList.ClientHeight - 1) div FRowHeight + 1) * FList.GetColumns - 1);
    if Result.Last >= FFiles.Count then Result.Last:= FFiles.Count - 1;
    if Result.First > Result.Last then Result.First:= Result.Last;
  end;
end;

procedure TTouchFileView.MouseScrollTimer(Sender: TObject);
begin
  // Scrolling is fully handled by the list itself
end;

procedure TTouchFileView.RedrawFile(FileIndex: PtrInt);
begin
  FList.Invalidate;
end;

procedure TTouchFileView.RedrawFile(DisplayFile: TDisplayFile);
begin
  FList.Invalidate;
end;

procedure TTouchFileView.RedrawFiles;
begin
  FList.Invalidate;
end;

procedure TTouchFileView.SetActiveFile(FileIndex: PtrInt; ScrollTo: Boolean; aLastTopRowIndex: PtrInt);
begin
  if not IsFileIndexInRange(FileIndex) then Exit;

  FActiveIndex:= FileIndex;

  if ScrollTo then
  begin
    if aLastTopRowIndex <> -1 then
      FList.Offset:= aLastTopRowIndex * FRowHeight;
    FList.MakeVisible(IndexToRow(FileIndex));
  end;

  FList.Invalidate;

  DoFileIndexChanged(FileIndex, FList.Offset div Max(1, FRowHeight));
end;

procedure TTouchFileView.ShowRenameFileEdit(var aFile: TFile; const withExt: Boolean);
begin
  if aFile.Name = EmptyStr then Exit;

  if not edtRename.Visible then
  begin
    SetNameFont(edtRename.Font);
    FList.StopKinetic;
    FList.MakeVisible(IndexToRow(FActiveIndex));
    UpdateRenameFileEditPosition(withExt);
  end;

  inherited ShowRenameFileEdit(aFile, withExt);
end;

procedure TTouchFileView.UpdateRenameFileEditPosition(const withExt: Boolean);
var
  ARect: TRect;
begin
  inherited UpdateRenameFileEditPosition(withExt);

  ARect:= GetFileRect(FActiveIndex);
  ARect.Left:= FIconColumn - MobilePx(2);
  ARect.Right:= ARect.Right - FMargin;
  ARect.Bottom:= ARect.Top + FNameHeight + FMargin;

  edtRename.SetBounds(ARect.Left, ARect.Top, ARect.Width, ARect.Height);
end;

procedure TTouchFileView.UpdateInfoPanel;
var
  I: Integer;
begin
  inherited UpdateInfoPanel;

  FTotalCount:= 0;
  if Assigned(FFiles) then
  begin
    for I:= 0 to FFiles.Count - 1 do
    begin
      if FFiles[I].FSFile.Name <> '..' then Inc(FTotalCount);
    end;
  end;

  if Assigned(FHeader) then FHeader.Invalidate;
end;

function TTouchFileView.Clone(NewParent: TWinControl): TTouchFileView;
begin
  Result:= TTouchFileView.Create(NewParent, Self);
  Result.GridMode:= FGridMode;
end;

procedure TTouchFileView.LoadConfiguration(AConfig: TXmlConfig; ANode: TXmlNode);
begin
  inherited LoadConfiguration(AConfig, ANode);
  FGridMode:= AConfig.GetAttr(ANode, 'Grid', False);
  FSavedPage:= EnsureRange(AConfig.GetAttr(ANode, 'Page', 0), 0, Ord(High(TPlacePage)) + 1);
  FSavedServer:= AConfig.GetAttr(ANode, 'Server', EmptyStr);
  FSavedPath:= AConfig.GetAttr(ANode, 'ServerPath', String(PathDelim));
  UpdateMetrics;
end;

procedure TTouchFileView.SaveConfiguration(AConfig: TXmlConfig; ANode: TXmlNode; ASaveHistory: Boolean);
begin
  inherited SaveConfiguration(AConfig, ANode, ASaveHistory);

  AConfig.SetAttr(ANode, 'Type', 'touch');
  AConfig.SetAttr(ANode, 'Grid', FGridMode);
  if FPlacesMode then
    AConfig.SetAttr(ANode, 'Page', Ord(FPage) + 1)
  else if FSavedPage > 0 then
    AConfig.SetAttr(ANode, 'Page', FSavedPage);
  // Sources of plugins are not in the history
  if FileSource.IsClass(TWfxPluginFileSource) then
  begin
    AConfig.SetAttr(ANode, 'Server', StringReplace(FileSource.CurrentAddress, 'wfx://', '', []));
    AConfig.SetAttr(ANode, 'ServerPath', CurrentPath);
  end
  else if Length(FSavedServer) > 0 then
  begin
    AConfig.SetAttr(ANode, 'Server', FSavedServer);
    AConfig.SetAttr(ANode, 'ServerPath', FSavedPath);
  end;
end;

procedure TTouchFileView.UpdateColor;
begin
  inherited UpdateColor;
  if Assigned(FHeader) then FHeader.Invalidate;
end;

finalization
  EmblemCache.Free;

end.
