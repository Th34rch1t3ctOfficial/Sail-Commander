{
   Sail Commander
   -------------------------------------------------------------------------
   Input of a touch screen: text of the screen keyboard, taps under an opened
   menu and the lists of the combo boxes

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

unit uMobileInput;

{$mode objfpc}{$H+}

interface

{en
   Starts watching of the input, does nothing when it is watched already
}
procedure MobileHookInput;

implementation

{$IF DEFINED(LCLQT5)}

uses
  Classes, SysUtils, Types, Controls, Forms, StdCtrls, LCLType, LCLIntf, LazUTF8, LazUTF16,
  qt5, qtint, qtobjects, qtwidgets, uMobile, uMobileUI;

type

  { TMobileInput }

  TMobileInput = class
  private
    FHook: QObject_hookH;
    FComboBox: TCustomComboBox;
    // The press was not delivered, the release should not be too
    FPressEaten: Boolean;
    function EventFilter(Sender: QObjectH; Event: QEventH): Boolean; cdecl;
    function InputText(Sender: QObjectH; Event: QEventH): Boolean;
    function MouseEvent(Sender: QObjectH; Event: QEventH): Boolean;
    procedure ShowComboBox(Data: PtrInt);
  end;

  TComboBoxAccess = class(TCustomComboBox);

var
  MobileInput: TMobileInput = nil;

function IsInside(AWidget, AParent: QWidgetH): Boolean;
begin
  while Assigned(AWidget) do
  begin
    if AWidget = AParent then Exit(True);
    AWidget:= QWidget_parentWidget(AWidget);
  end;
  Result:= False;
end;

function TMobileInput.EventFilter(Sender: QObjectH; Event: QEventH): Boolean; cdecl;
begin
  Result:= False;
  try
    case QEvent_type(Event) of
      QEventInputMethod:
        Result:= InputText(Sender, Event);
      QEventMouseButtonPress,
      QEventMouseButtonRelease,
      QEventMouseButtonDblClick:
        if QObject_isWidgetType(Sender) then
          Result:= MouseEvent(Sender, Event);
    end;
  except
    on E: Exception do Application.HandleException(Self);
  end;
end;

{en
   LCL makes a key from the first letter of the text and uses the code of the
   letter as a code of the key: the small "p" is F1, "t" is F5 and "w" is F8,
   so writing of a name copied and deleted files. The edits of Qt take the
   text by themselves, the other controls get keys with right codes.
}
function TMobileInput.InputText(Sender: QObjectH; Event: QEventH): Boolean;
var
  AKey: Cardinal;
  AText, AChar: WideString;
  I, ALength: Integer;
  AWidget: TQtWidget;
  AKeyEvent: QKeyEventH;
begin
  Result:= True;
  if QObject_inherits(Sender, 'QLineEdit') or QObject_inherits(Sender, 'QTextEdit') or
     QObject_inherits(Sender, 'QPlainTextEdit') or QObject_inherits(Sender, 'QComboBox') or
     QObject_inherits(Sender, 'QAbstractSpinBox') then
  begin
    QObject_event(Sender, Event);
    Exit;
  end;
  if not QObject_isWidgetType(Sender) then Exit(False);
  AWidget:= TQtWidget(HwndFromWidgetH(QWidgetH(Sender)));
  if AWidget = nil then Exit(False);
  AText:= '';
  QInputMethodEvent_commitString(QInputMethodEventH(Event), @AText);
  I:= 1;
  while I <= Length(AText) do
  begin
    AKey:= UTF16CharacterToUnicode(@AText[I], ALength);
    if ALength < 1 then ALength:= 1;
    AChar:= Copy(AText, I, ALength);
    Inc(I, ALength);
    if (AKey = 10) or (AKey = 13) then
    begin
      AKey:= QtKey_Return;
      AChar:= #13;
    end
    else if AKey = 9 then
      AKey:= QtKey_Tab
    // Codes of the letter keys are the codes of the capital letters
    else if (AKey >= Ord('a')) and (AKey <= Ord('z')) then
      Dec(AKey, 32)
    else if AKey >= $7B then
      AKey:= 0;
    AKeyEvent:= QKeyEvent_create(QEventKeyPress, PtrInt(AKey), QtNoModifier, @AChar, False, 1);
    try
      AWidget.SlotKey(Sender, AKeyEvent);
    finally
      QKeyEvent_destroy(AKeyEvent);
    end;
  end;
end;

function TMobileInput.MouseEvent(Sender: QObjectH; Event: QEventH): Boolean;
var
  AWidget: TQtWidget;
  APress: Boolean;
begin
  Result:= False;
  APress:= QEvent_type(Event) <> QEventMouseButtonRelease;

  // Nothing under an opened menu gets a tap, neither just after it is closed
  if Assigned(MobileMenuOverlay) and MobileMenuOverlay.HandleAllocated and
     not IsInside(QWidgetH(Sender), TQtWidget(MobileMenuOverlay.Handle).Widget) then
  begin
    if APress then
    begin
      FPressEaten:= True;
      Exit(True);
    end;
    if FPressEaten then
    begin
      FPressEaten:= False;
      MobileCloseMenu;
      Exit(True);
    end;
    Exit;
  end;
  if APress and (GetTickCount64 - MobileMenuClosed < 300) then
  begin
    FPressEaten:= True;
    Exit(True);
  end;
  if FPressEaten then
  begin
    if APress then
      FPressEaten:= False
    else begin
      FPressEaten:= False;
      Exit(True);
    end;
  end;

  // Windows of the lists are closed by the system at once and the program
  // waits for them, so the lists are shown as menus
  if QObject_inherits(Sender, 'QComboBox') then
  begin
    AWidget:= TQtWidget(HwndFromWidgetH(QWidgetH(Sender)));
    if (AWidget = nil) or not (AWidget.LCLObject is TCustomComboBox) then Exit;
    Result:= True;
    if APress or (FComboBox <> nil) or not AWidget.LCLObject.IsEnabled then Exit;
    FComboBox:= TCustomComboBox(AWidget.LCLObject);
    Application.QueueAsyncCall(@ShowComboBox, 0);
  end;
end;

procedure TMobileInput.ShowComboBox(Data: PtrInt);
var
  P: TPoint;
  AIndex: Integer;
  AComboBox: TComboBoxAccess;
begin
  AComboBox:= TComboBoxAccess(FComboBox);
  try
    if AComboBox.CanSetFocus then AComboBox.SetFocus;
    // The list can be filled now
    AComboBox.DropDown;
    P:= AComboBox.ClientToScreen(Classes.Point(0, AComboBox.Height));
    AIndex:= MobileChooseItem(AComboBox.Items, AComboBox.ItemIndex, P.X, P.Y, AComboBox.Width);
    if AIndex >= 0 then
    begin
      AComboBox.ItemIndex:= AIndex;
      AComboBox.Change;
      AComboBox.Select;
    end;
    AComboBox.CloseUp;
  finally
    FComboBox:= nil;
  end;
end;

procedure MobileHookInput;
begin
  if Assigned(MobileInput) or not gMobileMode then Exit;
  MobileInput:= TMobileInput.Create;
  // The filter of the application is asked before the ones of the controls
  MobileInput.FHook:= QObject_hook_create(QCoreApplication_instance());
  QObject_hook_hook_events(MobileInput.FHook, @MobileInput.EventFilter);
end;

finalization
  if Assigned(MobileInput) then
  begin
    QObject_hook_destroy(MobileInput.FHook);
    FreeAndNil(MobileInput);
  end;

{$ELSE}

procedure MobileHookInput;
begin
end;

{$ENDIF}

end.
