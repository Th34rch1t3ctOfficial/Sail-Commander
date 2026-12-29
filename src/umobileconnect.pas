{
   Sail Commander
   -------------------------------------------------------------------------
   Connecting to a server without blocking of the window

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
}

unit uMobileConnect;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uWfxModule;

{en
   Opens a saved connection in a thread, a small window with the button Cancel
   is shown meanwhile. Returns the same as WfxExecuteFile.
}
function MobileConnect(AModule: TWfxModule; const AName: String; var ARemoteName: String): LongInt;
{en
   @true in a thread which the user does not wait for anymore
}
function ConnectionAbandoned: Boolean;

implementation

uses
  Forms, Controls, StdCtrls, ExtCtrls, Buttons, syncobjs, WfxPlugin, uLng, uMobile, uOSForms, uShowMsg;

type

  { TConnectThread }

  TConnectThread = class(TThread)
  private
    FModule: TWfxModule;
    FMainWin: PtrInt;
    FRemoteName: String;
    FError: String;
    FResult: LongInt;
    FDone: Boolean;
    FAbandoned: Boolean;
    procedure Finish;
  protected
    procedure Execute; override;
  end;

  { TConnectForm }

  TConnectForm = class(TModalForm)
  private
    FThread: TConnectThread;
    procedure TimerTick(Sender: TObject);
  public
    constructor CreateFor(AThread: TConnectThread; const AName: String);
  end;

var
  // One connection at a time, also when the previous one was cancelled
  ConnectLock: TCriticalSection;

function ConnectionAbandoned: Boolean;
begin
  Result:= (GetCurrentThreadId <> MainThreadID) and
           (TThread.CurrentThread is TConnectThread) and
           TConnectThread(TThread.CurrentThread).FAbandoned;
end;

{ TConnectThread }

procedure TConnectThread.Finish;
begin
  FDone:= True;
  // Nobody reads the result
  if FAbandoned then FreeOnTerminate:= True;
end;

procedure TConnectThread.Execute;
begin
  ConnectLock.Acquire;
  try
    if not FAbandoned then
    try
      FResult:= FModule.WfxExecuteFile(FMainWin, FRemoteName, 'open');
    except
      on E: Exception do
      begin
        FError:= E.Message;
        FResult:= FS_EXEC_OK;
      end;
    end;
  finally
    ConnectLock.Release;
  end;
  Synchronize(@Finish);
end;

{ TConnectForm }

constructor TConnectForm.CreateFor(AThread: TConnectThread; const AName: String);
var
  ALabel: TLabel;
  APanel: TPanel;
  AButton: TBitBtn;
  ATimer: TTimer;
begin
  inherited CreateNew(Application);
  FThread:= AThread;
  AutoSize:= True;
  ALabel:= TLabel.Create(Self);
  ALabel.Caption:= Format(rsMobileConnecting, [AName]);
  ALabel.ShowAccelChar:= False;
  ALabel.WordWrap:= True;
  ALabel.Align:= alTop;
  ALabel.BorderSpacing.Around:= MobilePx(12);
  ALabel.Parent:= Self;
  APanel:= TPanel.Create(Self);
  APanel.BevelOuter:= bvNone;
  APanel.Caption:= EmptyStr;
  APanel.Top:= 1000;
  APanel.Align:= alTop;
  APanel.AutoSize:= True;
  APanel.ChildSizing.Layout:= cclLeftToRightThenTopToBottom;
  APanel.ChildSizing.ControlsPerLine:= 1;
  APanel.ChildSizing.LeftRightSpacing:= MobilePx(8);
  APanel.Parent:= Self;
  AButton:= TBitBtn.Create(Self);
  AButton.Kind:= bkCancel;
  AButton.Parent:= APanel;
  ATimer:= TTimer.Create(Self);
  ATimer.Interval:= 50;
  ATimer.OnTimer:= @TimerTick;
  ATimer.Enabled:= True;
end;

procedure TConnectForm.TimerTick(Sender: TObject);
begin
  if FThread.FDone and (Screen.GetCurrentModalForm = Self) then ModalResult:= mrOK;
end;

function MobileConnect(AModule: TWfxModule; const AName: String; var ARemoteName: String): LongInt;
var
  AStart: QWord;
  AForm: TConnectForm;
  AThread: TConnectThread;
begin
  AThread:= TConnectThread.Create(True);
  AThread.FModule:= AModule;
  AThread.FMainWin:= Application.MainForm.Tag;
  AThread.FRemoteName:= ARemoteName;
  AThread.FResult:= FS_EXEC_OK;
  AThread.Start;
  // A near server answers at once, the window would only blink
  AStart:= GetTickCount64;
  while not AThread.FDone and (GetTickCount64 - AStart < 300) do CheckSynchronize(20);
  if not AThread.FDone then
  begin
    AForm:= TConnectForm.CreateFor(AThread, AName);
    try
      AForm.ShowModal;
    finally
      AForm.Free;
    end;
  end;
  if not AThread.FDone then
  begin
    // The thread ends by itself when the time of the connection is over
    AThread.FAbandoned:= True;
    Exit(FS_EXEC_OK);
  end;
  Result:= AThread.FResult;
  if Length(AThread.FError) > 0 then msgError(AThread.FError);
  if Result = FS_EXEC_SYMLINK then ARemoteName:= AThread.FRemoteName;
  AThread.WaitFor;
  AThread.Free;
end;

initialization
  ConnectLock:= TCriticalSection.Create;

finalization
  // The lock can be used by a cancelled connection still

end.
