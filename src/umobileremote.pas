{
   Sail Commander
   -------------------------------------------------------------------------
   Files of servers are opened like the local ones: they are downloaded, and
   uploaded again when they are changed

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 2 of the License, or
   (at your option) any later version.
}

unit uMobileRemote;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uFile, uFileSource;

procedure MobileOpenRemote(const ASource: IFileSource; AFile: TFile);
{en
   The application is shown again: files which were changed by other
   applications meanwhile can be uploaded
}
procedure MobileCheckRemote;

implementation

uses
  uLng, uShowMsg, uShowForm, uShellExecute, uMimeType, DCOSUtils, DCStrUtils,
  uTempFileSystemFileSource, uFileSourceOperationTypes, uFileSourceOperation, uFileSourceCopyOperation,
  uOperationsManager, uDCUtils, uOSUtils, DCClassesUtf8, uFileProcs, uSysFolders, Forms;

type

  { TRemoteFiles }

  TRemoteFiles = class
  private
    FChecking: Boolean;
    // Opened by other applications, it is not known when they are closed
    FOpened: TFPList;
    procedure Downloaded(Operation: TFileSourceOperation; State: TFileSourceOperationState);
    procedure Open(Data: PtrInt);
    procedure Check(Data: PtrInt);
  public
    constructor Create;
  end;

var
  RemoteFiles: TRemoteFiles = nil;

constructor TRemoteFiles.Create;
begin
  FOpened:= TFPList.Create;
end;

procedure TRemoteFiles.Downloaded(Operation: TFileSourceOperation; State: TFileSourceOperationState);
var
  AData: TEditorWaitData;
begin
  if (State <> fsosStopped) or (Operation.Result <> fsorFinished) then Exit;
  with (Operation as TFileSourceCopyOperation).RetrieveStatistics do
    if DoneFiles <> TotalFiles then Exit;
  AData:= TEditorWaitData.Create(Operation as TFileSourceCopyOperation);
  Application.QueueAsyncCall(@Open, PtrInt(AData));
end;

procedure TRemoteFiles.Open(Data: PtrInt);
var
  AName, ADir: String;
  AData: TEditorWaitData absolute Data;
begin
  AName:= AData.Files[0].FullPath;
  if not mbFileExists(AName) then
  begin
    AData.Free;
    Exit;
  end;
  if StrBegins(GetFileMimeType(AName), 'text/') then
  begin
    ShowEditorByGlob(AData);
    Exit;
  end;
  ADir:= mbGetCurrentDir;
  if ShellExecuteEx('open', AName, ExtractFilePath(AName)) then
    FOpened.Add(AData)
  else
    AData.Free;
  mbSetCurrentDir(ADir);
end;

procedure TRemoteFiles.Check(Data: PtrInt);
var
  I: Integer;
  AData: TEditorWaitData;
begin
  // The question itself activates the application too
  if FChecking then Exit;
  FChecking:= True;
  try
    for I:= 0 to FOpened.Count - 1 do
    begin
      AData:= TEditorWaitData(FOpened[I]);
      if not AData.Changed then Continue;
      if msgYesNo(Format(rsMobileUploadAsk, [AData.Files[0].Name])) then
        AData.Upload
      else
        AData.Forget;
    end;
  finally
    FChecking:= False;
  end;
end;

procedure MobileCheckRemote;
begin
  if Assigned(RemoteFiles) and (RemoteFiles.FOpened.Count > 0) and not RemoteFiles.FChecking then
    Application.QueueAsyncCall(@RemoteFiles.Check, 0);
end;

procedure MobileOpenRemote(const ASource: IFileSource; AFile: TFile);
var
  AFiles: TFiles;
  ADirectory: String;
  ATemp: ITempFileSystemFileSource;
  AOperation: TFileSourceOperation;
begin
  if RemoteFiles = nil then RemoteFiles:= TRemoteFiles.Create;
  if not (fsoCopyOut in ASource.GetOperationsTypes) then Exit;
  ADirectory:= GetTempName(GetTempFolderDeletableAtTheEnd, EmptyStr);
  if not mbForceDirectory(ADirectory) then
  begin
    msgError(mbSysErrorMessage(GetLastOSError));
    Exit;
  end;
  ATemp:= TTempFileSystemFileSource.Create(ADirectory);
  AFiles:= TFiles.Create(AFile.Path);
  AFiles.Add(AFile.Clone);
  AOperation:= ASource.CreateCopyOutOperation(ATemp, AFiles, ATemp.FileSystemRoot);
  AFiles.Free;
  if AOperation = nil then Exit;
  AOperation.AddStateChangedListener([fsosStopped], @RemoteFiles.Downloaded);
  // The progress is in the line at the top
  OperationsManager.AddOperation(AOperation, False);
end;

end.
