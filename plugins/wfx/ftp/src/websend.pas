{
   Double commander
   -------------------------------------------------------------------------
   Wfx plugin for working with File Transfer Protocol

   WebDAV servers (reading and writing) and simple web servers which show
   the content of a directory as a page with links (reading only)

   This library is free software; you can redistribute it and/or
   modify it under the terms of the GNU Lesser General Public
   License as published by the Free Software Foundation; either
   version 2.1 of the License, or (at your option) any later version.

   This library is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
   Lesser General Public License for more details.

   You should have received a copy of the GNU Lesser General Public
   License along with this library; if not, write to the Free Software
   Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301 USA
}

unit WebSend;

{$mode delphi}{$H+}

interface

uses
  Classes, SysUtils, WfxPlugin, blcksock, FtpAdv;

type

  { TWebRequest }

  {en
     One request and its answer, every request has its own connection
  }
  TWebRequest = class
  public
    Method, Path: String;
    Headers: String;           // Additional headers, each one ends with CRLF
    Body: TStream;             // Data for the server
    BodySize: Int64;
    Answer: TStream;           // Data from the server, they are thrown away when nil
    ShowProgress: Boolean;
    SourceName, TargetName: UnicodeString;
    Status: Integer;           // 0 when there was no answer
    StatusText: String;
    AnswerHeaders: TStringList;
    AnswerSize: Int64;         // -1 when the server did not tell it
    constructor Create(const AMethod, APath: String);
    destructor Destroy; override;
    function Header(const AName: String): String;
    function Success: Boolean;
  end;

  { TWebSend }

  TWebSend = class(TFTPSendEx)
  private
    FWebDAV: Boolean;
    FOverwrite: Boolean;
    FFingerprint: String;
    FFolder: String;
    procedure Log(const AText: String; AError: Boolean = False);
    function OpenSocket: TTCPBlockSocket;
    function CheckCertificate(ASocket: TTCPBlockSocket): Boolean;
    function Execute(ARequest: TWebRequest): Boolean;
    function Simple(const AMethod, APath: String; const AHeaders: String = ''): Boolean;
    function HostHeader: String;
    function FullAddress(const APath: String): String;
    function PropFind(const APath: String; ADepth: Integer; AList: TFPList): Boolean;
    function ReadPage(const APath: String; AList: TFPList): Boolean;
    procedure ReadSizes(const APath: String; AList: TFPList);
  public
    constructor Create(const Encoding: String); override;
    function Login: Boolean; override;
    function Logout: Boolean; override;
    function NetworkError: Boolean; override;
    procedure CloneTo(AValue: TFTPSendEx); override;
    function GetCurrentDir: String; override;
    function ChangeWorkingDir(const Directory: string): Boolean; override;
    function FileSize(const FileName: String): Int64; override;
    function CreateDir(const Directory: string): Boolean; override;
    function DeleteDir(const Directory: string): Boolean; override;
    function DeleteFile(const FileName: string): Boolean; override;
    function RenameFile(const OldName, NewName: string): Boolean; override;
    function CopyFile(const OldName, NewName: String): Boolean; override;
    function ChangeMode(const FileName, Mode: String): Boolean; override;
    function FileProperties(const FileName: String): Boolean; override;
    function ExecuteCommand(const Command: String; const Directory: String = ''): Boolean; override;
    function List(Directory: String; NameList: Boolean): Boolean; override;
    function StoreFile(const FileName: string; Restore: Boolean): Boolean; override;
    function RetrieveFile(const FileName: string; FileSize: Int64; Restore: Boolean): Boolean; override;
    function FsFindNextW(Handle: Pointer; var FindData: TWin32FindDataW): BOOL; override;
    function FsSetTime(const FileName: String; LastAccessTime, LastWriteTime: PWfxFileTime): BOOL; override;
  public
    property WebDAV: Boolean read FWebDAV write FWebDAV;
    property Overwrite: Boolean read FOverwrite write FOverwrite;
    property Fingerprint: String read FFingerprint write FFingerprint;
  end;

{en
   Links of a page with the content of a directory: names and, when they are
   in the page, sizes and times of the files. The list owns TFTPListRecEx.
}
procedure ParseWebPage(const APage, APath: String; AList: TFPList);
procedure ParseWebDAV(AStream: TStream; const APath: String; ASelf: Boolean; AList: TFPList);

{en
   OpenSSL writes into the connection also when the server has closed it. The
   system would end the whole program then, now it is only an error.
}
procedure IgnoreBrokenPipe;

implementation

uses
{$IFDEF UNIX}
  BaseUnix,
{$ENDIF}
  LazUTF8, StrUtils, Math, DateUtils, DOM, XMLRead, synacode, synautil, synsock, ftpsend, FtpFunc,
  FtpUtils, FtpLng, DCClassesUtf8, DCOSUtils, DCConvertEncoding, DCFileAttributes, DCBasicTypes;

const
  BUFFER_SIZE = 65536;
  MAX_REDIRECTS = 5;
  MAX_PAGE = 16 * 1024 * 1024;
  // Sizes of the files are asked one by one only for this time (ms)
  SIZES_TIME = 3000;
  CA_FILES: array[0..2] of String = (
    '/etc/pki/tls/certs/ca-bundle.crt',
    '/etc/ssl/certs/ca-certificates.crt',
    '/etc/ssl/cert.pem');

type

  { TLimitedStream }

  {en
     Pages and lists are kept in the memory, so they can not be endless
  }
  TLimitedStream = class(TMemoryStream)
  public
    function Write(const Buffer; Count: LongInt): LongInt; override;
  end;

{$IFDEF UNIX}
procedure BrokenPipe(ASignal: cint); cdecl;
begin
end;
{$ENDIF}

procedure IgnoreBrokenPipe;
{$IFDEF UNIX}
var
  AOld: SigActionRec;
begin
  // An empty procedure and not SIG_IGN, which would be inherited by the
  // programs started from here
  if (fpSigAction(SIGPIPE, nil, @AOld) = 0) and not Assigned(AOld.sa_handler) then
    fpSignal(SIGPIPE, SignalHandler(@BrokenPipe));
end;
{$ELSE}
begin
end;
{$ENDIF}

function TLimitedStream.Write(const Buffer; Count: LongInt): LongInt;
begin
  if Size + Count > MAX_PAGE then raise EWriteError.Create('The answer of the server is too long');
  Result:= inherited Write(Buffer, Count);
end;

{en
   Path for a request, everything except the usual characters is encoded
}
function EncodePath(const APath: String): String;
var
  C: AnsiChar;
begin
  Result:= EmptyStr;
  for C in APath do
  begin
    if C in ['a'..'z', 'A'..'Z', '0'..'9', '/', '-', '_', '.', '~'] then
      Result:= Result + C
    else
      Result:= Result + '%' + IntToHex(Ord(C), 2);
  end;
end;

function DecodePath(const APath: String): String;
var
  I, ACode: Integer;
begin
  Result:= EmptyStr;
  I:= 1;
  while I <= Length(APath) do
  begin
    if (APath[I] = '%') and (I + 2 <= Length(APath)) and TryStrToInt('$' + Copy(APath, I + 1, 2), ACode) then
    begin
      Result:= Result + AnsiChar(ACode);
      Inc(I, 3);
    end
    else begin
      Result:= Result + APath[I];
      Inc(I);
    end;
  end;
end;

{en
   Path from an address, the server and the query are removed
}
function PathOfAddress(const AAddress: String): String;
var
  I: Integer;
begin
  Result:= AAddress;
  I:= Pos('://', Result);
  if I > 0 then
  begin
    I:= PosEx('/', Result, I + 3);
    if I = 0 then Exit('/');
    Delete(Result, 1, I - 1);
  end;
  I:= PosSet(['?', '#'], Result);
  if I > 0 then SetLength(Result, I - 1);
end;

{en
   The name comes from the server, so it must not lead out of the folder
}
function GoodName(const AName: String): Boolean;
begin
  Result:= (Length(AName) > 0) and (AName <> '.') and (AName <> '..') and
           (PosSet(['/', '\', #0..#31], AName) = 0);
end;

function CreateRecord(const AName: String; ADirectory: Boolean): TFTPListRecEx;
begin
  Result:= TFTPListRecEx.Create;
  Result.FileName:= AName;
  Result.Directory:= ADirectory;
  if ADirectory then
    Result.Mode:= S_IFDIR or &755
  else
    Result.Mode:= S_IFREG or &644;
end;

function DecodeEntities(const AText: String): String;
begin
  Result:= StringReplace(AText, '&lt;', '<', [rfReplaceAll, rfIgnoreCase]);
  Result:= StringReplace(Result, '&gt;', '>', [rfReplaceAll, rfIgnoreCase]);
  Result:= StringReplace(Result, '&quot;', '"', [rfReplaceAll, rfIgnoreCase]);
  Result:= StringReplace(Result, '&#x27;', '''', [rfReplaceAll, rfIgnoreCase]);
  Result:= StringReplace(Result, '&#39;', '''', [rfReplaceAll, rfIgnoreCase]);
  Result:= StringReplace(Result, '&amp;', '&', [rfReplaceAll, rfIgnoreCase]);
end;

{en
   Date, time and size behind the link: "29-Dec-2026 12:30  1234" (nginx),
   "2026-12-29 12:30  1.2K" (Apache). Rounded sizes are not used.
}
procedure ParseDetails(const AText: String; ARecord: TFTPListRecEx);
var
  ASize: Int64;
  AParts, ADate: TStringArray;
  I, AYear, AMonth, ADay: Integer;
  ATime: TDateTime;
begin
  AParts:= AText.Split([' ', #9, #10, #13], TStringSplitOptions.ExcludeEmpty);
  for I:= 0 to High(AParts) do
  begin
    ADate:= AParts[I].Split(['-']);
    if Length(ADate) <> 3 then Continue;
    if Length(ADate[0]) = 4 then
    begin
      AYear:= StrToIntDef(ADate[0], 0);
      ADay:= StrToIntDef(ADate[2], 0);
    end
    else begin
      AYear:= StrToIntDef(ADate[2], 0);
      ADay:= StrToIntDef(ADate[0], 0);
    end;
    AMonth:= StrToIntDef(ADate[1], 0);
    if AMonth = 0 then
      AMonth:= (Pos(LowerCase(ADate[1]), 'jan feb mar apr may jun jul aug sep oct nov dec') + 3) div 4;
    if not TryEncodeDate(AYear, AMonth, ADay, ATime) then Continue;
    ARecord.FileTime:= ATime;
    if I < High(AParts) then
    begin
      if TryStrToTime(AParts[I + 1], ATime, ':') then ARecord.FileTime:= ARecord.FileTime + ATime;
    end;
    if (I + 2 <= High(AParts)) and TryStrToInt64(AParts[I + 2], ASize) and (ASize >= 0) then
      ARecord.FileSize:= ASize;
    Break;
  end;
end;

function RemoveTags(const AText: String): String;
var
  C: AnsiChar;
  ATag: Boolean = False;
begin
  Result:= EmptyStr;
  for C in AText do
  begin
    if C = '<' then
    begin
      ATag:= True;
      Result:= Result + ' ';
    end
    else if C = '>' then
      ATag:= False
    else if not ATag then
      Result:= Result + C;
  end;
end;

procedure ParseWebPage(const APage, APath: String; AList: TFPList);
var
  ALower, ALink, AName, ABase: String;
  I, J, K, ANext: Integer;
  AQuote: AnsiChar;
  ADirectory: Boolean;
  ARecord: TFTPListRecEx;
  ANames: TStringList;
begin
  ABase:= IncludeTrailingBackslash(APath);
  ALower:= LowerCase(APage);
  ANames:= TStringList.Create;
  try
    ANames.CaseSensitive:= True;
    ANames.Sorted:= True;
    I:= Pos('<a ', ALower);
    while I > 0 do
    begin
      ANext:= PosEx('<a ', ALower, I + 3);
      K:= PosEx('>', ALower, I);
      if K = 0 then Break;
      J:= PosEx('href=', ALower, I);
      if (J > 0) and (J < K) then
      begin
        Inc(J, 5);
        AQuote:= APage[J];
        if AQuote in ['"', ''''] then
        begin
          Inc(J);
          K:= PosEx(AQuote, APage, J);
          if K = 0 then Break;
        end;
        ALink:= DecodeEntities(Copy(APage, J, K - J));
        // Sorting of the table, parts of the page and other servers are not files
        if (Length(ALink) > 0) and not (ALink[1] in ['?', '#']) and (Pos('?', ALink) = 0) and
           (Pos('://', ALink) = 0) and (Pos('//', ALink) <> 1) then
        begin
          ALink:= DecodePath(PathOfAddress(ALink));
          if Pos('./', ALink) = 1 then Delete(ALink, 1, 2);
          if (Length(ALink) > 0) and (ALink[1] = '/') then
          begin
            if Pos(ABase, ALink) = 1 then
              Delete(ALink, 1, Length(ABase))
            else
              ALink:= EmptyStr;
          end;
          ADirectory:= (Length(ALink) > 0) and (ALink[Length(ALink)] = '/');
          AName:= ALink;
          if ADirectory then SetLength(AName, Length(AName) - 1);
          // Links as "mailto:" have a colon, files from python have it as "./a:b"
          if GoodName(AName) and (Pos('mailto:', LowerCase(AName)) <> 1) and
             (Pos('javascript:', LowerCase(AName)) <> 1) and (ANames.IndexOf(AName) < 0) then
          begin
            ANames.Add(AName);
            ARecord:= CreateRecord(AName, ADirectory);
            ARecord.FileSize:= -1;
            J:= PosEx('</a>', ALower, K);
            if J > 0 then
            begin
              if ANext > 0 then K:= ANext else K:= Length(APage) + 1;
              if K > J then ParseDetails(RemoveTags(Copy(APage, J + 4, Min(K - J - 4, 400))), ARecord);
            end;
            AList.Add(ARecord);
          end;
        end;
      end;
      I:= ANext;
    end;
  finally
    ANames.Free;
  end;
end;

function LocalName(ANode: TDOMNode): String;
var
  I: Integer;
begin
  Result:= String(ANode.NodeName);
  I:= Pos(':', Result);
  if I > 0 then Delete(Result, 1, I);
  Result:= LowerCase(Result);
end;

function FindNode(AParent: TDOMNode; const AName: String): TDOMNode;
var
  ANode: TDOMNode;
begin
  ANode:= AParent.FirstChild;
  while Assigned(ANode) do
  begin
    if LocalName(ANode) = AName then Exit(ANode);
    ANode:= ANode.NextSibling;
  end;
  Result:= nil;
end;

function NodeText(AParent: TDOMNode; const AName: String): String;
var
  ANode: TDOMNode;
begin
  ANode:= FindNode(AParent, AName);
  if Assigned(ANode) then
    Result:= Trim(UTF16ToUTF8(UnicodeString(ANode.TextContent)))
  else
    Result:= EmptyStr;
end;

procedure ParseWebDAV(AStream: TStream; const APath: String; ASelf: Boolean; AList: TFPList);
var
  AStart, AHref, AText, ASelfPath: String;
  ADocument: TXMLDocument = nil;
  AResponse, AStat, AProp, AType: TDOMNode;
  ARecord: TFTPListRecEx;
  ADirectory: Boolean;
begin
  // An answer never has its own definitions, they could be used for an attack
  SetLength(AStart, Min(AStream.Size, 4096));
  AStream.Position:= 0;
  if Length(AStart) > 0 then AStream.ReadBuffer(AStart[1], Length(AStart));
  if Pos('<!DOCTYPE', UpperCase(AStart)) > 0 then Exit;
  AStream.Position:= 0;
  ASelfPath:= ExcludeTrailingBackslash(APath);
  ReadXMLFile(ADocument, AStream);
  try
    if ADocument.DocumentElement = nil then Exit;
    AResponse:= ADocument.DocumentElement.FirstChild;
    while Assigned(AResponse) do
    begin
      if LocalName(AResponse) = 'response' then
      begin
        AHref:= ExcludeTrailingBackslash(DecodePath(PathOfAddress(NodeText(AResponse, 'href'))));
        if ASelf = (AHref = ASelfPath) then
        begin
          AProp:= nil;
          AStat:= AResponse.FirstChild;
          while Assigned(AStat) do
          begin
            if (LocalName(AStat) = 'propstat') and (Pos(' 200', NodeText(AStat, 'status')) > 0) then
            begin
              AProp:= FindNode(AStat, 'prop');
              Break;
            end;
            AStat:= AStat.NextSibling;
          end;
          ADirectory:= False;
          if Assigned(AProp) then
          begin
            AType:= FindNode(AProp, 'resourcetype');
            ADirectory:= Assigned(AType) and Assigned(FindNode(AType, 'collection'));
          end;
          AHref:= Copy(AHref, LastDelimiter('/', AHref) + 1, MaxInt);
          if ASelf or GoodName(AHref) then
          begin
            ARecord:= CreateRecord(AHref, ADirectory);
            if Assigned(AProp) then
            begin
              AText:= NodeText(AProp, 'getlastmodified');
              if Length(AText) > 0 then ARecord.FileTime:= DecodeRfcDateTime(AText);
              if not ADirectory then
                ARecord.FileSize:= StrToInt64Def(NodeText(AProp, 'getcontentlength'), 0);
            end;
            AList.Add(ARecord);
          end;
        end;
      end;
      AResponse:= AResponse.NextSibling;
    end;
  finally
    ADocument.Free;
  end;
end;

procedure FreeRecords(AList: TFPList);
var
  I: Integer;
begin
  for I:= 0 to AList.Count - 1 do TObject(AList[I]).Free;
  AList.Free;
end;

{ TWebRequest }

constructor TWebRequest.Create(const AMethod, APath: String);
begin
  Method:= AMethod;
  Path:= APath;
  AnswerHeaders:= TStringList.Create;
end;

destructor TWebRequest.Destroy;
begin
  AnswerHeaders.Free;
  inherited Destroy;
end;

function TWebRequest.Header(const AName: String): String;
var
  I: Integer;
begin
  for I:= 0 to AnswerHeaders.Count - 1 do
    if Pos(LowerCase(AName) + ':', LowerCase(AnswerHeaders[I])) = 1 then
      Exit(Trim(Copy(AnswerHeaders[I], Length(AName) + 2, MaxInt)));
  Result:= EmptyStr;
end;

function TWebRequest.Success: Boolean;
begin
  Result:= (Status div 100) = 2;
end;

{ TWebSend }

constructor TWebSend.Create(const Encoding: String);
begin
  // Addresses are always in this encoding
  inherited Create('utf8');
  FCanResume:= False;
  FFolder:= '/';
  FTimeout:= 20000;
end;

procedure TWebSend.Log(const AText: String; AError: Boolean);
begin
  LogProc(PluginNumber, IfThen(AError, msgtype_importanterror, msgtype_details), PWideChar(CeUtf8ToUtf16(AText)));
end;

function TWebSend.HostHeader: String;
begin
  Result:= FTargetHost;
  if Pos(':', Result) > 0 then Result:= '[' + Result + ']';
  if (FTargetPort <> IfThen(FFullSSL, '443', '80')) then Result:= Result + ':' + FTargetPort;
end;

function TWebSend.FullAddress(const APath: String): String;
begin
  Result:= IfThen(FFullSSL, 'https://', 'http://') + HostHeader + EncodePath(APath);
end;

function TWebSend.CheckCertificate(ASocket: TTCPBlockSocket): Boolean;
var
  I: Integer;
  AText, AHash: String;
  AMessage: UnicodeString;
begin
  // Signed by an authority the phone knows and made for this server
  if ASocket.SSL.GetVerifyCert = 0 then Exit(True);
  AHash:= ASocket.SSL.GetPeerFingerprint;
  if Length(AHash) = 0 then
  begin
    Log(rsWebNoCertificate, True);
    Exit(False);
  end;
  AText:= EmptyStr;
  for I:= 1 to Length(AHash) do AText:= AText + IntToHex(Ord(AHash[I]), 2);
  if AText = FFingerprint then Exit(True);
  // Own certificates are usual at home, so the user decides, once
  if Length(FFingerprint) = 0 then
    AMessage:= CeUtf8ToUtf16(rsWebUnknownCertificate)
  else
    AMessage:= CeUtf8ToUtf16(rsWebChangedCertificate);
  AMessage:= AMessage + UnicodeString(LineEnding + LineEnding + FTargetHost + LineEnding + 'SHA256: ' + AText);
  Result:= RequestProc(PluginNumber, RT_MsgYesNo, nil, PWideChar(AMessage), nil, 0);
  if Result then FFingerprint:= AText;
end;

function TWebSend.OpenSocket: TTCPBlockSocket;
var
  AFile: String;
begin
  Result:= TTCPBlockSocket.Create;
  try
    Result.ConnectionTimeout:= FTimeout;
    Result.HTTPTunnelIP:= Sock.HTTPTunnelIP;
    Result.HTTPTunnelPort:= Sock.HTTPTunnelPort;
    Result.HTTPTunnelUser:= Sock.HTTPTunnelUser;
    Result.HTTPTunnelPass:= Sock.HTTPTunnelPass;
    Result.SocksIP:= Sock.SocksIP;
    Result.SocksType:= Sock.SocksType;
    Result.SocksPort:= Sock.SocksPort;
    Result.SocksUsername:= Sock.SocksUsername;
    Result.SocksPassword:= Sock.SocksPassword;
    Result.Connect(FTargetHost, FTargetPort);
    if (Result.LastError = 0) and FFullSSL then
    begin
      for AFile in CA_FILES do
        if mbFileExists(AFile) then
        begin
          Result.SSL.CertCAFile:= AFile;
          Break;
        end;
      Result.SSL.SNIHost:= FTargetHost;
      Result.SSLDoConnect;
      if (Result.LastError = 0) and not CheckCertificate(Result) then FreeAndNil(Result);
    end;
    if Assigned(Result) and (Result.LastError <> 0) then
    begin
      Log(FTargetHost + ': ' + CeSysToUtf8(Result.LastErrorDesc), True);
      FreeAndNil(Result);
    end;
  except
    FreeAndNil(Result);
    raise;
  end;
end;

function TWebSend.Execute(ARequest: TWebRequest): Boolean;
var
  ALine: String;
  ADone, ATotal: Int64;
  AAnswer: Boolean = False;
  ABuffer: array of Byte;
  ASocket: TTCPBlockSocket;
  ARedirects: Integer = 0;
  AStart: Int64 = 0;

  procedure Progress;
  var
    APercent: Integer;
  begin
    if not ARequest.ShowProgress then Exit;
    if ATotal > 0 then APercent:= Min(100, ADone * 100 div ATotal) else APercent:= 0;
    if ProgressProc(PluginNumber, PWideChar(ARequest.SourceName), PWideChar(ARequest.TargetName), APercent) = 1 then
      raise EUserAbort.Create(EmptyStr);
  end;

  procedure Take(ACount: Integer);
  begin
    // Only the right answer is written, not the page about an error
    if Assigned(ARequest.Answer) and ARequest.Success then
      ARequest.Answer.WriteBuffer(ABuffer[0], ACount);
    Inc(ADone, ACount);
    Progress;
  end;

  function TakePart(ASize: Int64): Boolean;
  var
    ACount: Integer;
  begin
    while ASize > 0 do
    begin
      ACount:= ASocket.RecvBufferEx(@ABuffer[0], Min(ASize, Length(ABuffer)), FTimeout);
      if (ACount <= 0) or (ASocket.LastError <> 0) then Exit(False);
      Dec(ASize, ACount);
      Take(ACount);
    end;
    Result:= True;
  end;

  function SendBody: Boolean;
  var
    ACount: Integer;
    ALeft: Int64;
  begin
    ALeft:= ARequest.BodySize;
    while ALeft > 0 do
    begin
      ACount:= ARequest.Body.Read(ABuffer[0], Min(ALeft, Length(ABuffer)));
      if ACount <= 0 then raise EReadError.Create(EmptyStr);
      ASocket.SendBuffer(@ABuffer[0], ACount);
      // The server can refuse the file before all of it is sent
      if ASocket.LastError <> 0 then Exit(False);
      Dec(ALeft, ACount);
      if ARequest.ShowProgress then
      begin
        Inc(ADone, ACount);
        Progress;
      end;
    end;
    Result:= True;
  end;

  function ReceiveBody: Boolean;
  var
    ASize: Int64;
    ACount: Integer;
    AData: AnsiString;
  begin
    ADone:= 0;
    ATotal:= Max(ARequest.AnswerSize, 0);
    if (ARequest.Method = 'HEAD') or (ARequest.Status = 204) or (ARequest.Status = 304) then Exit(True);
    if Pos('chunked', LowerCase(ARequest.Header('Transfer-Encoding'))) > 0 then
    begin
      repeat
        ALine:= Trim(ASocket.RecvString(FTimeout));
        if ASocket.LastError <> 0 then Exit(False);
        ALine:= Trim(Copy2SymbDel(ALine, ';'));
        if not TryStrToInt64('$' + ALine, ASize) or (ASize < 0) then Exit(False);
        if not TakePart(ASize) then Exit(False);
        ASocket.RecvString(FTimeout);
      until ASize = 0;
      Result:= True;
    end
    else if ARequest.AnswerSize >= 0 then
      Result:= TakePart(ARequest.AnswerSize)
    else begin
      // Everything until the server closes the connection
      repeat
        AData:= ASocket.RecvPacket(FTimeout);
        ACount:= Length(AData);
        if ACount > 0 then
        begin
          if ACount > Length(ABuffer) then SetLength(ABuffer, ACount);
          Move(AData[1], ABuffer[0], ACount);
          Take(ACount);
        end;
      until ASocket.LastError <> 0;
      Result:= (ASocket.LastError = WSAECONNRESET);
    end;
  end;

begin
  Result:= False;
  SetLength(ABuffer, BUFFER_SIZE);
  if Assigned(ARequest.Body) then AStart:= ARequest.Body.Position;
  repeat
    ADone:= 0;
    ATotal:= ARequest.BodySize;
    ARequest.Status:= 0;
    ARequest.AnswerSize:= -1;
    ARequest.AnswerHeaders.Clear;
    ASocket:= OpenSocket;
    if ASocket = nil then Exit;
    try
      ALine:= ARequest.Method + ' ' + EncodePath(ARequest.Path) + ' HTTP/1.1' + CRLF +
              'Host: ' + HostHeader + CRLF +
              'User-Agent: Sail Commander' + CRLF +
              'Accept: */*' + CRLF +
              'Connection: close' + CRLF;
      if Length(FUsername) > 0 then
        ALine:= ALine + 'Authorization: Basic ' + synacode.EncodeBase64(FUsername + ':' + FPassword) + CRLF;
      if Assigned(ARequest.Body) then
        ALine:= ALine + 'Content-Length: ' + IntToStr(ARequest.BodySize) + CRLF;
      Log(ARequest.Method + ' ' + ARequest.Path);
      ASocket.SendString(ALine + ARequest.Headers + CRLF);
      if (ASocket.LastError = 0) and Assigned(ARequest.Body) then
      begin
        ARequest.Body.Position:= AStart;
        SendBody;
      end;

      // Status and headers, "100 Continue" can be before them
      repeat
        ALine:= ASocket.RecvString(FTimeout);
        if (ASocket.LastError <> 0) or (Pos('HTTP/', ALine) <> 1) then
        begin
          Log(FTargetHost + ': ' + CeSysToUtf8(ASocket.LastErrorDesc), True);
          Exit;
        end;
        Copy2SymbDel(ALine, ' ');
        ARequest.StatusText:= ALine;
        ARequest.Status:= StrToIntDef(Copy(ALine, 1, 3), 0);
        ARequest.AnswerHeaders.Clear;
        repeat
          ALine:= ASocket.RecvString(FTimeout);
          if ASocket.LastError <> 0 then Exit;
          if (Length(ALine) > 0) and (ARequest.AnswerHeaders.Count < 200) then
            ARequest.AnswerHeaders.Add(ALine);
        until Length(ALine) = 0;
      until (ARequest.Status div 100) <> 1;
      ARequest.AnswerSize:= StrToInt64Def(ARequest.Header('Content-Length'), -1);
      if ARequest.Status >= 400 then Log(ARequest.StatusText, True);

      // The server can only send us to another folder of itself, the password
      // would go to a stranger otherwise
      if (ARequest.Status = 301) or (ARequest.Status = 302) or (ARequest.Status = 307) or (ARequest.Status = 308) then
      begin
        ALine:= ARequest.Header('Location');
        Inc(ARedirects);
        if (ARedirects <= MAX_REDIRECTS) and
           (((Pos('/', ALine) = 1) and (Pos('//', ALine) <> 1)) or
            (Pos(LowerCase(FullAddress('/')), LowerCase(ALine)) = 1)) then
        begin
          ARequest.Path:= DecodePath(PathOfAddress(ALine));
          Continue;
        end;
        Log(ARequest.StatusText + ' ' + ALine, True);
        Exit;
      end;
      AAnswer:= ReceiveBody;
      Break;
    finally
      ASocket.CloseSocket;
      ASocket.Free;
    end;
  until False;
  Result:= AAnswer and ARequest.Success;
end;

function TWebSend.Simple(const AMethod, APath: String; const AHeaders: String): Boolean;
var
  ARequest: TWebRequest;
begin
  ARequest:= TWebRequest.Create(AMethod, APath);
  try
    ARequest.Headers:= AHeaders;
    // "207" means that a part of the files could not be done
    Result:= Execute(ARequest) and (ARequest.Status <> 207);
  finally
    ARequest.Free;
  end;
end;

function TWebSend.PropFind(const APath: String; ADepth: Integer; AList: TFPList): Boolean;
const
  QUERY = '<?xml version="1.0" encoding="utf-8"?>' +
          '<propfind xmlns="DAV:"><prop><resourcetype/><getcontentlength/><getlastmodified/></prop></propfind>';
var
  ARequest: TWebRequest;
begin
  ARequest:= TWebRequest.Create('PROPFIND', APath);
  try
    ARequest.Headers:= 'Depth: ' + IntToStr(ADepth) + CRLF + 'Content-Type: application/xml; charset=utf-8' + CRLF;
    ARequest.Body:= TStringStream.Create(QUERY);
    ARequest.BodySize:= Length(QUERY);
    ARequest.Answer:= TLimitedStream.Create;
    Result:= Execute(ARequest) and (ARequest.Status = 207);
    if Result then
    try
      ParseWebDAV(ARequest.Answer, ARequest.Path, ADepth = 0, AList);
    except
      on E: Exception do
      begin
        Log(E.Message, True);
        Result:= False;
      end;
    end;
  finally
    ARequest.Answer.Free;
    ARequest.Body.Free;
    ARequest.Free;
  end;
end;

function TWebSend.ReadPage(const APath: String; AList: TFPList): Boolean;
var
  APage: String;
  ARequest: TWebRequest;
begin
  ARequest:= TWebRequest.Create('GET', APath);
  try
    ARequest.Answer:= TLimitedStream.Create;
    try
      Result:= Execute(ARequest);
    except
      on E: EWriteError do
      begin
        Log(E.Message, True);
        Result:= False;
      end;
    end;
    if Result and (Pos('html', LowerCase(ARequest.Header('Content-Type'))) > 0) then
    begin
      SetLength(APage, ARequest.Answer.Size);
      ARequest.Answer.Position:= 0;
      if Length(APage) > 0 then ARequest.Answer.ReadBuffer(APage[1], Length(APage));
      ParseWebPage(APage, ARequest.Path, AList);
    end;
  finally
    ARequest.Answer.Free;
    ARequest.Free;
  end;
end;

procedure TWebSend.ReadSizes(const APath: String; AList: TFPList);
var
  I: Integer;
  AStart: QWord;
  AText: String;
  ARequest: TWebRequest;
  ARecord: TFTPListRecEx;
begin
  AStart:= GetTickCount64;
  for I:= 0 to AList.Count - 1 do
  begin
    ARecord:= TFTPListRecEx(AList[I]);
    if ARecord.FileSize >= 0 then Continue;
    ARecord.FileSize:= 0;
    if ARecord.Directory or (GetTickCount64 - AStart > SIZES_TIME) then Continue;
    ARequest:= TWebRequest.Create('HEAD', APath + ARecord.FileName);
    try
      if Execute(ARequest) then
      begin
        ARecord.FileSize:= Max(ARequest.AnswerSize, 0);
        AText:= ARequest.Header('Last-Modified');
        if Length(AText) > 0 then ARecord.FileTime:= DecodeRfcDateTime(AText);
      end;
    finally
      ARequest.Free;
    end;
  end;
end;

function TWebSend.Login: Boolean;
var
  AList: TFPList;
begin
  AList:= TFPList.Create;
  try
    if FWebDAV then
      Result:= PropFind(FFolder, 0, AList)
    else
      Result:= ReadPage(FFolder, AList);
  finally
    FreeRecords(AList);
  end;
  if Result then LogProc(PluginNumber, MSGTYPE_CONNECT, nil);
end;

function TWebSend.Logout: Boolean;
begin
  Result:= True;
end;

function TWebSend.NetworkError: Boolean;
begin
  // Every request has a new connection
  Result:= False;
end;

procedure TWebSend.CloneTo(AValue: TFTPSendEx);
begin
  inherited CloneTo(AValue);
  TWebSend(AValue).FWebDAV:= FWebDAV;
  TWebSend(AValue).FFolder:= FFolder;
  TWebSend(AValue).FFingerprint:= FFingerprint;
end;

function TWebSend.GetCurrentDir: String;
begin
  Result:= FFolder;
end;

function TWebSend.ChangeWorkingDir(const Directory: string): Boolean;
begin
  Result:= True;
  FFolder:= Directory;
  if (Length(FFolder) = 0) or (FFolder[1] <> '/') then FFolder:= '/' + FFolder;
  FFolder:= IncludeTrailingBackslash(FFolder);
end;

function TWebSend.List(Directory: String; NameList: Boolean): Boolean;
var
  I: Integer;
  AList: TFPList;
begin
  FFTPList.Clear;
  Directory:= IncludeTrailingBackslash(Directory);
  AList:= TFPList.Create;
  try
    if FWebDAV then
      Result:= PropFind(Directory, 1, AList)
    else begin
      Result:= ReadPage(Directory, AList);
      if Result then ReadSizes(Directory, AList);
    end;
    // The list with one row is not taken as an error when the folder is empty
    if Result then FFTPList.List.Add(CreateRecord('..', True));
    if Result then
    begin
      for I:= 0 to AList.Count - 1 do FFTPList.List.Add(AList[I]);
      AList.Clear;
    end;
  finally
    FreeRecords(AList);
  end;
end;

function TWebSend.FileSize(const FileName: String): Int64;
var
  AList: TFPList;
  ARequest: TWebRequest;
begin
  Result:= -1;
  if FWebDAV then
  begin
    AList:= TFPList.Create;
    try
      if PropFind(FileName, 0, AList) and (AList.Count > 0) then
        Result:= Max(0, TFTPListRecEx(AList[0]).FileSize);
    finally
      FreeRecords(AList);
    end;
    Exit;
  end;
  ARequest:= TWebRequest.Create('HEAD', FileName);
  try
    if Execute(ARequest) then Result:= Max(ARequest.AnswerSize, 0);
  finally
    ARequest.Free;
  end;
end;

function TWebSend.CreateDir(const Directory: string): Boolean;
begin
  if not FWebDAV then Exit(False);
  Result:= (FileSize(Directory) >= 0) or Simple('MKCOL', IncludeTrailingBackslash(Directory));
end;

function TWebSend.DeleteDir(const Directory: string): Boolean;
var
  AEmpty: Boolean;
  AList: TFPList;
begin
  if not FWebDAV then Exit(False);
  // The server would delete also everything in the folder, for example files
  // which the user has skipped, so only empty folders are deleted
  AList:= TFPList.Create;
  try
    AEmpty:= PropFind(IncludeTrailingBackslash(Directory), 1, AList) and (AList.Count = 0);
  finally
    FreeRecords(AList);
  end;
  Result:= AEmpty and Simple('DELETE', IncludeTrailingBackslash(Directory));
end;

function TWebSend.DeleteFile(const FileName: string): Boolean;
begin
  Result:= FWebDAV and Simple('DELETE', FileName);
end;

function TWebSend.RenameFile(const OldName, NewName: string): Boolean;
begin
  Result:= FWebDAV and
           Simple('MOVE', OldName, 'Destination: ' + FullAddress(NewName) + CRLF +
                  'Overwrite: ' + IfThen(FOverwrite, 'T', 'F') + CRLF);
end;

function TWebSend.CopyFile(const OldName, NewName: String): Boolean;
begin
  Result:= FWebDAV and
           Simple('COPY', OldName, 'Destination: ' + FullAddress(NewName) + CRLF +
                  'Overwrite: ' + IfThen(FOverwrite, 'T', 'F') + CRLF);
end;

function TWebSend.ChangeMode(const FileName, Mode: String): Boolean;
begin
  Result:= False;
end;

function TWebSend.ExecuteCommand(const Command: String; const Directory: String): Boolean;
begin
  Result:= False;
end;

function TWebSend.FsFindNextW(Handle: Pointer; var FindData: TWin32FindDataW): BOOL;
var
  ATime: TDateTime;
begin
  Result:= inherited FsFindNextW(Handle, FindData);
  if Result then
  begin
    ATime:= TFTPListEx(Handle).Items[TFTPListEx(Handle).Position - 1].FileTime;
    // The page does not tell the time, the value means that it is not known
    if ATime = 0 then
    begin
      FindData.ftLastWriteTime.dwLowDateTime:= $FFFFFFFE;
      FindData.ftLastWriteTime.dwHighDateTime:= $FFFFFFFF;
    end;
  end;
end;

function TWebSend.FsSetTime(const FileName: String; LastAccessTime, LastWriteTime: PWfxFileTime): BOOL;
begin
  Result:= False;
end;

function TWebSend.FileProperties(const FileName: String): Boolean;
var
  ARequest: TWebRequest;
begin
  ARequest:= TWebRequest.Create('HEAD', FileName);
  try
    Result:= Execute(ARequest);
    FFullResult.Assign(ARequest.AnswerHeaders);
    FFullResult.Insert(0, FullAddress(FileName));
  finally
    ARequest.Free;
  end;
end;

function TWebSend.StoreFile(const FileName: string; Restore: Boolean): Boolean;
var
  ARequest: TWebRequest;
begin
  if not FWebDAV then
  begin
    Log(rsWebReadOnly, True);
    Exit(False);
  end;
  ARequest:= TWebRequest.Create('PUT', FileName);
  try
    ARequest.Body:= TFileStreamEx.Create(FDirectFileName, fmOpenRead or fmShareDenyWrite);
    ARequest.BodySize:= ARequest.Body.Size;
    ARequest.ShowProgress:= True;
    ARequest.SourceName:= CeUtf8ToUtf16(FDirectFileName);
    ARequest.TargetName:= ServerToClient(FileName);
    ARequest.Headers:= 'Content-Type: application/octet-stream' + CRLF;
    Result:= Execute(ARequest);
  finally
    ARequest.Body.Free;
    ARequest.Free;
  end;
end;

function TWebSend.RetrieveFile(const FileName: string; FileSize: Int64; Restore: Boolean): Boolean;
var
  ARequest: TWebRequest;
begin
  ARequest:= TWebRequest.Create('GET', FileName);
  try
    ARequest.Answer:= TFileStreamEx.Create(FDirectFileName, fmCreate or fmShareDenyWrite);
    ARequest.ShowProgress:= True;
    ARequest.SourceName:= ServerToClient(FileName);
    ARequest.TargetName:= CeUtf8ToUtf16(FDirectFileName);
    Result:= Execute(ARequest);
  finally
    ARequest.Answer.Free;
    ARequest.Free;
  end;
end;

end.
