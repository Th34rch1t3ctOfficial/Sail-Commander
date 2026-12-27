{
   Sail Commander
   -------------------------------------------------------------------------
   Renaming of many files, synchronizing of folders and copying of file
   names made for a phone

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
}

unit uMobileTools;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, Forms, Graphics, ExtCtrls, LCLType, Types, uFile, uFileView;

const
  ID_BACK = 1;
  ID_CANCEL = 2;
  ID_OK = 3;
  ID_USER = 10;
  // Rows of the list
  ID_ROW = 1000000;
  ID_ROW_BUTTON = 2000000;

type

  { TToolView }

  {en
     Page drawn at once, every part which reacts to a finger
     is registered when it is drawn
  }
  TToolView = class(TCustomControl)
  protected
    FHits: array of record
      Rect: TRect;
      Id: Integer;
    end;
    FPressed: Integer;
    FDown, FDragging: Boolean;
    FDownPoint: TPoint;
    FDownOffset, FLastY, FSpeed: Integer;
    // Scrolled part of the page
    FTop, FBottom, FContent, FOffset: Integer;
    FMoveTimer: TTimer;
    procedure MoveTimer(Sender: TObject);
    procedure SetOffset(AValue: Integer);
    function HitAt(X, Y: Integer): Integer;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
    procedure DoClick(Data: PtrInt);
  protected
    Back, Ink, Dim, Line, Field, Face, Accent: TColor;
    FBig, FSmall: Integer;
    procedure SetFont(ABig, ABold: Boolean; AColor: TColor);
    procedure AddHit(const ARect: TRect; AId: Integer);
    procedure Box(const ARect: TRect; AFill, ABorder: TColor);
    procedure TextAt(X, Y, AWidth: Integer; const S: String);
    procedure TextCenter(const ARect: TRect; const S: String);
    procedure Icon(X, Y, ASize: Integer; ABitmap: TBitmap);
    procedure Button(const ARect: TRect; const S: String; AId: Integer; AActive: Boolean);
    procedure Header(const ACaption, AIcon: String);
    procedure Footer(const ACaption: String; AEnabled: Boolean);
    function HeaderHeight: Integer;
    function FooterHeight: Integer;
    {en
       Draws the scrolled part first, the rest is drawn over it
    }
    procedure Draw; virtual; abstract;
    procedure Click(AId: Integer); virtual; abstract; reintroduce;
  public
    constructor Create(AOwner: TComponent); override;
  end;

  { TMobileToolForm }

  TMobileToolForm = class(TForm)
  public
    constructor CreateTool;
    procedure AutoAdjustLayout(AMode: TLayoutAdjustmentPolicy; const AFromPPI, AToPPI,
      AOldFormWidth, ANewFormWidth: Integer); override;
  end;

{en
   Shows the page for renaming of the files, @false when it is not possible
}
procedure MobileMultiRename(AView: TFileView; AFiles: TFiles);
{en
   Shows the page for synchronizing of the folders in both panels
}
procedure MobileSyncDirs(ALeft, ARight: TFileView);
{en
   Asks what to copy and puts it to the clipboard
}
procedure MobileCopyNames(AView: TFileView);

implementation

uses
  LCLIntf, StdCtrls, Math, LazUTF8, Clipbrd, BaseUnix,
  DCOSUtils, DCStrUtils, DCClassesUtf8, uMobile, uMobileUI, uGlobs, uLng, uPixMapManager, uGraphics,
  uDCUtils, uFileProperty, uFileSource, uFileSystemFileSource, uFileSourceOperation, uFileSourceCopyOperation,
  uFileSourceOperationOptions, DCBasicTypes, DCDateTimeUtils, uFileSystemDeleteOperation, uOperationsManager, uShowMsg, uTypes, uFileProcs, fMain;

type
  TLetterCase = (lcKeep, lcLower, lcUpper, lcFirst);

  { TRenameView }

  TRenameView = class(TToolView)
  private
    FFiles: TFiles;
    FNames: TStringList;     // New names
    FIcons: array of PtrInt;
    FErrors: Boolean;
    FChanged: Integer;
    FCase: TLetterCase;
    FName, FFind, FReplace: TEdit;
    procedure EditChange(Sender: TObject);
    procedure NameKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure Place;
    procedure UpdateNames;
    function Rename: Boolean;
  protected
    procedure Draw; override;
    procedure Click(AId: Integer); override;
    procedure Resize; override;
  public
    constructor CreateTool(AForm: TMobileToolForm; AFiles: TFiles);
    destructor Destroy; override;
  end;

  TSyncAction = (saSame, saRight, saLeft, saAsk, saSkip, saDeleteLeft, saDeleteRight);
  TSyncMode = (smRight, smLeft, smBoth);

  TSyncItem = class
    Name: String;            // With the path below the compared folder
    Folder: Boolean;
    LeftThere, RightThere: Boolean;
    LeftSize, RightSize: Int64;
    LeftTime, RightTime: Int64;
    Different: Boolean;
    Icon: PtrInt;
    Start, Action: TSyncAction;
  end;

  { TCompareThread }

  TCompareThread = class(TThread)
  private
    FLeft, FRight: String;
    FDeep, FContents, FDelete: Boolean;
    FMode: TSyncMode;
    FItems: TFPList;
    function Same(const ALeft, ARight: String): Boolean;
    procedure Compare(const AFolder: String);
    function Choose(AItem: TSyncItem): TSyncAction;
  protected
    procedure Execute; override;
  end;

  { TSyncView }

  TSyncView = class(TToolView)
  private
    FLeft, FRight: String;
    FMode: TSyncMode;
    FDeep, FContents, FDelete: Boolean;
    FItems: TFPList;
    FShown: array of TSyncItem;
    // Shown items: -1 = all the different ones
    FFilter: Integer;
    FThread: TCompareThread;
    FThreadTimer: TTimer;
    FResults: Boolean;
    procedure ThreadTimer(Sender: TObject);
    procedure ClearItems;
    procedure UpdateShown;
    function Count(AAction: Integer): Integer;
    procedure DrawSetup;
    procedure DrawResults;
    procedure Toggle(AItem: TSyncItem);
    function Describe(AItem: TSyncItem): String;
    procedure Synchronize;
  protected
    procedure Draw; override;
    procedure Click(AId: Integer); override;
  public
    constructor CreateTool(AForm: TMobileToolForm; const ALeft, ARight: String);
    destructor Destroy; override;
  end;

const
  CLR_RIGHT = TColor($66CC77);
  CLR_LEFT = TColor($FFA95A);
  CLR_ASK = TColor($3AA8FF);
  CLR_BAD = TColor($5050F0);

function RGBDark(AColor: TColor): Boolean;
begin
  AColor:= ColorToRGB(AColor);
  Result:= Red(AColor) + Green(AColor) + Blue(AColor) < 384;
end;

{en
   Bright signs are not seen well on a white page
}
function SignColor(AColor, ABack: TColor): TColor;
begin
  if RGBDark(ABack) then
    Result:= AColor
  else
    Result:= BlendColor(AColor, clBlack, 35);
end;

function FrameX: Integer; inline;
begin
  Result:= MobilePx(8);
end;

function FrameY: Integer; inline;
begin
  Result:= MobilePx(5);
end;

{ TMobileToolForm }

constructor TMobileToolForm.CreateTool;
begin
  inherited CreateNew(Application);
  Caption:= EmptyStr;
end;

procedure TMobileToolForm.AutoAdjustLayout(AMode: TLayoutAdjustmentPolicy; const AFromPPI, AToPPI,
  AOldFormWidth, ANewFormWidth: Integer);
begin
  // The sizes are computed for the screen already
end;

{ TToolView }

constructor TToolView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle:= ControlStyle + [csOpaque];
  DoubleBuffered:= True;
  Align:= alClient;
  FMoveTimer:= TTimer.Create(Self);
  FMoveTimer.Enabled:= False;
  FMoveTimer.Interval:= 15;
  FMoveTimer.OnTimer:= @MoveTimer;

  Back:= ColorToRGB(gColors.FilePanel^.BackColor);
  Ink:= ColorToRGB(gColors.FilePanel^.ForeColor);
  Dim:= BlendColor(Back, Ink, 65);
  Line:= BlendColor(Back, Ink, 22);
  Face:= BlendColor(Back, Ink, 12);
  Field:= BlendColor(Back, Ink, 4);
  Accent:= RGBToColor(46, 111, 208);

  FContent:= 0;
  Canvas.Font.PixelsPerInch:= Screen.PixelsPerInch;
  FontOptionsToFont(gFonts[dcfMain], Canvas.Font);
  FBig:= Canvas.Font.Size;
  FSmall:= Max(6, (FBig * 3 + 2) div 4);
end;

procedure TToolView.SetFont(ABig, ABold: Boolean; AColor: TColor);
begin
  Canvas.Font.PixelsPerInch:= Screen.PixelsPerInch;
  FontOptionsToFont(gFonts[dcfMain], Canvas.Font);
  if ABig then
    Canvas.Font.Size:= FBig
  else
    Canvas.Font.Size:= FSmall;
  if ABold then
    Canvas.Font.Style:= [fsBold]
  else
    Canvas.Font.Style:= [];
  Canvas.Font.Color:= AColor;
end;

procedure TToolView.AddHit(const ARect: TRect; AId: Integer);
begin
  SetLength(FHits, Length(FHits) + 1);
  FHits[High(FHits)].Rect:= ARect;
  FHits[High(FHits)].Id:= AId;
end;

function TToolView.HitAt(X, Y: Integer): Integer;
var
  I: Integer;
begin
  // What was drawn later is above
  for I:= High(FHits) downto 0 do
    if PtInRect(FHits[I].Rect, Classes.Point(X, Y)) then
    begin
      if (FHits[I].Id >= ID_ROW) and ((Y < FTop) or (Y >= FBottom)) then Continue;
      Exit(FHits[I].Id);
    end;
  Result:= 0;
end;

procedure TToolView.Box(const ARect: TRect; AFill, ABorder: TColor);
begin
  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= AFill;
  Canvas.Pen.Style:= psSolid;
  Canvas.Pen.Width:= Max(1, MobilePx(1));
  Canvas.Pen.Color:= ABorder;
  Canvas.RoundRect(ARect, MobilePx(6), MobilePx(6));
end;

procedure TToolView.TextAt(X, Y, AWidth: Integer; const S: String);
var
  T: String;
begin
  T:= S;
  if Canvas.TextWidth(T) > AWidth then
  begin
    // The end of a name says more than its middle
    while (UTF8Length(T) > 3) and (Canvas.TextWidth(T + '…') > AWidth) do
      UTF8Delete(T, UTF8Length(T) div 2, 1);
    UTF8Insert('…', T, UTF8Length(T) div 2 + 1);
  end;
  Canvas.Brush.Style:= bsClear;
  Canvas.TextOut(X, Y, T);
end;

procedure TToolView.TextCenter(const ARect: TRect; const S: String);
var
  W: Integer;
begin
  W:= Min(Canvas.TextWidth(S), ARect.Width - MobilePx(4));
  TextAt((ARect.Left + ARect.Right - W) div 2,
         (ARect.Top + ARect.Bottom - Canvas.TextHeight('Wg')) div 2, W + 1, S);
end;

procedure TToolView.Icon(X, Y, ASize: Integer; ABitmap: TBitmap);
begin
  if ABitmap = nil then Exit;
  Canvas.Draw(X + (ASize - ABitmap.Width) div 2, Y + (ASize - ABitmap.Height) div 2, ABitmap);
end;

procedure TToolView.Button(const ARect: TRect; const S: String; AId: Integer; AActive: Boolean);
var
  AFill: TColor;
begin
  if AActive then AFill:= Accent else AFill:= Face;
  if FPressed = AId then AFill:= BlendColor(AFill, Ink, 20);
  Box(ARect, AFill, AFill);
  if AActive then Canvas.Font.Color:= clWhite;
  // Long translations are smaller, never cut
  while (Canvas.TextWidth(S) > ARect.Width - MobilePx(6)) and (Canvas.Font.Size > 6) do
    Canvas.Font.Size:= Canvas.Font.Size - 1;
  TextCenter(ARect, S);
  AddHit(ARect, AId);
end;

function TToolView.HeaderHeight: Integer;
begin
  Result:= MobilePx(48);
end;

function TToolView.FooterHeight: Integer;
begin
  Result:= MobilePx(64);
end;

procedure TToolView.Header(const ACaption, AIcon: String);
var
  R: TRect;
  ABitmap: TBitmap;
  X, H, ASize: Integer;
begin
  R:= Classes.Rect(0, 0, ClientWidth, HeaderHeight);
  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= Face;
  Canvas.FillRect(R);
  if FPressed = ID_BACK then
  begin
    Canvas.Brush.Color:= BlendColor(Face, Ink, 18);
    Canvas.FillRect(0, 0, MobilePx(48), R.Bottom);
  end;
  H:= MobilePx(6);
  Canvas.Pen.Color:= Ink;
  Canvas.Pen.Width:= Max(2, MobilePx(5) div 2);
  X:= MobilePx(20);
  Canvas.Polyline([Classes.Point(X + H, R.Bottom div 2 - H), Classes.Point(X, R.Bottom div 2),
                   Classes.Point(X + H, R.Bottom div 2 + H)]);
  Canvas.Pen.Width:= 1;
  SetFont(True, True, Ink);
  ASize:= gToolBarIconSize;
  X:= Max(MobilePx(48), (ClientWidth - Canvas.TextWidth(ACaption) - ASize - MobilePx(10)) div 2);
  ABitmap:= PixMapManager.GetThemeIcon(AIcon, ASize);
  Icon(X, (R.Bottom - ASize) div 2, ASize, ABitmap);
  ABitmap.Free;
  Inc(X, ASize + MobilePx(10));
  TextAt(X, (R.Bottom - Canvas.TextHeight('Wg')) div 2, ClientWidth - X - MobilePx(4), ACaption);
  AddHit(Classes.Rect(0, 0, MobilePx(64), R.Bottom), ID_BACK);
end;

procedure TToolView.Footer(const ACaption: String; AEnabled: Boolean);

  procedure DrawButton(const ARect: TRect; const S, ASign: String; ASignColor: TColor; AId: Integer; AFill: TColor);
  var
    X, Y, W, D: Integer;
  begin
    if FPressed = AId then AFill:= BlendColor(AFill, Ink, 18);
    Box(ARect, AFill, Line);
    if RGBDark(AFill) then SetFont(True, True, clWhite) else SetFont(True, True, clBlack);
    D:= MobilePx(12);
    while (Canvas.TextWidth(S) > ARect.Width - D * 3) and (Canvas.Font.Size > 6) do
      Canvas.Font.Size:= Canvas.Font.Size - 1;
    W:= Canvas.TextWidth(S);
    X:= (ARect.Left + ARect.Right - W - D * 2) div 2;
    Y:= (ARect.Top + ARect.Bottom) div 2;
    TextAt(X + D * 2, Y - Canvas.TextHeight('Wg') div 2, W + 1, S);
    Canvas.Pen.Color:= ASignColor;
    Canvas.Pen.Width:= Max(2, MobilePx(5) div 2);
    if ASign = 'x' then
    begin
      Canvas.Line(X, Y - D div 2, X + D, Y + D div 2);
      Canvas.Line(X, Y + D div 2, X + D, Y - D div 2);
    end
    else
      Canvas.Polyline([Classes.Point(X, Y), Classes.Point(X + D div 3, Y + D div 2),
                       Classes.Point(X + D, Y - D div 2)]);
    Canvas.Pen.Width:= 1;
  end;

var
  R: TRect;
  M, W: Integer;
begin
  M:= MobilePx(12);
  R:= Classes.Rect(0, ClientHeight - FooterHeight, ClientWidth, ClientHeight);
  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= Back;
  Canvas.FillRect(R);
  Canvas.Pen.Width:= Max(1, MobilePx(1));
  Canvas.Pen.Color:= Line;
  Canvas.Line(0, R.Top, R.Right, R.Top);
  W:= (ClientWidth - M * 3) div 2;
  DrawButton(Classes.Rect(M, R.Top + M, M + W, R.Bottom - M), StringReplace(rsDlgButtonCancel, '&', '', []), 'x', CLR_BAD, ID_CANCEL, Face);
  AddHit(Classes.Rect(0, R.Top, ClientWidth div 2, R.Bottom), ID_CANCEL);
  if AEnabled then
  begin
    DrawButton(Classes.Rect(M * 2 + W, R.Top + M, ClientWidth - M, R.Bottom - M), ACaption, 'v', CLR_RIGHT, ID_OK,
         BlendColor(Face, Accent, 35));
    AddHit(Classes.Rect(ClientWidth div 2, R.Top, ClientWidth, R.Bottom), ID_OK);
  end
  else
    DrawButton(Classes.Rect(M * 2 + W, R.Top + M, ClientWidth - M, R.Bottom - M), ACaption, 'v', Dim, -1, Back);
end;

procedure TToolView.Paint;
var
  H: Integer;
begin
  SetLength(FHits, 0);
  Canvas.AntialiasingMode:= amOn;
  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= Back;
  Canvas.FillRect(ClientRect);
  Draw;
  // The place in a long list
  if FContent > FBottom - FTop then
  begin
    H:= Max(MobilePx(24), Int64(FBottom - FTop) * (FBottom - FTop) div FContent);
    Canvas.Brush.Style:= bsSolid;
    Canvas.Brush.Color:= BlendColor(Back, Ink, 40);
    H:= Max(1, H);
    Canvas.FillRect(ClientWidth - MobilePx(3),
      FTop + Int64(FBottom - FTop - H) * FOffset div (FContent - FBottom + FTop), ClientWidth,
      FTop + Int64(FBottom - FTop - H) * FOffset div (FContent - FBottom + FTop) + H);
  end;
end;

procedure TToolView.SetOffset(AValue: Integer);
begin
  AValue:= EnsureRange(AValue, 0, Max(0, FContent - (FBottom - FTop)));
  if AValue = FOffset then
    FMoveTimer.Enabled:= False
  else begin
    FOffset:= AValue;
    Invalidate;
  end;
end;

procedure TToolView.MoveTimer(Sender: TObject);
begin
  FSpeed:= (FSpeed * 95) div 100;
  if Abs(FSpeed) < 1 then
    FMoveTimer.Enabled:= False
  else
    SetOffset(FOffset - FSpeed);
end;

procedure TToolView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  FDown:= True;
  // A tap stops the moving list
  FDragging:= FMoveTimer.Enabled;
  FMoveTimer.Enabled:= False;
  FSpeed:= 0;
  FDownPoint:= Classes.Point(X, Y);
  FLastY:= Y;
  FDownOffset:= FOffset;
  FPressed:= HitAt(X, Y);
  Invalidate;
end;

procedure TToolView.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseMove(Shift, X, Y);
  if not FDown then Exit;
  if not FDragging and (Abs(Y - FDownPoint.Y) > MobilePx(8)) then
  begin
    FDragging:= True;
    FPressed:= 0;
    Invalidate;
  end;
  if FDragging and (FDownPoint.Y >= FTop) and (FDownPoint.Y < FBottom) then
  begin
    FSpeed:= (FSpeed + (Y - FLastY)) div 2;
    FLastY:= Y;
    SetOffset(FDownOffset - (Y - FDownPoint.Y));
  end;
end;

procedure TToolView.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  AId: Integer;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if (Button <> mbLeft) or not FDown then Exit;
  FDown:= False;
  AId:= FPressed;
  FPressed:= 0;
  Invalidate;
  if FDragging then
    FMoveTimer.Enabled:= Abs(FSpeed) > 1
  else if (AId > 0) and (AId = HitAt(X, Y)) then
    // The page can be closed by it, so not from its own event
    Application.QueueAsyncCall(@DoClick, AId);
end;

procedure TToolView.DoClick(Data: PtrInt);
begin
  if (Data = ID_BACK) or (Data = ID_OK) then
    // The edits can be left with the keyboard still opened
    if TForm(Owner).CanFocus then TForm(Owner).ActiveControl:= nil;
  Click(Data);
end;

function TToolView.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  SetOffset(FOffset - WheelDelta);
  Result:= True;
end;

{ TRenameView }

constructor TRenameView.CreateTool(AForm: TMobileToolForm; AFiles: TFiles);

  function NewEdit(const AText: String): TEdit;
  begin
    Result:= TEdit.Create(Self);
    Result.Font.PixelsPerInch:= Screen.PixelsPerInch;
    Result.Font.Size:= FBig;
    Result.Text:= AText;
    Result.AutoSize:= False;
    // The frame is drawn by the page. The keyboard is opened by a tap only,
    // it would hide the names
    Result.BorderStyle:= bsNone;
    Result.TabStop:= False;
    Result.OnChange:= @EditChange;
    Result.Parent:= Self;
  end;

var
  I: Integer;
begin
  inherited Create(AForm);
  Parent:= AForm;
  FFiles:= AFiles;
  FNames:= TStringList.Create;
  SetLength(FIcons, FFiles.Count);
  for I:= 0 to High(FIcons) do
    FIcons[I]:= PixMapManager.GetIconByFile(FFiles[I], True, True, sim_all_and_exe);
  FName:= NewEdit('[' + rsMobileRenameOriginal + ']');
  FName.OnKeyDown:= @NameKeyDown;
  FFind:= NewEdit(EmptyStr);
  FFind.TextHint:= rsMobileRenameNothing;
  FReplace:= NewEdit(EmptyStr);
  FReplace.TextHint:= rsMobileRenameNothing;
  UpdateNames;
  Place;
end;

destructor TRenameView.Destroy;
begin
  FNames.Free;
  inherited Destroy;
end;

procedure TRenameView.EditChange(Sender: TObject);
begin
  if FReplace = nil then Exit;
  UpdateNames;
  Invalidate;
end;

procedure TRenameView.NameKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  S: String;
  I, J: Integer;
begin
  // [Date] is deleted at once
  if (Key <> VK_BACK) or (FName.SelLength > 0) then Exit;
  S:= FName.Text;
  I:= FName.SelStart;
  if (I = 0) or (UTF8Copy(S, I, 1) <> ']') then Exit;
  J:= I;
  while (J > 1) and (UTF8Copy(S, J, 1) <> '[') do Dec(J);
  if UTF8Copy(S, J, 1) <> '[' then Exit;
  UTF8Delete(S, J, I - J + 1);
  FName.Text:= S;
  FName.SelStart:= J - 1;
  Key:= 0;
end;

procedure TRenameView.Resize;
begin
  inherited Resize;
  if Assigned(FReplace) then Place;
end;

procedure TRenameView.Place;

  procedure SetEdit(AEdit: TEdit; X, Y, W, H: Integer);
  begin
    AEdit.SetBounds(X + FrameX, Y + FrameY, W - FrameX * 2, H - FrameY * 2);
  end;

var
  M, W, Y, H, L: Integer;
begin
  M:= MobilePx(12);
  H:= MobilePx(42);
  L:= MobilePx(26);
  W:= (ClientWidth - M * 3) div 2;
  Y:= HeaderHeight + L;
  SetEdit(FName, M, Y, ClientWidth - M * 2, H);
  // Buttons are between them
  Inc(Y, H + MobilePx(8) + MobilePx(36) + L);
  SetEdit(FFind, M, Y, W, H);
  SetEdit(FReplace, M * 2 + W, Y, W, H);
end;

procedure TRenameView.UpdateNames;

  function FirstUpper(const S: String): String;
  begin
    Result:= UTF8UpperCase(UTF8Copy(S, 1, 1)) + UTF8LowerCase(UTF8Copy(S, 2, MaxInt));
  end;

var
  I, ADigits: Integer;
  S, AOld, AExt: String;
  ATime: TDateTime;
  AUsed: TStringListEx;
begin
  FNames.Clear;
  FErrors:= False;
  FChanged:= 0;
  ADigits:= Max(3, Length(IntToStr(FFiles.Count)));
  AUsed:= TStringListEx.Create;
  try
    AUsed.CaseSensitive:= True;
    AUsed.Sorted:= True;
    for I:= 0 to FFiles.Count - 1 do
    begin
      if FFiles[I].IsDirectory or FFiles[I].IsLinkToDirectory then
      begin
        AOld:= FFiles[I].Name;
        AExt:= EmptyStr;
      end
      else begin
        AOld:= FFiles[I].NameNoExt;
        AExt:= Copy(FFiles[I].Name, Length(AOld) + 1, MaxInt);
      end;
      if Length(FFind.Text) > 0 then
        AOld:= StringReplace(AOld, FFind.Text, FReplace.Text, [rfReplaceAll]);
      ATime:= FFiles[I].ModificationTime;
      S:= FName.Text;
      S:= StringReplace(S, '[' + rsMobileRenameNumber + ']', Format('%.*d', [ADigits, I + 1]), [rfReplaceAll]);
      S:= StringReplace(S, '[' + rsMobileRenameDate + ']', FormatDateTime('yyyy"-"mm"-"dd', ATime), [rfReplaceAll]);
      S:= StringReplace(S, '[' + rsMobileRenameTime + ']', FormatDateTime('hh"-"nn"-"ss', ATime), [rfReplaceAll]);
      S:= StringReplace(S, '[' + rsMobileRenameOriginal + ']', AOld, [rfReplaceAll]);
      case FCase of
        lcLower: S:= UTF8LowerCase(S);
        lcUpper: S:= UTF8UpperCase(S);
        lcFirst: S:= FirstUpper(S);
      end;
      S:= Trim(S) + AExt;
      // An empty name, a path or two same names
      if (Length(S) = Length(AExt)) or (Pos(PathDelim, S) > 0) or (AUsed.IndexOf(S) >= 0) or
         (S = '.') or (S = '..') then
      begin
        FErrors:= True;
        FNames.AddObject(S, TObject(PtrUInt(1)));
      end
      else
        FNames.Add(S);
      AUsed.Add(S);
      if S <> FFiles[I].Name then Inc(FChanged);
    end;
    // A file which is not renamed can have the name already
    AUsed.Clear;
    for I:= 0 to FFiles.Count - 1 do AUsed.Add(FFiles[I].Name);
    for I:= 0 to FFiles.Count - 1 do
      if (FNames[I] <> FFiles[I].Name) and (AUsed.IndexOf(FNames[I]) < 0) and
         mbFileSystemEntryExists(FFiles.Path + FNames[I]) and
         // Only the size of letters is changed on a memory card
         (UTF8CompareText(FNames[I], FFiles[I].Name) <> 0) then
      begin
        FErrors:= True;
        FNames.Objects[I]:= TObject(PtrUInt(1));
      end;
  finally
    AUsed.Free;
  end;
end;

procedure TRenameView.Draw;

  procedure Frame(AEdit: TEdit);
  var
    R: TRect;
  begin
    R:= AEdit.BoundsRect;
    InflateRect(R, FrameX, FrameY);
    if AEdit.Focused then Box(R, ColorToRGB(clWindow), Accent) else Box(R, ColorToRGB(clWindow), Line);
  end;

var
  R: TRect;
  I, X, Y, M, W, H, L, AIcon: Integer;
  ABitmap: TBitmap;
  AColor: TColor;
begin
  M:= MobilePx(12);
  L:= MobilePx(26);
  H:= MobilePx(36);
  W:= (ClientWidth - M * 2 - MobilePx(8) * 3) div 4;
  AIcon:= gIconsSize;

  // The list
  FTop:= FFind.Top + FFind.Height + FrameY + L + H + MobilePx(34);
  FBottom:= ClientHeight - FooterHeight;
  FContent:= FFiles.Count * MobilePx(58);
  for I:= FOffset div MobilePx(58) to FFiles.Count - 1 do
  begin
    Y:= FTop + I * MobilePx(58) - FOffset;
    if Y >= FBottom then Break;
    ABitmap:= PixMapManager.GetBitmap(FIcons[I]);
    Icon(M, Y + (MobilePx(58) - AIcon) div 2, AIcon, ABitmap);
    ABitmap.Free;
    X:= M * 2 + AIcon;
    SetFont(False, False, Dim);
    TextAt(X, Y + MobilePx(7), ClientWidth - X - M, FFiles[I].Name);
    if FNames.Objects[I] <> nil then
      AColor:= SignColor(CLR_BAD, Back)
    else if FNames[I] = FFiles[I].Name then
      AColor:= Ink
    else
      AColor:= SignColor(CLR_RIGHT, Back);
    SetFont(True, True, AColor);
    TextAt(X, Y + MobilePx(28), ClientWidth - X - M, FNames[I]);
    Canvas.Pen.Color:= Line;
    Canvas.Line(0, Y + MobilePx(58) - 1, ClientWidth, Y + MobilePx(58) - 1);
  end;

  // The rest is above it
  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= Back;
  Canvas.FillRect(0, 0, ClientWidth, FTop);
  Header(rsMobileRenameTitle, 'cm_multirename');

  Frame(FName);
  Frame(FFind);
  Frame(FReplace);
  SetFont(False, False, Dim);
  TextAt(M, FName.Top - FrameY - MobilePx(20), ClientWidth, rsMobileRenameName);
  TextAt(M, FFind.Top - FrameY - MobilePx(20), FFind.Width, rsMobileRenameFind);
  TextAt(FReplace.Left - FrameX, FFind.Top - FrameY - MobilePx(20), FFind.Width, rsMobileRenameReplace);

  Y:= FName.Top + FName.Height + FrameY + MobilePx(8);
  for I:= 0 to 3 do
  begin
    R:= Classes.Rect(M + I * (W + MobilePx(8)), Y, M + I * (W + MobilePx(8)) + W, Y + H);
    SetFont(False, True, Ink);
    case I of
      0: Button(R, '+ ' + rsMobileRenameOriginal, ID_USER, False);
      1: Button(R, '+ ' + rsMobileRenameNumber, ID_USER + 1, False);
      2: Button(R, '+ ' + rsMobileRenameDate, ID_USER + 2, False);
      3: Button(R, '+ ' + rsMobileRenameTime, ID_USER + 3, False);
    end;
  end;

  Y:= FFind.Top + FFind.Height + FrameY + L;
  SetFont(False, False, Dim);
  TextAt(M, Y - MobilePx(20), ClientWidth, rsMobileRenameLetters);
  for I:= 0 to 3 do
  begin
    R:= Classes.Rect(M + I * (W + MobilePx(8)), Y, M + I * (W + MobilePx(8)) + W, Y + H);
    SetFont(False, True, Ink);
    case I of
      0: Button(R, rsMobileRenameKeep, ID_USER + 10, FCase = lcKeep);
      1: Button(R, rsMobileRenameLower, ID_USER + 11, FCase = lcLower);
      2: Button(R, rsMobileRenameUpper, ID_USER + 12, FCase = lcUpper);
      3: Button(R, rsMobileRenameFirst, ID_USER + 13, FCase = lcFirst);
    end;
  end;

  SetFont(False, True, BlendColor(Accent, Ink, 25));
  if FErrors then
  begin
    Canvas.Font.Color:= SignColor(CLR_BAD, Back);
    TextAt(M, FTop - MobilePx(26), ClientWidth - M * 2, rsMobileRenameBad);
  end
  else
    TextAt(M, FTop - MobilePx(26), ClientWidth - M * 2, Format(rsMobileRenameResult, [FFiles.Count]));

  Footer(Format('%s (%d)', [rsMobileRenameStart, FChanged]), not FErrors and (FChanged > 0));
end;

procedure TRenameView.Click(AId: Integer);

  procedure Insert(const AName: String);
  var
    S: String;
    AStart: Integer;
  begin
    S:= FName.Text;
    AStart:= FName.SelStart;
    UTF8Delete(S, AStart + 1, FName.SelLength);
    UTF8Insert('[' + AName + ']', S, AStart + 1);
    FName.Text:= S;
    FName.SelStart:= AStart + UTF8Length(AName) + 2;
  end;

begin
  case AId of
    ID_BACK, ID_CANCEL: TForm(Owner).ModalResult:= mrCancel;
    ID_OK: if Rename then TForm(Owner).ModalResult:= mrOK;
    ID_USER: Insert(rsMobileRenameOriginal);
    ID_USER + 1: Insert(rsMobileRenameNumber);
    ID_USER + 2: Insert(rsMobileRenameDate);
    ID_USER + 3: Insert(rsMobileRenameTime);
    ID_USER + 10..ID_USER + 13:
      begin
        FCase:= TLetterCase(AId - ID_USER - 10);
        UpdateNames;
        Invalidate;
      end;
  end;
end;

function TRenameView.Rename: Boolean;
var
  I, ACount: Integer;
  APath, AError: String;
  ATemp: TStringList;
begin
  // The files could be changed meanwhile
  UpdateNames;
  Result:= not FErrors;
  if not Result then
  begin
    Invalidate;
    Exit;
  end;
  APath:= FFiles.Path;
  AError:= EmptyStr;
  ACount:= 0;
  ATemp:= TStringList.Create;
  try
    // In two steps, a new name can be the old one of another file
    for I:= 0 to FFiles.Count - 1 do
    begin
      ATemp.Add(EmptyStr);
      if FNames[I] = FFiles[I].Name then Continue;
      ATemp[I]:= APath + '.sc-rename-' + IntToStr(GetProcessID) + '-' + IntToStr(I);
      if not mbRenameFile(APath + FFiles[I].Name, ATemp[I]) then
      begin
        if Length(AError) = 0 then AError:= FFiles[I].Name + ': ' + mbSysErrorMessage;
        ATemp[I]:= EmptyStr;
      end;
    end;
    for I:= 0 to FFiles.Count - 1 do
    begin
      if Length(ATemp[I]) = 0 then Continue;
      // Never overwrite another file
      if not mbFileSystemEntryExists(APath + FNames[I]) and mbRenameFile(ATemp[I], APath + FNames[I]) then
        Inc(ACount)
      else begin
        if Length(AError) = 0 then AError:= FFiles[I].Name + ': ' + mbSysErrorMessage;
        mbRenameFile(ATemp[I], APath + FFiles[I].Name);
      end;
    end;
  finally
    ATemp.Free;
  end;
  if Length(AError) > 0 then
    msgError(AError)
  else
    MobileShowToast(Format(rsMobileRenameDone, [ACount]));
end;

procedure MobileMultiRename(AView: TFileView; AFiles: TFiles);
var
  AForm: TMobileToolForm;
begin
  if not AView.FileSource.IsClass(TFileSystemFileSource) or AView.FlatView then
  begin
    MobileShowToast(rsMobileNotHere);
    Exit;
  end;
  SetCaptureControl(nil);
  AForm:= TMobileToolForm.CreateTool;
  try
    TRenameView.CreateTool(AForm, AFiles);
    if AForm.ShowModal = mrOK then
    begin
      AView.MarkFiles(False);
      AView.Reload;
    end;
  finally
    AForm.Free;
  end;
end;

{ TCompareThread }

function TCompareThread.Same(const ALeft, ARight: String): Boolean;
const
  BLOCK = 262144;
var
  L, R: THandle;
  A, B: PByte;
  ARead: Integer;
begin
  Result:= False;
  L:= mbFileOpen(ALeft, fmOpenRead or fmShareDenyNone);
  if L = feInvalidHandle then Exit;
  R:= mbFileOpen(ARight, fmOpenRead or fmShareDenyNone);
  A:= GetMem(BLOCK);
  B:= GetMem(BLOCK);
  try
    if R = feInvalidHandle then Exit;
    repeat
      ARead:= FileRead(L, A^, BLOCK);
      if (ARead < 0) or (FileRead(R, B^, BLOCK) <> ARead) then Exit;
      if (ARead > 0) and not CompareMem(A, B, ARead) then Exit;
    until (ARead < BLOCK) or Terminated;
    Result:= True;
  finally
    FreeMem(A);
    FreeMem(B);
    FileClose(L);
    if R <> feInvalidHandle then FileClose(R);
  end;
end;

function TCompareThread.Choose(AItem: TSyncItem): TSyncAction;
const
  // Memory cards round the time to two seconds
  TOLERANCE = 2;
var
  ANewer: Integer;
begin
  if not AItem.RightThere then
    case FMode of
      smRight, smBoth: Exit(saRight);
      else if FDelete then Exit(saDeleteLeft) else Exit(saSkip);
    end;
  if not AItem.LeftThere then
    case FMode of
      smLeft, smBoth: Exit(saLeft);
      else if FDelete then Exit(saDeleteRight) else Exit(saSkip);
    end;
  if not AItem.Different then Exit(saSame);
  if Abs(AItem.LeftTime - AItem.RightTime) <= TOLERANCE then
    ANewer:= 0
  else
    ANewer:= Sign(AItem.LeftTime - AItem.RightTime);
  Result:= saAsk;
  if (ANewer > 0) and (FMode <> smLeft) then Result:= saRight;
  if (ANewer < 0) and (FMode <> smRight) then Result:= saLeft;
end;

procedure TCompareThread.Compare(const AFolder: String);

  procedure Read(const APath: String; AList: TStringList);
  var
    ASearch: TSearchRec;
    AStat: BaseUnix.Stat;
    AItem: TSyncItem;
  begin
    if SysUtils.FindFirst(APath + AFolder + '*', faAnyFile or faHidden or faSysFile or faSymLink, ASearch) = 0 then
      repeat
        if (ASearch.Name = '.') or (ASearch.Name = '..') then Continue;
        if fpLStat(APath + AFolder + ASearch.Name, AStat) < 0 then Continue;
        // Links and devices are left alone
        if not (fpS_ISREG(AStat.st_mode) or fpS_ISDIR(AStat.st_mode)) then Continue;
        AItem:= TSyncItem.Create;
        AItem.Name:= AFolder + ASearch.Name;
        AItem.Folder:= fpS_ISDIR(AStat.st_mode);
        AItem.LeftSize:= AStat.st_size;
        AItem.LeftTime:= AStat.st_mtime;
        AItem.Icon:= -1;
        AList.AddObject(ASearch.Name, AItem);
      until (SysUtils.FindNext(ASearch) <> 0) or Terminated;
    SysUtils.FindClose(ASearch);
  end;

var
  I, J: Integer;
  A, B: TSyncItem;
  ALeft, ARight: TStringList;
begin
  ALeft:= TStringList.Create;
  ARight:= TStringList.Create;
  try
    ALeft.CaseSensitive:= True;
    ARight.CaseSensitive:= True;
    ARight.Sorted:= True;
    Read(FLeft, ALeft);
    Read(FRight, ARight);
    ALeft.Sort;
    for I:= 0 to ALeft.Count - 1 do
    begin
      A:= TSyncItem(ALeft.Objects[I]);
      if Terminated then
      begin
        A.Free;
        Continue;
      end;
      A.LeftThere:= True;
      J:= ARight.IndexOf(ALeft[I]);
      if J >= 0 then
      begin
        B:= TSyncItem(ARight.Objects[J]);
        A.RightThere:= True;
        A.RightSize:= B.LeftSize;
        A.RightTime:= B.LeftTime;
        // A file can not be replaced by a folder, nothing is done with them
        if A.Folder <> B.Folder then
        begin
          A.Free;
          Continue;
        end;
      end;
      if A.Folder then
      begin
        if A.RightThere then
        begin
          if FDeep then Compare(A.Name + PathDelim);
          A.Free;
          Continue;
        end
        else if not FDeep then
        begin
          A.Free;
          Continue;
        end;
      end
      else if A.RightThere then
      begin
        if A.LeftSize <> A.RightSize then
          A.Different:= True
        else if FContents then
          A.Different:= not Same(FLeft + A.Name, FRight + A.Name)
        else
          A.Different:= Abs(A.LeftTime - A.RightTime) > 2;
      end;
      A.Start:= Choose(A);
      A.Action:= A.Start;
      FItems.Add(A);
    end;
    // Files which are only at the right side
    for J:= 0 to ARight.Count - 1 do
    begin
      B:= TSyncItem(ARight.Objects[J]);
      if Terminated or (ALeft.IndexOf(ARight[J]) >= 0) or (B.Folder and not FDeep) then
      begin
        B.Free;
        Continue;
      end;
      B.RightThere:= True;
      B.RightSize:= B.LeftSize;
      B.RightTime:= B.LeftTime;
      B.Start:= Choose(B);
      B.Action:= B.Start;
      FItems.Add(B);
    end;
  finally
    ALeft.Free;
    ARight.Free;
  end;
end;

procedure TCompareThread.Execute;
begin
  Compare(EmptyStr);
end;

{ TSyncView }

constructor TSyncView.CreateTool(AForm: TMobileToolForm; const ALeft, ARight: String);
begin
  inherited Create(AForm);
  Parent:= AForm;
  FLeft:= ALeft;
  FRight:= ARight;
  FDeep:= True;
  FFilter:= -1;
  FItems:= TFPList.Create;
  FThreadTimer:= TTimer.Create(Self);
  FThreadTimer.Enabled:= False;
  FThreadTimer.Interval:= 100;
  FThreadTimer.OnTimer:= @ThreadTimer;
end;

destructor TSyncView.Destroy;
begin
  if Assigned(FThread) then
  begin
    FThread.Terminate;
    FThread.WaitFor;
    FThread.Free;
  end;
  ClearItems;
  FItems.Free;
  inherited Destroy;
end;

procedure TSyncView.ClearItems;
var
  I: Integer;
begin
  SetLength(FShown, 0);
  for I:= 0 to FItems.Count - 1 do TSyncItem(FItems[I]).Free;
  FItems.Clear;
end;

procedure TSyncView.ThreadTimer(Sender: TObject);
begin
  if not FThread.Finished then Exit;
  FThreadTimer.Enabled:= False;
  FThread.WaitFor;
  FreeAndNil(FThread);
  FResults:= True;
  FFilter:= -1;
  FOffset:= 0;
  UpdateShown;
  Invalidate;
end;

function TSyncView.Count(AAction: Integer): Integer;
var
  I: Integer;
begin
  Result:= 0;
  for I:= 0 to FItems.Count - 1 do
    with TSyncItem(FItems[I]) do
      if ((AAction < 0) and (Action <> saSame)) or (AAction = Ord(Action)) then Inc(Result);
end;

procedure TSyncView.UpdateShown;
var
  I: Integer;
begin
  SetLength(FShown, 0);
  for I:= 0 to FItems.Count - 1 do
    with TSyncItem(FItems[I]) do
      if ((FFilter < 0) and (Action <> saSame)) or (FFilter = Ord(Action)) or
         ((FFilter = Ord(saDeleteRight)) and (Action = saDeleteLeft)) then
      begin
        SetLength(FShown, Length(FShown) + 1);
        FShown[High(FShown)]:= TSyncItem(FItems[I]);
      end;
end;

procedure TSyncView.DrawSetup;
var
  M, X, Y, D, ARow: Integer;

  procedure Folder(const ATitle, APath: String);
  var
    R: TRect;
    ABitmap: TBitmap;
    AName: String;
  begin
    SetFont(False, False, Dim);
    TextAt(M, Y, ClientWidth, ATitle);
    Inc(Y, MobilePx(22));
    R:= Classes.Rect(M, Y, ClientWidth - M, Y + MobilePx(58));
    Box(R, Field, Line);
    ABitmap:= PixMapManager.GetFolderIcon(gIconsSize, Field);
    Icon(M + MobilePx(8), Y, R.Height, ABitmap);
    ABitmap.Free;
    AName:= ExtractFileName(ExcludeTrailingPathDelimiter(APath));
    if Length(AName) = 0 then AName:= APath;
    X:= M + MobilePx(16) + R.Height;
    SetFont(True, True, Ink);
    TextAt(X, Y + MobilePx(7), R.Right - X - MobilePx(6), AName);
    SetFont(False, False, Dim);
    TextAt(X, Y + MobilePx(33), R.Right - X - MobilePx(6), APath);
    Inc(Y, R.Height + MobilePx(10));
  end;

  procedure Section(const S: String);
  begin
    SetFont(False, True, BlendColor(Accent, Ink, 25));
    TextAt(M, Y + MobilePx(4), ClientWidth, S);
    Inc(Y, MobilePx(28));
  end;

  procedure Mode(AMode: TSyncMode; const ATitle, AHint, ASign: String; AColor: TColor);
  var
    CX, CY: Integer;
  begin
    if FMode = AMode then
    begin
      Canvas.Brush.Style:= bsSolid;
      Canvas.Brush.Color:= BlendColor(Back, Accent, 30);
      Canvas.FillRect(0, Y, ClientWidth, Y + ARow);
    end;
    Box(Classes.Rect(M, Y + MobilePx(10), M + ARow - MobilePx(18), Y + ARow - MobilePx(10)), Face, Face);
    SetFont(True, True, SignColor(AColor, Back));
    Canvas.Font.Size:= (FBig * 8) div 5;
    TextCenter(Classes.Rect(M, Y, M + ARow - MobilePx(18), Y + ARow), ASign);
    X:= M + ARow - MobilePx(8);
    SetFont(True, True, Ink);
    TextAt(X, Y + MobilePx(9), ClientWidth - X - MobilePx(48), ATitle);
    SetFont(False, False, Dim);
    TextAt(X, Y + MobilePx(34), ClientWidth - X - MobilePx(48), AHint);
    D:= MobilePx(12);
    CX:= ClientWidth - M - D;
    CY:= Y + ARow div 2;
    Canvas.Brush.Style:= bsSolid;
    if FMode = AMode then Canvas.Brush.Color:= Accent else Canvas.Brush.Color:= Field;
    Canvas.Pen.Color:= Line;
    Canvas.Ellipse(CX - D, CY - D, CX + D, CY + D);
    if FMode = AMode then
    begin
      Canvas.Pen.Color:= clWhite;
      Canvas.Pen.Width:= Max(2, MobilePx(2));
      Canvas.Polyline([Classes.Point(CX - D div 2, CY), Classes.Point(CX - D div 8, CY + D * 2 div 5),
                       Classes.Point(CX + D div 2, CY - D * 2 div 5)]);
      Canvas.Pen.Width:= 1;
    end;
    AddHit(Classes.Rect(0, Y, ClientWidth, Y + ARow), ID_ROW + Ord(AMode));
    Inc(Y, ARow);
    Canvas.Pen.Color:= Line;
    Canvas.Line(0, Y - 1, ClientWidth, Y - 1);
  end;

  procedure Check(AId: Integer; const ATitle, AHint: String; AChecked: Boolean);
  var
    R: TRect;
  begin
    SetFont(True, True, Ink);
    if Length(AHint) = 0 then
      TextAt(M, Y + (MobilePx(54) - Canvas.TextHeight('Wg')) div 2, ClientWidth - M - MobilePx(48), ATitle)
    else begin
      TextAt(M, Y + MobilePx(5), ClientWidth - M - MobilePx(48), ATitle);
      SetFont(False, False, Dim);
      TextAt(M, Y + MobilePx(30), ClientWidth - M - MobilePx(48), AHint);
    end;
    R:= Bounds(ClientWidth - M - MobilePx(24), Y + MobilePx(15), MobilePx(24), MobilePx(24));
    if AChecked then Box(R, Accent, Accent) else Box(R, Field, Line);
    if AChecked then
    begin
      Canvas.Pen.Color:= clWhite;
      Canvas.Pen.Width:= Max(2, MobilePx(2));
      Canvas.Polyline([Classes.Point(R.Left + MobilePx(6), R.Top + MobilePx(12)),
                       Classes.Point(R.Left + MobilePx(10), R.Top + MobilePx(17)),
                       Classes.Point(R.Left + MobilePx(18), R.Top + MobilePx(7))]);
      Canvas.Pen.Width:= 1;
    end;
    AddHit(Classes.Rect(0, Y, ClientWidth, Y + MobilePx(54)), AId);
    Inc(Y, MobilePx(54));
    Canvas.Pen.Color:= Line;
    Canvas.Line(0, Y - 1, ClientWidth, Y - 1);
  end;

var
  AStart: Integer;
begin
  M:= MobilePx(12);
  ARow:= MobilePx(62);
  FTop:= HeaderHeight;
  FBottom:= ClientHeight - FooterHeight;
  Y:= FTop + MobilePx(8) - FOffset;
  AStart:= Y;
  Folder(rsMobileSyncLeft, FLeft);
  Folder(rsMobileSyncRight, FRight);
  Section(rsMobileSyncWhat);
  Mode(smRight, rsMobileSyncToRight, rsMobileSyncToRightHint, '→', CLR_RIGHT);
  Mode(smLeft, rsMobileSyncToLeft, rsMobileSyncToLeftHint, '←', CLR_LEFT);
  Mode(smBoth, rsMobileSyncBoth, rsMobileSyncBothHint, '⇄', CLR_ASK);
  Inc(Y, MobilePx(6));
  Section(rsMobileSyncOptions);
  Check(ID_ROW + 10, rsMobileSyncDeep, EmptyStr, FDeep);
  Check(ID_ROW + 11, rsMobileSyncContents, rsMobileSyncContentsHint, FContents);
  if FMode = smRight then
    Check(ID_ROW + 12, rsMobileSyncDeleteLeft, rsMobileSyncDeleteHint, FDelete)
  else if FMode = smLeft then
    Check(ID_ROW + 12, rsMobileSyncDeleteRight, rsMobileSyncDeleteHint, FDelete);
  FContent:= Y - AStart + MobilePx(16);

  Header(rsMobileSyncTitle, 'cm_syncdirs');
  if Assigned(FThread) then
    Footer(rsMobileSyncComparing, False)
  else
    Footer(rsMobileSyncCompare, True);
end;

function TSyncView.Describe(AItem: TSyncItem): String;
var
  ADateFormat: String;

  function When(ATime: Int64): String;
  begin
    Result:= FormatDateTime(ADateFormat, FileTimeToDateTime(DCBasicTypes.TFileTime(ATime)));
  end;

begin
  // Two dates have to fit to the row, the time tells more on the same day
  ADateFormat:= 'd.m.yyyy hh:nn';
  if AItem.LeftThere and AItem.RightThere then
  begin
    ADateFormat:= 'd.m.yyyy';
    if When(AItem.LeftTime) = When(AItem.RightTime) then ADateFormat:= 'hh:nn:ss';
  end;
  with AItem do
    if Action = saSkip then
      Result:= rsMobileSyncSkipped
    else if Action in [saDeleteLeft, saDeleteRight] then
      Result:= rsMobileSyncDeleted
    else if Folder then
      Result:= rsMobileSyncNewFolder
    else if not RightThere then
      Result:= rsMobileSyncNew + ' · ' + cnvFormatFileSize(LeftSize, uoscFile)
    else if not LeftThere then
      Result:= rsMobileSyncNew + ' · ' + cnvFormatFileSize(RightSize, uoscFile)
    else if not Different then
      Result:= When(LeftTime)
    else if LeftTime > RightTime + 2 then
      Result:= rsMobileSyncLeftNewer + ' · ' + When(LeftTime) + ' ↔ ' + When(RightTime)
    else if RightTime > LeftTime + 2 then
      Result:= rsMobileSyncRightNewer + ' · ' + When(LeftTime) + ' ↔ ' + When(RightTime)
    else
      Result:= rsMobileSyncOther + ' · ' + cnvFormatFileSize(LeftSize, uoscFile) + ' ↔ ' +
               cnvFormatFileSize(RightSize, uoscFile);
end;

procedure TSyncView.DrawResults;
const
  SIGNS: array[TSyncAction] of String = ('=', '→', '←', '?', '–', '×', '×');
var
  R: TRect;
  S: String;
  M, W, G, X, Y, I, ARow, ACount: Integer;
  AFile: TFile;
  AItem: TSyncItem;
  ABitmap: TBitmap;
  AChips: array of record
    Caption: String;
    Id: Integer;
  end;

  procedure Chip(const ACaption: String; AId, ANumber: Integer; AAlways: Boolean);
  begin
    if (ANumber = 0) and not AAlways then Exit;
    SetLength(AChips, Length(AChips) + 1);
    AChips[High(AChips)].Caption:= ACaption + ' ' + IntToStr(ANumber);
    AChips[High(AChips)].Id:= AId;
  end;

  function SignOf(AAction: TSyncAction): TColor;
  begin
    case AAction of
      saRight: Result:= SignColor(CLR_RIGHT, Back);
      saLeft: Result:= SignColor(CLR_LEFT, Back);
      saAsk: Result:= SignColor(CLR_ASK, Back);
      saDeleteLeft, saDeleteRight: Result:= SignColor(CLR_BAD, Back);
      else Result:= Ink;
    end;
  end;

begin
  M:= MobilePx(12);
  G:= MobilePx(8);
  ARow:= MobilePx(62);
  FTop:= HeaderHeight + MobilePx(116);
  FBottom:= ClientHeight - FooterHeight;
  FContent:= Length(FShown) * ARow;

  for I:= FOffset div ARow to High(FShown) do
  begin
    Y:= FTop + I * ARow - FOffset;
    if Y >= FBottom then Break;
    AItem:= FShown[I];
    if AItem.Icon < 0 then
    begin
      try
        if AItem.LeftThere then S:= FLeft else S:= FRight;
        AFile:= TFileSystemFileSource.CreateFileFromFile(S + AItem.Name);
        try
          AItem.Icon:= PixMapManager.GetIconByFile(AFile, True, True, sim_all_and_exe);
        finally
          AFile.Free;
        end;
      except
        on EFileNotFound do ;
      end;
    end;
    if AItem.Icon >= 0 then
    begin
      ABitmap:= PixMapManager.GetBitmap(AItem.Icon);
      Icon(M, Y + (ARow - gIconsSize) div 2, gIconsSize, ABitmap);
      ABitmap.Free;
    end;
    X:= M * 2 + gIconsSize;
    R:= Classes.Rect(ClientWidth - M - ARow + MobilePx(8), Y + MobilePx(8), ClientWidth - M, Y + ARow - MobilePx(8));
    SetFont(True, True, Ink);
    TextAt(X, Y + MobilePx(8), R.Left - X - G, AItem.Name);
    SetFont(False, False, Dim);
    TextAt(X, Y + MobilePx(34), R.Left - X - G, Describe(AItem));
    if AItem.Action <> saSame then
    begin
      SetFont(True, True, SignOf(AItem.Action));
      Canvas.Font.Size:= (FBig * 8) div 5;
      Button(R, SIGNS[AItem.Action], ID_ROW_BUTTON + I, False);
      AddHit(Classes.Rect(R.Left - G, Y, ClientWidth, Y + ARow), ID_ROW_BUTTON + I);
    end;
    Canvas.Pen.Color:= Line;
    Canvas.Line(0, Y + ARow - 1, ClientWidth, Y + ARow - 1);
  end;

  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= Back;
  Canvas.FillRect(0, 0, ClientWidth, FTop);
  Header(rsMobileSyncTitle, 'cm_syncdirs');
  case FMode of
    smRight: S:= ' → ';
    smLeft: S:= ' ← ';
    else S:= ' ⇄ ';
  end;
  SetFont(True, True, Ink);
  TextAt(M, HeaderHeight + MobilePx(8), ClientWidth - M * 2,
    ExtractFileName(ExcludeTrailingPathDelimiter(FLeft)) + S + ExtractFileName(ExcludeTrailingPathDelimiter(FRight)));
  SetFont(False, False, Dim);
  if Count(-1) = 0 then
    TextAt(M, HeaderHeight + MobilePx(36), ClientWidth - M * 2, rsMobileSyncNothing)
  else
    TextAt(M, HeaderHeight + MobilePx(36), ClientWidth - M * 2, rsMobileSyncHint);

  AChips:= nil;
  Chip(rsMobileSyncAll, ID_USER, Count(-1), True);
  Chip('→', ID_USER + 1 + Ord(saRight), Count(Ord(saRight)), False);
  Chip('←', ID_USER + 1 + Ord(saLeft), Count(Ord(saLeft)), False);
  Chip('?', ID_USER + 1 + Ord(saAsk), Count(Ord(saAsk)), False);
  Chip('×', ID_USER + 1 + Ord(saDeleteRight), Count(Ord(saDeleteRight)) + Count(Ord(saDeleteLeft)), False);
  Chip(rsMobileSyncSkip, ID_USER + 1 + Ord(saSkip), Count(Ord(saSkip)), False);
  Chip(rsMobileSyncSame, ID_USER + 1 + Ord(saSame), Count(Ord(saSame)), True);
  W:= (ClientWidth - M * 2 - G * High(AChips)) div Length(AChips);
  for I:= 0 to High(AChips) do
  begin
    R:= Bounds(M + I * (W + G), HeaderHeight + MobilePx(66), W, MobilePx(38));
    SetFont(False, True, Ink);
    Button(R, AChips[I].Caption, AChips[I].Id, FFilter = AChips[I].Id - ID_USER - 1);
  end;

  ACount:= Count(Ord(saRight)) + Count(Ord(saLeft)) + Count(Ord(saDeleteLeft)) + Count(Ord(saDeleteRight));
  Footer(Format('%s (%d)', [rsMobileSyncStart, ACount]), ACount > 0);
end;

procedure TSyncView.Toggle(AItem: TSyncItem);
var
  AOrder: array of TSyncAction;
  I: Integer;
begin
  with AItem do
  begin
    if LeftThere and RightThere then
      AOrder:= [saRight, saLeft, saSkip]
    else if LeftThere then
      AOrder:= [saRight, saSkip]
    else
      AOrder:= [saLeft, saSkip];
    // Deleting is offered only when it was allowed
    if Start in [saDeleteLeft, saDeleteRight] then
    begin
      SetLength(AOrder, Length(AOrder) + 1);
      AOrder[High(AOrder)]:= Start;
    end;
    for I:= 0 to High(AOrder) do
      if AOrder[I] = Action then
      begin
        Action:= AOrder[(I + 1) mod Length(AOrder)];
        Exit;
      end;
    // It was the question
    Action:= AOrder[0];
  end;
end;

procedure TSyncView.Synchronize;
  procedure Run(AAction: TSyncAction; const AFrom, ATo: String);
  var
    I: Integer;
    AFolder, ALast: String;
    AFiles: TFiles = nil;

    procedure Flush;
    var
      AOperation: TFileSourceOperation;
      ASource: IFileSource;
    begin
      if AFiles = nil then Exit;
      ASource:= TFileSystemFileSource.GetFileSource;
      if AAction in [saDeleteLeft, saDeleteRight] then
      begin
        AOperation:= ASource.CreateDeleteOperation(AFiles);
        // It can be returned from the trash
        if AOperation is TFileSystemDeleteOperation then
          TFileSystemDeleteOperation(AOperation).Recycle:= True;
      end
      else begin
        mbForceDirectory(ATo + ALast);
        AOperation:= ASource.CreateCopyOperation(AFiles, ATo + ALast);
        if AOperation is TFileSourceCopyOperation then
          TFileSourceCopyOperation(AOperation).FileExistsOption:= fsoofeOverwrite;
      end;
      if Assigned(AOperation) then OperationsManager.AddOperation(AOperation, SingleQueueId, False);
      FreeAndNil(AFiles);
    end;

  begin
    ALast:= EmptyStr;
    // The files are sorted by folders
    for I:= 0 to FItems.Count - 1 do
      with TSyncItem(FItems[I]) do
        if Action = AAction then
        begin
          AFolder:= ExtractFilePath(Name);
          if (AFiles = nil) or (AFolder <> ALast) then
          begin
            Flush;
            ALast:= AFolder;
            AFiles:= TFiles.Create(AFrom + AFolder);
          end;
          try
            AFiles.Add(TFileSystemFileSource.CreateFileFromFile(AFrom + Name));
          except
            // Deleted meanwhile
            on EFileNotFound do ;
          end;
        end;
    Flush;
  end;

begin
  Run(saRight, FLeft, FRight);
  Run(saLeft, FRight, FLeft);
  Run(saDeleteLeft, FLeft, EmptyStr);
  Run(saDeleteRight, FRight, EmptyStr);
end;

procedure TSyncView.Draw;
begin
  if FResults then DrawResults else DrawSetup;
end;

procedure TSyncView.Click(AId: Integer);
var
  ACount: Integer;
begin
  if FResults then
    case AId of
      ID_BACK:
        begin
          FResults:= False;
          FOffset:= 0;
        end;
      ID_CANCEL: TForm(Owner).ModalResult:= mrCancel;
      ID_OK:
        begin
          ACount:= Count(Ord(saDeleteLeft)) + Count(Ord(saDeleteRight));
          if (ACount > 0) and not msgYesNo(Format(rsMobileSyncDeleteAsk, [ACount])) then Exit;
          Synchronize;
          TForm(Owner).ModalResult:= mrOK;
        end;
      ID_USER..ID_USER + 20:
        begin
          FFilter:= AId - ID_USER - 1;
          FOffset:= 0;
          UpdateShown;
        end;
      else if (AId >= ID_ROW_BUTTON) and (AId - ID_ROW_BUTTON <= High(FShown)) then
        // The item stays in the list till the filter is changed
        Toggle(FShown[AId - ID_ROW_BUTTON]);
    end
  else
    case AId of
      ID_BACK, ID_CANCEL: TForm(Owner).ModalResult:= mrCancel;
      ID_OK:
        if FThread = nil then
        begin
          ClearItems;
          FThread:= TCompareThread.Create(True);
          FThread.FLeft:= FLeft;
          FThread.FRight:= FRight;
          FThread.FDeep:= FDeep;
          FThread.FContents:= FContents;
          FThread.FDelete:= FDelete and (FMode <> smBoth);
          FThread.FMode:= FMode;
          FThread.FItems:= FItems;
          FThread.Start;
          FThreadTimer.Enabled:= True;
        end;
      else if FThread = nil then
        case AId - ID_ROW of
          0..2: FMode:= TSyncMode(AId - ID_ROW);
          10: FDeep:= not FDeep;
          11: FContents:= not FContents;
          12: FDelete:= not FDelete;
        end;
    end;
  Invalidate;
end;

procedure MobileSyncDirs(ALeft, ARight: TFileView);
var
  AForm: TMobileToolForm;
begin
  if not ALeft.FileSource.IsClass(TFileSystemFileSource) or not ARight.FileSource.IsClass(TFileSystemFileSource) then
  begin
    msgWarning(rsMobileSyncOnlyFolders);
    Exit;
  end;
  // A folder can not be synchronized with itself or with its own part
  if StrBegins(ALeft.CurrentPath, ARight.CurrentPath) or StrBegins(ARight.CurrentPath, ALeft.CurrentPath) then
  begin
    msgWarning(rsMobileSyncSameFolder);
    Exit;
  end;
  SetCaptureControl(nil);
  AForm:= TMobileToolForm.CreateTool;
  try
    TSyncView.CreateTool(AForm, ALeft.CurrentPath, ARight.CurrentPath);
    AForm.ShowModal;
  finally
    AForm.Free;
  end;
end;

procedure MobileCopyNames(AView: TFileView);
var
  P: TPoint;
  I, AChoice: Integer;
  AFiles: TFiles;
  APath, AText, ACaption: String;
  AItems: TStringList;
begin
  AFiles:= AView.CloneSelectedOrActiveFiles;
  try
    APath:= AView.CurrentPath;
    AItems:= TStringList.Create;
    try
      if AFiles.Count > 0 then
      begin
        AItems.Add(rsMobileCopyPaths + LineEnding + APath + AFiles[0].Name);
        AItems.Add(rsMobileCopyNames + LineEnding + AFiles[0].Name);
      end;
      AItems.Add(rsMobileCopyFolder + LineEnding + ExcludeTrailingBackslash(APath));
      P:= frmMain.ClientToScreen(Classes.Point(frmMain.ClientWidth, MobileTopMargin + MobilePx(60)));
            if AFiles.Count > 0 then
        ACaption:= Format(rsMobileCopyAsText, [AFiles.Count])
      else
        ACaption:= rsMobileCopyText;
      AChoice:= MobileChooseItem(AItems, -1, P.X, P.Y, MobilePx(270), ACaption);
      if AChoice < 0 then Exit;
      if AFiles.Count = 0 then AChoice:= 2;
    finally
      AItems.Free;
    end;
    AText:= EmptyStr;
    if AChoice = 2 then
      AText:= ExcludeTrailingBackslash(APath)
    else
      for I:= 0 to AFiles.Count - 1 do
      begin
        if I > 0 then AText:= AText + LineEnding;
        if AChoice = 0 then AText:= AText + AFiles[I].Path;
        AText:= AText + AFiles[I].Name;
      end;
    Clipboard.AsText:= AText;
    AView.MarkFiles(False);
    MobileShowToast(rsMobileTextCopied);
  finally
    AFiles.Free;
  end;
end;

end.
