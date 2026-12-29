unit FtpLng;

{$mode Delphi}

interface

uses
  Classes, SysUtils;

var
  cAddConnection: String;
  cQuickConnection: String;

resourcestring
  rsAddConnection = 'Add connection';
  rsQuickConnection = 'Quick connection';
  rsConnectionLost = 'Connection lost, unable to reconnect!';
  rsCanNotConnect = 'Can not connect to the server!';
  rsCanNotSave = 'Cannot save connection!';
  rsNameAndHost = 'You MUST at least specify a connection and host name!';
  rsKeyPair = 'You must enter the location of the public/private key pair!';
  rsNoOpenSSL = 'OpenSSL library not found! It is needed for encrypted connections.';
  rsNoLibSSH = 'LibSSH2 library not found! It is needed for SFTP and SCP.';
  rsSSHFirstTime = 'You are using this connection for the first time.'#10'Please verify that the following host fingerprint matches the fingerprint of your server:';
  rsSSHChanged = 'WARNING!'#10'The fingerprint of the host has changed!'#10'Please make sure that the new fingerprint matches your server:';
  rsWebUnknownCertificate = 'The certificate of this server is not signed by a known authority. Connect only when you know the server. Do you want to connect?';
  rsWebChangedCertificate = 'WARNING! The certificate of this server has changed, somebody else may pretend to be your server. Do you want to connect?';
  rsWebNoCertificate = 'The server has no certificate';
  rsPasswordFor = 'Password for %s:';
  rsWebReadOnly = 'Files can not be written to this server, it is only for reading';

procedure TranslateResourceStrings;

implementation

uses
  FtpFunc;

function Translate(Name, Value: AnsiString; Hash: LongInt; Arg: Pointer): AnsiString;
var
  ALen: Integer;
begin
  with gStartupInfo do
  begin
    SetLength(Result, MaxSmallint);
    ALen:= TranslateString(Translation, PAnsiChar(Name), PAnsiChar(Value), PAnsiChar(Result), MaxSmallint);
    SetLength(Result, ALen);
  end;
end;

procedure TranslateResourceStrings;
begin
  if Assigned(gStartupInfo.Translation) then
  begin
    SetResourceStrings(@Translate, nil);
  end;
  cAddConnection:= '<' + rsAddConnection + '>';
  cQuickConnection:= '<' + rsQuickConnection + '>';
end;

end.

