{
   Sail Commander
   -------------------------------------------------------------------------
   Listening to a sound without starting another application. The files are
   played by GStreamer, which is a part of the system.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
}

unit uMobilePlayer;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

{en
   Plays the file in a small window.
   @returns(@false if it cannot be played or another application is wanted)
}
function MobilePlay(const AFileName: String): Boolean;

implementation

uses
  Types, Forms, Controls, Graphics, ExtCtrls, Buttons, StdCtrls, URIParser, uGObject2, gst,
  DCOSUtils, uMobile, uMobileUI, uMobileProgress, uPixMapManager, uOSForms, uShowMsg, uLng;

const
  GST_FORMAT_TIME          = 3;
  GST_SEEK_FLAG_FLUSH      = 1;
  GST_SEEK_FLAG_KEY_UNIT   = 4;
  // Only the sound: a picture on the cover would open an own window
  GST_PLAY_FLAGS           = $02 or $10;
  BACK_COLOR               = $101010;

type

  { TPlayerView }

  {en
     Black screen with the name, the time and the line which moves the sound
  }
  TPlayerView = class(TCustomControl)
  private
    FName: String;
    FPlaying, FSeeking: Boolean;
    FPosition, FDuration: Int64;
    FOnSeek, FOnPlay: TNotifyEvent;
    FPlayIcon, FPauseIcon: TBitmap;
    function LineRect: TRect;
    procedure MoveTo(X: Integer);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

  { TPlayerForm }

  TPlayerForm = class(TModalForm)
  private
    FEnded: Boolean;
    FView: TPlayerView;
    FPlayBin: PGstElement;
    FBus: PGstBus;
    procedure PlayClick(Sender: TObject);
    procedure SeekClick(Sender: TObject);
    procedure TimerTick(Sender: TObject);
    function Popped(AType: GstMessageType): Boolean;
    procedure Seek(APosition: Int64);
  protected
    procedure DoShow; override;
  public
    constructor CreateFor(const AFileName: String; APlayBin: PGstElement);
    destructor Destroy; override;
  end;

var
  Checked: Boolean = False;
  Available: Boolean = False;

function TimeText(ATime: Int64): String;
begin
  ATime:= ATime div 1000000000;
  if ATime >= 3600 then
    Result:= Format('%d:%.2d:%.2d', [ATime div 3600, ATime div 60 mod 60, ATime mod 60])
  else
    Result:= Format('%d:%.2d', [ATime div 60, ATime mod 60]);
end;

{ TPlayerView }

constructor TPlayerView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  DoubleBuffered:= True;
  ControlStyle:= ControlStyle + [csOpaque];
  FPlayIcon:= PixMapManager.GetThemeIcon('media-playback-start', MobileIconSize(32));
  FPauseIcon:= PixMapManager.GetThemeIcon('media-playback-pause', MobileIconSize(32));
end;

destructor TPlayerView.Destroy;
begin
  FPlayIcon.Free;
  FPauseIcon.Free;
  inherited Destroy;
end;

function TPlayerView.LineRect: TRect;
begin
  Result:= Rect(MobilePx(64), ClientHeight - MobilePx(38), ClientWidth - MobilePx(16), ClientHeight - MobilePx(30));
end;

procedure TPlayerView.Paint;
var
  R: TRect;
  S: String;
  Y, D: Integer;
  AIcon: TBitmap;
  APart: Double = 0;
begin
  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= BACK_COLOR;
  Canvas.FillRect(ClientRect);
  Canvas.Font:= Font;
  Canvas.Brush.Style:= bsClear;

  Canvas.Font.Color:= clWhite;
  R:= Rect(MobilePx(16), MobilePx(14), ClientWidth - MobilePx(16), LineRect.Top - MobilePx(16));
  S:= MobileWrap(FName, Canvas.Font, R.Width);
  with TStringList.Create do
  try
    Text:= S;
    Y:= R.Top;
    for D:= 0 to Count - 1 do
    begin
      if Y + Canvas.TextHeight('Ág') > R.Bottom then Break;
      Canvas.TextOut(R.Left, Y, Strings[D]);
      Inc(Y, Canvas.TextHeight('Ág') + MobilePx(2));
    end;
  finally
    Free;
  end;

  if FPlaying then AIcon:= FPauseIcon else AIcon:= FPlayIcon;
  R:= LineRect;
  if Assigned(AIcon) then
    Canvas.Draw((R.Left - AIcon.Width) div 2, (R.Top + R.Bottom - AIcon.Height) div 2, AIcon);

  if FDuration > 0 then APart:= FPosition / FDuration;
  if APart > 1 then APart:= 1;
  MobileDrawProgress(Canvas, R, APart, BACK_COLOR, clWhite);
  // The place which can be held
  D:= MobilePx(7);
  Y:= (R.Top + R.Bottom) div 2;
  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= clWhite;
  Canvas.Pen.Color:= clWhite;
  Canvas.Ellipse(R.Left + Round(R.Width * APart) - D, Y - D, R.Left + Round(R.Width * APart) + D, Y + D);

  Canvas.Brush.Style:= bsClear;
  Canvas.Font.Color:= $B0B0B0;
  Y:= R.Bottom + MobilePx(5);
  Canvas.TextOut(R.Left, Y, TimeText(FPosition));
  if FDuration > 0 then
  begin
    S:= TimeText(FDuration);
    Canvas.TextOut(R.Right - Canvas.TextWidth(S), Y, S);
  end;
end;

procedure TPlayerView.MoveTo(X: Integer);
var
  R: TRect;
begin
  if FDuration <= 0 then Exit;
  R:= LineRect;
  if X < R.Left then X:= R.Left;
  if X > R.Right then X:= R.Right;
  FPosition:= Round(FDuration * ((X - R.Left) / R.Width));
  Invalidate;
end;

procedure TPlayerView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if (Y > LineRect.Top - MobilePx(16)) and (X > LineRect.Left - MobilePx(10)) then
  begin
    FSeeking:= FDuration > 0;
    MoveTo(X);
  end;
end;

procedure TPlayerView.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseMove(Shift, X, Y);
  if FSeeking then MoveTo(X);
end;

procedure TPlayerView.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  if FSeeking then
  begin
    MoveTo(X);
    FSeeking:= False;
    FOnSeek(Self);
  end
  else
    FOnPlay(Self);
end;

{ TPlayerForm }

constructor TPlayerForm.CreateFor(const AFileName: String; APlayBin: PGstElement);
var
  ATimer: TTimer;
  APanel: TPanel;
  AButton: TBitBtn;
begin
  inherited CreateNew(Application);
  AutoSize:= True;
  FPlayBin:= APlayBin;
  FBus:= gst_element_get_bus(FPlayBin);

  FView:= TPlayerView.Create(Self);
  FView.FName:= ExtractFileName(AFileName);
  FView.FPlaying:= True;
  FView.FOnPlay:= @PlayClick;
  FView.FOnSeek:= @SeekClick;
  FView.Height:= MobilePx(130);
  FView.Align:= alTop;
  FView.Parent:= Self;

  APanel:= TPanel.Create(Self);
  APanel.BevelOuter:= bvNone;
  APanel.Caption:= EmptyStr;
  APanel.Top:= 1000;
  APanel.Align:= alTop;
  APanel.AutoSize:= True;
  APanel.ChildSizing.Layout:= cclLeftToRightThenTopToBottom;
  APanel.ChildSizing.ControlsPerLine:= 2;
  APanel.ChildSizing.EnlargeHorizontal:= crsHomogenousChildResize;
  APanel.ChildSizing.HorizontalSpacing:= MobilePx(8);
  APanel.ChildSizing.LeftRightSpacing:= MobilePx(8);
  APanel.ChildSizing.TopBottomSpacing:= MobilePx(8);
  APanel.Parent:= Self;
  AButton:= TBitBtn.Create(Self);
  AButton.Caption:= rsMobilePlayerClose;
  AButton.Cancel:= True;
  AButton.ModalResult:= mrCancel;
  AButton.Parent:= APanel;
  AButton:= TBitBtn.Create(Self);
  AButton.Caption:= rsMobilePlayerOpen;
  AButton.ModalResult:= mrRetry;
  AButton.Parent:= APanel;

  ATimer:= TTimer.Create(Self);
  ATimer.Interval:= 250;
  ATimer.OnTimer:= @TimerTick;
end;

destructor TPlayerForm.Destroy;
begin
  gst_element_set_state(FPlayBin, GST_STATE_NULL);
  gst_object_unref(FBus);
  gst_object_unref(FPlayBin);
  inherited Destroy;
end;

procedure TPlayerForm.DoShow;
begin
  // The window was scaled meanwhile
  FView.Height:= MobilePx(130);
  inherited DoShow;
end;

procedure TPlayerForm.Seek(APosition: Int64);
begin
  gst_element_seek_simple(FPlayBin, GST_FORMAT_TIME, GST_SEEK_FLAG_FLUSH or GST_SEEK_FLAG_KEY_UNIT, APosition);
end;

procedure TPlayerForm.PlayClick(Sender: TObject);
begin
  FView.FPlaying:= not FView.FPlaying;
  if FView.FPlaying then
  begin
    if FEnded then Seek(0);
    FEnded:= False;
    gst_element_set_state(FPlayBin, GST_STATE_PLAYING);
  end
  else
    gst_element_set_state(FPlayBin, GST_STATE_PAUSED);
  FView.Invalidate;
end;

procedure TPlayerForm.SeekClick(Sender: TObject);
begin
  FEnded:= False;
  Seek(FView.FPosition);
end;

function TPlayerForm.Popped(AType: GstMessageType): Boolean;
var
  AMessage: PGstMessage;
begin
  AMessage:= gst_bus_timed_pop_filtered(FBus, 0, AType);
  Result:= Assigned(AMessage);
  if Result then gst_mini_object_unref(AMessage);
end;

procedure TPlayerForm.TimerTick(Sender: TObject);
var
  AValue: Int64;
begin
  if Popped(GST_MESSAGE_ERROR) then
  begin
    TTimer(Sender).Enabled:= False;
    gst_element_set_state(FPlayBin, GST_STATE_NULL);
    // The system has another decoder for it maybe
    ModalResult:= mrRetry;
    Exit;
  end;
  if Popped(GST_MESSAGE_EOS) then
  begin
    FEnded:= True;
    FView.FPlaying:= False;
    gst_element_set_state(FPlayBin, GST_STATE_PAUSED);
    FView.FPosition:= 0;
    FView.Invalidate;
  end;
  AValue:= 0;
  if gst_element_query_duration(FPlayBin, GST_FORMAT_TIME, @AValue) then FView.FDuration:= AValue;
  if FEnded or FView.FSeeking then Exit;
  if gst_element_query_position(FPlayBin, GST_FORMAT_TIME, @AValue) then
  begin
    FView.FPosition:= AValue;
    FView.Invalidate;
  end;
end;

function MobilePlay(const AFileName: String): Boolean;
var
  APlayBin: PGstElement;
begin
  if not Checked then
  begin
    Checked:= True;
    Available:= GST_Initialize and Assigned(gst_element_seek_simple);
  end;
  if not Available then Exit(False);
  APlayBin:= gst_element_factory_make('playbin', nil);
  if APlayBin = nil then Exit(False);
  g_object_set(APlayBin, 'uri', [PAnsiChar(FilenameToURI(AFileName)), nil]);
  g_object_set(APlayBin, 'flags', [GST_PLAY_FLAGS, nil]);
  with TPlayerForm.CreateFor(AFileName, APlayBin) do
  try
    gst_element_set_state(APlayBin, GST_STATE_PLAYING);
    Result:= ShowModal <> mrRetry;
  finally
    Free;
  end;
end;

end.
