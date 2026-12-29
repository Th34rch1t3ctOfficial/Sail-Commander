{
   Sail Commander
   -------------------------------------------------------------------------
   Pages of the help shown inside the application

   The pages of https://doublecmd.github.io are shown without the menus and
   decorations of the web, only as a text with pictures in the colors of the
   application. They are a part of the application, newer ones and the other
   languages are downloaded.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
}

unit uMobileHelp;

{$mode objfpc}{$H+}

interface

{en
   Shows the list of the help pages
}
procedure MobileHelp;

implementation

uses
  Classes, SysUtils, Controls, Forms, Graphics, StdCtrls, LCLType, Types, Math, StrUtils, Clipbrd,
  LazUTF8, qt5, qtobjects, DCOSUtils, DCStrUtils, DCClassesUtf8, uGlobs, uGlobsPaths, uLng, uFileProcs, uPixMapManager,
  uGraphics, uMobile, uMobileUI, uMobileTools{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN) AND NOT DEFINED(HAIKU)}, uMobileOpen{$ENDIF};

const
  HELP_URL = 'https://doublecmd.github.io/doc/';

  ID_FIND = ID_USER;
  ID_REFRESH = ID_USER + 1;
  ID_NEXT = ID_USER + 2;
  ID_PREVIOUS = ID_USER + 3;
  ID_FIND_CLOSE = ID_USER + 4;

  // Marks a place inside of the page, never used by a text
  PLACE_MARK = WideChar($E000);

type

  THelpPlace = record
    Page, Anchor: String;
    Offset: Integer;
  end;

  { THelpView }

  THelpView = class(TToolView)
  private
    FDocument: QTextDocumentH;
    FHome: String;
    FPlace: THelpPlace;
    FHistory: array of THelpPlace;
    FFind: TEdit;
    FMatches: array of Integer;
    FMatch: Integer;
    FFound: Boolean;
    FPageWidth: Integer;
    // Downloading
    FManager: QNetworkAccessManagerH;
    FManagerHook: QNetworkAccessManager_hookH;
    FQueue: TStringList;
    FLoading: String;
    FWanted: THelpPlace;
    FHasWanted, FUpdating: Boolean;
    procedure Finished(AReply: QNetworkReplyH); cdecl;
    procedure NextDownload;
    procedure QueuePictures(const APage: String; AHtml: String);
    procedure QueueLinks(const APage: String; AHtml: String);
    procedure Add(const APath: String);
    procedure Downloaded(Data: PtrInt);
    procedure Failed(Data: PtrInt);

    function LocalFile(const APath: String): String;
    function Prepare(const APage, AHtml, AAnchor: String): String;
    function Show(const APlace: THelpPlace; AQuiet: Boolean = False): Boolean;
    procedure GoTo_(const ALink: String);
    procedure GoBack;
    procedure Refresh;
    procedure UpdatePlaces;
    procedure ClearFound;
    procedure FindAll;
    procedure ShowMatch;
    procedure FindStep(AStep: Integer);
    procedure ToggleFind;
    procedure FindChange(Sender: TObject);
    procedure FindKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    function LinkAt(X, Y: Integer): String;
    function PositionTop(ACursor: QTextCursorH): Integer;
  protected
    procedure Draw; override;
    procedure Click(AId: Integer); override;
    procedure Resize; override;
  public
    constructor CreateHelp(AForm: TMobileToolForm);
    destructor Destroy; override;
  end;

function ReadPage(const AFileName: String): String;
var
  AStream: TFileStreamEx;
begin
  Result:= EmptyStr;
  try
    AStream:= TFileStreamEx.Create(AFileName, fmOpenRead or fmShareDenyNone);
    try
      SetLength(Result, AStream.Size);
      if Length(Result) > 0 then AStream.ReadBuffer(Result[1], Length(Result));
    finally
      AStream.Free;
    end;
  except
    Result:= EmptyStr;
  end;
end;

{en
   Value of an attribute of a tag
}
function GetAttr(const ATag, AName: String): String;
var
  I, J: Integer;
begin
  Result:= EmptyStr;
  I:= Pos(' ' + AName + '="', LowerCase(ATag));
  if I = 0 then Exit;
  Inc(I, Length(AName) + 3);
  J:= PosEx('"', ATag, I);
  if J > 0 then Result:= Copy(ATag, I, J - I);
end;

{en
   Address of a link inside of the help, an empty string when it leads elsewhere
}
function ResolveLink(const APage, ALink: String): String;
var
  I: Integer;
  AParts, AResult: TStringList;
begin
  Result:= EmptyStr;
  if StartsText(HELP_URL, ALink) then
    Exit(ResolveLink('index.html', Copy(ALink, Length(HELP_URL) + 1, MaxInt)));
  if (Pos(':', ALink) > 0) or StartsStr('/', ALink) then Exit;
  AParts:= TStringList.Create;
  AResult:= TStringList.Create;
  try
    AParts.StrictDelimiter:= True;
    AParts.Delimiter:= '/';
    AParts.DelimitedText:= Copy(APage, 1, RPos('/', APage)) + ALink;
    for I:= 0 to AParts.Count - 1 do
      if AParts[I] = '..' then
      begin
        // Pictures of the application are beside the documentation
        if AResult.Count > 0 then AResult.Delete(AResult.Count - 1)
        else AResult.Add('..');
      end
      else if (AParts[I] <> '.') and (AParts[I] <> '') then
        AResult.Add(AParts[I]);
    for I:= 0 to AResult.Count - 1 do
      Result:= Result + IfThen(I > 0, '/') + AResult[I];
    // Nothing else can be read or written by a page
    if (Pos('..', Result) > 0) and not StartsStr('../pixmaps/', Result) then Result:= EmptyStr;
    if Pos('..', Copy(Result, 4, MaxInt)) > 0 then Result:= EmptyStr;
  finally
    AParts.Free;
    AResult.Free;
  end;
end;

function IsPage(const APath: String): Boolean;
begin
  Result:= EndsText('.html', APath) or SameText(APath, 'COPYING.txt');
end;

{ THelpView }

constructor THelpView.CreateHelp(AForm: TMobileToolForm);
var
  ALanguage: String;
begin
  inherited Create(AForm);
  Parent:= AForm;
  FQueue:= TStringList.Create;

  FFind:= TEdit.Create(Self);
  FFind.Font.PixelsPerInch:= Screen.PixelsPerInch;
  FFind.Font.Size:= FBig;
  FFind.AutoSize:= False;
  FFind.Visible:= False;
  FFind.TextHint:= rsMobileHelpSearch;
  FFind.OnChange:= @FindChange;
  FFind.OnKeyDown:= @FindKeyDown;
  FFind.Parent:= Self;

  ALanguage:= Copy(ExtractDelimited(2, ExtractFileName(gPOFileName), ['.']), 1, 2);
  FPlace.Page:= 'mobile/index.' + ALanguage + '.html';
  if not mbFileExists(LocalFile(FPlace.Page)) then FPlace.Page:= 'mobile/index.en.html';
  FHome:= FPlace.Page;
end;

destructor THelpView.Destroy;
begin
  Application.RemoveAsyncCalls(Self);
  if Assigned(FManagerHook) then QNetworkAccessManager_hook_Destroy(FManagerHook);
  if Assigned(FManager) then QNetworkAccessManager_Destroy(FManager);
  if Assigned(FDocument) then QTextDocument_Destroy(FDocument);
  FQueue.Free;
  inherited Destroy;
end;

function THelpView.LocalFile(const APath: String): String;
begin
  if StartsStr('../', APath) then
    Exit(gpExePath + Copy(APath, 4, MaxInt));
  // A downloaded page is newer
  Result:= gpCacheDir + PathDelim + 'help' + PathDelim + APath;
  if not mbFileExists(Result) then Result:= gpExePath + 'doc' + PathDelim + APath;
end;

{en
   Leaves only the text of the page and fits the pictures to the screen
}
function THelpView.Prepare(const APage, AHtml, AAnchor: String): String;
var
  S, ATag, AName, AFile, ALink: String;
  I, J, AWidth, AHeight, AMax: Integer;
  AOut: TStringStream;
  ASkipEnd: Boolean = False;

  function Color(AColor: TColor): String;
  begin
    AColor:= ColorToRGB(AColor);
    Result:= '#' + HexStr(Red(AColor), 2) + HexStr(Green(AColor), 2) + HexStr(Blue(AColor), 2);
  end;

begin
  S:= AHtml;
  if EndsText('.txt', APage) then
  begin
    S:= StringReplace(S, '&', '&amp;', [rfReplaceAll]);
    S:= StringReplace(S, '<', '&lt;', [rfReplaceAll]);
    S:= '<pre>' + StringReplace(S, #13, '', [rfReplaceAll]) + '</pre>';
  end;
  // Menus above and below the text
  I:= Pos('<div class="dchelpage">', S);
  if I > 0 then
  begin
    J:= RPos('<div class="footer">', S);
    if J < I then J:= Length(S) + 1;
    S:= Copy(S, I, J - I);
  end;

  AMax:= FPageWidth - MobilePx(24);
  if Red(ColorToRGB(Back)) < 128 then ALink:= '#8AB4F8' else ALink:= '#0000EE';
  AOut:= TStringStream.Create('');
  try
    AOut.WriteString('<html><head><style type="text/css">' +
      'body { color: ' + Color(Ink) + '; } ' +
      'a { color: ' + ALink + '; } ' +
      'code, var, kbd, tt { font-weight: bold; background-color: ' + Color(Face) + '; } ' +
      'pre { white-space: pre-wrap; ' + IfThen(EndsText('.txt', APage), '', 'background-color: ' + Color(Face) + '; ') + '} ' +
      'span.luacmt { color: #559955; } span.luastr { color: #CC6666; } span.luakyw { color: ' + ALink + '; } ' +
      '.italic, span.versionref { font-style: italic; } .bold { font-weight: bold; } ' +
      '</style></head><body>');
    I:= 1;
    while I <= Length(S) do
    begin
      J:= PosEx('<', S, I);
      if J = 0 then J:= Length(S) + 1;
      AOut.WriteString(Copy(S, I, J - I));
      if J > Length(S) then Break;
      I:= J;
      J:= PosEx('>', S, I);
      if J = 0 then Break;
      ATag:= Copy(S, I, J - I + 1);
      I:= J + 1;

      if StartsText('<img ', ATag) then
      begin
        AFile:= ResolveLink(APage, GetAttr(ATag, 'src'));
        if Length(AFile) > 0 then AFile:= LocalFile(AFile);
        if (Length(AFile) = 0) or not mbFileExists(AFile) then Continue;
        AWidth:= StrToIntDef(GetAttr(ATag, 'width'), 32);
        AHeight:= StrToIntDef(GetAttr(ATag, 'height'), 0);
        // Points of the web are bigger on this screen
        AHeight:= MobilePx(AHeight);
        AWidth:= MobilePx(AWidth);
        if AWidth > AMax then
        begin
          AHeight:= Int64(AHeight) * AMax div AWidth;
          AWidth:= AMax;
        end;
        ATag:= '<img src="file://' + AFile + '" width="' + IntToStr(AWidth) + '"' +
               IfThen(AHeight > 0, ' height="' + IntToStr(AHeight) + '"') + '>';
        // Black letters in the icons are not seen on a dark page
        if (Red(ColorToRGB(Back)) < 128) and StartsStr(gpExePath + 'pixmaps' + PathDelim + 'dctheme', AFile) then
          ATag:= '<span style="background-color: #D8D8D8;">' + ATag + '</span>';
        AOut.WriteString(ATag);
        Continue;
      end;

      // Columns are as wide as they need to be
      AName:= GetAttr(ATag, 'width');
      if (Length(AName) > 0) and not EndsStr('%', AName) then
        ATag:= StringReplace(ATag, ' width="' + AName + '"', '', [rfIgnoreCase]);
      // Only a name of a place, it would look like a link
      if StartsText('<a ', ATag) and (Pos(' href=', LowerCase(ATag)) = 0) then
        ASkipEnd:= True
      else if ASkipEnd and SameText(ATag, '</a>') then
        ASkipEnd:= False
      else
        AOut.WriteString(ATag);
      if (Length(AAnchor) > 0) and ((GetAttr(ATag, 'name') = AAnchor) or (GetAttr(ATag, 'id') = AAnchor)) then
        AOut.WriteString('&#xE000;');
    end;
    AOut.WriteString('</body></html>');
    Result:= AOut.DataString;
  finally
    AOut.Free;
  end;
end;

function THelpView.PositionTop(ACursor: QTextCursorH): Integer;
var
  ABlock: QTextBlockH;
  ARect: QRectFH;
begin
  ABlock:= QTextBlock_Create();
  ARect:= QRectF_Create();
  try
    QTextCursor_block(ACursor, ABlock);
    QAbstractTextDocumentLayout_blockBoundingRect(QTextDocument_documentLayout(FDocument), ARect, ABlock);
    Result:= Trunc(QRectF_top(ARect));
  finally
    QRectF_Destroy(ARect);
    QTextBlock_Destroy(ABlock);
  end;
end;

procedure THelpView.UpdatePlaces;
begin
  FTop:= HeaderHeight;
  if FFind.Visible then
  begin
    FFind.SetBounds(MobilePx(8), FTop + MobilePx(6), ClientWidth - MobilePx(164), MobilePx(36));
    Inc(FTop, MobilePx(48));
  end;
  FBottom:= ClientHeight;
end;

function THelpView.Show(const APlace: THelpPlace; AQuiet: Boolean): Boolean;
var
  S, AMark: WideString;
  AHtml, AFile: String;
  AFont: QFontH;
  ASize: QSizeFH;
  ACursor: QTextCursorH;
  AOption: QTextOptionH;
  AOffset: Integer;
begin
  AFile:= LocalFile(APlace.Page);
  Result:= mbFileExists(AFile);
  if not Result then
  begin
    if AQuiet then Exit;
    // Downloaded and shown then
    FWanted:= APlace;
    FHasWanted:= True;
    Add(APlace.Page);
    NextDownload;
    Exit;
  end;
  FHasWanted:= False;
  AHtml:= ReadPage(AFile);
  UpdatePlaces;
  FPageWidth:= ClientWidth;

  if Assigned(FDocument) then QTextDocument_Destroy(FDocument);
  FDocument:= QTextDocument_Create();
  QTextDocument_setUndoRedoEnabled(FDocument, False);
  QTextDocument_setDocumentMargin(FDocument, MobilePx(12));
  SetFont(True, False, Ink);
  AFont:= TQtFont(Canvas.Font.Reference.Handle).FHandle;
  QTextDocument_setDefaultFont(FDocument, AFont);
  AOption:= QTextOption_Create();
  QTextOption_setWrapMode(AOption, QTextOptionWrapAtWordBoundaryOrAnywhere);
  QTextDocument_setDefaultTextOption(FDocument, AOption);
  QTextOption_Destroy(AOption);
  S:= UTF8Decode(Prepare(APlace.Page, AHtml, APlace.Anchor));
  QTextDocument_setHtml(FDocument, @S);
  QTextDocument_setTextWidth(FDocument, FPageWidth);

  AOffset:= APlace.Offset;
  if Length(APlace.Anchor) > 0 then
  begin
    AMark:= PLACE_MARK;
    ACursor:= QTextCursor_Create();
    QTextDocument_find(FDocument, ACursor, @AMark);
    if not QTextCursor_isNull(ACursor) then
    begin
      QTextCursor_removeSelectedText(ACursor);
      if AOffset < 0 then AOffset:= PositionTop(ACursor) - MobilePx(8);
    end;
    QTextCursor_Destroy(ACursor);
  end;
  // The found text is marked by a change, which is taken back
  QTextDocument_setUndoRedoEnabled(FDocument, True);
  FFound:= False;
  SetLength(FMatches, 0);

  ASize:= QSizeF_Create();
  QTextDocument_size(FDocument, ASize);
  FContent:= Ceil(QSizeF_height(ASize));
  QSizeF_Destroy(ASize);

  FPlace:= APlace;
  FMoveTimer.Enabled:= False;
  FOffset:= EnsureRange(AOffset, 0, Max(0, FContent - (FBottom - FTop)));
  if FFind.Visible then FindAll;
  Invalidate;
end;

procedure THelpView.GoTo_(const ALink: String);
var
  I: Integer;
  AOld, APlace: THelpPlace;
begin
  I:= Pos('#', ALink);
  APlace.Offset:= 0;
  APlace.Anchor:= EmptyStr;
  APlace.Page:= ALink;
  if I > 0 then
  begin
    APlace.Anchor:= Copy(ALink, I + 1, MaxInt);
    APlace.Page:= Copy(ALink, 1, I - 1);
    APlace.Offset:= -1;
  end;
  if Length(APlace.Page) = 0 then
    APlace.Page:= FPlace.Page
  else
    APlace.Page:= ResolveLink(FPlace.Page, APlace.Page);
  if not IsPage(APlace.Page) then
  begin
{$IF DEFINED(UNIX) AND NOT DEFINED(DARWIN) AND NOT DEFINED(HAIKU)}
    if (Pos('://', ALink) > 0) and MobileOpenURL(ALink) then Exit;
{$ENDIF}
    Clipbrd.Clipboard.AsText:= ALink;
    MobileShowToastOn(TForm(Owner), rsMobileHelpLinkCopied);
    Exit;
  end;
  AOld:= FPlace;
  AOld.Offset:= FOffset;
  if Show(APlace) then
  begin
    SetLength(FHistory, Length(FHistory) + 1);
    FHistory[High(FHistory)]:= AOld;
  end;
end;

procedure THelpView.GoBack;
var
  APlace: THelpPlace;
begin
  if Length(FHistory) = 0 then Exit;
  APlace:= FHistory[High(FHistory)];
  SetLength(FHistory, Length(FHistory) - 1);
  Show(APlace, True);
end;

{ Downloading }

procedure THelpView.Add(const APath: String);
begin
  if (FQueue.IndexOf(APath) < 0) and (APath <> FLoading) then FQueue.Add(APath);
end;

procedure THelpView.QueuePictures(const APage: String; AHtml: String);
var
  I, J: Integer;
  APath: String;
begin
  I:= PosEx('<img ', AHtml, 1);
  while I > 0 do
  begin
    J:= PosEx('>', AHtml, I);
    if J = 0 then Exit;
    APath:= ResolveLink(APage, GetAttr(Copy(AHtml, I, J - I), 'src'));
    if (Length(APath) > 0) and not StartsStr('../', APath) and
       (EndsText('.png', APath) or EndsText('.gif', APath) or EndsText('.jpg', APath)) and
       not mbFileExists(LocalFile(APath)) then Add(APath);
    I:= PosEx('<img ', AHtml, J);
  end;
end;

procedure THelpView.QueueLinks(const APage: String; AHtml: String);
var
  I, J: Integer;
  APath: String;
begin
  I:= PosEx('<a ', AHtml, 1);
  while I > 0 do
  begin
    J:= PosEx('>', AHtml, I);
    if J = 0 then Exit;
    APath:= ResolveLink(APage, GetAttr(Copy(AHtml, I, J - I), 'href'));
    if StartsStr('en/', APath) and EndsText('.html', APath) then Add(APath);
    I:= PosEx('<a ', AHtml, J);
  end;
end;

procedure THelpView.Refresh;
begin
  if Length(FLoading) > 0 then Exit;
  FUpdating:= True;
  if StartsStr('mobile/', FPlace.Page) or not EndsText('.html', FPlace.Page) then
    // Everything what the list leads to
    QueueLinks(FPlace.Page, ReadPage(LocalFile('mobile/index.en.html')))
  else
    Add(FPlace.Page);
  NextDownload;
end;

procedure THelpView.NextDownload;
var
  S: WideString;
  AUrl: QUrlH;
  ARequest: QNetworkRequestH;
begin
  Invalidate;
  if (Length(FLoading) > 0) or (FQueue.Count = 0) then Exit;
  if FManager = nil then
  begin
    FManager:= QNetworkAccessManager_Create();
    FManagerHook:= QNetworkAccessManager_hook_Create(FManager);
    QNetworkAccessManager_hook_hook_finished(FManagerHook, @Finished);
  end;
  FLoading:= FQueue[0];
  FQueue.Delete(0);
  S:= UTF8Decode(GetEnvironmentVariable('DC_HELP_URL'));
  if Length(S) = 0 then S:= HELP_URL;
  S:= S + UTF8Decode(FLoading);
  AUrl:= QUrl_Create(@S);
  ARequest:= QNetworkRequest_Create(AUrl);
  QNetworkAccessManager_get(FManager, ARequest);
  QNetworkRequest_Destroy(ARequest);
  QUrl_Destroy(AUrl);
end;

procedure THelpView.Finished(AReply: QNetworkReplyH); cdecl;
var
  AData: QByteArrayH;
  AStream: TFileStreamEx;
  APath, AFile, S: String;
  AError: Integer;
begin
  APath:= FLoading;
  FLoading:= EmptyStr;
  AError:= Integer(QNetworkReply_error(AReply));
  S:= EmptyStr;
  if AError = 0 then
  begin
    AData:= QByteArray_Create();
    QIODevice_readAll(QIODeviceH(AReply), AData);
    SetString(S, QByteArray_constData(AData), QByteArray_size(AData));
    QByteArray_Destroy(AData);
  end;
  QObject_deleteLater(AReply);

  // A sign in page of a network is not the help
  if (AError = 0) and EndsText('.html', APath) and (Pos('dchelpage', S) = 0) then AError:= -1;

  if AError = 0 then
  try
    AFile:= gpCacheDir + PathDelim + 'help' + PathDelim + StringReplace(APath, '/', PathDelim, [rfReplaceAll]);
    mbForceDirectory(ExtractFileDir(AFile));
    AStream:= TFileStreamEx.Create(AFile, fmCreate);
    try
      if Length(S) > 0 then AStream.WriteBuffer(S[1], Length(S));
    finally
      AStream.Free;
    end;
    if EndsText('.html', APath) then QueuePictures(APath, S);
  except
    AError:= -1;
  end;

  // A missing picture is not important
  if (AError <> 0) and EndsText('.html', APath) then
  begin
    FQueue.Clear;
    Application.QueueAsyncCall(@Failed, 0);
  end
  else if FQueue.Count > 0 then
    NextDownload
  else
    Application.QueueAsyncCall(@Downloaded, 0);
end;

procedure THelpView.Downloaded(Data: PtrInt);
var
  AOld: THelpPlace;
begin
  AOld:= FPlace;
  AOld.Offset:= FOffset;
  if FHasWanted then
  begin
    if Show(FWanted, True) then
    begin
      SetLength(FHistory, Length(FHistory) + 1);
      FHistory[High(FHistory)]:= AOld;
    end;
  end
  else begin
    Show(AOld, True);
    if FUpdating then MobileShowToastOn(TForm(Owner), rsMobileHelpUpdated);
  end;
  FUpdating:= False;
  Invalidate;
end;

procedure THelpView.Failed(Data: PtrInt);
begin
  FHasWanted:= False;
  FUpdating:= False;
  MobileShowToastOn(TForm(Owner), rsMobileHelpOffline);
  Invalidate;
end;

{ Searching }

procedure THelpView.ClearFound;
begin
  if FFound then QTextDocument_undo(FDocument);
  FFound:= False;
end;

{en
   Finds all places of the text, the marked one is the first on the screen
}
procedure THelpView.FindAll;
var
  S: WideString;
  AFrom: Integer = 0;
  ACursor: QTextCursorH;
begin
  ClearFound;
  SetLength(FMatches, 0);
  FMatch:= 0;
  // One letter is everywhere
  if Assigned(FDocument) and (UTF8Length(FFind.Text) > 1) then
  begin
    S:= UTF8Decode(FFind.Text);
    ACursor:= QTextCursor_Create();
    try
      repeat
        QTextDocument_find(FDocument, ACursor, @S, AFrom);
        if QTextCursor_isNull(ACursor) then Break;
        AFrom:= QTextCursor_selectionEnd(ACursor);
        SetLength(FMatches, Length(FMatches) + 1);
        FMatches[High(FMatches)]:= QTextCursor_selectionStart(ACursor);
        if PositionTop(ACursor) < FOffset then FMatch:= Length(FMatches);
      until False;
    finally
      QTextCursor_Destroy(ACursor);
    end;
    if FMatch > High(FMatches) then FMatch:= 0;
  end;
  ShowMatch;
end;

procedure THelpView.ShowMatch;
var
  S: WideString;
  AColor: TQColor;
  ABrush: QBrushH;
  ACursor: QTextCursorH;
  AFormat: QTextCharFormatH;
  AY: Integer;
begin
  Invalidate;
  ClearFound;
  if Length(FMatches) = 0 then Exit;
  S:= UTF8Decode(FFind.Text);
  ACursor:= QTextCursor_Create();
  try
    QTextDocument_find(FDocument, ACursor, @S, FMatches[FMatch]);
    if QTextCursor_isNull(ACursor) then Exit;
    AY:= PositionTop(ACursor);
    AFormat:= QTextCharFormat_Create();
    ColorRefToTQColor(ColorToRGB(RGBToColor(255, 170, 60)), AColor);
    ABrush:= QBrush_Create(@AColor);
    QTextFormat_setBackground(AFormat, ABrush);
    QBrush_Destroy(ABrush);
    ColorRefToTQColor(clBlack, AColor);
    ABrush:= QBrush_Create(@AColor);
    QTextFormat_setForeground(AFormat, ABrush);
    QBrush_Destroy(ABrush);
    QTextCursor_mergeCharFormat(ACursor, AFormat);
    QTextCharFormat_Destroy(AFormat);
    FFound:= True;
    if (AY < FOffset) or (AY > FOffset + (FBottom - FTop) * 2 div 3) then
      SetOffset(AY - (FBottom - FTop) div 4);
  finally
    QTextCursor_Destroy(ACursor);
  end;
end;

procedure THelpView.FindStep(AStep: Integer);
begin
  if Length(FMatches) = 0 then Exit;
  FMatch:= (FMatch + AStep + Length(FMatches)) mod Length(FMatches);
  ShowMatch;
end;

procedure THelpView.ToggleFind;
begin
  FFind.Visible:= not FFind.Visible;
  if not FFind.Visible then
  begin
    // The keyboard is closed too
    if TForm(Owner).CanFocus then TForm(Owner).ActiveControl:= nil;
    FFind.Text:= EmptyStr;
  end;
  UpdatePlaces;
  SetOffset(FOffset);
  if FFind.Visible and FFind.CanFocus then FFind.SetFocus;
  Invalidate;
end;

procedure THelpView.FindChange(Sender: TObject);
begin
  FindAll;
end;

procedure THelpView.FindKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    Key:= 0;
    FindStep(1);
  end;
end;

{ Page }

function THelpView.LinkAt(X, Y: Integer): String;
const
  // A finger is not exact
  NEAR: array[0..6, 0..1] of Integer = ((0, 0), (-6, 0), (6, 0), (0, -7), (0, 7), (-12, 0), (12, 0));
var
  I: Integer;
  S: WideString;
  P: TQtPointF;
begin
  Result:= EmptyStr;
  if FDocument = nil then Exit;
  for I:= Low(NEAR) to High(NEAR) do
  begin
    P.x:= X + MobilePx(Abs(NEAR[I, 0])) * Sign(NEAR[I, 0]);
    P.y:= Y - FTop + FOffset + MobilePx(Abs(NEAR[I, 1])) * Sign(NEAR[I, 1]);
    S:= '';
    QAbstractTextDocumentLayout_anchorAt(QTextDocument_documentLayout(FDocument), @S, @P);
    if Length(S) > 0 then Exit(UTF8Encode(S));
  end;
end;

procedure THelpView.Resize;
var
  APlace: THelpPlace;
begin
  inherited Resize;
  if (FFind = nil) or (ClientWidth <= 0) then Exit;
  UpdatePlaces;
  if (Parent = nil) or not HandleAllocated or (ClientWidth = FPageWidth) then Exit;
  APlace:= FPlace;
  // The same place of a page which is now shorter or longer
  if FContent > 0 then APlace.Offset:= FOffset;
  Show(APlace, True);
end;

procedure THelpView.Draw;
var
  R: TRect;
  ARect: QRectFH;
  APainter: QPainterH;
  S: String;
  X, H, ASize, HeadWidth: Integer;

  procedure HeadIcon(ARight: Integer; const AName: String; AId: Integer);
  var
    ABitmap: TBitmap;
  begin
    R:= Classes.Rect(ARight - HeadWidth, 0, ARight, HeaderHeight);
    if FPressed = AId then
    begin
      Canvas.Brush.Style:= bsSolid;
      Canvas.Brush.Color:= BlendColor(Face, Ink, 18);
      Canvas.FillRect(R);
    end;
    // The same icon as in the panels, the bigger sizes look different
    if AId = ID_REFRESH then
    begin
      ABitmap:= PixMapManager.GetThemeIcon(AName, 24);
      if Assigned(ABitmap) and (ASize > 24) then ABitmap:= StretchBitmap(ABitmap, ASize, Face, True);
    end
    else
      ABitmap:= PixMapManager.GetThemeIcon(AName, ASize);
    Icon(R.Left + (R.Width - ASize) div 2, (R.Height - ASize) div 2, ASize, ABitmap);
    ABitmap.Free;
    AddHit(R, AId);
  end;

  procedure FindButton(ARight: Integer; const AName: String; AId: Integer);
  var
    ABitmap: TBitmap;
    AWidth: Integer;
  begin
    R:= Classes.Rect(ARight - MobilePx(44), HeaderHeight + MobilePx(6), ARight, HeaderHeight + MobilePx(42));
    Box(R, BlendColor(Face, Ink, IfThen(FPressed = AId, 30, 12)), BlendColor(Face, Ink, 12));
    AWidth:= Min(ASize, MobilePx(24));
    ABitmap:= PixMapManager.GetThemeIcon(AName, AWidth);
    Icon(R.Left + (R.Width - AWidth) div 2, R.Top + (R.Height - AWidth) div 2, AWidth, ABitmap);
    ABitmap.Free;
    AddHit(R, AId);
  end;

begin
  UpdatePlaces;
  if FPageWidth <> ClientWidth then Exit;

  if Assigned(FDocument) then
  begin
    APainter:= TQtDeviceContext(Canvas.Handle).Widget;
    ARect:= QRectF_Create(0, FOffset, ClientWidth, FBottom - FTop);
    QPainter_save(APainter);
    // Otherwise the texts would cover their own background
    QPainter_setBackgroundMode(APainter, QtTransparentMode);
    QPainter_translate(APainter, 0, FTop - FOffset);
    QTextDocument_drawContents(FDocument, APainter, ARect);
    QPainter_restore(APainter);
    QRectF_Destroy(ARect);
    AddHit(Classes.Rect(0, FTop, ClientWidth, FBottom), ID_ROW);
  end;

  // Title
  R:= Classes.Rect(0, 0, ClientWidth, HeaderHeight);
  Canvas.Brush.Style:= bsSolid;
  Canvas.Brush.Color:= Face;
  Canvas.FillRect(R);
  ASize:= gToolBarIconSize;
  HeadWidth:= MobilePx(40);
  HeadIcon(ClientWidth, 'process-stop', ID_CANCEL);
  HeadIcon(ClientWidth - HeadWidth, 'cm_refresh', ID_REFRESH);
  HeadIcon(ClientWidth - HeadWidth * 2, 'cm_search', ID_FIND);

  X:= MobilePx(16);
  if Length(FHistory) > 0 then
  begin
    if FPressed = ID_BACK then
    begin
      Canvas.Brush.Style:= bsSolid;
      Canvas.Brush.Color:= BlendColor(Face, Ink, 18);
      Canvas.FillRect(0, 0, MobilePx(48), HeaderHeight);
    end;
    H:= MobilePx(6);
    X:= MobilePx(20);
    Canvas.Pen.Color:= Ink;
    Canvas.Pen.Width:= Max(2, MobilePx(5) div 2);
    Canvas.Polyline([Classes.Point(X + H, HeaderHeight div 2 - H), Classes.Point(X, HeaderHeight div 2),
                     Classes.Point(X + H, HeaderHeight div 2 + H)]);
    Canvas.Pen.Width:= 1;
    X:= MobilePx(44);
    AddHit(Classes.Rect(0, 0, ClientWidth - HeadWidth * 3, HeaderHeight), ID_BACK);
  end;
  SetFont(True, True, Ink);
  TextAt(X, (HeaderHeight - Canvas.TextHeight('Wg')) div 2, ClientWidth - X - HeadWidth * 3,
         IfThen((Length(FLoading) > 0) or (FQueue.Count > 0), rsMobileHelpLoading, rsMobileMenuHelp));

  if FFind.Visible then
  begin
    Canvas.Brush.Style:= bsSolid;
    Canvas.Brush.Color:= Face;
    Canvas.FillRect(0, HeaderHeight, ClientWidth, FTop);
    FindButton(ClientWidth - MobilePx(104), 'go-previous', ID_PREVIOUS);
    FindButton(ClientWidth - MobilePx(56), 'go-next', ID_NEXT);
    FindButton(ClientWidth - MobilePx(8), 'mr-clearfield', ID_FIND_CLOSE);
    // Which one of the found places it is
    if UTF8Length(FFind.Text) > 1 then
    begin
      SetFont(False, False, Ink);
      S:= IntToStr(IfThen(Length(FMatches) > 0, FMatch + 1, 0)) + '/' + IntToStr(Length(FMatches));
      X:= Canvas.TextWidth(S) + MobilePx(12);
      H:= Canvas.TextHeight(S) + MobilePx(4);
      Canvas.Brush.Style:= bsSolid;
      Canvas.Brush.Color:= Face;
      Canvas.FillRect(ClientWidth - X, FTop, ClientWidth, FTop + H);
      TextAt(ClientWidth - X + MobilePx(6), FTop + MobilePx(2), X, S);
    end;
  end;
  Canvas.Pen.Color:= Line;
  Canvas.Line(0, FTop - 1, ClientWidth, FTop - 1);
end;

procedure THelpView.Click(AId: Integer);
var
  S: String;
  APlace: THelpPlace;
begin
  case AId of
    ID_CANCEL: TForm(Owner).ModalResult:= mrCancel;
    ID_BACK: GoBack;
    ID_REFRESH:
      // Returns to the list, there it downloads newer pages
      if FPlace.Page = FHome then
        Refresh
      else if Length(FLoading) = 0 then
      begin
        SetLength(FHistory, 0);
        APlace.Page:= FHome;
        APlace.Anchor:= EmptyStr;
        APlace.Offset:= 0;
        Show(APlace, True);
      end;
    ID_NEXT: FindStep(1);
    ID_PREVIOUS: FindStep(-1);
    ID_FIND, ID_FIND_CLOSE: ToggleFind;
    ID_ROW:
      begin
        S:= LinkAt(FDownPoint.X, FDownPoint.Y);
        if Length(S) > 0 then GoTo_(S);
      end;
  end;
end;

procedure MobileHelp;
var
  AForm: TMobileToolForm;
begin
  SetCaptureControl(nil);
  AForm:= TMobileToolForm.CreateTool;
  try
    THelpView.CreateHelp(AForm);
    AForm.ShowModal;
  finally
    AForm.Free;
  end;
end;

end.
