
{
   Double commander
   -------------------------------------------------------------------------
   Implementing of Showing messages with localization

   Copyright (C) 2007-2020 Alexander Koblov (alexx2000@mail.ru)

   This library is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.

   This library is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
   GNU General Public License for more details.

   You should have received a copy of the GNU General Public License
   along with this library. If not, see <http://www.gnu.org/licenses/>.
}

{
   Seksi Commander
   ----------------------------
   Implementing of Showing messages with localization

   Licence  : GNU GPL v 2.0
   Author   : radek.cervinka@centrum.cz

   contributors:

   Koblov Alexander (Alexx2000@mail.ru)
}

unit uShowMsg;

{$mode delphi}{$H+}

interface

uses
  Forms, Dialogs, Classes, IntegerList, DCBasicTypes, Graphics;

type
  TMyMsgResult=(mmrOK, mmrNo, mmrYes, mmrCancel, mmrNone,
                mmrAppend, mmrResume, mmrCopyInto, mmrCopyIntoAll,
                mmrOverwrite, mmrOverwriteAll, mmrOverwriteOlder,
                mmrOverwriteSmaller, mmrOverwriteLarger, mmrAutoRenameSource, mmrAutoRenameTarget, mmrRenameSource,
                mmrSkip, mmrSkipAll, mmrIgnore, mmrIgnoreAll, mmrAll, mmrRetry, mmrAbort, mmrRetryAdmin,
                mmrUnlock);

  TMyMsgButton=(msmbOK, msmbNo, msmbYes, msmbCancel, msmbNone,
                msmbAppend, msmbResume, msmbCopyInto, msmbCopyIntoAll,
                msmbOverwrite, msmbOverwriteAll, msmbOverwriteOlder,
                msmbOverwriteSmaller, msmbOverwriteLarger, msmbAutoRenameSource, msmbAutoRenameTarget, msmbRenameSource,
                msmbSkip, msmbSkipAll, msmbIgnore, msmbIgnoreAll, msmbAll, msmbRetry, msmbAbort, msmbRetryAdmin,
                msmbUnlock,
                // Actions, they do not close the form and therefore have no corresponding result value:
                msmbCompare);

  TMyMsgActionButton = msmbCompare..High(TMyMsgButton);

  TMyMsgActionHandler = procedure(Button: TMyMsgActionButton) of object;

  { TDialogMainThread }

  TDialogMainThread = class
  private
    procedure SyncMsgBox;
    procedure SyncMessageBox;
    procedure SyncInputQuery;
    procedure SyncMessageChoiceBox;
  protected
    FThread: TThread;
    FCaption,
    FMessage,
    FValue: String;
    FMaskInput: Boolean;
    FFlags: Longint;
    FBtnDef, FBtnEsc: Integer;
    FButtons: array of TMyMsgButton;
    FButDefault,
    FButEscape: TMyMsgButton;
    FInputQueryResult: Boolean;
    FMsgBoxResult: TMyMsgResult;
    FMessageBoxResult: LongInt;
    FChoices: TDynamicStringArray;
  public
    constructor Create(AThread: TThread);
    destructor Destroy;override;
    function ShowMsgBox(const sMsg: String; const Buttons: array of TMyMsgButton; ButDefault, ButEscape:TMyMsgButton) : TMyMsgResult;
    function ShowMessageBox(const AText, ACaption: String; Flags: LongInt): LongInt;
    function ShowMessageChoiceBox(const Message, ACaption: String; Buttons: TDynamicStringArray; BtnDef, BtnEsc: Integer): Integer;
    function ShowInputQuery(const ACaption, APrompt: String; MaskInput: Boolean; var Value: String) : Boolean;
  end;

function msgYesNo(const sMsg: String; ButDefault: TMyMsgButton = msmbYes): Boolean; overload;
function msgYesNo(Thread: TThread; const sMsg: String): Boolean; overload;

function msgYesNoCancel(const sMsg: String; ButDefault: TMyMsgButton = msmbYes):TMyMsgResult; overload;
function msgYesNoCancel(Thread: TThread; const sMsg: String): TMyMsgResult; overload;

procedure msgOK(const sMsg: String); overload;
procedure msgOK(Thread: TThread; const sMsg: String); overload;

procedure msgWarning(const sMsg: String); overload;
procedure msgWarning(Thread: TThread; const sMsg: String); overload;

{en
   Splits the text to lines which are not wider, long words (paths) too
}
function MobileWrap(const AText: String; AFont: TFont; AWidth: Integer): String;
procedure msgError(const sMsg: String); overload;
procedure msgError(Thread: TThread; const sMsg: String); overload;

function MsgBox(const sMsg: String; const Buttons: array of TMyMsgButton; ButDefault, ButEscape: TMyMsgButton; ActionHandler: TMyMsgActionHandler = nil): TMyMsgResult; overload;
function MsgBox(Thread: TThread; const sMsg: String; const Buttons: array of TMyMsgButton; ButDefault, ButEscape: TMyMsgButton): TMyMsgResult; overload;

function MsgTest:TMyMsgResult;

function MsgChoiceBox(const Message: String; Buttons: TDynamicStringArray; BtnDef, BtnEsc: Integer): Integer; overload;
function MsgChoiceBox(const Message, ACaption: String; Buttons: TDynamicStringArray; BtnDef, BtnEsc: Integer): Integer; overload;
function MsgChoiceBox(const Message, ACaption: String; DlgType: TMsgDlgType; Buttons: TDynamicStringArray; BtnDef, BtnEsc: Integer; const ACopyText: String = ''): Integer; overload;
function MsgChoiceBox(Thread: TThread; const Message: String; Buttons: TDynamicStringArray; BtnDef, BtnEsc: Integer): Integer; overload;
function MsgChoiceBox(Thread: TThread; const Message, ACaption: String; Buttons: TDynamicStringArray; BtnDef, BtnEsc: Integer): Integer; overload;

{en
   Message box of the system with the look of the other messages, main thread only
}
function MobileMessageBox(const AText: String; AFlags: LongInt): LongInt;
{en
   Picture of the next message (idDialogXXX)
}
procedure MsgBoxKind(AKind: Integer);

function ShowMessageBox(const AText, ACaption: String; Flags: LongInt): LongInt; overload;
function ShowMessageBox(Thread: TThread; const AText, ACaption: String; Flags: LongInt): LongInt; overload;

function ShowInputQuery(const ACaption, APrompt: String; MaskInput: Boolean; var Value: String): Boolean; overload;
function ShowInputQuery(Thread: TThread; const ACaption, APrompt: String; MaskInput: Boolean; var Value: String): Boolean; overload;

function ShowInputQuery(const ACaption, APrompt: String; var Value: String): Boolean; overload;
function ShowInputQuery(Thread: TThread; const ACaption, APrompt: String; var Value: String): Boolean; overload;

function ShowInputComboBox(const sCaption, sPrompt : String; slValueList : TStringList; var sValue : String) : Boolean;
function ShowInputListBox(const sCaption, sPrompt : String; slValueList : TStringList; var sValue : String; var SelectedChoice:integer) : Boolean;
function ShowInputMultiSelectListBox(const sCaption, sPrompt : String; slValueList, slOutputSelected: TStringList) : Boolean; overload;
function ShowInputMultiSelectListBox(const sCaption, sPrompt : String; slValueList: TStringList; slOutputIndexSelected: TIntegerList) : Boolean; overload;

procedure msgLoadLng;

implementation

uses
  LCLIntf, LCLType, SysUtils, StdCtrls, Math, typinfo, Menus,
  fMsg, uLng, uMobile, Buttons, Controls, uLog, uGlobs, uDebug, ExtCtrls, DialogRes, LazUTF8,
  uPixMapManager;

const
  cMsgName = 'Double Commander';

var
  cLngButton: array[TMyMsgButton] of String;

{ TDialogMainThread }

procedure TDialogMainThread.SyncMsgBox;
begin
  FMsgBoxResult:= MsgBox(FMessage, FButtons, FButDefault, FButEscape);
end;

procedure TDialogMainThread.SyncMessageBox;
begin
  // The same window as for the other messages
  if gMobileMode then
  begin
    FMessageBoxResult:= MobileMessageBox(FMessage, FFlags);
    Exit;
  end;
  FMessageBoxResult:= MessageBoxFunction(PAnsiChar(FMessage), PAnsiChar(FCaption), FFlags);
end;

procedure TDialogMainThread.SyncInputQuery;
begin
  FInputQueryResult := LCLIntf.RequestInput(FCaption, FMessage, FMaskInput, FValue);
end;

procedure TDialogMainThread.SyncMessageChoiceBox;
begin
  FMessageBoxResult:= MsgChoiceBox(FMessage, FCaption, FChoices, FBtnDef, FBtnEsc);
end;

constructor TDialogMainThread.Create(AThread : TThread);
begin
  FThread:= AThread;
end;

destructor TDialogMainThread.Destroy;
begin
  FButtons:= nil;
  inherited Destroy;
end;

function TDialogMainThread.ShowMsgBox(const sMsg: String;
                           const Buttons: array of TMyMsgButton; ButDefault,
                           ButEscape: TMyMsgButton) : TMyMsgResult;
var
  I : Integer;
begin
  FMessage := sMsg;

  SetLength(FButtons, Length(Buttons));
  for I := Low(Buttons) to High(Buttons) do
    FButtons[I] := Buttons[I];

  FButDefault := ButDefault;
  FButEscape := ButEscape;

  TThread.Synchronize(FThread, SyncMsgBox);

  Result := FMsgBoxResult;
end;

function TDialogMainThread.ShowMessageBox(const AText, ACaption: String; Flags: LongInt): LongInt;
begin
  FCaption:= ACaption;
  FMessage:= AText;
  FFlags:= Flags;

  TThread.Synchronize(FThread, SyncMessageBox);

  Result:= FMessageBoxResult;
end;

function TDialogMainThread.ShowMessageChoiceBox(const Message,
  ACaption: String; Buttons: TDynamicStringArray; BtnDef, BtnEsc: Integer): Integer;
begin
  FBtnDef:= BtnDef;
  FBtnEsc:= BtnEsc;
  FMessage:= Message;
  FChoices:= Buttons;
  FCaption:= ACaption;

  TThread.Synchronize(FThread, SyncMessageChoiceBox);

  Result:= FMessageBoxResult;
end;

function TDialogMainThread.ShowInputQuery(const ACaption, APrompt: String;
  MaskInput: Boolean; var Value: String): Boolean;
begin
  FCaption:= ACaption;
  FMessage:= APrompt;
  FMaskInput:= MaskInput;
  FValue:= Value;

  TThread.Synchronize(FThread, SyncInputQuery);

  Value:= FValue;
  Result:= FInputQueryResult;
end;

var
  // Kind of the next message, zero when it is not told
  NextKind: Integer = 0;

procedure MobileGlyph(AButton: TControl; const AName: String);
var
  ABitmap: TBitmap;
begin
  ABitmap:= PixMapManager.GetThemeIcon(AName, MobileIconSize(16));
  if Assigned(ABitmap) then
  begin
    TBitBtn(AButton).Glyph.Assign(ABitmap);
    ABitmap.Free;
  end;
end;

{en
   Errors of the system and of the plugins are in English often, somebody else
   has to explain them
}
function IsForeignText(const AText: String): Boolean;
var
  I: Integer;
begin
  Result:= (StripHotkey(rsDlgButtonCancel) <> 'Cancel') and (Length(AText) > 25);
  if not Result then Exit;
  for I:= 1 to Length(AText) do
    if Ord(AText[I]) > 127 then Exit(False);
end;

function MobileWrap(const AText: String; AFont: TFont; AWidth: Integer): String;
var
  I, ALast, ACount: Integer;
  ALine, AChar: String;
  ABitmap: TBitmap;
begin
  Result:= EmptyStr;
  ALine:= EmptyStr;
  ALast:= 0;
  ABitmap:= TBitmap.Create;
  try
    ABitmap.Canvas.Font.Assign(AFont);
    ACount:= UTF8Length(AText);
    for I:= 1 to ACount do
    begin
      AChar:= UTF8Copy(AText, I, 1);
      ALine:= ALine + AChar;
      if (Length(ALine) > 1) and (ABitmap.Canvas.TextWidth(ALine) > AWidth) then
      begin
        if ALast = 0 then ALast:= Length(ALine) - Length(AChar);
        Result:= Result + TrimRight(Copy(ALine, 1, ALast)) + LineEnding;
        Delete(ALine, 1, ALast);
        ALast:= 0;
      end;
      if AChar[1] in [' ', PathDelim, '_', '-', '.'] then ALast:= Length(ALine);
    end;
  finally
    ABitmap.Free;
  end;
  Result:= Result + ALine;
end;

function SplitLongWords(const AText: String): String;
const
  LIMIT = 30;
var
  I, J: Integer;
  AWord, ALine: String;

  procedure AddWord;
  begin
    while UTF8Length(AWord) > LIMIT do
    begin
      ALine:= UTF8Copy(AWord, 1, LIMIT);
      // A path is split behind a folder
      J:= Length(ALine);
      while (J > LIMIT div 3) and (ALine[J] <> PathDelim) do Dec(J);
      if J > LIMIT div 3 then ALine:= Copy(ALine, 1, J);
      Result:= Result + ALine + LineEnding;
      Delete(AWord, 1, Length(ALine));
    end;
    Result:= Result + AWord;
    AWord:= EmptyStr;
  end;

begin
  Result:= EmptyStr;
  if Length(AText) > 4000 then Exit(AText);
  AWord:= EmptyStr;
  for I:= 1 to Length(AText) do
  begin
    if AText[I] in [#10, #13, ' '] then
    begin
      AddWord;
      Result:= Result + AText[I];
    end
    else
      AWord:= AWord + AText[I];
  end;
  AddWord;
end;

{en
   All the messages look the same: a picture of the kind of the message, the
   text and the buttons below
}
procedure SetMobileMsgBox(frmMsg: TfrmMsg; const sMsg: String; ACount: Integer);
var
  AKind, ASize: Integer;
  AImage: TImage;
  AButton: TBitBtn;
  ACopy: Boolean;
begin
  ACopy:= Length(frmMsg.CopyText) > 0;
  AKind:= NextKind;
  NextKind:= 0;
  if AKind = 0 then
  begin
    if ACount > 1 then AKind:= idDialogConfirm else AKind:= idDialogInfo;
  end;
  ASize:= MobilePx(32);
  AImage:= TImage.Create(frmMsg);
  AImage.Images:= DialogGlyphs;
  AImage.ImageIndex:= DialogGlyphs.DialogIcon[AKind];
  AImage.ImageWidth:= 32;
  AImage.Stretch:= True;
  AImage.Proportional:= True;
  AImage.SetBounds(MobilePx(14), MobilePx(14), ASize, ASize);
  AImage.Parent:= frmMsg;
  // A long word (a fingerprint, a path) would be cut
  frmMsg.lblMsg.Caption:= SplitLongWords(sMsg);
  if Length(frmMsg.CopyText) = 0 then frmMsg.CopyText:= sMsg;
  frmMsg.lblMsg.Layout:= tlCenter;
  frmMsg.lblMsg.Constraints.MinHeight:= ASize;
  frmMsg.lblMsg.BorderSpacing.Left:= MobilePx(20) + ASize;
  frmMsg.pnlButtons.BorderSpacing.Left:= 0;
  frmMsg.pnlButtons.BorderSpacing.Right:= 0;
  frmMsg.pnlButtons.BorderSpacing.Bottom:= 0;
  frmMsg.pnlButtons.Align:= alTop;
  if (ACount = 1) and (ACopy or (UTF8Length(sMsg) > 160) or IsForeignText(sMsg)) then
  begin
    // On the left of the OK button
    AButton:= TBitBtn.Create(frmMsg);
    AButton.Caption:= rsMobileEditCopy;
    AButton.Parent:= frmMsg.pnlButtons;
    MobileGlyph(AButton, 'edit-copy');
    AButton.OnClick:= frmMsg.ButtonCopyClick;
    frmMsg.pnlButtons.SetControlIndex(AButton, 0);
  end;
end;

procedure SetMsgBoxParams(var frmMsg: TfrmMsg; const sMsg: String;
                          const Buttons: array of TMyMsgButton; ButDefault, ButEscape: TMyMsgButton);

  procedure FormShowEvent(Self, Sender: TCustomForm);
  begin
    if (Self.Tag <> 0) and (TObject(Self.Tag) is TButton) then
      SendMessage(TButton(Self.Tag).Handle, $160C, 0, 1);
  end;

const
  cButtonCount = 8;
  cButtonSpace = 8;
var
  iIndex: Integer;
  iCount: Integer;
  Handler: TMethod;
  MenuItem: TMenuItem;
  CaptionWidth: Integer;
  More: Boolean = False;
  MinButtonWidth: Integer;
  iIndexDefault : Integer = -1;
begin
  Assert(Assigned(frmMsg));
  frmMsg.Position:= poScreenCenter;
  frmMsg.BorderStyle:= bsSingle;
  frmMsg.BorderIcons:= [biSystemMenu];

  frmMsg.Caption:= cMsgName;
  frmMsg.lblMsg.Caption:= sMsg;

  // Get default button width
  with TButton.Create(nil) do
  begin
    MinButtonWidth:= GetDefaultWidth;
    Free;
  end;

  // Determine number of buttons
  iCount:= High(Buttons);
  if iCount > cButtonCount then
  begin
    More:= True;
    iCount:= cButtonCount - 1;
    CaptionWidth:= frmMsg.Canvas.TextWidth(rsDlgButtonOther);
    if CaptionWidth >= (MinButtonWidth - cButtonSpace) then
      MinButtonWidth:= CaptionWidth + cButtonSpace;
  end;

  // Calculate minimum button width
  for iIndex:= Low(Buttons) to iCount do
  begin
    CaptionWidth:= frmMsg.Canvas.TextWidth(cLngButton[Buttons[iIndex]]);
    if CaptionWidth >= (MinButtonWidth - cButtonSpace) then
      MinButtonWidth:= CaptionWidth + cButtonSpace;
  end;

  // Add first 9 items as buttons
  for iIndex:= Low(Buttons) to iCount do
  begin
    if gMobileMode and (Buttons[iIndex] < Low(TMyMsgActionButton)) then
    begin
      // The same buttons with icons as in the other dialogs
      with TBitBtn.Create(frmMsg) do
      begin
        AutoSize:= True;
        Parent:= frmMsg.pnlButtons;
        Tag:= iIndex;
        // A question with two answers has the usual buttons, but "Cancel"
        // would not be clear when it is asked about cancelling
        if (Length(Buttons) = 2) and (sMsg <> rsMsgCancelOperation) and
           (Buttons[0] in [msmbOK, msmbYes]) and (Buttons[1] in [msmbNo, msmbCancel]) then
        begin
          if Buttons[iIndex] in [msmbOK, msmbYes] then
            Caption:= cLngButton[msmbOK]
          else
            Caption:= cLngButton[msmbCancel];
        end
        else
          Caption:= cLngButton[Buttons[iIndex]];
        case Buttons[iIndex] of
          msmbOK, msmbYes: LoadGlyphFromStock(idButtonOk);
          msmbNo, msmbCancel, msmbAbort: LoadGlyphFromStock(idButtonCancel);
          msmbRetry: LoadGlyphFromStock(idButtonRetry);
          msmbIgnore, msmbIgnoreAll: LoadGlyphFromStock(idButtonIgnore);
          msmbAll: LoadGlyphFromStock(idButtonYesToAll);
          msmbOverwrite, msmbOverwriteAll, msmbCopyInto, msmbCopyIntoAll:
            MobileGlyph(frmMsg.pnlButtons.Controls[frmMsg.pnlButtons.ControlCount - 1], 'edit-copy');
          msmbSkip, msmbSkipAll: MobileGlyph(frmMsg.pnlButtons.Controls[frmMsg.pnlButtons.ControlCount - 1], 'go-next');
        end;
        Constraints.MinWidth:= MinButtonWidth;
        OnClick:= frmMsg.ButtonClick;
        OnMouseUp:= frmMsg.MouseUpEvent;
        // Tells which button is on the right
        if Buttons[iIndex] in [msmbOK, msmbYes] then ModalResult:= mrOK;
        Cancel:= (Buttons[iIndex] = ButEscape);
        Default:= (Buttons[iIndex] = ButDefault);
        if Buttons[iIndex] = ButEscape then frmMsg.Escape:= iIndex;
      end;
      Continue;
    end;
    with TButton.Create(frmMsg) do
    begin
{$IF DEFINED(LCLCOCOA)}
      Constraints.MinHeight:= 34;
{$ENDIF}
      AutoSize:= True;
      Caption:= cLngButton[Buttons[iIndex]];
      Parent:= frmMsg.pnlButtons;
      Constraints.MinWidth:= MinButtonWidth;

      if Buttons[iIndex] >= Low(TMyMsgActionButton) then
        Tag:= -2-iIndex
      else
        Tag:= iIndex;

      if Buttons[iIndex] = msmbRetryAdmin then
      begin
        Handler.Data:= frmMsg;
        frmMsg.Tag:= GetHashCode;
        Handler.Code:= @FormShowEvent;
        frmMsg.OnShow:= TNotifyEvent(Handler);
        Constraints.MinWidth:= MinButtonWidth + GetSystemMetrics(49);
      end;

      OnClick:= frmMsg.ButtonClick;
      OnMouseUp:= frmMsg.MouseUpEvent;
      if Buttons[iIndex] = ButDefault then
      begin
        Default:= True;
        iIndexDefault:=iIndex;
      end;
      if Buttons[iIndex] = ButEscape then
        frmMsg.Escape:= iIndex;
    end;
  end;

  //Once the buttons has been added, let's set the correct "TabOrder" in such way:
  //1o) The one with the default is "TabOrder=0"
  //2o) If we press "TAB" key, it keeps moving to the right
  //Let's determine what should be the "TabOrder" initial value so
  //1. The default button will have tab order 0
  //2. When moving with "tab" key, it will move from left to right
  //"TabOrder" need to be set *after* all the buttons are there
  if iIndexDefault<>-1 then
  begin
    for iIndex:= 0 to pred(frmMsg.ComponentCount) do
    begin
      if frmMsg.Components[iIndex] is TButton then
        with frmMsg.Components[iIndex] as TButton do
        begin
          if Tag >= 0 then
            TabOrder:= (Tag+(iCount+1)-iIndexDefault) mod (iCount+1) //Tricky but it does it, no "if", no negative after to check, etc.
          else
            TabOrder:= (-2-Tag+(iCount+1)-iIndexDefault) mod (iCount+1);
        end;
    end;
  end;

  if gMobileMode then SetMobileMsgBox(frmMsg, sMsg, Length(Buttons));

  // More add as popup menu
  if More then
  begin
    // Add button with popup menu
    with TButton.Create(frmMsg) do
    begin
      AutoSize:= True;
      Caption:= rsDlgButtonOther;
      Parent:= frmMsg.pnlButtons;
      Constraints.MinWidth:= MinButtonWidth;
      OnClick:= frmMsg.ButtonOtherClick;
    end;
    // Fill popup menu
    for iIndex:= cButtonCount to High(Buttons) do
    begin
      MenuItem:= TMenuItem.Create(frmMsg.mnuOther);
      with MenuItem do
      begin
        if Buttons[iIndex] >= Low(TMyMsgActionButton) then
          Tag:= -2-iIndex
        else
          Tag:= iIndex;
        Caption:= cLngButton[Buttons[iIndex]];
        OnClick:= frmMsg.ButtonClick;
        frmMsg.mnuOther.Items.Add(MenuItem);
      end;
    end;
  end;
end;

type TMsgBoxHelper = class
  Buttons: array of TMyMsgButton;
  ActionHandler: TMyMsgActionHandler;
  procedure MsgBoxActionHandler(Tag: PtrInt);
end;

procedure TMsgBoxHelper.MsgBoxActionHandler(Tag: PtrInt);
begin
  ActionHandler(Buttons[-Tag-2]);
end;

function MsgBox(const sMsg: String; const Buttons: array of TMyMsgButton; ButDefault, ButEscape: TMyMsgButton; ActionHandler: TMyMsgActionHandler = nil): TMyMsgResult;
var
  frmMsg:TfrmMsg;
  MsgBoxHelper: TMsgBoxHelper = nil;
  I: Integer;
begin
  frmMsg:=TfrmMsg.Create(Application);
  try
    MsgBoxHelper := TMsgBoxHelper.Create();
    SetLength(MsgBoxHelper.Buttons, Length(Buttons));
    for I := Low(Buttons) to High(Buttons) do
      MsgBoxHelper.Buttons[I] := Buttons[I];
    MsgBoxHelper.ActionHandler := ActionHandler;
    frmMsg.ActionHandler := MsgBoxHelper.MsgBoxActionHandler;
  
    SetMsgBoxParams(frmMsg, sMsg, Buttons, ButDefault, ButEscape);
  
    frmMsg.ShowModal;
    if (frmMsg.iSelected)=-1 then
      Result:=mmrNone
    else
      { TODO : not safe code because of direct typecast from one enumeration to another,
               better to use array lookup }
      Result:=TMyMsgResult(Buttons[frmMsg.iSelected]);
  finally
    frmMsg.Free;
    MsgBoxHelper.Free;
  end;
end;

function MsgBox(Thread: TThread; const sMsg: String;
                         const Buttons: array of TMyMsgButton; ButDefault,
                         ButEscape: TMyMsgButton): TMyMsgResult;
var
  DialogMainThread : TDialogMainThread;
begin
  Result := mmrNone;
  DialogMainThread := TDialogMainThread.Create(Thread);
  try
    Result := DialogMainThread.ShowMsgBox(sMsg, Buttons, ButDefault, ButEscape);
  finally
    DialogMainThread.Free;
  end;
end;

function MsgTest: TMyMsgResult;
begin
  Result:= MsgBox('test language of msg subsystem'#10'Second line',[msmbOK, msmbNO, msmbYes, msmbCancel, msmbNone,
                       msmbAppend, msmbOverwrite, msmbOverwriteAll],msmbOK, msmbNO);
end;

function msgYesNo(const sMsg: String; ButDefault: TMyMsgButton = msmbYes):Boolean;
begin
  Result:= MsgBox(nil, sMsg,[msmbYes, msmbNo], ButDefault, msmbNo )= mmrYes;
end;

function msgYesNo(Thread: TThread; const sMsg: String): Boolean;
begin
  Result:= MsgBox(Thread, sMsg,[msmbYes, msmbNo], msmbYes, msmbNo )= mmrYes;
end;

function msgYesNoCancel(const sMsg: String; ButDefault: TMyMsgButton = msmbYes):TMyMsgResult;
begin
  Result:= MsgBox(sMsg,[msmbYes, msmbNo, msmbCancel], ButDefault, msmbCancel);
end;

function msgYesNoCancel(Thread: TThread; const sMsg: String): TMyMsgResult;
begin
  Result:= MsgBox(Thread, sMsg,[msmbYes, msmbNo, msmbCancel], msmbYes, msmbCancel);
end;

procedure MsgBoxKind(AKind: Integer);
begin
  if AKind in [idDialogWarning, idDialogError, idDialogInfo, idDialogConfirm] then NextKind:= AKind;
end;

function MobileMessageBox(const AText: String; AFlags: LongInt): LongInt;

  function Ask(const AButtons: array of TMyMsgButton): LongInt;
  var
    ADefault: Integer;
  begin
    ADefault:= (AFlags and $300) shr 8;
    if ADefault > High(AButtons) then ADefault:= 0;
    case MsgBox(AText, AButtons, AButtons[ADefault], AButtons[High(AButtons)]) of
      mmrOK: Result:= IDOK;
      mmrYes: Result:= IDYES;
      mmrNo: Result:= IDNO;
      mmrRetry: Result:= IDRETRY;
      mmrIgnore: Result:= IDIGNORE;
      mmrAbort: Result:= IDABORT;
      else Result:= IDCANCEL;
    end;
  end;

begin
  case AFlags and $F0 of
    MB_ICONERROR: NextKind:= idDialogError;
    MB_ICONWARNING: NextKind:= idDialogWarning;
    MB_ICONQUESTION: NextKind:= idDialogConfirm;
    MB_ICONINFORMATION: NextKind:= idDialogInfo;
    // Plugins do not tell it, it is a failed operation almost always
    else if (AFlags and $0F) = MB_OK then NextKind:= idDialogWarning;
  end;
  case AFlags and $0F of
    MB_OKCANCEL: Result:= Ask([msmbOK, msmbCancel]);
    MB_ABORTRETRYIGNORE: Result:= Ask([msmbRetry, msmbIgnore, msmbAbort]);
    MB_YESNOCANCEL: Result:= Ask([msmbYes, msmbNo, msmbCancel]);
    MB_YESNO: Result:= Ask([msmbYes, msmbNo]);
    MB_RETRYCANCEL: Result:= Ask([msmbRetry, msmbCancel]);
    else begin
      MsgBox(AText, [msmbOK], msmbOK, msmbOK);
      Result:= IDOK;
    end;
  end;
end;

procedure msgOK(const sMsg: String);
begin
  MsgBox(sMsg,[msmbOK],msmbOK, msmbOK);
end;

procedure msgOK(Thread: TThread; const sMsg: String);
begin
  MsgBox(Thread, sMsg,[msmbOK],msmbOK, msmbOK);
end;

procedure msgError(const sMsg: String);
begin
  NextKind:= idDialogError;
  MsgBox(sMsg,[msmbOK],msmbOK, msmbOK);
end;

procedure msgError(Thread: TThread; const sMsg: String);
begin
  NextKind:= idDialogError;
  MsgBox(Thread, sMsg,[msmbOK],msmbOK, msmbOK)
end;

procedure msgWarning(const sMsg: String);
begin
  if gShowWarningMessages then
  begin
    NextKind:= idDialogWarning;
    MsgBox(sMsg,[msmbOK],msmbOK, msmbOK);
  end
  else
    begin
      if gLogWindow then // if log window enabled then write error to it
        logWrite(sMsg, lmtError)
      else
        Beep;
    end;
end;

procedure msgWarning(Thread: TThread; const sMsg: String);
begin
  if gShowWarningMessages then
    MsgBox(Thread, sMsg,[msmbOK],msmbOK, msmbOK)
  else
    begin
      if gLogWindow then // if log window enabled then write error to it
        logWrite(Thread, sMsg, lmtError)
      else
        Beep;
    end;
end;

function ShowMessageBox(const AText, ACaption: String; Flags: LongInt): LongInt;
begin
  Result:= ShowMessageBox(nil, AText, ACaption, Flags);
end;

function ShowMessageBox(Thread: TThread; const AText, ACaption: String;
  Flags: LongInt): LongInt;
var
  DialogMainThread : TDialogMainThread;
begin
  Result:= 0;
  DialogMainThread:= TDialogMainThread.Create(Thread);
  try
    Result:= DialogMainThread.ShowMessageBox(AText, ACaption, Flags);
  finally
    DialogMainThread.Free;
  end;
end;

function ShowInputQuery(const ACaption, APrompt: String;
  MaskInput: Boolean; var Value: String): Boolean; overload;
begin
  Result:= ShowInputQuery(nil, ACaption, APrompt, MaskInput, Value);
end;

function ShowInputQuery(Thread: TThread; const ACaption, APrompt: String;
  MaskInput: Boolean; var Value: String): Boolean;
var
  DialogMainThread : TDialogMainThread;
begin
  Result := False;
  DialogMainThread:= TDialogMainThread.Create(Thread);
  try
    Result:= DialogMainThread.ShowInputQuery(ACaption, APrompt, MaskInput, Value);
  finally
    DialogMainThread.Free;
  end;
end;

function ShowInputQuery(const ACaption, APrompt: String;
  var Value: String): Boolean; overload;
begin
  Result:= ShowInputQuery(nil, ACaption, APrompt, False, Value);
end;

function ShowInputQuery(Thread: TThread; const ACaption, APrompt: String;
  var Value: String): Boolean;
begin
  Result:= ShowInputQuery(Thread, ACaption, APrompt, False, Value);
end;

function ShowInputComboBox(const sCaption, sPrompt : String; slValueList : TStringList;
                           var sValue : String) : Boolean;
var
  Index: Integer;
  frmDialog : TForm;
  lblPrompt : TLabel;
  cbValue : TComboBox;
  bbtnOK,
  bbtnCancel : TBitBtn;
begin
  frmDialog := TForm.CreateNew(nil, 0);
  with frmDialog do
    try
      BorderStyle := bsDialog;
      Position := poScreenCenter;
      AutoSize := True;
      Height := 120;
      ChildSizing.TopBottomSpacing := 8;
      ChildSizing.LeftRightSpacing := 8;
      Caption := sCaption;
      lblPrompt := TLabel.Create(frmDialog);
      with lblPrompt do
        begin
          Parent := frmDialog;
          Caption := sPrompt;
          Top := 6;
          Left := 6;
          WordWrap := True;
        end;
      cbValue := TComboBox.Create(frmDialog);
      with cbValue do
        begin
          Parent := frmDialog;
          Items.Assign(slValueList);
          Text := sValue;
          Left := 6;
          AnchorToNeighbour(akTop, 6, lblPrompt);
          Constraints.MinWidth := max(280, Screen.Width div 4);
        end;
      lblPrompt.AnchorSide[akRight].Side:= asrBottom;
      lblPrompt.AnchorSide[akRight].Control:= cbValue;
      lblPrompt.Anchors := lblPrompt.Anchors + [akRight];
      bbtnCancel := TBitBtn.Create(frmDialog);
      with bbtnCancel do
        begin
          Parent := frmDialog;
          Kind := bkCancel;
          Cancel := True;
          Left := 6;
          Width:= 90;
          Anchors := [akTop, akRight];
          AnchorToNeighbour(akTop, 18, cbValue);
          AnchorSide[akRight].Control := cbValue;
          AnchorSide[akRight].Side := asrRight;
        end;
      bbtnOK := TBitBtn.Create(frmDialog);
      with bbtnOK do
        begin
          Parent := frmDialog;
          Kind := bkOk;
          Default := True;
          Width:= 90;
          Anchors := [akTop, akRight];
          AnchorToNeighbour(akTop, 18, cbValue);
          AnchorToNeighbour(akRight, 6, bbtnCancel);
        end;
      Result := (ShowModal = mrOK);
      if Result then
      begin
        Index:= slValueList.IndexOf(cbValue.Text);
        if Index < 0 then
          slValueList.Add(cbValue.Text)
        else begin
          slValueList.Move(Index, 0);
        end;
        sValue := cbValue.Text;
      end;
    finally
      FreeAndNil(frmDialog);
    end; // with frmDialog
end;

type
  TProcedureHolder=class(TObject)
    public
      procedure ListBoxDblClick(Sender: TObject);
  end;

procedure TProcedureHolder.ListBoxDblClick(Sender: TObject);
begin
  TForm(TComponent(Sender).Owner).ModalResult:=mrOk;
end;

function InnerShowInputListBox(const sCaption, sPrompt: String; bMultiSelect:boolean; slValueList, slOutputSelected: TStringList; slOutputIndexSelected: TIntegerList; var sValue: String; var SelectedChoice:integer) : Boolean;
var
  frmDialog : TForm;
  lblPrompt : TLabel;
  lbValue : TListBox;
  bbtnOK, bbtnCancel, bbtnSelectAll : TBitBtn;
  iIndex, iModalResult: integer;
  ProcedureHolder:TProcedureHolder;
begin
  SelectedChoice:=-1;
  ProcedureHolder:=TProcedureHolder.Create;
  try
  frmDialog := TForm.CreateNew(nil, 0);
  with frmDialog do
    try
      BorderStyle := bsDialog;
      Position := poScreenCenter;
      AutoSize := True;
      Height := 120;
      ChildSizing.TopBottomSpacing := 8;
      ChildSizing.LeftRightSpacing := 8;
      Caption := sCaption;
      lblPrompt := TLabel.Create(frmDialog);
      with lblPrompt do
        begin
          Parent := frmDialog;
          Caption := sPrompt;
          Top := 6;
          Left := 6;
          WordWrap := True;
        end;
      lbValue := TListBox.Create(frmDialog);
      with lbValue do
        begin
          Parent := frmDialog;
          Height := (slValueList.Count*15)+50;
          if height=0 then Height:=150 else
            if height > (screen.Height div 2) then
              height := (Screen.Height div 2);
          Items.Assign(slValueList);
          ItemIndex:=Items.IndexOf(sValue);
          lbValue.MultiSelect:=bMultiSelect;
          if (ItemIndex=-1) AND (Items.count>0) then ItemIndex:=0;
          Left := 6;
          AnchorToNeighbour(akTop, 6, lblPrompt);
          Constraints.MinWidth := max(280, Screen.Width div 4);
          OnDblClick:= ProcedureHolder.ListBoxDblClick;
        end;
      lblPrompt.AnchorSide[akRight].Side:= asrBottom;
      lblPrompt.AnchorSide[akRight].Control:= lbValue;
      lblPrompt.Anchors := lblPrompt.Anchors + [akRight];
      if bMultiSelect then
        begin
          bbtnSelectAll := TBitBtn.Create(frmDialog);
          with bbtnSelectAll do
            begin
              Parent := frmDialog;
              Kind := bkAll;
              Cancel := True;
              Left := 6;
              Width:= 90;
              Anchors := [akTop, akLeft];
              AnchorToNeighbour(akTop, 18, lbValue);
              AnchorSide[akLeft].Control := lbValue;
              AnchorSide[akLeft].Side := asrLeft;
            end;
        end;
      bbtnCancel := TBitBtn.Create(frmDialog);
      with bbtnCancel do
        begin
          Parent := frmDialog;
          Kind := bkCancel;
          Cancel := True;
          Left := 6;
          Width:= 90;
          Anchors := [akTop, akRight];
          AnchorToNeighbour(akTop, 18, lbValue);
          AnchorSide[akRight].Control := lbValue;
          AnchorSide[akRight].Side := asrRight;
        end;
      bbtnOK := TBitBtn.Create(frmDialog);
      with bbtnOK do
        begin
          Parent := frmDialog;
          Kind := bkOk;
          Default := True;
          Width:= 90;
          Anchors := [akTop, akRight];
          AnchorToNeighbour(akTop, 18, lbValue);
          AnchorToNeighbour(akRight, 6, bbtnCancel);
        end;
      iModalResult:= ShowModal;
      Result := (iModalResult = mrOK) AND (lbValue.ItemIndex<>-1);
      if (not Result) AND (bMultiSelect) then
      begin
        Result:= (iModalResult = mrAll) and (lbValue.Items.Count > 0);
      end;
      if Result then
      begin
        sValue:=lbValue.Items.Strings[lbValue.ItemIndex];
        SelectedChoice:=lbValue.ItemIndex;
        if bMultiSelect then
        begin
          for iIndex:=0 to Pred(lbValue.Items.Count) do
          begin
            if (iModalResult = mrAll) or lbValue.Selected[iIndex] then
            begin
              if Assigned(slOutputSelected) then slOutputSelected.Add(lbValue.Items[iIndex]);
              if Assigned(slOutputIndexSelected) then slOutputIndexSelected.Add(iIndex);
            end;
          end;
        end;
      end;
    finally
      FreeAndNil(frmDialog);
    end; // with frmDialog

  finally
    ProcedureHolder.Free;
  end;
end;

function ShowInputListBox(const sCaption, sPrompt : String; slValueList : TStringList; var sValue : String; var SelectedChoice:integer) : Boolean;
begin
  Result := InnerShowInputListBox(sCaption, sPrompt, False, slValueList, nil, nil, sValue, SelectedChoice);
end;

function ShowInputMultiSelectListBox(const sCaption, sPrompt: String; slValueList, slOutputSelected: TStringList): Boolean;
var
  sDummyValue: String;
  iDummySelectedChoice: Integer = 0;
begin
  if slValueList.Count > 0 then sDummyValue := slValueList.Strings[0];
  Result := InnerShowInputListBox(sCaption, sPrompt, True, slValueList, slOutputSelected, nil, sDummyValue, iDummySelectedChoice);
end;

function ShowInputMultiSelectListBox(const sCaption, sPrompt: String; slValueList: TStringList; slOutputIndexSelected: TIntegerList): Boolean;
var
  sDummyValue: String;
  iDummySelectedChoice: Integer = 0;
begin
  if slValueList.Count > 0 then sDummyValue := slValueList.Strings[0];
  Result := InnerShowInputListBox(sCaption, sPrompt, True, slValueList, nil, slOutputIndexSelected, sDummyValue, iDummySelectedChoice);
end;

function MsgChoiceBox(const Message: String; Buttons: TDynamicStringArray; BtnDef, BtnEsc: Integer): Integer;
begin
  Result:= MsgChoiceBox(Message, EmptyStr, mtCustom, Buttons, BtnDef, BtnEsc);
end;

function MsgChoiceBox(const Message, ACaption: String; Buttons: TDynamicStringArray; BtnDef, BtnEsc: Integer): Integer;
begin
  Result:= MsgChoiceBox(Message, ACaption, mtCustom, Buttons, BtnDef, BtnEsc);
end;

function MsgChoiceBox(const Message, ACaption: String; DlgType: TMsgDlgType; Buttons: TDynamicStringArray; BtnDef, BtnEsc: Integer; const ACopyText: String = ''): Integer;
const
  cButtonSpace = 8;
var
  Index: Integer;
  frmMsg: TfrmMsg;
  CaptionWidth: Integer;
  MinButtonWidth, iCount: Integer;
begin
  frmMsg:= TfrmMsg.Create(Application);
  try
    frmMsg.BorderStyle:= bsSingle;
    frmMsg.Position:= poScreenCenter;
    frmMsg.BorderIcons:= [biSystemMenu];

    if Length(ACaption) > 0 then
      frmMsg.Caption:= ACaption
    else begin
      frmMsg.Caption:= Application.Title;
    end;

    frmMsg.lblMsg.WordWrap:= True;
    frmMsg.lblMsg.Caption:= Message;
    frmMsg.Constraints.MaxWidth:= 600;

    // Get default button width
    with TButton.Create(nil) do
    begin
      MinButtonWidth:= GetDefaultWidth;
      Free;
    end;

    // Calculate minimum button width
    for Index:= Low(Buttons) to High(Buttons) do
    begin
      CaptionWidth:= frmMsg.Canvas.TextWidth(Buttons[Index]);
      if CaptionWidth >= (MinButtonWidth - cButtonSpace) then
        MinButtonWidth:= CaptionWidth + cButtonSpace;
    end;
    iCount:= Length(Buttons);

    if gMobileMode then
    begin
      case DlgType of
        mtError: NextKind:= idDialogError;
        mtWarning: NextKind:= idDialogWarning;
        mtInformation: NextKind:= idDialogInfo;
      end;
      SetMobileMsgBox(frmMsg, Message, 2);
    end;

    if Length(ACopyText) > 0 then
    begin
      frmMsg.CopyText:= ACopyText;
      with TButton.Create(frmMsg) do
      begin
        AutoSize:= True;
        Caption:= rsMobileEditCopy;
        Parent:= frmMsg.pnlButtons;
        Constraints.MinWidth:= MinButtonWidth;
        OnClick:= frmMsg.ButtonCopyClick;
      end;
    end;

    // Add all buttons
    for Index:= Low(Buttons) to High(Buttons) do
    begin
      with TButton.Create(frmMsg) do
      begin
        Tag:= Index;
        AutoSize:= True;
        Caption:= Buttons[Index];
        Parent:= frmMsg.pnlButtons;
        OnClick:= frmMsg.ButtonClick;
        Constraints.MinWidth:= MinButtonWidth;
        if Index = BtnDef then
          Default:= True
        else if (Index = BtnEsc) then
        begin
          Cancel:= True;
          frmMsg.Escape:= BtnEsc;
        end;
        if BtnDef > -1 then
        begin
          TabOrder:= (Tag + iCount - BtnDef) mod iCount;
        end;
      end;
    end;

    frmMsg.ShowModal;
    Result:= frmMsg.iSelected;

  finally
    frmMsg.Free;
  end;
end;

function MsgChoiceBox(Thread: TThread; const Message: String;
  Buttons: TDynamicStringArray; BtnDef, BtnEsc: Integer): Integer;
begin
  Result:= MsgChoiceBox(Thread, Message, EmptyStr, Buttons, BtnDef, BtnEsc);
end;

function MsgChoiceBox(Thread: TThread; const Message, ACaption: String;
  Buttons: TDynamicStringArray; BtnDef, BtnEsc: Integer): Integer;
var
  DialogMainThread : TDialogMainThread;
begin
  Result := -1;
  DialogMainThread:= TDialogMainThread.Create(Thread);
  try
    Result:= DialogMainThread.ShowMessageChoiceBox(Message, ACaption, Buttons, BtnDef, BtnEsc);
  finally
    DialogMainThread.Free;
  end;
end;

procedure msgLoadLng;
var
  I: TMyMsgButton;
begin
  cLngButton[msmbOK]               := rsDlgButtonOK;
  cLngButton[msmbNo]               := rsDlgButtonNo;
  cLngButton[msmbYes]              := rsDlgButtonYes;
  cLngButton[msmbCancel]           := rsDlgButtonCancel;
  cLngButton[msmbNone]             := rsDlgButtonNone;
  cLngButton[msmbAppend]           := rsDlgButtonAppend;
  cLngButton[msmbResume]           := rsDlgButtonResume;
  cLngButton[msmbCopyInto]         := rsDlgButtonCopyInto;
  cLngButton[msmbCopyIntoAll]      := rsDlgButtonCopyIntoAll;
  cLngButton[msmbOverwrite]        := rsDlgButtonOverwrite;
  cLngButton[msmbOverwriteAll]     := rsDlgButtonOverwriteAll;
  cLngButton[msmbOverwriteOlder]   := rsDlgButtonOverwriteOlder;
  cLngButton[msmbOverwriteSmaller] := rsDlgButtonOverwriteSmaller;
  cLngButton[msmbOverwriteLarger]  := rsDlgButtonOverwriteLarger;
  cLngButton[msmbAutoRenameSource] := rsDlgButtonAutoRenameSource;
  cLngButton[msmbAutoRenameTarget] := rsDlgButtonAutoRenameTarget;
  cLngButton[msmbRenameSource]     := rsDlgButtonRename;
  cLngButton[msmbSkip]             := rsDlgButtonSkip;
  cLngButton[msmbSkipAll]          := rsDlgButtonSkipAll;
  cLngButton[msmbIgnore]           := rsDlgButtonIgnore;
  cLngButton[msmbIgnoreAll]        := rsDlgButtonIgnoreAll;
  cLngButton[msmbAll]              := rsDlgButtonAll;
  cLngButton[msmbRetry]            := rsDlgButtonRetry;
  cLngButton[msmbAbort]            := rsDlgButtonAbort;
  cLngButton[msmbRetryAdmin]       := rsDlgButtonRetryAdmin;
  cLngButton[msmbUnlock]           := rsDlgButtonUnlock;
  cLngButton[msmbCompare]          := rsDlgButtonCompare;

  for I:= Low(TMyMsgButton) to High(TMyMsgButton) do
  begin
    // A reminder in case someone forgots to assign text.
    if cLngButton[I] = EmptyStr then
      DCDebug('Warning: MsgBox button ' + GetEnumName(TypeInfo(TMyMsgButton), Integer(I)) + ' caption not set.');
  end;
end;

end.
