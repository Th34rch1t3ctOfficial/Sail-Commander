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

uses
  Classes;

{en
   Starts the application of the desktop file the way the system does it
   (D-Bus, sandbox). Returns @false when it is not possible.
}
function MobileLaunch(const ADesktop, AFileName: String): Boolean;
{en
   Opens the files with the application
}
procedure MobileOpenWith(const ADesktop: String; AFiles: TStrings);
{en
   Applications for the type of the file, the default one is the first.
   Every item is a full name of a desktop file.
}
procedure MobileAppsFor(const AFileName: String; AList: TStrings);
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
{en
   Opens a link always in an internet browser. A link of a page has the type
   of a text for some applications, so it is not opened like a file.
}
function MobileOpenURL(const AUrl: String): Boolean;

implementation

uses
  SysUtils, Process, Forms, LCLIntf, URIParser, uMobileUI, uShowMsg, uLng, DCOSUtils, DCStrUtils, DCBasicTypes, uMobile, uMimeType,
  uMimeActions, uXdg, uSysFolders, uKeyFile, uMyUnix, uOSUtils, uOSForms, uShowForm,
  uTypes, uLog, uDCUtils{$IF DEFINED(LCLQT5)}, qt5{$ENDIF};

const
  // The database of types can be missing or incomplete
  KNOWN_TYPES: array[0..44] of array[0..1] of String = (
    ('jpg', 'image/jpeg'), ('jpeg', 'image/jpeg'), ('png', 'image/png'), ('gif', 'image/gif'),
    ('webp', 'image/webp'), ('bmp', 'image/bmp'), ('svg', 'image/svg+xml'), ('heic', 'image/heic'),
    ('tif', 'image/tiff'), ('tiff', 'image/tiff'),
    ('mp4', 'video/mp4'), ('m4v', 'video/mp4'), ('mov', 'video/quicktime'), ('mkv', 'video/x-matroska'),
    ('webm', 'video/webm'), ('avi', 'video/x-msvideo'), ('3gp', 'video/3gpp'), ('mpg', 'video/mpeg'),
    ('mpeg', 'video/mpeg'), ('ts', 'video/mp2t'), ('m2ts', 'video/mp2t'), ('ogv', 'video/ogg'), ('wmv', 'video/x-ms-wmv'),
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

procedure WriteLog(const AText: String);
begin
  LogWrite('Open: ' + AText, lmtInfo);
end;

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
   Android applications have desktop files made by the system
}
function IsAndroid(const ADesktop: String): Boolean;
var
  AFile: TKeyFile;
begin
  Result:= StrBegins(ExtractFileName(ADesktop), 'apkd');
  if Result then Exit;
  try
    AFile:= TKeyFile.Create(ADesktop);
    try
      Result:= Pos('apkd-launcher', AFile.ReadString('Desktop Entry', 'Exec', EmptyStr)) > 0;
    finally
      AFile.Free;
    end;
  except
    Result:= False;
  end;
end;

{en
   Android applications which open files of the type
}
procedure FindAndroid(const AType: String; AList: TStrings);
var
  ADirs: TDynamicStringArray;

  procedure Find(const APath: String);
  var
    I, AScore: Integer;
    AFound: TSearchRec;
    ADesktop: TKeyFile;
    AItems: TDynamicStringArray;
  begin
    if FindFirst(APath + '*.desktop', faAnyFile, AFound) = 0 then
      repeat
        if not IsAndroid(APath + AFound.Name) then Continue;
        try
          ADesktop:= TKeyFile.Create(APath + AFound.Name);
          try
            AItems:= SplitString(LowerCase(ADesktop.ReadString('Desktop Entry', 'MimeType', EmptyStr)), ';');
          finally
            ADesktop.Free;
          end;
        except
          Continue;
        end;
        AScore:= 0;
        for I:= Low(AItems) to High(AItems) do
        begin
          AItems[I]:= Trim(AItems[I]);
          if AItems[I] = AType then
            AScore:= 3
          else if (AScore < 2) and (AItems[I] = Copy(AType, 1, Pos('/', AType)) + '*') then
            AScore:= 2
          else if (AScore < 1) and (AItems[I] = '*/*') then
            AScore:= 1;
        end;
        // The best ones are the first
        if AScore > 0 then AList.Add(Chr(Ord('9') - AScore) + APath + AFound.Name);
      until FindNext(AFound) <> 0;
    FindClose(AFound);
  end;

var
  I: Integer;
  AFound: TStringList;
begin
  AFound:= TStringList.Create;
  try
    AList.BeginUpdate;
    Find(IncludeTrailingPathDelimiter(GetUserDataDir) + 'applications/');
    ADirs:= GetSystemDataDirs;
    for I:= Low(ADirs) to High(ADirs) do
      Find(IncludeTrailingPathDelimiter(ADirs[I]) + 'applications/');
    AFound.Assign(AList);
    AFound.Sort;
    AList.Clear;
    for I:= 0 to AFound.Count - 1 do AList.Add(Copy(AFound[I], 2, MaxInt));
    AList.EndUpdate;
  finally
    AFound.Free;
  end;
end;

{en
   Applications run in a sandbox and see only the folders which are in their
   permissions. @false when the application would not see the file.
}
function CanRead(const ADesktop, AFileName: String): Boolean;
var
  I: Integer;
  AFile: TKeyFile;
  AHome, AName, APermission: String;
  AItems: TDynamicStringArray;

  function Inside(const APath: String): Boolean;
  begin
    Result:= StrBegins(AName, AHome + APath + '/');
  end;

begin
  AItems:= nil;
  try
    AFile:= TKeyFile.Create(ADesktop);
    try
      if not AFile.SectionExists('X-Sailjail') or
         SameText(AFile.ReadString('X-Sailjail', 'Sandboxing', EmptyStr), 'Disabled') then Exit(True);
      AItems:= SplitString(AFile.ReadString('X-Sailjail', 'Permissions', EmptyStr), ';');
    finally
      AFile.Free;
    end;
  except
    Exit(True);
  end;
  AName:= AFileName;
  AHome:= IncludeTrailingPathDelimiter(GetHomeDir);
  for I:= Low(AItems) to High(AItems) do
  begin
    APermission:= Trim(AItems[I]);
    case APermission of
      'Pictures': Result:= Inside('Pictures') or Inside('android_storage/Pictures') or Inside('android_storage/DCIM');
      'Videos': Result:= Inside('Videos') or Inside('android_storage/Movies');
      'Music': Result:= Inside('Music') or Inside('android_storage/Music');
      'Documents': Result:= Inside('Documents');
      'Downloads': Result:= Inside('Downloads') or Inside('android_storage/Download');
      'PublicDir': Result:= Inside('Public');
      'RemovableMedia': Result:= StrBegins(AName, '/run/media/') or StrBegins(AName, '/media/');
      'UserDirs': Result:= Inside('Pictures') or Inside('Videos') or Inside('Music') or Inside('Documents') or
                           Inside('Downloads') or Inside('Public') or Inside('Templates') or Inside('Desktop');
      else Result:= False;
    end;
    if Result then Exit;
  end;
  Result:= StrBegins(AName, '/usr/share/');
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
        // A player of music declares only some of the formats
        else if (AScore = 0) and StrBegins(AType, 'audio/') and StrBegins(AItems[I], 'audio/') then
          AScore:= 1
        else if (AScore = 0) and (Length(AItems[I]) > 2) and (AItems[I][Length(AItems[I])] = '*') and
                (AItems[I][1] <> '*') and StrBegins(AType, Copy(AItems[I], 1, Length(AItems[I]) - 1)) then
          AScore:= 1;
      end;
      if AScore = 0 then Continue;
      // They are only a replacement, see FindAndroid
      if IsAndroid(APath + AFound.Name) then Continue;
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


function MobileLaunch(const ADesktop, AFileName: String): Boolean;
var
  AUri: String;
begin
  // A link is sent as it is
  if Pos('://', AFileName) > 0 then AUri:= AFileName else AUri:= FilenameToURI(AFileName);
  // The tool looks for the name in the folders with applications
  Result:= gMobileMode and ExecutableInSystemPath('lca-tool') and
           ExecCmdFork('lca-tool --triggerdesktop ' + QuoteStr(ExtractFileName(ADesktop)) + ' ' +
                       QuoteStr(AUri));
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
    if ((AItem = '*/*') and IsAndroid(ADesktop)) or (AItem = AType) or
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

{en
   The Gallery refuses photos sent by other applications, also those from
   its own folders
}
function GalleryRefuses(const ADesktop, AType: String): Boolean;
begin
  Result:= StrBegins(AType, 'image/') and StrBegins(ExtractFileName(ADesktop), 'jolla-gallery');
end;

{en
   Starts the application by the command of its desktop file
}
function StartApplication(const ADesktop, AFileName, AType: String): Boolean;
var
  ACommand: String;
  AList: TStringList;
  AEntry: PDesktopFileEntry;
begin
  if MobileLaunch(ADesktop, AFileName) then Exit(True);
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
  Result:= ExecCmdFork(ACommand);
end;

function MobileOpenURL(const AUrl: String): Boolean;
var
  AType, ADesktop, AReason: String;
begin
  AType:= 'x-scheme-handler/' + LowerCase(Copy(AUrl, 1, Pos(':', AUrl) - 1));
  Result:= FindApplication(AType, ADesktop, AReason);
  if not Result then
  begin
    // The browser of the system
    ADesktop:= GetDesktopPath('sailfish-browser.desktop');
    Result:= (Length(ADesktop) > 0) and mbFileExists(ADesktop);
    AReason:= 'browser';
  end;
  if Result then
  begin
    WriteLog('link: ' + ADesktop + ' (' + AReason + ')');
    Result:= StartApplication(ADesktop, AUrl, AType);
  end;
  if not Result then
    Result:= (mbFileExists('/usr/bin/xdg-open') and ExecCmdFork('/usr/bin/xdg-open ' + QuoteStr(AUrl))) or
             OpenURL(AUrl);
end;

procedure MobileOpenWith(const ADesktop: String; AFiles: TStrings);
var
  I: Integer;
begin
  WriteLog('chosen: ' + ADesktop);
  for I:= 0 to AFiles.Count - 1 do
    StartApplication(ADesktop, AFiles[I], GetExactType(AFiles[I]));
end;

procedure MobileAppsFor(const AFileName: String; AList: TStrings);
var
  I: Integer;
  AIcon, AName: String;
  ADirs: TDynamicStringArray;
  AType, ADesktop, AReason: String;
  AFound, AAndroid, ANames: TStringList;

  procedure Add(const APath: String);
  begin
    if (Length(APath) = 0) or not mbFileExists(APath) or IsUnwanted(APath, AType, False) or
       GalleryRefuses(APath, AType) then Exit;
    AIcon:= EmptyStr;
    AName:= EmptyStr;
    MobileAppTitle(APath, AName, AIcon);
    // One application can have more desktop files
    if ANames.IndexOf(AName) >= 0 then Exit;
    ANames.Add(AName);
    AList.Add(APath);
  end;

begin
  AType:= GetExactType(AFileName);
  AFound:= TStringList.Create;
  ANames:= TStringList.Create;
  AAndroid:= TStringList.Create;
  try
    if FindApplication(AType, ADesktop, AReason) then Add(ADesktop);
    ADirs:= GetSystemDataDirs;
    for I:= Low(ADirs) to High(ADirs) do
      FindApplications(IncludeTrailingPathDelimiter(ADirs[I]) + 'applications/', AType, AFound);
    FindApplications(IncludeTrailingPathDelimiter(GetUserDataDir) + 'applications/', AType, AFound);
    AFound.Sort;
    for I:= 0 to AFound.Count - 1 do Add(GetDesktopPath(Copy(AFound[I], 2, MaxInt)));
    FindAndroid(AType, AAndroid);
    for I:= 0 to AAndroid.Count - 1 do Add(AAndroid[I]);
  finally
    AAndroid.Free;
    ANames.Free;
    AFound.Free;
  end;
end;

{en
   Newer systems have no desktop files of Android applications for files,
   the system itself is asked
}
function AskSystem(const AFileName, AType: String): Boolean;
const
  SERVICE = 'org.sailfishos.fileservice';
var
  AOutput: String;
begin
  AOutput:= EmptyStr;
  if not ExecutableInSystemPath('dbus-send') then Exit(False);
  Result:= RunCommand('dbus-send', ['--session', '--print-reply', '--reply-timeout=2000', '--dest=' + SERVICE, '/',
                      SERVICE + '.checkMimeSupported', 'string:' + AType], AOutput, [poNoConsole, poStderrToOutPut]) and
           (Pos('boolean true', AOutput) > 0);
  WriteLog('system: ' + StringReplace(Trim(AOutput), LineEnding, ' ', [rfReplaceAll]));
  if Result then
    Result:= RunCommand('dbus-send', ['--session', '--print-reply', '--reply-timeout=2000', '--dest=' + SERVICE, '/',
                        SERVICE + '.openUrl', 'string:' + FilenameToURI(AFileName)], AOutput, [poNoConsole, poStderrToOutPut]);
end;

{en
   Shows the own list of applications of Android. It is shown when the launcher
   of the system gets only a file and its type, but no application.
}
function AskAndroid(const AFileName, AType: String): Boolean;
const
  LAUNCHER = 'apkd-launcher';
var
  S: String;
  ACount: Integer;
  AStart: QWord;
  AProcess: TProcess;
  AOutput: String = '';
begin
  Result:= False;
  if not ExecutableInSystemPath(LAUNCHER) then Exit;
  AProcess:= TProcess.Create(nil);
  try
    AProcess.Executable:= LAUNCHER;
    AProcess.Parameters.Add('--data');
    AProcess.Parameters.Add(FilenameToURI(AFileName));
    AProcess.Parameters.Add('--mime');
    AProcess.Parameters.Add(AType);
    AProcess.Options:= [poUsePipes, poStderrToOutPut, poNoConsole];
    try
      AProcess.Execute;
      AStart:= GetTickCount64;
      // It can wait for a window of Android, which is started at first
      repeat
        Sleep(20);
        ACount:= AProcess.Output.NumBytesAvailable;
        if ACount > 0 then
        begin
          SetLength(S, ACount);
          SetLength(S, AProcess.Output.Read(S[1], ACount));
          AOutput+= S;
        end;
      until ((ACount = 0) and not AProcess.Running) or (GetTickCount64 - AStart > 1500);
      Result:= AProcess.Running or (AProcess.ExitCode = 0);
    except
      on E: Exception do AOutput:= E.Message;
    end;
    // Older systems need to know the application
    if Pos('usage:', LowerCase(AOutput)) > 0 then Result:= False;
    WriteLog('list of Android: ' + BoolToStr(Result, 'yes', 'no') + ' ' +
             StringReplace(Trim(AOutput), LineEnding, ' ', [rfReplaceAll]));
  finally
    AProcess.Free;
  end;
end;

{en
   Opens the file with an Android application, @false when there is none
}
function OpenAndroid(const AFileName, AType: String): Boolean;
var
  I: Integer;
  AName, AIcon: String;
  AList, ANames: TStringList;
begin
  AList:= TStringList.Create;
  ANames:= TStringList.Create;
  try
    FindAndroid(AType, AList);
    I:= 0;
    while I < AList.Count do
    begin
      WriteLog('Android: ' + AList[I]);
      AName:= EmptyStr;
      AIcon:= EmptyStr;
      MobileAppTitle(AList[I], AName, AIcon);
      if ANames.IndexOf(AName) >= 0 then
        AList.Delete(I)
      else begin
        ANames.Add(AName);
        Inc(I);
      end;
    end;
    if AList.Count = 0 then
      Exit(AskAndroid(AFileName, AType) or AskSystem(AFileName, AType));
    I:= 0;
    if AList.Count > 1 then
    begin
      I:= MobileChooseItem(ANames, -1, 0, Screen.Height div 3, Screen.Width, ExtractFileName(AFileName));
      // Nothing was chosen, nothing is opened
      if I < 0 then Exit(True);
    end;
    Result:= StartApplication(AList[I], AFileName, AType);
  finally
    ANames.Free;
    AList.Free;
  end;
end;

function OpenFile(const AFileName: String): Boolean;
var
  AList: TStringList;
  AGallery: Boolean;
  AName, AIcon: String;
  AType, ADesktop, AReason: String;
begin
  Result:= True;
  AType:= GetExactType(AFileName);
  if FindApplication(AType, ADesktop, AReason) then
  begin
    WriteLog(AType + ' (' + AReason + '): ' + ADesktop);
    AGallery:= GalleryRefuses(ADesktop, AType);
    if AGallery or not CanRead(ADesktop, AFileName) then
    begin
      WriteLog('the application would not show it');
      if OpenAndroid(AFileName, AType) then Exit;
      // Texts can be shown at least here
      if not IsText(AFileName, AType) then
      begin
        AName:= EmptyStr;
        AIcon:= EmptyStr;
        MobileAppTitle(ADesktop, AName, AIcon);
        if AGallery then
          msgWarning(rsMobileGalleryRefuses)
        else
          msgWarning(Format(rsMobileCanNotRead, [AName]));
        Exit;
      end;
    end
    else
      Exit(StartApplication(ADesktop, AFileName, AType));
  end;

  if IsText(AFileName, AType) then
  begin
    WriteLog(AType + ': own window');
    // A change of an unpacked file would be lost
    if StrBegins(AFileName, GetTempDir) or StrBegins(AFileName, GetTempFolder) or
       StrBegins(AFileName, GetTempFolderDeletableAtTheEnd) then
      ShowViewerByGlob(AFileName)
    else
      ShowEditorByGlob(AFileName);
    Exit;
  end;

  if OpenAndroid(AFileName, AType) then Exit;

  WriteLog(AType + ': no application');
  AList:= TStringList.Create;
  AList.Add(AFileName);
  // The list is freed by the window
  ShowOpenWithDialog(nil, AList);
end;

initialization
  if gMobileMode then gMobileOpenFile:= @OpenFile;

end.
