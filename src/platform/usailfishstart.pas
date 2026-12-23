{
   Double Commander
   -------------------------------------------------------------------------
   Start of the program on Sailfish OS

   The home screen compares the command of the launcher with the running
   process. When they differ, it does not know that the program has started
   and shows a loading card next to the window. So the launcher is directly
   the program (/usr/bin/sailcommander), without a shell script, and what
   the script would prepare is prepared here, before Qt is loaded.
}

unit uSailfishStart;

{$mode objfpc}{$H+}

interface

const
  SAILFISH_LAUNCHER = '/usr/bin/sailcommander';

{en
   Directory with the data of the program, empty if it is next to the program
}
function SailfishDataDir: String;

implementation

uses
  SysUtils, BaseUnix, termio, DCOSUtils;

const
  DATA_DIRS: array[0..1] of String = ('/usr/lib64/sailcommander/', '/usr/lib/sailcommander/');

function SailfishDataDir: String;
var
  I: Integer;
begin
  Result:= EmptyStr;
  if ParamStr(0) <> SAILFISH_LAUNCHER then Exit;
  for I:= Low(DATA_DIRS) to High(DATA_DIRS) do
  begin
    if DirectoryExists(DATA_DIRS[I] + 'language') then Exit(DATA_DIRS[I]);
  end;
end;

procedure SetDefault(const AName, AValue: String);
begin
  if GetEnvironmentVariable(AName) = EmptyStr then
    mbSetEnvironmentVariable(AName, AValue);
end;

{en
   Without a terminal the output has nowhere to go, it is written to a log
   file which is useful when something goes wrong (the previous one is kept)
}
procedure RedirectOutput;
var
  ADir, ALog: String;
  AHandle: cint;
begin
  if IsATTY(1) <> 0 then Exit;
  ADir:= GetEnvironmentVariable('XDG_CACHE_HOME');
  if ADir = EmptyStr then ADir:= GetEnvironmentVariable('HOME') + '/.cache';
  ADir:= ADir + '/sailcommander';
  if not ForceDirectories(ADir) then Exit;
  ALog:= ADir + '/sailcommander.log';
  if FileExists(ALog) then
    fpRename(ALog, ADir + '/sailcommander.old.log');
  AHandle:= fpOpen(ALog, O_WRONLY or O_CREAT or O_TRUNC, &600);
  if AHandle < 0 then Exit;
  fpDup2(AHandle, 1);
  fpDup2(AHandle, 2);
  if AHandle > 2 then fpClose(AHandle);
end;

initialization
  // The administrator worker is the same program started by root
  if (ParamStr(0) = SAILFISH_LAUNCHER) and (fpGetUID <> 0) then
  begin
    // Sailfish OS compositor is a Wayland compositor
    // which draws the window decorations by itself
    SetDefault('QT_QPA_PLATFORM', 'wayland');
    SetDefault('QT_WAYLAND_DISABLE_WINDOWDECORATION', '1');
    RedirectOutput;
  end;

end.
