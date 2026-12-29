{
    Double Commander
    -------------------------------------------------------------------------
    Some functions for working with trash

    Copyright (C) 2009-2022 Alexander Koblov (alexx2000@mail.ru)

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

unit uTrash;

{$mode objfpc}{$H+}

{$IF DEFINED(DARWIN)}
{$modeswitch objectivec1}
{$ENDIF}

interface

uses
  LazUtf8, Classes, SysUtils;

// this function move files and folders to trash can.
function mbDeleteToTrash(const FileName: String): Boolean;
// this funсtion checks trash availability.
function mbCheckTrash(sPath: String): Boolean;

{$IF DEFINED(UNIX) AND NOT (DEFINED(DARWIN) OR DEFINED(HAIKU))}
type
  TTrashedItem = record
    Original, Data, Info: String;
    Deleted: String;    // Date and time, known only for listed items
  end;
  TTrashedItems = array of TTrashedItem;

{en
   Returns what was moved to the trash since the last call
}
function TakeTrashedItems: TTrashedItems;
{en
   Moves items back from the trash, returns number of the restored ones
}
function RestoreTrashedItems(const AItems: TTrashedItems): Integer;
{en
   Size of files in the trash of the home directory and of the given mount points
}
function GetTrashSize(AMounts: TStrings): Int64;
{en
   Returns an empty string or the reason why something was not deleted
}
function EmptyTrash(AMounts: TStrings): String;
{en
   Everything what is in the trash, the last deleted items are the first
}
function ListTrash(AMounts: TStrings): TTrashedItems;
{en
   Deletes an item of the trash for good, AError is the reason when it fails
}
function DeleteTrashedItem(const AItem: TTrashedItem; out AError: String): Boolean;
{$ENDIF}

var
  FileTrashUtf8: function(const FileName: String): Boolean;

implementation

uses
  DCOSUtils, DCStrUtils,
  {$IF DEFINED(MSWINDOWS)}
  Windows, ShellApi, DCConvertEncoding, uMyWindows
  {$ELSEIF DEFINED(UNIX)}
  BaseUnix, DCUnix, uMyUnix, uOSUtils, FileUtil, uSysFolders
    {$IF DEFINED(DARWIN)}
    , MacOSAll, DynLibs, CocoaAll, uDarwinUtil
    {$ELSEIF DEFINED(HAIKU)}
    , DCHaiku, DCConvertEncoding
    {$ELSE}
    , uFileProcs, uClipboard, uXdg, DCBasicTypes, DCDateTimeUtils
    {$ENDIF}
  {$ENDIF}
  ;

{$IF DEFINED(DARWIN)}
type
  NSFileManager = objcclass external (NSObject)
  public
    class function defaultManager: NSFileManager; message 'defaultManager';
    function trashItemAtURL_resultingItemURL_error(url: NSURL; outResultingURL: NSURLPtr; error: NSErrorPtr): Boolean; message 'trashItemAtURL:resultingItemURL:error:';
  end;

var
  CoreLib: TLibHandle;
  FSMoveObjectToTrash: function( const (*var*) source: FSRef; var target: FSRef; options: OptionBits ): OSStatus; stdcall;
{$ENDIF}

{$IF DEFINED(UNIX) AND NOT (DEFINED(DARWIN) OR DEFINED(HAIKU))}
var
  TrashedLock: TRTLCriticalSection;
  TrashedItems: TTrashedItems;

procedure AddTrashedItem(const AOriginal, AData, AInfo: String);
begin
  // It is called by the thread of the operation
  EnterCriticalSection(TrashedLock);
  try
    SetLength(TrashedItems, Length(TrashedItems) + 1);
    with TrashedItems[High(TrashedItems)] do
    begin
      Original:= AOriginal;
      Data:= AData;
      Info:= AInfo;
    end;
  finally
    LeaveCriticalSection(TrashedLock);
  end;
end;

function TakeTrashedItems: TTrashedItems;
begin
  EnterCriticalSection(TrashedLock);
  try
    Result:= TrashedItems;
    TrashedItems:= nil;
  finally
    LeaveCriticalSection(TrashedLock);
  end;
end;

function RestoreTrashedItems(const AItems: TTrashedItems): Integer;
var
  I: Integer;
begin
  Result:= 0;
  // A folder could be deleted after its files
  for I:= High(AItems) downto Low(AItems) do
  begin
    // Never overwrite what was created meanwhile
    if mbFileSystemEntryExists(AItems[I].Original) then Continue;
    // Its folder could be deleted later
    mbForceDirectory(ExtractFileDir(AItems[I].Original));
    if fpRename(UTF8ToSys(AItems[I].Data), UTF8ToSys(AItems[I].Original)) >= 0 then
    begin
      mbDeleteFile(AItems[I].Info);
      Inc(Result);
    end;
  end;
end;

var
  // The first reason why something was not deleted
  TrashError: cint = 0;
  TrashErrorName: RawByteString = '';

type
  TRawNames = array of RawByteString;

procedure KeepError(const AName: RawByteString);
begin
  if TrashError <> 0 then Exit;
  TrashError:= fpGetErrno;
  TrashErrorName:= AName;
end;

function TrashErrorText: String;
begin
  Result:= SysErrorMessage(TrashError);
  // It says which file holds the folder
  if Length(TrashErrorName) > 0 then
    Result:= Result + LineEnding + ExtractFileName(TrashErrorName);
end;

{en
   Names of everything in a directory, exactly as they are on the disk
}
function ListRawNames(const APath: RawByteString): TRawNames;
var
  ADir: pDir;
  AEntry: pDirent;
  AName: RawByteString;
  ACount: Integer = 0;
begin
  Result:= nil;
  ADir:= fpOpenDir(PAnsiChar(APath));
  if ADir = nil then
  begin
    if fpGetErrno <> ESysENOENT then KeepError(APath);
    Exit;
  end;
  repeat
    AEntry:= fpReadDir(ADir^);
    if AEntry = nil then Break;
    AName:= PAnsiChar(@AEntry^.d_name[0]);
    if (AName = '.') or (AName = '..') then Continue;
    if ACount = Length(Result) then SetLength(Result, ACount * 2 + 16);
    Result[ACount]:= AName;
    Inc(ACount);
  until False;
  fpCloseDir(ADir^);
  SetLength(Result, ACount);
end;

{en
   Goes through a directory, links are not followed
}
function WalkTrash(const APath: RawByteString; ADelete: Boolean): Int64;
var
  AStat: Stat;
  I, ARound: Integer;
  AFull: RawByteString;
  ANames: TRawNames;
begin
  Result:= 0;
  // A folder can be protected against deleting of its files
  if ADelete and (fpLStat(PAnsiChar(APath), AStat) >= 0) and (AStat.st_mode and S_IRWXU <> S_IRWXU) then
    fpChmod(PAnsiChar(APath), (AStat.st_mode and &7777) or S_IRWXU);
  // The list is read before the deleting and once more after it, because
  // something could be added meanwhile
  for ARound:= 1 to 3 do
  begin
    ANames:= ListRawNames(APath);
    if Length(ANames) = 0 then Break;
    for I:= 0 to High(ANames) do
    begin
      AFull:= APath + PathDelim + ANames[I];
      if fpLStat(PAnsiChar(AFull), AStat) < 0 then
      begin
        if ADelete and (fpGetErrno <> ESysENOENT) then KeepError(AFull);
        Continue;
      end;
      if fpS_ISDIR(AStat.st_mode) then
      begin
        Result:= Result + WalkTrash(AFull, ADelete);
        if ADelete and (fpRmDir(PAnsiChar(AFull)) < 0) then KeepError(AFull);
      end
      else begin
        Result:= Result + AStat.st_size;
        if ADelete and (fpUnlink(PAnsiChar(AFull)) < 0) then KeepError(AFull);
      end;
    end;
    if (not ADelete) or (TrashError <> 0) then Break;
  end;
end;

function WalkAllTrash(AMounts: TStrings; ADelete: Boolean): Int64;
var
  I: Integer;
  AUser: String;

  procedure Walk(const ATrash: String);
  var
    AStat: Stat;
  begin
    // Not a link to somewhere else
    if (fpLStat(ATrash, AStat) < 0) or not fpS_ISDIR(AStat.st_mode) then Exit;
    Result:= Result + WalkTrash(ATrash + '/files', ADelete);
    if ADelete then WalkTrash(ATrash + '/info', True);
  end;

begin
  Result:= 0;
  AUser:= IntToStr(fpGetUID);
  Walk(IncludeTrailingPathDelimiter(GetUserDataDir) + 'Trash');
  for I:= 0 to AMounts.Count - 1 do
  begin
    Walk(IncludeTrailingPathDelimiter(AMounts[I]) + '.Trash/' + AUser);
    Walk(IncludeTrailingPathDelimiter(AMounts[I]) + '.Trash-' + AUser);
  end;
end;

function GetTrashSize(AMounts: TStrings): Int64;
begin
  Result:= WalkAllTrash(AMounts, False);
end;

function EmptyTrash(AMounts: TStrings): String;
begin
  TrashError:= 0;
  TrashErrorName:= EmptyStr;
  WalkAllTrash(AMounts, True);
  Result:= EmptyStr;
  if TrashError <> 0 then Result:= TrashErrorText;
end;

function ListTrash(AMounts: TStrings): TTrashedItems;
var
  I, J: Integer;
  AUser: String;
  AItem: TTrashedItem;
  AItems: TTrashedItems = nil;

  procedure Add(const ATrash, ATop: String);
  var
    K: Integer;
    AStat: Stat;
    AInfo: TStringList;
    ASearch: TSearchRec;
  begin
    // Not a link to somewhere else
    if (fpLStat(UTF8ToSys(ATrash), AStat) < 0) or not fpS_ISDIR(AStat.st_mode) then Exit;
    AInfo:= TStringList.Create;
    try
      if FindFirst(ATrash + '/files/*', faAnyFile or faHidden or faSysFile or faSymLink, ASearch) = 0 then
      repeat
        if (ASearch.Name = '.') or (ASearch.Name = '..') then Continue;
        AItem:= Default(TTrashedItem);
        AItem.Data:= ATrash + '/files/' + ASearch.Name;
        AItem.Info:= ATrash + '/info/' + ASearch.Name + '.trashinfo';
        AInfo.Clear;
        try
          if mbFileExists(AItem.Info) then AInfo.LoadFromFile(AItem.Info);
        except
          AInfo.Clear;
        end;
        for K:= 0 to AInfo.Count - 1 do
        begin
          if StrBegins(AInfo[K], 'Path=') then
            AItem.Original:= URIDecode(Copy(AInfo[K], 6, MaxInt))
          else if StrBegins(AInfo[K], 'DeletionDate=') then
            AItem.Deleted:= StringReplace(Copy(AInfo[K], 14, MaxInt), 'T', ' ', []);
        end;
        // The path can be relative to the mount point
        if (Length(AItem.Original) > 0) and (AItem.Original[1] <> PathDelim) then
          AItem.Original:= IncludeTrailingPathDelimiter(ATop) + AItem.Original;
        SetLength(AItems, Length(AItems) + 1);
        AItems[High(AItems)]:= AItem;
      until FindNext(ASearch) <> 0;
      FindClose(ASearch);
    finally
      AInfo.Free;
    end;
  end;

begin
  AUser:= IntToStr(fpGetUID);
  Add(IncludeTrailingPathDelimiter(GetUserDataDir) + 'Trash', PathDelim);
  for I:= 0 to AMounts.Count - 1 do
  begin
    Add(IncludeTrailingPathDelimiter(AMounts[I]) + '.Trash/' + AUser, AMounts[I]);
    Add(IncludeTrailingPathDelimiter(AMounts[I]) + '.Trash-' + AUser, AMounts[I]);
  end;
  for I:= 1 to High(AItems) do
  begin
    AItem:= AItems[I];
    J:= I - 1;
    while (J >= 0) and (AItems[J].Deleted < AItem.Deleted) do
    begin
      AItems[J + 1]:= AItems[J];
      Dec(J);
    end;
    AItems[J + 1]:= AItem;
  end;
  Result:= AItems;
end;

function DeleteTrashedItem(const AItem: TTrashedItem; out AError: String): Boolean;
var
  AStat: Stat;
begin
  TrashError:= 0;
  TrashErrorName:= EmptyStr;
  AError:= EmptyStr;
  Result:= fpLStat(UTF8ToSys(AItem.Data), AStat) >= 0;
  if not Result then
  begin
    AError:= SysErrorMessage(fpGetErrno);
    Exit;
  end;
  if fpS_ISDIR(AStat.st_mode) then
  begin
    WalkTrash(AItem.Data, True);
    Result:= fpRmDir(UTF8ToSys(AItem.Data)) >= 0;
  end
  else
    Result:= fpUnlink(UTF8ToSys(AItem.Data)) >= 0;
  if Result then
    mbDeleteFile(AItem.Info)
  else begin
    KeepError(EmptyStr);
    AError:= TrashErrorText;
  end;
end;
{$ENDIF}

function mbDeleteToTrash(const FileName: String): Boolean;
{$IF DEFINED(MSWINDOWS)}
var
  wsFileName: WideString;
  FileOp: TSHFileOpStructW;
  dwFileAttributes: LongWord;
begin
  // Windows cannot move file with space at the end into
  // recycle bin correctly, so we return False in this case
  if StrEnds(FileName, ' ') then
    Exit(False);

  wsFileName:= CeUtf8ToUtf16(FileName);
  // Windows before Vista cannot move symlink into
  // recycle bin correctly, so we return False in this case
  if (Win32Platform = VER_PLATFORM_WIN32_NT) and (Win32MajorVersion < 6) then
  begin
    dwFileAttributes:= GetFileAttributesW(PWideChar(wsFileName));
    if FPS_ISLNK(dwFileAttributes) and FPS_ISDIR(dwFileAttributes) then
      Exit(False);
  end;

  wsFileName:= wsFileName + #0;
  FillChar(FileOp, SizeOf(FileOp), 0);
  FileOp.wFunc := FO_DELETE;
  FileOp.pFrom := PWideChar(wsFileName);
  // Move without question
  FileOp.fFlags := FOF_ALLOWUNDO or FOF_NOERRORUI or FOF_SILENT or FOF_NOCONFIRMATION;
  Result := (SHFileOperationW(@FileOp) = 0) and (not FileOp.fAnyOperationsAborted);
end;
{$ELSEIF DEFINED(DARWIN)}
var
  theSourceFSRef,
  theTargetFSRef: FSRef;
  newFileName: String;
  trashDir: String;
begin
  // Mac OS X >= 10.8
  if (NSAppKitVersionNumber >= 1187) then
  begin
    Result:= NSFileManager.defaultManager.trashItemAtURL_resultingItemURL_error(NSURL(NSURL.fileURLWithPath(StringToNSString(FileName))), nil, nil);
    Exit;
  end;

  // Mac OS X >= 10.5
  if Assigned(FSMoveObjectToTrash) then
  begin
    if (FSPathMakeRefWithOptions(PAnsiChar(FileName), kFSPathMakeRefDoNotFollowLeafSymlink, theSourceFSRef, nil) = noErr) then
    begin
      Result:= (FSMoveObjectToTrash(theSourceFSRef, theTargetFSRef, kFSFileOperationDefaultOptions) = noErr);
      Exit;
    end;
  end; { if }

 {
  MacOSX 10.4 and below compatibility mode:
  - If file is in base drive, it gets moved to $HOME/.Trash/
  - If file is in some other local drive, it gets moved to /Volumes/$(Volume)/.Trashes/$UID/
  - If file is in network, it can't be moved to trash
  Trash folders are automatically created by OS at login and deleted if empty at logout.
  If a file with same name exists in trash folder, time is appended to filename
}
  trashDir := FindMountPointPath(FileName);
  if (trashDir = PathDelim) then
    trashDir := GetHomeDir + '/.Trash'
  else begin
    // file is not located at base drive
    trashDir += '.Trashes/' + IntToStr(fpGetUID);
  end; { if }

  // check if trash folder exists (e.g. network drives don't have one)
  if not mbDirectoryExists(trashDir) then
  begin
    Result := false;
    Exit;
  end; { if }

  newFileName := trashDir + PathDelim + ExtractFileName(FileName);
  if mbFileSystemEntryExists(newFileName) then
    newFileName := Format('%s %s', [newFileName, FormatDateTime('hh-nn-ss', Time)]);

  Result := mbRenameFile(FileName, newFileName);
end;
{$ELSEIF DEFINED(HAIKU)}
const
  kAttrOriginalPath = '_trk/original_path';
var
  dev: dev_t;
  ATrash: String;
  AHandle: THandle;
  AFileName, ATrashFile: String;
begin
  AFileName:= CeUtf8ToSys(FileName);
  dev:= dev_for_path(PAnsiChar(AFileName));
  if not mbFindDirectory(B_TRASH_DIRECTORY, dev, True, ATrash) then
    Exit(False);
  if IsInPath(ATrash, FileName, True, True) then
    Exit(False);
  ATrash:= IncludeTrailingBackslash(ATrash);
  ATrashFile:= ATrash + ExtractOnlyFileName(FileName);
  ATrashFile:= GetTempName(ATrashFile, ExtractOnlyFileExt(FileName));

  if fpRename(FileName, ATrashFile) < 0 then
    Exit(False);

  Result:= mbFileWriteXattr(ATrashFile, kAttrOriginalPath, AFileName);
  if not Result then begin
    fpRename(ATrashFile, FileName);
  end;
end;
{$ELSEIF DEFINED(UNIX)}
// This implementation is based on FreeDesktop.org "Trash Specification"
// (http://www.freedesktop.org/wiki/Specifications/trash-spec)
const
  trashFolder = '.Trash';
  trashFiles = 'files';
  trashInfo = 'info';
  trashExt =  '.trashinfo';
var
  sUserID: AnsiString;
  sTopDir, sFileName,
  sTemp, sNow, sHomeDir,
  sTrashInfoFile,
  sTrashDataFile: String;
  dtNow: TDateTime;
  st1, st2: Stat;

  function CreateTrashInfoFile: Boolean;
  var
    hFile: THandle;
  begin
    Result:= False;
    hFile:= mbFileCreate(sTrashInfoFile);
    if hFile <> feInvalidHandle then
    begin
      sTemp:= '[Trash Info]' + LineEnding;
      FileWrite(hFile, PChar(sTemp)[0], Length(sTemp));
      sTemp:= 'Path=' + URIEncode(FileName) + LineEnding;
      FileWrite(hFile, PChar(sTemp)[0], Length(sTemp));
      // The function Now does not know the time zone when its database is only
      // in the slim format, but the system does
      dtNow:= UnixFileTimeToDateTime(TUnixFileTime(fpTime));
      sTemp:= 'DeletionDate=' + FormatDateTime('YYYY-MM-DD', dtNow);
      sTemp:= sTemp + 'T' + FormatDateTime('hh:nn:ss', dtNow) + LineEnding;
      FileWrite(hFile, PChar(sTemp)[0], Length(sTemp));
      FileClose(hFile);
      Result:= True;
    end;
  end;

  function TrashFile: Boolean;
  begin
    Result:= False;
    if CreateTrashInfoFile then
    begin
      Result:= (fpRename(UTF8ToSys(FileName), sTrashDataFile) >= 0);
      if not Result then
        mbDeleteFile(sTrashInfoFile)
      else
        AddTrashedItem(FileName, sTrashDataFile, sTrashInfoFile);
    end;
  end;

begin
  Result:= False;
  dtNow:= Now;
  sNow:= IntToStr(Trunc(dtNow * 86400000)); // The time in milliseconds
  sFileName:= ExtractOnlyFileName(FileName) + '_' + sNow + ExtractFileExt(FileName);
  // Get user home directory
  sHomeDir:= GetHomeDir;
  // Check if file in home directory
  // If it's a file, stat the parent directory instead for correct behavior on OverlayFS,
  // it shouldn't make any difference in other cases
  if (fpStat(UTF8ToSys(sHomeDir), st1) >= 0)
     and (fpLStat(UTF8ToSys(FileName), st2) >= 0)
     and (fpS_ISDIR(st2.st_mode) or (fpStat(UTF8ToSys(ExtractFileDir(FileName)), st2) >= 0))
     and (st1.st_dev = st2.st_dev) then
  begin
    // Get trash directory in $XDG_DATA_HOME
    sTemp:= IncludeTrailingPathDelimiter(GetUserDataDir) + 'Trash';
    // Create destination directories if needed
    if (mbForceDirectory(sTemp + PathDelim + trashFiles) and mbForceDirectory(sTemp + PathDelim + trashInfo)) then
    begin
      sTrashInfoFile:= sTemp + PathDelim + trashInfo + PathDelim + sFileName + trashExt;
      sTrashDataFile:= sTemp + PathDelim + trashFiles + PathDelim + sFileName;
      Result:= TrashFile;
      Exit;
    end;
  end;
  sUserID:= IntToStr(fpGetUID);
  // Get “top directory” for file
  sTopDir:= FindMountPointPath(FileName);
  // Try to use "$topdir/.Trash/$uid" directory
  sTemp:= sTopDir + trashFolder;
  if (fpLStat(UTF8ToSys(sTemp), st1) >= 0)
     and fpS_ISDIR(st1.st_mode) and not fpS_ISLNK(st1.st_mode) then
    begin
      sTemp:= sTemp + PathDelim + sUserID;
      // Create destination directories if needed
      if mbForceDirectory(sTemp + PathDelim + trashFiles) and mbForceDirectory(sTemp + PathDelim + trashInfo) then
      begin
        sTrashInfoFile:= sTemp + PathDelim + trashInfo + PathDelim + sFileName + trashExt;
        sTrashDataFile:= sTemp + PathDelim + trashFiles + PathDelim + sFileName;
        Result:= TrashFile;
        Exit;
      end;
    end;
  // Try to use "$topdir/.Trash-$uid" directory
  sTemp:= sTopDir + trashFolder + '-' + sUserID;
  if ((fpLStat(UTF8ToSys(sTemp), st1) >= 0) and fpS_ISDIR(st1.st_mode)
     and not fpS_ISLNK(st1.st_mode)) or mbCreateDir(sTemp) then
    begin
      // Create destination directories if needed
      if mbForceDirectory(sTemp + PathDelim + trashFiles) and mbForceDirectory(sTemp + PathDelim + trashInfo) then
      begin
        sTrashInfoFile:= sTemp + PathDelim + trashInfo + PathDelim + sFileName + trashExt;
        sTrashDataFile:= sTemp + PathDelim + trashFiles + PathDelim + sFileName;
        Result:= TrashFile;
        Exit;
      end;
    end;
end;
{$ELSE}
begin
  Result:= False;
end;
{$ENDIF}

function mbCheckTrash(sPath: String): Boolean;
{$IF DEFINED(MSWINDOWS)}
const
  wsRoot: WideString = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\BitBucket\';
var
  Key: HKEY;
  Value: DWORD;
  ValueSize: LongInt;
  VolumeName: WideString;
begin
  Result:= False;
  if not mbDirectoryExists(sPath) then Exit;
  ValueSize:= SizeOf(DWORD);
  // Windows Vista/Seven
  if (Win32Platform = VER_PLATFORM_WIN32_NT) and (Win32MajorVersion >= 6) then
    begin
      VolumeName:= GetMountPointVolumeName(CeUtf8ToUtf16(ExtractFileDrive(sPath)));
      VolumeName:= 'Volume' + PathDelim + ExtractVolumeGUID(VolumeName);
      if RegOpenKeyExW(HKEY_CURRENT_USER, PWideChar(wsRoot + VolumeName), 0, KEY_READ, Key) = ERROR_SUCCESS then
        begin
          if RegQueryValueExW(Key, 'NukeOnDelete', nil, nil, @Value, @ValueSize) <> ERROR_SUCCESS then
            Value:= 0; // delete to trash by default
          Result:= (Value = 0);
          RegCloseKey(Key);
        end;
    end
  // Windows 2000/XP
  else if RegOpenKeyExW(HKEY_LOCAL_MACHINE, PWideChar(wsRoot), 0, KEY_READ, Key) = ERROR_SUCCESS then
    begin
      if RegQueryValueExW(Key, 'UseGlobalSettings', nil, nil, @Value, @ValueSize) <> ERROR_SUCCESS then
        Value:= 1; // use global settings by default
      if (Value = 1) then
        begin
          if RegQueryValueExW(Key, 'NukeOnDelete', nil, nil, @Value, @ValueSize) <> ERROR_SUCCESS then
            Value:= 0; // delete to trash by default
          Result:= (Value = 0);
          RegCloseKey(Key);
        end
      else
        begin
          RegCloseKey(Key);
          if RegOpenKeyExW(HKEY_LOCAL_MACHINE, PWideChar(wsRoot + sPath[1]), 0, KEY_READ, Key) = ERROR_SUCCESS then
            begin
              if RegQueryValueExW(Key, 'NukeOnDelete', nil, nil, @Value, @ValueSize) <> ERROR_SUCCESS then
                Value:= 0; // delete to trash by default
              Result:= (Value = 0);
              RegCloseKey(Key);
            end;
        end;
    end;
end;
{$ELSE}
begin
  Result := True;
end;
{$ENDIF}

initialization
  FileTrashUtf8:= @mbDeleteToTrash;
{$IF DEFINED(UNIX) AND NOT (DEFINED(DARWIN) OR DEFINED(HAIKU))}
  InitCriticalSection(TrashedLock);
{$ENDIF}
{$IF DEFINED(DARWIN)}
  CoreLib := LoadLibrary('CoreServices.framework/CoreServices');
  if CoreLib <> NilHandle then begin
    Pointer(FSMoveObjectToTrash) := GetProcedureAddress(CoreLib, 'FSMoveObjectToTrashSync');
  end;
{$ENDIF}

end.
