{
    Double Commander
    -------------------------------------------------------------------------
    Progress of the file operations for the mobile mode: how much is done,
    from where and to where, speed and remaining time

    This program is free software; you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation; either version 2 of the License, or
    (at your option) any later version.
}

unit uMobileProgress;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Graphics, Controls, uFileSourceOperation;

const
  PROGRESS_COLOR: TColor = $50AF4C; // green, RGB(76, 175, 80)

type

  TMobileOperationDetails = record
    Title: String;
    PathFrom, PathTo: String;
    Amount: String;     // Files and bytes
    Speed: String;
    Remaining: String;
  end;

  TOperationButton = (obPause, obCancel);

procedure MobileDrawProgress(ACanvas: TCanvas; const ARect: TRect; AProgress: Double;
                             ABackColor, ATextColor: TColor);

function MobileOperationHeight(ACanvas: TCanvas): Integer;

function MobileOperationButton(const ARect: TRect; AButton: TOperationButton): TRect;

{en
   AStopping: how long the operation is being stopped in milliseconds,
   -1 when it is not
}
procedure MobileDrawOperation(ACanvas: TCanvas; const ARect: TRect;
                              AOperation: TFileSourceOperation;
                              ABackColor: TColor; AStopping: Int64);

const
  // After this time an operation which does not react can be ended by force
  STOP_TIMEOUT = 5000;

{en
   An operation is stuck in a plugin and does not react, the only way out
   is to end the application
}
procedure MobileForceQuit;

type

  { TMobileOperationControl }

  {en
     One operation in its own window
  }
  TMobileOperationControl = class(TCustomControl)
  private
    FOperation: TFileSourceOperation;
    FStopTime: QWord;
    FOnStop: TNotifyEvent;
  protected
    procedure Paint; override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    // nil when it is finished
    property Operation: TFileSourceOperation read FOperation write FOperation;
    property OnStop: TNotifyEvent read FOnStop write FOnStop;
  end;

implementation

uses
  Math, Forms, LCLType, LazUTF8, DCStrUtils, uMobile, uMobileUI, uLng, uDCUtils, uGlobs, fMain,
  uFileSourceOperationTypes, uFileSourceCopyOperation, uFileSourceMoveOperation,
  uFileSourceDeleteOperation, uFileSourceWipeOperation, uFileSourceSplitOperation,
  uFileSourceCombineOperation, uFileSourceTestArchiveOperation,
  uFileSourceCalcChecksumOperation
{$IF DEFINED(UNIX)}
  , BaseUnix
{$ENDIF}
  ;

procedure MobileForceQuit;
begin
  try
    frmMain.ConfigSaveSettings(False);
  except
    // The end is more important
  end;
{$IF DEFINED(UNIX)}
  fpKill(fpGetPid, SIGKILL);
{$ELSE}
  Halt(1);
{$ENDIF}
end;

procedure MobileDrawProgress(ACanvas: TCanvas; const ARect: TRect; AProgress: Double;
  ABackColor, ATextColor: TColor);
var
  R: TRect;
begin
  ACanvas.Pen.Style:= psClear;
  ACanvas.Brush.Style:= bsSolid;
  ACanvas.Brush.Color:= BlendColor(ABackColor, ATextColor, 20);
  ACanvas.FillRect(ARect);
  R:= ARect;
  R.Right:= R.Left + Round(EnsureRange(AProgress, 0, 1) * ARect.Width);
  ACanvas.Brush.Color:= PROGRESS_COLOR;
  ACanvas.FillRect(R);
end;

{en
   The end of a path is the most important, so it is cut in the middle
}
function CutPath(ACanvas: TCanvas; const AText: String; AWidth: Integer): String;
var
  ALength, AKeep: Integer;
begin
  Result:= AText;
  if ACanvas.TextWidth(Result) <= AWidth then Exit;
  ALength:= UTF8Length(AText);
  AKeep:= ALength - 1;
  while AKeep > 4 do
  begin
    Result:= UTF8Copy(AText, 1, AKeep div 3) + '…' +
             UTF8Copy(AText, ALength - (AKeep - AKeep div 3) + 1, MaxInt);
    if ACanvas.TextWidth(Result) <= AWidth then Exit;
    Dec(AKeep, Max(1, AKeep div 24));
  end;
end;

function GetDetails(AOperation: TFileSourceOperation): TMobileOperationDetails;

  procedure SetAmount(ADoneFiles, ATotalFiles, ADoneBytes, ATotalBytes: Int64);
  begin
    if ATotalFiles > 0 then
      Result.Amount:= Format(rsMobileOperationsFiles, [Max(0, ADoneFiles), ATotalFiles]);
    if ATotalBytes > 0 then
    begin
      if Length(Result.Amount) > 0 then Result.Amount+= '   ';
      Result.Amount+= cnvFormatFileSize(Max(0, ADoneBytes), uoscOperation) + ' / ' +
                      cnvFormatFileSize(ATotalBytes, uoscOperation);
    end;
  end;

  procedure SetTime(ABytes: Int64; ATime: TDateTime);
  begin
    if AOperation.State <> fsosRunning then Exit;
    if ABytes > 0 then
      Result.Speed:= cnvFormatFileSize(ABytes, uoscOperation) + '/s';
    if ATime > 0 then
    begin
      if ATime >= 1 then
        Result.Remaining:= IntToStr(Trunc(ATime)) + ' d ' + FormatDateTime('hh:nn:ss', ATime)
      else
        Result.Remaining:= FormatDateTime('hh:nn:ss', ATime);
      Result.Remaining:= Format(rsMobileOperationsRemaining, [Result.Remaining]);
    end;
  end;

begin
  Result:= Default(TMobileOperationDetails);
  Result.Title:= AOperation.GetDescription(fsoddJob);
  if AOperation is TFileSourceCopyOperation then
    with TFileSourceCopyOperation(AOperation).RetrieveStatistics do
    begin
      Result.PathFrom:= CurrentFileFrom;
      Result.PathTo:= CurrentFileTo;
      SetAmount(DoneFiles, TotalFiles, DoneBytes, TotalBytes);
      SetTime(BytesPerSecond, RemainingTime);
    end
  else if AOperation is TFileSourceMoveOperation then
    with TFileSourceMoveOperation(AOperation).RetrieveStatistics do
    begin
      Result.PathFrom:= CurrentFileFrom;
      Result.PathTo:= CurrentFileTo;
      SetAmount(DoneFiles, TotalFiles, DoneBytes, TotalBytes);
      SetTime(BytesPerSecond, RemainingTime);
    end
  else if AOperation is TFileSourceDeleteOperation then
    with TFileSourceDeleteOperation(AOperation).RetrieveStatistics do
    begin
      Result.PathFrom:= CurrentFile;
      SetAmount(DoneFiles, TotalFiles, 0, 0);
      SetTime(0, RemainingTime);
    end
  else if AOperation is TFileSourceWipeOperation then
    with TFileSourceWipeOperation(AOperation).RetrieveStatistics do
    begin
      Result.PathFrom:= CurrentFile;
      SetAmount(DoneFiles, TotalFiles, DoneBytes, TotalBytes);
      SetTime(BytesPerSecond, RemainingTime);
    end
  else if AOperation is TFileSourceSplitOperation then
    with TFileSourceSplitOperation(AOperation).RetrieveStatistics do
    begin
      Result.PathFrom:= CurrentFileFrom;
      Result.PathTo:= CurrentFileTo;
      SetAmount(DoneFiles, TotalFiles, DoneBytes, TotalBytes);
      SetTime(BytesPerSecond, RemainingTime);
    end
  else if AOperation is TFileSourceCombineOperation then
    with TFileSourceCombineOperation(AOperation).RetrieveStatistics do
    begin
      Result.PathFrom:= CurrentFileFrom;
      Result.PathTo:= CurrentFileTo;
      SetAmount(DoneFiles, TotalFiles, DoneBytes, TotalBytes);
      SetTime(BytesPerSecond, RemainingTime);
    end
  else if AOperation is TFileSourceTestArchiveOperation then
    with TFileSourceTestArchiveOperation(AOperation).RetrieveStatistics do
    begin
      Result.PathFrom:= ArchiveFile;
      Result.PathTo:= CurrentFile;
      SetAmount(DoneFiles, TotalFiles, DoneBytes, TotalBytes);
      SetTime(BytesPerSecond, RemainingTime);
    end
  else if AOperation is TFileSourceCalcChecksumOperation then
    with TFileSourceCalcChecksumOperation(AOperation).RetrieveStatistics do
    begin
      Result.PathFrom:= CurrentFile;
      SetAmount(DoneFiles, TotalFiles, DoneBytes, TotalBytes);
      SetTime(BytesPerSecond, RemainingTime);
    end;
end;

function LineHeight(ACanvas: TCanvas): Integer;
begin
  Result:= ACanvas.TextHeight('Ág') + MobilePx(3);
end;

function MobileOperationHeight(ACanvas: TCanvas): Integer;
begin
  // The title, the bar, four lines and the buttons
  Result:= MobilePx(12) + LineHeight(ACanvas) * 5 + MobilePx(6 + 10 + 12 + 46 + 12);
end;

function MobileOperationButton(const ARect: TRect; AButton: TOperationButton): TRect;
var
  M, G, W: Integer;
begin
  M:= MobilePx(16);
  G:= MobilePx(10);
  W:= (ARect.Width - M * 2 - G) div 2;
  Result.Bottom:= ARect.Bottom - MobilePx(12);
  Result.Top:= Result.Bottom - MobilePx(46);
  Result.Left:= ARect.Left + M + Ord(AButton) * (W + G);
  Result.Right:= Result.Left + W;
end;

procedure MobileDrawOperation(ACanvas: TCanvas; const ARect: TRect;
  AOperation: TFileSourceOperation; ABackColor: TColor; AStopping: Int64);
var
  S: String;
  R: TRect;
  M, X, Y, H, W: Integer;
  AButton: TOperationButton;
  ATextColor, AGray: TColor;
  ADetails: TMobileOperationDetails;

  procedure Line(const ACaption, AText: String);
  begin
    if Length(AText) > 0 then
    begin
      ACanvas.Font.Color:= AGray;
      ACanvas.TextOut(X, Y, ACaption);
      ACanvas.Font.Color:= ATextColor;
      ACanvas.TextOut(X + W, Y, CutPath(ACanvas, AText, ARect.Right - M - X - W));
    end;
    Inc(Y, H);
  end;

begin
  ABackColor:= ColorToRGB(ABackColor);
  ATextColor:= ColorToRGB(clBtnText);
  AGray:= BlendColor(ATextColor, ABackColor, 40);
  M:= MobilePx(16);
  X:= ARect.Left + M;
  Y:= ARect.Top + MobilePx(12);
  H:= LineHeight(ACanvas);
  ADetails:= GetDetails(AOperation);

  // What is done and how much of it
  ACanvas.Brush.Style:= bsClear;
  ACanvas.Font.Style:= [fsBold];
  ACanvas.Font.Color:= PROGRESS_COLOR;
  S:= IntToStr(Trunc(EnsureRange(AOperation.Progress, 0, 1) * 100)) + ' %';
  ACanvas.TextOut(ARect.Right - M - ACanvas.TextWidth(S), Y, S);
  W:= ARect.Width - M * 3 - ACanvas.TextWidth(S);
  ACanvas.Font.Color:= ATextColor;
  if AStopping >= 0 then
    S:= rsMobileOperationsStopping
  else begin
    S:= ADetails.Title;
    if AOperation.State in [fsosPaused, fsosPausing] then
      S:= S + ' (' + rsMobileOperationsPaused + ')';
  end;
  ACanvas.TextOut(X, Y, CutPath(ACanvas, S, W));
  ACanvas.Font.Style:= [];
  Inc(Y, H + MobilePx(6));

  R:= Classes.Rect(X, Y, ARect.Right - M, Y + MobilePx(8));
  MobileDrawProgress(ACanvas, R, AOperation.Progress, ABackColor, ATextColor);
  Inc(Y, MobilePx(8 + 10));

  ACanvas.Brush.Style:= bsClear;
  W:= Max(ACanvas.TextWidth(rsMobileOperationsFrom), ACanvas.TextWidth(rsMobileOperationsTo)) + MobilePx(8);
  Line(rsMobileOperationsFrom, ADetails.PathFrom);
  Line(rsMobileOperationsTo, ADetails.PathTo);
  ACanvas.Font.Color:= ATextColor;
  ACanvas.TextOut(X, Y, ADetails.Amount);
  Inc(Y, H);
  ACanvas.TextOut(X, Y, ADetails.Speed);
  ACanvas.TextOut(ARect.Right - M - ACanvas.TextWidth(ADetails.Remaining), Y, ADetails.Remaining);

  for AButton:= Low(TOperationButton) to High(TOperationButton) do
  begin
    if (AStopping >= 0) and ((AButton = obPause) or (AStopping < STOP_TIMEOUT)) then Continue;
    R:= MobileOperationButton(ARect, AButton);
    if AStopping >= 0 then R.Left:= X;
    ACanvas.Pen.Style:= psClear;
    ACanvas.Brush.Style:= bsSolid;
    ACanvas.Brush.Color:= BlendColor(ABackColor, ATextColor, 14);
    ACanvas.RoundRect(R, MobilePx(8), MobilePx(8));
    ACanvas.Brush.Style:= bsClear;
    if AStopping >= 0 then
      S:= rsMobileOperationsForce
    else if AButton = obCancel then
      S:= rsMobileOperationsCancel
    else if AOperation.State in [fsosPaused, fsosPausing] then
      S:= rsMobileOperationsResume
    else
      S:= rsMobileOperationsPause;
    ACanvas.TextOut(R.Left + (R.Width - ACanvas.TextWidth(S)) div 2,
                    R.Top + (R.Height - ACanvas.TextHeight(S)) div 2, S);
  end;
end;

{ TMobileOperationControl }

constructor TMobileOperationControl.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  DoubleBuffered:= True;
  ControlStyle:= ControlStyle + [csOpaque];
end;

procedure TMobileOperationControl.Paint;
var
  AStopping: Int64 = -1;
begin
  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= clForm;
  Canvas.FillRect(ClientRect);
  Canvas.Font:= Font;
  if FOperation = nil then Exit;
  if FStopTime > 0 then AStopping:= GetTickCount64 - FStopTime;
  MobileDrawOperation(Canvas, ClientRect, FOperation, clForm, AStopping);
end;

procedure TMobileOperationControl.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  if (Button <> mbLeft) or (FOperation = nil) then Exit;
  if FStopTime > 0 then
  begin
    if (GetTickCount64 - FStopTime >= STOP_TIMEOUT) and
       (Y >= MobileOperationButton(ClientRect, obCancel).Top) then MobileForceQuit;
    Exit;
  end;
  if PtInRect(MobileOperationButton(ClientRect, obPause), Classes.Point(X, Y)) then
    FOperation.TogglePause
  else if PtInRect(MobileOperationButton(ClientRect, obCancel), Classes.Point(X, Y)) then
  begin
    // At once and without a question: the question paused the operation
    // and it waited forever when the question could not be seen
    FStopTime:= GetTickCount64;
    FOperation.Stop;
    if Assigned(FOnStop) then FOnStop(Self);
  end;
  Invalidate;
end;

end.
