{
   Sail Commander
   -------------------------------------------------------------------------
   Opening of files with the applications of Sailfish OS

   The default application is chosen by the exact type of the file. Generic
   parent types (text/plain, application/octet-stream) are never used, any
   application which declares them would get all the files.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
}

unit uMobileOpen;

{$mode objfpc}{$H+}

interface

{en
   Starts the application of the desktop file the way the system does it
   (D-Bus, sandbox). Returns @false when it is not possible.
}
function MobileLaunch(const ADesktop, AFileName: String): Boolean;
{en
   Type of the file, known extensions do not need the database of types
}
function MobileFileType(const AFileName: String): String;
{en
   Tells if the installed application opens files of the type and what
   it is made for according to the types, because applications of
   Sailfish OS usually have no category.
   @param(ACategory Name of the main category, empty when it is not known)
   @returns(@true if the application can open any files)
}
function MobileAppOpens(const ADesktop, AType: String; out ASuitable: Boolean; out ACategory: String): Boolean;
{en
   Changes the name and the icon of an application to those which are shown
   by the system. Files are often opened by a hidden helper without an own
   name and icon (jolla-gallery-openfile), they are taken from its application.
}
procedure MobileAppTitle(const ADesktop: String; var AName, AIcon: String);

implementation

uses
  Classes, SysUtils, URIParser, DCOSUtils, DCStrUtils, DCBasicTypes, uMobile, uMimeType,
  uMimeActions, uXdg, uSysFolders, uKeyFile, uMyUnix, uOSUtils, uOSForms, uShowForm,
  uTypes, uLog, uDCUtils{$IF DEFINED(LCLQT5)}, qt5{$ENDIF};

const
  // The database of types can be missing or incomplete
  KNOWN_TYPES: array[0..41] of array[0..1] of String = (
    ('jpg', 'image/jpeg'), ('jpeg', 'image/jpeg'), ('png', 'image/png'), ('gif', 'image/gif'),
    ('webp', 'image/webp'), ('bmp', 'image/bmp'), ('svg', 'image/svg+xml'), ('heic', 'image/heic'),
    ('tif', 'image/tiff'), ('tiff', 'image/tiff'),
    ('mp4', 'video/mp4'), ('m4v', 'video/mp4'), ('mov', 'video/quicktime'), ('mkv', 'video/x-matroska'),
    ('webm', 'video/webm'), ('avi', 'video/x-msvideo'), ('3gp', 'video/3gpp'), ('mpg', 'video/mpeg'),
    ('mpeg', 'video/mpeg'), ('wmv', 'video/x-ms-wmv'),
    ('mp3', 'audio/mpeg'), ('ogg', 'audio/ogg'), ('oga', 'audio/ogg'), ('opus', 'audio/ogg'),
    ('flac', 'audio/flac'), ('wav', 'audio/x-wav'), ('m4a', 'audio/mp4'), ('aac', 'audio/aac'),
    ('pdf', 'application/pdf'), ('doc', 'application/msword'), ('xls', 'application/vnd.ms-excel'),
    ('ppt', 'application/vnd.ms-powerpoint'),
    ('docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'),
    ('xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
    ('pptx', 'application/vnd.openxmlformats-officedocument.presentationml.presentation'),
    ('odt', 'application/vnd.oasis.opendocument.text'),
    ('ods', 'application/vnd.oasis.opendocument.spreadsheet'),
    ('odp', 'application/vnd.oasis.opendocument.presentation'),
    ('apk', 'application/vnd.android.package-archive'), ('rpm', 'application/x-rpm'),
    ('html', 'text/html'), ('htm', 'text/html'));

function GetExactType(const AFileName: String): String;
var
  I: Integer;
  AExt: String;
begin
  AExt:= LowerCase(Copy(ExtractFileExt(AFileName), 2, MaxInt));
  for I:= Low(KNOWN_TYPES) to High(KNOWN_TYPES) do
    if KNOWN_TYPES[I][0] = AExt then Exit(KNOWN_TYPES[I][1]);
  Result:= uMimeType.GetFileMimeType(AFileName);
end;

{en
   Applications which declare many types, but do not show the files
}
function IsUnwanted(const ADesktop, AType: String; AByUser: Boolean): Boolean;
begin
  // Speech Note reads texts aloud and transcribes records
  Result:= (Pos('dsnote', LowerCase(ADesktop)) > 0) and
           not (AByUser and (StrBegins(AType, 'text/') or StrBegins(AType, 'audio/')));
end;

{en
   Default applications of the type from a file in the mimeapps.list format
}
procedure ReadDefaults(const AFileName, AType: String; AList: TStrings);
var
  I, J: Integer;
  ALine: String;
  ADefaults: Boolean = False;
  AFile: TStringList;
  AItems: TDynamicStringArray;
begin
  if not mbFileExists(AFileName) then Exit;
  AFile:= TStringList.Create;
  try
    try
      AFile.LoadFromFile(AFileName);
    except
      Exit;
    end;
    for I:= 0 to AFile.Count - 1 do
    begin
      ALine:= Trim(AFile[I]);
      if StrBegins(ALine, '[') then
        ADefaults:= SameText(ALine, '[Default Applications]')
      else if ADefaults and StrBegins(ALine, AType + '=') then
      begin
        AItems:= SplitString(Copy(ALine, Length(AType) + 2, MaxInt), ';');
        for J:= Low(AItems) to High(AItems) do
          if Length(Trim(AItems[J])) > 0 then AList.Add(Trim(AItems[J]));
      end;
    end;
  finally
    AFile.Free;
  end;
end;

{en
   Installed applications which declare the type, the system ones are the first
}
procedure FindApplications(const APath, AType: String; AList: TStrings);
var
  AFound: TSearchRec;
  ADesktop: TKeyFile;
  AItems: TDynamicStringArray;
  I, AScore: Integer;
begin
  if FindFirst(APath + '*.desktop', faAnyFile, AFound) = 0 then
  try
    repeat
      AScore:= 0;
      try
        ADesktop:= TKeyFile.Create(APath + AFound.Name);
        try
          if ADesktop.ReadBool('Desktop Entry', 'Hidden', False) then Continue;
          AItems:= SplitString(ADesktop.ReadString('Desktop Entry', 'MimeType', EmptyStr), ';');
        finally
          ADesktop.Free;
        end;
      except
        Continue;
      end;
      for I:= Low(AItems) to High(AItems) do
      begin
        AItems[I]:= LowerCase(Trim(AItems[I]));
        if AItems[I] = AType then
          AScore:= 2
        else if (AScore = 0) and (Length(AItems[I]) > 2) and (AItems[I][Length(AItems[I])] = '*') and
                (AItems[I][1] <> '*') and StrBegins(AType, Copy(AItems[I], 1, Length(AItems[I]) - 1)) then
          AScore:= 1;
      end;
      if AScore = 0 then Continue;
      if StrBegins(AFound.Name, 'jolla-') or StrBegins(AFound.Name, 'sailfish-') then
        Inc(AScore, 2);
      // Sorted from the best one
      AList.Add(Chr(Ord('9') - AScore) + AFound.Name);
    until FindNext(AFound) <> 0;
  finally
    FindClose(AFound);
  end;
end;

function FindApplication(const AType: String; out ADesktop, AReason: String): Boolean;

  function Take(AList: TStrings; AByUser: Boolean; const AName: String): Boolean;
  var
    I: Integer;
    APath: String;
  begin
    for I:= 0 to AList.Count - 1 do
    begin
      if IsUnwanted(AList[I], AType, AByUser) then Continue;
      APath:= GetDesktopPath(AList[I]);
      if (Length(APath) = 0) or not mbFileExists(APath) then Continue;
      ADesktop:= APath;
      AReason:= AName;
      Exit(True);
    end;
    Result:= False;
  end;

var
  I: Integer;
  AUserApps: String;
  AList: TStringList;
  ADirs: TDynamicStringArray;
begin
  Result:= False;
  AUserApps:= IncludeTrailingPathDelimiter(GetUserDataDir) + 'applications/';
  AList:= TStringList.Create;
  try
    ReadDefaults(IncludeTrailingPathDelimiter(GetUserConfigDir) + 'mimeapps.list', AType, AList);
    ReadDefaults(AUserApps + 'mimeapps.list', AType, AList);
    ReadDefaults(AUserApps + 'defaults.list', AType, AList);
    if Take(AList, True, 'user') then Exit(True);
    AList.Clear;
    ReadDefaults('/etc/xdg/mimeapps.list', AType, AList);
    ADirs:= GetSystemDataDirs;
    for I:= Low(ADirs) to High(ADirs) do
    begin
      ReadDefaults(IncludeTrailingPathDelimiter(ADirs[I]) + 'applications/mimeapps.list', AType, AList);
      ReadDefaults(IncludeTrailingPathDelimiter(ADirs[I]) + 'applications/defaults.list', AType, AList);
    end;
    if Take(AList, False, 'system') then Exit(True);
    AList.Clear;
    for I:= Low(ADirs) to High(ADirs) do
      FindApplications(IncludeTrailingPathDelimiter(ADirs[I]) + 'applications/', AType, AList);
    FindApplications(AUserApps, AType, AList);
    AList.Sort;
    for I:= 0 to AList.Count - 1 do AList[I]:= Copy(AList[I], 2, MaxInt);
    if Take(AList, False, 'type') then Exit(True);
  finally
    AList.Free;
  end;
end;

function IsText(const AFileName, AType: String): Boolean;
var
  I: Integer;
  ATypes: TDynamicStringArray;
begin
  if StrBegins(AType, 'text/') then Exit(True);
  for I:= Low(KNOWN_TYPES) to High(KNOWN_TYPES) do
    if KNOWN_TYPES[I][1] = AType then Exit(False);
  ATypes:= GetFileMimeTypes(AFileName);
  for I:= Low(ATypes) to High(ATypes) do
    if ATypes[I] = 'text/plain' then Exit(True);
  Result:= False;
end;

procedure WriteLog(const AText: String);
begin
  LogWrite('Open: ' + AText, lmtInfo);
end;

function MobileLaunch(const ADesktop, AFileName: String): Boolean;
begin
  // The tool looks for the name in the folders with applications
  Result:= gMobileMode and ExecutableInSystemPath('lca-tool') and
           ExecCmdFork('lca-tool --triggerdesktop ' + QuoteStr(ExtractFileName(ADesktop)) + ' ' +
                       QuoteStr(FilenameToURI(AFileName)));
end;

function MobileFileType(const AFileName: String): String;
begin
  Result:= GetExactType(AFileName);
end;

function MobileAppOpens(const ADesktop, AType: String; out ASuitable: Boolean; out ACategory: String): Boolean;
var
  I: Integer;
  AItem, AExec: String;
  AFile: TKeyFile;
  AItems: TDynamicStringArray;
begin
  ASuitable:= False;
  ACategory:= EmptyStr;
  try
    AFile:= TKeyFile.Create(ADesktop);
    try
      AExec:= AFile.ReadString('Desktop Entry', 'Exec', EmptyStr);
      AItems:= SplitString(AFile.ReadString('Desktop Entry', 'MimeType', EmptyStr), ';');
    finally
      AFile.Free;
    end;
  except
    Exit(False);
  end;
  Result:= (Pos('%f', LowerCase(AExec)) > 0) or (Pos('%u', LowerCase(AExec)) > 0);
  for I:= Low(AItems) to High(AItems) do
  begin
    AItem:= LowerCase(Trim(AItems[I]));
    // Links are not files
    if (Length(AItem) = 0) or StrBegins(AItem, 'x-scheme-handler/') then Continue;
    Result:= True;
    if (AItem = AType) or
       ((Length(AItem) > 2) and (AItem[Length(AItem)] = '*') and (AItem[1] <> '*') and
        StrBegins(AType, Copy(AItem, 1, Length(AItem) - 1))) then ASuitable:= True;
    if Length(ACategory) > 0 then Continue;
    if StrBegins(AItem, 'video/') or StrBegins(AItem, 'audio/') then
      ACategory:= 'AudioVideo'
    else if StrBegins(AItem, 'image/') then
      ACategory:= 'Graphics'
    else if (AItem = 'application/pdf') or (AItem = 'application/msword') or (AItem = 'application/rtf') or
            StrBegins(AItem, 'application/vnd.ms-') or StrBegins(AItem, 'application/vnd.o') then
      ACategory:= 'Office'
    else if AItem = 'text/html' then
      ACategory:= 'Network';
  end;
  if ASuitable and IsUnwanted(ADesktop, AType, True) then ASuitable:= False;
end;

{en
   Applications of Sailfish OS keep the translated names in the catalogs of Qt
}
function TranslateTitle(const ACatalog, AId: String): String;
{$IF DEFINED(LCLQT5)}
const
  FOLDER = '/usr/share/translations/';
var
  ALanguage: String;
  AFile, AFolder, AText: WideString;
  ATranslator: QTranslatorH;
begin
  Result:= EmptyStr;
  if (Length(ACatalog) = 0) or (Length(AId) = 0) then Exit;
  ALanguage:= GetEnvironmentVariable('LC_ALL');
  if Length(ALanguage) = 0 then ALanguage:= GetEnvironmentVariable('LC_MESSAGES');
  if Length(ALanguage) = 0 then ALanguage:= GetEnvironmentVariable('LANG');
  if Pos('.', ALanguage) > 0 then ALanguage:= Copy(ALanguage, 1, Pos('.', ALanguage) - 1);
  if Length(ALanguage) = 0 then Exit;
  AFolder:= '';
  AFile:= UTF8Decode(FOLDER + ACatalog + '-' + ALanguage + '.qm');
  // Usually there is only the language without a country
  if (Pos('_', ALanguage) > 0) and not mbFileExists(UTF8Encode(AFile)) then
    AFile:= UTF8Decode(FOLDER + ACatalog + '-' + Copy(ALanguage, 1, Pos('_', ALanguage) - 1) + '.qm');
  if not mbFileExists(UTF8Encode(AFile)) then Exit;
  ATranslator:= QTranslator_Create(nil);
  try
    if QTranslator_load(ATranslator, @AFile, @AFolder) then
    begin
      AText:= '';
      QTranslator_translate(ATranslator, @AText, nil, PAnsiChar(AId));
      Result:= UTF8Encode(AText);
    end;
  finally
    QTranslator_Destroy(ATranslator);
  end;
end;
{$ELSE}
begin
  Result:= EmptyStr;
end;
{$ENDIF}

procedure MobileAppTitle(const ADesktop: String; var AName, AIcon: String);
const
  GROUP = 'Desktop Entry';
  PREFIXES: array[0..2] of String = ('jolla-', 'sailfish-', 'harbour-');
var
  I: Integer;
  ABase, AParent, S: String;

  function ReadTitle(const AFileName: String; AVisible: Boolean): Boolean;
  var
    AFile: TKeyFile;
    ATitle: String;
  begin
    Result:= False;
    try
      AFile:= TKeyFile.Create(AFileName);
      try
        if AVisible and AFile.ReadBool(GROUP, 'NoDisplay', False) then Exit;
        ATitle:= TranslateTitle(AFile.ReadString(GROUP, 'X-Amber-Translation-Catalog', EmptyStr),
                                AFile.ReadString(GROUP, 'X-Amber-Logical-Id', EmptyStr));
        if Length(ATitle) = 0 then
          ATitle:= TranslateTitle(AFile.ReadString(GROUP, 'X-MeeGo-Translation-Catalog', EmptyStr),
                                  AFile.ReadString(GROUP, 'X-MeeGo-Logical-Id', EmptyStr));
        if Length(ATitle) = 0 then ATitle:= AFile.ReadLocaleString(GROUP, 'Name', EmptyStr);
        if Length(ATitle) > 0 then AName:= ATitle;
        ATitle:= AFile.ReadString(GROUP, 'Icon', EmptyStr);
        if Length(ATitle) > 0 then AIcon:= ATitle;
        // Only a helper needs the title of its application
        Result:= AVisible or not AFile.ReadBool(GROUP, 'NoDisplay', False);
      finally
        AFile.Free;
      end;
    except
      Result:= False;
    end;
  end;

begin
  ABase:= ChangeFileExt(ExtractFileName(ADesktop), EmptyStr);
  if not ReadTitle(ADesktop, False) or (Length(AIcon) = 0) then
  begin
    AParent:= ABase;
    while Pos('-', AParent) > 0 do
    begin
      I:= Length(AParent);
      while AParent[I] <> '-' do Dec(I);
      SetLength(AParent, I - 1);
      S:= ExtractFilePath(ADesktop) + AParent + '.desktop';
      if mbFileExists(S) and ReadTitle(S, True) then Break;
    end;
  end;
  // Still a name of the package
  if (Length(AName) = 0) or SameText(AName, ABase) then
  begin
    AName:= ABase;
    for I:= Low(PREFIXES) to High(PREFIXES) do
      if StrBegins(AName, PREFIXES[I]) then AName:= Copy(AName, Length(PREFIXES[I]) + 1, MaxInt);
    if StrEnds(AName, '-openfile') then SetLength(AName, Length(AName) - Length('-openfile'));
    AName:= StringReplace(AName, '-', ' ', [rfReplaceAll]);
    if Length(AName) > 0 then AName[1]:= UpCase(AName[1]);
  end;
end;

function OpenFile(const AFileName: String): Boolean;
var
  ACommand: String;
  AList: TStringList;
  AEntry: PDesktopFileEntry;
  AType, ADesktop, AReason: String;
begin
  Result:= True;
  AType:= GetExactType(AFileName);
  if FindApplication(AType, ADesktop, AReason) then
  begin
    WriteLog(AType + ' (' + AReason + '): ' + ADesktop);
    if MobileLaunch(ADesktop, AFileName) then Exit;
    AEntry:= GetDesktopEntry(ADesktop);
    if AEntry = nil then Exit(False);
    AList:= TStringList.Create;
    try
      AList.Add(AFileName);
      AEntry^.MimeType:= AType;
      ACommand:= TranslateAppExecToCmdLine(AEntry, AList);
    finally
      AList.Free;
      Dispose(AEntry);
    end;
    Exit(ExecCmdFork(ACommand));
  end;

  if IsText(AFileName, AType) then
  begin
    WriteLog(AType + ': own window');
    // A change of an unpacked file would be lost
    if StrBegins(AFileName, GetTempDir) then
      ShowViewerByGlob(AFileName)
    else
      ShowEditorByGlob(AFileName);
    Exit;
  end;

  WriteLog(AType + ': no application');
  AList:= TStringList.Create;
  AList.Add(AFileName);
  // The list is freed by the window
  ShowOpenWithDialog(nil, AList);
end;

initialization
  if gMobileMode then gMobileOpenFile:= @OpenFile;

end.
