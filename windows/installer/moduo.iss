; 摩多的安装包（Inno Setup 6）。
; 由 tool\release\make_installer.py 生成文件清单（files.iss）和向导图片（images.iss）后调 ISCC 编，不要手改那两个文件。
;
; 规矩：
;   - 只给当前用户装，不要管理员、不弹 UAC（PrivilegesRequired=lowest，不许在命令行或对话框里换成管理员）。
;   - 目录让用户选。默认：有本地固定磁盘 D: 且能写就用 D:\Moduo，否则 {localappdata}\Programs\Moduo。
;   - 文件清单只放程序文件（名单 windows\installer\allowed_top.txt）；dkp\、Anime\、logs\ 和运行时生成的东西不进清单。
;   - 选的目录里已经有 Moduo.exe（老的绿色版）：就地升级，只换程序文件。
;   - 卸载只删清单里的文件，加上自动更新留下的 .update\、换下来的 <名字>.old、更新新加的文件（都算程序文件）；
;     目录里还有东西就不删目录。设置、片库记录、下载一律不删（这一步没有「同时删除」的勾选）。
;   - 摩多在跑：用摩多自己的退出口子请它退出（下载器由摩多 app/shutdown 体面停），不强杀、不交给 Restart Manager。
;     请它退出的是我们自己的小程序 moduo-update.exe（windows\updater\，只用 Win32）：安装时解到 {tmp} 去跑，
;     卸载时从程序目录拷到 {tmp} 去跑（不再用隐藏运行的 PowerShell）。
;
; 编译参数（/D）：SourceDir release 构建目录；AppVersion X.Y.Z；AppBuild N；OutputDir 输出目录；TestInstall 测试用（AppId 换成 Moduo-Test）。

#ifndef SourceDir
  #error 缺 /DSourceDir=<要打包的发版构建目录>
#endif
#ifndef AppVersion
  #error 缺 /DAppVersion=X.Y.Z
#endif
#ifndef AppBuild
  #error 缺 /DAppBuild=N
#endif
#ifndef OutputDir
  #define OutputDir "out"
#endif
#ifndef IconFile
  #define IconFile "..\runner\resources\app_icon.ico"
#endif
#ifdef TestInstall
  #define MyAppId "Moduo-Test"
  #define MyAppName "摩多（测试）"
  #define MyGroup "摩多（测试）"
#else
  #define MyAppId "Moduo"
  #define MyAppName "摩多"
  #define MyGroup "摩多"
#endif

#include "images.iss"

[Setup]
AppId={#MyAppId}
AppName={#MyAppName}
AppVersion={#AppVersion}
AppVerName={#MyAppName} {#AppVersion}
AppPublisher=摩多
VersionInfoVersion={#AppVersion}.{#AppBuild}
VersionInfoProductName=摩多
VersionInfoDescription=摩多 安装程序
DefaultDirName={code:DefaultInstallDir}
DefaultGroupName={#MyGroup}
; 只留 选安装位置 → 快捷方式 → 正在安装 → 完成；
; 不要欢迎页、许可协议页、开始菜单文件夹页（总建在「摩多」下面）、「准备安装」页；已经装过时不出选位置页。
DisableProgramGroupPage=yes
DisableWelcomePage=yes
DisableReadyPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=
UsePreviousAppDir=yes
DirExistsWarning=no
AppendDefaultDirName=no
CloseApplications=no
RestartApplications=no
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename=Moduo-{#AppVersion}-setup
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\Moduo.exe
UninstallDisplayName={#MyAppName}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
WizardImageFile={#WizardImages}
WizardSmallImageFile={#WizardSmallImages}
ShowLanguageDialog=no
SetupLogging=yes

[Languages]
Name: "zh"; MessagesFile: "ChineseSimplified.isl"

[Tasks]
; 只有这一个勾选框，默认勾上
Name: "desktopicon"; Description: "在桌面放一个快捷方式"

[Files]
; 安装前解到 {tmp} 去跑、请摩多退出的那一份（不装；装进程序目录的那一份在 files.iss 里）
Source: "{#SourceDir}\moduo-update.exe"; DestDir: "{tmp}"; Flags: dontcopy
#include "files.iss"

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\Moduo.exe"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\Moduo.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Moduo.exe"; Description: "打开摩多"; Flags: nowait postinstall skipifsilent

[Code]
const
  DRIVE_FIXED = 3;

function GetDriveType(lpRootPathName: String): UINT;
  external 'GetDriveTypeW@kernel32.dll stdcall';

{ 默认目录：有本地固定磁盘 D: 且能写就用 D:\Moduo，否则 %LOCALAPPDATA%\Programs\Moduo }
function DefaultInstallDir(Param: String): String;
var
  Probe: String;
begin
  Result := ExpandConstant('{localappdata}\Programs\Moduo');
  if GetDriveType('D:\') = DRIVE_FIXED then
  begin
    Probe := 'D:\moduo-setup-probe.tmp';
    if SaveStringToFile(Probe, '', False) then
    begin
      DeleteFile(Probe);
      Result := 'D:\Moduo';
    end;
  end;
end;

{ 请装在 Dir 里、正在跑的摩多自己退出，等它和下载器都退完（最多 120 秒）。Helper 是临时目录里的 moduo-update.exe。
  只认这个目录里的 Moduo.exe、qbittorrent-nox.exe，不结束任何进程。True：没在跑或者都退了。 }
function AskModuoToQuit(Helper, Dir: String): Boolean;
var
  Code: Integer;
  Arg: String;
begin
  Result := True;
  if not FileExists(AddBackslash(Dir) + 'Moduo.exe') then Exit;
  if (Helper = '') or not FileExists(Helper) then
  begin
    Log('没有 moduo-update.exe，不能请摩多退出');
    Exit;
  end;
  { 目录末尾的反斜杠会把后面的引号转义掉（盘符根目录 D:\ 时补一个点） }
  Arg := RemoveBackslashUnlessRoot(Dir);
  if Copy(Arg, Length(Arg), 1) = '\' then Arg := Arg + '.';
  Code := -1;
  if Exec(Helper, 'quit --dir "' + Arg + '"', '', SW_HIDE, ewWaitUntilTerminated, Code) then
    Result := (Code = 0)
  else
    Result := False;
  Log(Format('请摩多退出：%s（%d）', [Dir, Code]));
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  ExtractTemporaryFile('moduo-update.exe');
  if not AskModuoToQuit(ExpandConstant('{tmp}\moduo-update.exe'), ExpandConstant('{app}')) then
    Result := '摩多还在运行，没能自动退出。请先退出摩多（托盘图标 → 退出），再重新运行安装程序。';
end;

function InitializeUninstall(): Boolean;
var
  Helper: String;
begin
  // 程序目录里那一份拷到临时目录去跑：卸载要删程序目录里的文件
  Helper := '';
  if FileExists(ExpandConstant('{app}\moduo-update.exe')) then
  begin
    Helper := ExpandConstant('{tmp}\moduo-update.exe');
    if not FileCopy(ExpandConstant('{app}\moduo-update.exe'), Helper, False) then Helper := '';
  end;
  Result := AskModuoToQuit(Helper, ExpandConstant('{app}'));
  if not Result then
    SuppressibleMsgBox('摩多还在运行，没能自动退出。请先退出摩多（托盘图标 → 退出），再卸载。', mbError, MB_OK, IDOK);
end;

{ 自动更新记下来的相对路径能不能删：不能有冒号、..，第一段不能是 dkp、Anime、logs、.update }
function UpdateRelOk(Rel: String): Boolean;
var
  First: String;
  P: Integer;
begin
  Result := False;
  if (Rel = '') or (Pos(':', Rel) > 0) or (Pos('..', Rel) > 0) or (Copy(Rel, 1, 1) = '\') then Exit;
  P := Pos('\', Rel);
  if P > 0 then First := Copy(Rel, 1, P - 1) else First := Rel;
  First := Lowercase(First);
  Result := (First <> 'dkp') and (First <> 'anime') and (First <> 'logs') and (First <> '.update');
end;

{ 删一个文件，再把它上面变空的文件夹删掉（到程序目录为止） }
procedure DeleteWithEmptyParents(App, Rel: String);
var
  Dir: String;
begin
  if not DeleteFile(App + '\' + Rel) then Exit;
  Dir := ExtractFileDir(App + '\' + Rel);
  while (Length(Dir) > Length(App)) and RemoveDir(Dir) do
    Dir := ExtractFileDir(Dir);
end;

{ 自动更新留下的东西（都算程序文件）：.update\added.txt 记着更新新加的文件，.update\applied.txt 记着换下来、还没删的
  <名字>.old；删完记录里的，再删整个 .update。只删记录里、路径合规的，不碰 dkp、Anime、logs。 }
procedure DeleteUpdateLeftovers(App: String);
var
  Lines: TArrayOfString;
  I: Integer;
  Rel: String;
begin
  if LoadStringsFromFile(App + '\.update\added.txt', Lines) then
    for I := 0 to GetArrayLength(Lines) - 1 do
    begin
      Rel := Trim(Lines[I]);
      StringChangeEx(Rel, '/', '\', True);
      if UpdateRelOk(Rel) then DeleteWithEmptyParents(App, Rel);
    end;
  if LoadStringsFromFile(App + '\.update\applied.txt', Lines) then
    for I := 0 to GetArrayLength(Lines) - 1 do
      if Copy(Lines[I], 1, 7) = 'swap'#9'1'#9 then
      begin
        Rel := Trim(Copy(Lines[I], 8, Length(Lines[I])));
        StringChangeEx(Rel, '/', '\', True);
        if UpdateRelOk(Rel) then DeleteWithEmptyParents(App, Rel + '.old');
      end;
  if DirExists(App + '\.update') then
  begin
    DelTree(App + '\.update', True, True, True);
    Log('删了自动更新留下的 .update');
  end;
  RemoveDir(App);
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
    DeleteUpdateLeftovers(ExpandConstant('{app}'));
end;

{ 没有「准备安装」页，快捷方式页的按钮直接是「安装」 }
procedure CurPageChanged(CurPageID: Integer);
begin
  if CurPageID = wpSelectTasks then
    WizardForm.NextButton.Caption := SetupMessage(msgButtonInstall);
end;
