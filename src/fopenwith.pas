{
    Double Commander
    -------------------------------------------------------------------------
    Open with other application dialog

    Copyright (C) 2012-2019 Alexander Koblov (alexx2000@mail.ru)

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

unit fOpenWith;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, FileUtil, TreeFilterEdit, Forms, Controls, Graphics,
  Dialogs, StdCtrls, ExtCtrls, EditBtn, Buttons, ButtonPanel, ComCtrls, Menus;

type

  { TfrmOpenWith }

  TfrmOpenWith = class(TForm)
    btnCommands: TSpeedButton;
    ButtonPanel: TButtonPanel;
    chkSaveAssociation: TCheckBox;
    chkCustomCommand: TCheckBox;
    chkUseAsDefault: TCheckBox;
    fneCommand: TFileNameEdit;
    ImageList: TImageList;
    lblMimeType: TLabel;
    miListOfURLs: TMenuItem;
    miSingleURL: TMenuItem;
    miListOfFiles: TMenuItem;
    miSingleFileName: TMenuItem;
    pnlFilter: TPanel;
    pnlOpenWith: TPanel;
    pmFieldCodes: TPopupMenu;
    tfeApplications: TTreeFilterEdit;
    tvApplications: TTreeView;
    procedure btnCommandsClick(Sender: TObject);
    procedure CancelButtonClick(Sender: TObject);
    procedure chkCustomCommandChange(Sender: TObject);
    procedure chkSaveAssociationChange(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure miFieldCodeClick(Sender: TObject);
    procedure OKButtonClick(Sender: TObject);
    procedure tvApplicationsDeletion(Sender: TObject; Node: TTreeNode);
    procedure tvApplicationsSelectionChanged(Sender: TObject);
  private
    FFactor: Double;
    FMimeType: String;
    FFileList: TStringList;
    FDownPoint: TPoint;
    FIconSize: Integer;
    procedure LoadApplicationList;
    procedure TreeMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure TreeMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    function TreeNodeCompare(Node1, Node2: TTreeNode): Integer;
    procedure LoadBitmap(ANode: TTreeNode; const AName: String);
  public
    constructor Create(TheOwner: TComponent; AFileList: TStringList); reintroduce;
  end;

procedure ShowOpenWithDlg(TheOwner: TComponent; const FileList: TStringList);

implementation

{$R *.lfm}

uses
  LCLProc, DCStrUtils, uOSUtils, uPixMapManager, uGlobs, uMimeActions,
  uMimeType, uLng, LazUTF8, Math, uXdg, uGraphics, uMobile, uMobileOpen, uMobileIcons;

const
  CATEGORY_OTHER = 11; // 'Other' category index
  CATEGORY_SUITABLE = 12; // Applications for the file, only on a phone

const
  // See https://specifications.freedesktop.org/menu-spec/latest
  CATEGORIES: array[0..12] of String =
  (
    'AudioVideo',
    'Audio',
    'Video',
    'Development',
    'Education',
    'Game',
    'Graphics',
    'Network',
    'Office',
    'Science',
    'Settings',
    'System',
    'Utility'
  );

procedure ShowOpenWithDlg(TheOwner: TComponent; const FileList: TStringList);
begin
  with TfrmOpenWith.Create(TheOwner, FileList) do
  begin
    Show;
  end;
end;

{ TfrmOpenWith }

constructor TfrmOpenWith.Create(TheOwner: TComponent; AFileList: TStringList);
begin
  FFileList:= AFileList;
  inherited Create(TheOwner);
  InitPropStorage(Self);
end;

procedure TfrmOpenWith.TreeMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FDownPoint:= Classes.Point(X, Y);
end;

procedure TfrmOpenWith.TreeMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  ANode: TTreeNode;
begin
  if (Button <> mbLeft) or (Abs(X - FDownPoint.X) + Abs(Y - FDownPoint.Y) > MobilePx(10)) then Exit;
  ANode:= tvApplications.GetNodeAt(X, Y);
  if Assigned(ANode) and (ANode.Data = nil) then ANode.Expanded:= not ANode.Expanded;
end;

procedure TfrmOpenWith.FormCreate(Sender: TObject);
var
  I: Integer;
begin
  FIconSize:= gIconsSize;
  // More applications fit to the screen of a phone
  if gMobileMode then FIconSize:= (gIconsSize * 2) div 3;
  ImageList.Clear;
  ImageList.Width:= FIconSize;
  ImageList.Height:= FIconSize;
  FFactor:= GetCanvasScaleFactor;
  ImageList.RegisterResolutions([Round(FIconSize * FFactor)]);

  if gMobileMode then
    FMimeType:= MobileFileType(FFileList[0])
  else
    FMimeType:= GetFileMimeType(FFileList[0]);
  lblMimeType.Caption:= Format(lblMimeType.Caption, [FMimeType]);
  with tvApplications do
  begin
    LoadBitmap(Items.AddChild(nil, rsOpenWithMultimedia), 'applications-multimedia');
    LoadBitmap(Items.AddChild(nil, rsOpenWithDevelopment), 'applications-development');
    LoadBitmap(Items.AddChild(nil, rsOpenWithEducation), 'applications-education');
    LoadBitmap(Items.AddChild(nil, rsOpenWithGames), 'applications-games');
    LoadBitmap(Items.AddChild(nil, rsOpenWithGraphics), 'applications-graphics');
    LoadBitmap(Items.AddChild(nil, rsOpenWithNetwork), 'applications-internet');
    LoadBitmap(Items.AddChild(nil, rsOpenWithOffice), 'applications-office');
    LoadBitmap(Items.AddChild(nil, rsOpenWithScience), 'applications-science');
    LoadBitmap(Items.AddChild(nil, rsOpenWithSettings), 'preferences-system');
    LoadBitmap(Items.AddChild(nil, rsOpenWithSystem), 'applications-system');
    LoadBitmap(Items.AddChild(nil, rsOpenWithUtility), 'applications-accessories');
    LoadBitmap(Items.AddChild(nil, rsOpenWithOther), 'applications-other');
    if gMobileMode then Items.AddChild(nil, rsMobileOpenSuitable);
  end;
  LoadApplicationList;
  tvApplications.CustomSort(@TreeNodeCompare);
  if gMobileMode then
  begin
    // A tap opens and closes a category
    with tvApplications do
    begin
      Options:= Options - [tvoShowButtons, tvoShowLines, tvoToolTips] + [tvoRowSelect];
      // Empty categories are not needed
      for I:= Items.TopLvlCount - 1 downto 0 do
        if Items.TopLvlItems[I].Count = 0 then Items.TopLvlItems[I].Delete;
      OnMouseDown:= @TreeMouseDown;
      OnMouseUp:= @TreeMouseUp;
      // The first category are the applications for the file
      if Items.TopLvlCount > 0 then Items.TopLvlItems[0].Expanded:= True;
      for I:= 0 to Items.TopLvlCount - 1 do
        Items.TopLvlItems[I].Text:= Items.TopLvlItems[I].Text + '  (' + IntToStr(Items.TopLvlItems[I].Count) + ')';
    end;
  end;
end;

procedure TfrmOpenWith.chkCustomCommandChange(Sender: TObject);
begin
  pnlOpenWith.Enabled:= chkCustomCommand.Checked;
end;

procedure TfrmOpenWith.chkSaveAssociationChange(Sender: TObject);
begin
  chkUseAsDefault.Enabled:= chkSaveAssociation.Checked;
end;

procedure TfrmOpenWith.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  CloseAction:= caFree;
end;

procedure TfrmOpenWith.btnCommandsClick(Sender: TObject);
begin
  pmFieldCodes.PopUp();
end;

procedure TfrmOpenWith.CancelButtonClick(Sender: TObject);
begin
  Close;
end;

procedure TfrmOpenWith.FormDestroy(Sender: TObject);
begin
  FFileList.Free;
end;

procedure TfrmOpenWith.miFieldCodeClick(Sender: TObject);
begin
  fneCommand.Text:= fneCommand.Text + #32 + TMenuItem(Sender).Hint;
  fneCommand.SelStart:= UTF8Length(fneCommand.Text);
end;

procedure TfrmOpenWith.OKButtonClick(Sender: TObject);
var
  DesktopEntry: TDesktopFileEntry;
  DesktopFile: PDesktopFileEntry = nil;
begin
  if chkCustomCommand.Checked then
    begin
      DesktopFile:= @DesktopEntry;
      DesktopEntry.MimeType:= FMimeType;
      DesktopEntry.ExecWithParams:= fneCommand.Text;
    end
  else if tvApplications.SelectionCount > 0 then
    begin
      if Assigned(tvApplications.Selected.Data) then
      begin
        DesktopFile:= PDesktopFileEntry(tvApplications.Selected.Data);
        fneCommand.Text:= DesktopFile^.DesktopFilePath;
      end;
    end;
  if Assigned(DesktopFile) then
  begin
    if chkSaveAssociation.Checked then
    begin
      if not AddDesktopEntry(FMimeType, fneCommand.Text, chkUseAsDefault.Checked) then
      begin
        MessageDlg(rsMsgErrSaveAssociation, mtError, [mbOK], 0);
      end;
    end;
    if chkCustomCommand.Checked or (FFileList.Count <> 1) or
       not MobileLaunch(DesktopFile^.DesktopFilePath, FFileList[0]) then
    begin
      fneCommand.Text:= TranslateAppExecToCmdLine(DesktopFile, FFileList);
      ExecCmdFork(fneCommand.Text);
    end;
  end;
  Close;
end;

procedure TfrmOpenWith.tvApplicationsDeletion(Sender: TObject; Node: TTreeNode);
var
  DesktopFile: PDesktopFileEntry;
begin
  if Assigned(Node.Data) then
  begin
    DesktopFile:= PDesktopFileEntry(Node.Data);
    Dispose(DesktopFile);
  end;
end;

procedure TfrmOpenWith.tvApplicationsSelectionChanged(Sender: TObject);
var
  DesktopFile: PDesktopFileEntry;
begin
  if tvApplications.SelectionCount > 0 then
  begin
    chkCustomCommand.Checked:= False;
    if (tvApplications.Selected.Data = nil) then
    begin
      DesktopFile:= nil;
      fneCommand.Text:= EmptyStr;
    end
    else begin
      DesktopFile:= PDesktopFileEntry(tvApplications.Selected.Data);
      fneCommand.Text:= DesktopFile^.ExecWithParams;
    end;
  end;
end;

procedure TfrmOpenWith.LoadApplicationList;
const
  APPS = 'applications';
var
  Folder: String;
  I, J, K: Integer;
  TreeNode: TTreeNode;
  Index, Count: Integer;
  DataDirs: TStringArray;
  DesktopFile: PDesktopFileEntry;
  Applications, Folders: TStringList;
  ASuitable: Boolean = False;
  ACategory: String = '';

  function GetCategoryIndex(const Category: String): Integer;
  var
    Index: Integer;
  begin
    Result:= CATEGORY_OTHER; // Default 'other' category
    for Index:= Low(CATEGORIES) to High(CATEGORIES) do
    begin
      if SameText(CATEGORIES[Index], Category) then
      begin
        if Index < 3 then
          Result:= 0
        else begin
          Result:= Index - 2;
        end;
        Break;
      end;
    end;
  end;

begin
  Folders:= TStringList.Create;
  Folders.CaseSensitive:= True;
  // $XDG_DATA_HOME
  Folder:= IncludeTrailingBackslash(GetUserDataDir) + APPS;
  if (Folders.IndexOf(Folder) < 0) then Folders.Add(Folder);
  // $XDG_DATA_DIRS
  DataDirs:= GetSystemDataDirs;
  for I:= Low(DataDirs) to High(DataDirs) do
  begin
    Folder:= IncludeTrailingBackslash(DataDirs[I]) + APPS;
    if (Folders.IndexOf(Folder) < 0) then Folders.Add(Folder);
  end;
  for I:= 0 to Folders.Count - 1 do
  begin
    Applications:= FindAllFiles(Folders[I], '*.desktop', True);
    for J:= 0 to Applications.Count - 1 do
    begin
      DesktopFile:= GetDesktopEntry(Applications[J]);
      if Assigned(DesktopFile) then
      begin
        if gMobileMode then
        begin
          // Only applications which open files, the hidden ones are made for it
          if MobileAppOpens(Applications[J], FMimeType, ASuitable, ACategory) then
          begin
            if ASuitable then DesktopFile^.Hidden:= False;
          end
          else
            DesktopFile^.Hidden:= True;
        end;
        if DesktopFile^.Hidden or Contains(DesktopFile^.Categories, 'Screensaver') then
        begin
          Dispose(DesktopFile);
          Continue;
        end;
        with DesktopFile^ do
        begin
          DesktopFilePath:= ExtractDirLevel(Folders[I] + PathDelim, DesktopFilePath);
          DesktopFilePath:= StringReplace(DesktopFilePath, PathDelim, '-', [rfReplaceAll]);
        end;

        // Determine application category
        Count:= Min(3, Length(DesktopFile^.Categories));
        if Count = 0 then
          Index:= CATEGORY_OTHER
        else begin
          for K:= 0 to Count - 1 do
          begin
            Index:= GetCategoryIndex(DesktopFile^.Categories[K]);
            if Index <> CATEGORY_OTHER then Break;
          end;
        end;

        if gMobileMode then
        begin
          if (Index = CATEGORY_OTHER) and (Length(ACategory) > 0) then Index:= GetCategoryIndex(ACategory);
          if ASuitable then Index:= CATEGORY_SUITABLE;
          MobileAppTitle(Applications[J], DesktopFile^.DisplayName, DesktopFile^.IconName);
          // An application and its helper would be there twice
          if Assigned(tvApplications.Items.TopLvlItems[Index].FindNode(DesktopFile^.DisplayName)) then
          begin
            Dispose(DesktopFile);
            Continue;
          end;
        end;

        TreeNode:= tvApplications.Items.TopLvlItems[Index];
        TreeNode:= tvApplications.Items.AddChild(TreeNode, DesktopFile^.DisplayName);
        TreeNode.Data:= DesktopFile;

        LoadBitmap(TreeNode, DesktopFile^.IconName);
        if gMobileMode and (TreeNode.ImageIndex < 0) then
          LoadBitmap(TreeNode, 'application-x-executable');
      end;
    end;
    Applications.Free;
  end;
  Folders.Free;
  // Hide empty categories
  for Index:= 0 to tvApplications.Items.TopLvlCount - 1 do
  begin
    if tvApplications.Items.TopLvlItems[Index].Count = 0 then
      tvApplications.Items.TopLvlItems[Index].Visible:= False;
  end;
end;

function TfrmOpenWith.TreeNodeCompare(Node1, Node2: TTreeNode): Integer;
begin
  if SameText(Node1.Text, rsMobileOpenSuitable) then
    Result:= -1
  else if SameText(Node2.Text, rsMobileOpenSuitable) then
    Result:= +1
  else if SameText(Node1.Text, rsOpenWithOther) then
    Result:= +1
  else if SameText(Node2.Text, rsOpenWithOther) then
    Result:= -1
  else
    Result := mbCompareStr(Node1.Text, Node2.Text);
end;

procedure TfrmOpenWith.LoadBitmap(ANode: TTreeNode; const AName: String);
var
  ASize: Integer;
  Bitmap: TBitmap;
  ImageIndex: PtrInt;
begin
  Bitmap:= nil;
  ASize:= Round(FIconSize * FFactor);
  ImageIndex:= PixMapManager.GetIconByName(AName);
  if (ImageIndex >= 0) or gMobileMode then
  begin
    if ImageIndex >= 0 then
    begin
      Bitmap:= PixMapManager.GetBitmap(ImageIndex);
      if gMobileMode and Assigned(Bitmap) and (Max(Bitmap.Width, Bitmap.Height) > ASize) then
        Bitmap:= SmoothIcon(Bitmap, ASize);
    end
    else if Length(MobileAppIconFile(AName)) > 0 then
      Bitmap:= MobileNamedIcon(MobileAppIconFile(AName), ASize);
    if Assigned(Bitmap) then
    begin
      BitmapCenter(Bitmap, ASize, ASize);
      ANode.ImageIndex:= ImageList.Add(Bitmap, nil);
      ANode.SelectedIndex:= ANode.ImageIndex;
      ANode.StateIndex:= ANode.ImageIndex;
      Bitmap.Free;
    end;
  end;
end;

end.

