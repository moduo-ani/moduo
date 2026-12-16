; 摩多安装包的简体中文语言文件（照 Inno Setup 6.7.4 的 Default.isl 逐条译写；Inno 官方不带简体中文）。
; 文案照摩多的规矩：短、中性，不解释原理。条目名和%1、[name]这类占位不能改。

[LangOptions]
LanguageName=简体中文
LanguageID=$0804
LanguageCodePage=0

[Messages]

SetupAppTitle=安装
SetupWindowTitle=安装%1
UninstallAppTitle=卸载
UninstallAppFullTitle=卸载%1

InformationTitle=提示
ConfirmTitle=确认
ErrorTitle=出错

SetupLdrStartupMessage=将安装%1。继续吗？
LdrCannotCreateTemp=无法创建临时文件，安装已停止
LdrCannotExecTemp=无法运行临时目录里的文件，安装已停止
HelpTextNote=

LastErrorMessage=%1。%n%n错误 %2：%3
SetupFileMissing=安装目录里缺少文件%1。请重新获取安装程序。
SetupFileCorrupt=安装文件已损坏。请重新获取安装程序。
SetupFileCorruptOrWrongVer=安装文件已损坏，或与这个版本的安装程序不配。请重新获取安装程序。
InvalidParameter=命令行参数无效：%n%n%1
SetupAlreadyRunning=安装程序已经在运行。
WindowsVersionNotSupported=这个程序不支持当前的 Windows 版本。
WindowsServicePackRequired=这个程序需要%1 Service Pack %2 或更高版本。
NotOnThisPlatform=这个程序不能在%1上运行。
OnlyOnThisPlatform=这个程序只能在%1上运行。
OnlyOnTheseArchitectures=这个程序只能装在以下处理器架构的 Windows 上：%n%n%1
WinVersionTooLowError=这个程序需要%1 %2 或更高版本。
WinVersionTooHighError=这个程序不能装在%1 %2 或更高版本上。
AdminPrivilegesRequired=安装这个程序需要以管理员身份登录。
PowerUserPrivilegesRequired=安装这个程序需要以管理员或 Power Users 组成员的身份登录。
SetupAppRunningError=%1正在运行。%n%n请先关闭它，再点「确定」继续；点「取消」退出安装。
UninstallAppRunningError=%1正在运行。%n%n请先关闭它，再点「确定」继续；点「取消」退出卸载。

PrivilegesRequiredOverrideTitle=选择安装方式
PrivilegesRequiredOverrideInstruction=选择安装方式
PrivilegesRequiredOverrideText1=%1可以为所有用户安装（需要管理员权限），也可以只为你安装。
PrivilegesRequiredOverrideText2=%1可以只为你安装，也可以为所有用户安装（需要管理员权限）。
PrivilegesRequiredOverrideAllUsers=为所有用户安装(&A)
PrivilegesRequiredOverrideAllUsersRecommended=为所有用户安装（推荐）(&A)
PrivilegesRequiredOverrideCurrentUser=只为我安装(&M)
PrivilegesRequiredOverrideCurrentUserRecommended=只为我安装（推荐）(&M)

ErrorCreatingDir=无法创建文件夹「%1」
ErrorTooManyFilesInDir=文件夹「%1」里文件太多，无法再创建文件

ExitSetupTitle=退出安装
ExitSetupMessage=安装还没完成，现在退出就不会安装。%n%n以后可以再运行安装程序。%n%n退出安装吗？

AboutSetupMenuItem=关于安装程序(&A)...
AboutSetupTitle=关于安装程序
AboutSetupMessage=%1 %2%n%3%n%n%1主页：%n%4
AboutSetupNote=
TranslatorNote=

ButtonBack=< 上一步(&B)
ButtonNext=下一步(&N) >
ButtonInstall=安装(&I)
ButtonOK=确定
ButtonCancel=取消
ButtonYes=是(&Y)
ButtonYesToAll=全部是(&A)
ButtonNo=否(&N)
ButtonNoToAll=全部否(&O)
ButtonFinish=完成(&F)
ButtonBrowse=浏览(&B)...
ButtonWizardBrowse=浏览(&R)...
ButtonNewFolder=新建文件夹(&M)

SelectLanguageTitle=选择安装语言
SelectLanguageLabel=选择安装时使用的语言。

ClickNext=点「下一步」继续，点「取消」退出安装。
BeveledLabel=
BrowseDialogTitle=选择文件夹
BrowseDialogLabel=在下面选一个文件夹，然后点「确定」。
NewFolderName=新建文件夹

WelcomeLabel1=安装[name]
WelcomeLabel2=将在这台电脑上安装[name/ver]。

WizardPassword=密码
PasswordLabel1=这个安装程序有密码保护。
PasswordLabel3=请输入密码，然后点「下一步」。密码区分大小写。
PasswordEditLabel=密码(&P)：
IncorrectPassword=密码不对，请重新输入。

WizardLicense=许可协议
LicenseLabel=继续之前请阅读以下内容。
LicenseLabel3=请阅读以下许可协议。接受协议才能继续安装。
LicenseAccepted=我接受协议(&A)
LicenseNotAccepted=我不接受协议(&D)

WizardInfoBefore=说明
InfoBeforeLabel=继续之前请阅读以下内容。
InfoBeforeClickLabel=准备好后点「下一步」。
WizardInfoAfter=说明
InfoAfterLabel=继续之前请阅读以下内容。
InfoAfterClickLabel=准备好后点「下一步」。

WizardUserInfo=用户信息
UserInfoDesc=请填写你的信息。
UserInfoName=用户名(&U)：
UserInfoOrg=组织(&O)：
UserInfoSerial=序列号(&S)：
UserInfoNameRequired=请填写用户名。

WizardSelectDir=选择安装位置
SelectDirDesc=[name]装到哪里？
SelectDirLabel3=[name]会装到下面的文件夹。下载的番剧默认也存在这里，选一个空间够的盘。
SelectDirBrowseLabel=点「下一步」继续；要换文件夹，点「浏览」。
DiskSpaceGBLabel=至少需要 [gb] GB 磁盘空间
DiskSpaceMBLabel=至少需要 [mb] MB 磁盘空间
CannotInstallToNetworkDrive=不能装在网络驱动器上。
CannotInstallToUNCPath=不能装在 UNC 路径上。
InvalidPath=请填写带盘符的完整路径，例如：%n%nC:\APP%n%n或者这样的 UNC 路径：%n%n\\server\share
InvalidDrive=选的驱动器或共享不存在，或者无法访问，请换一个。
DiskSpaceWarningTitle=空间不够
DiskSpaceWarning=安装至少需要%1 KB 空闲空间，所选驱动器只有 %2 KB。%n%n仍要继续吗？
DirNameTooLong=文件夹名或路径太长。
InvalidDirName=文件夹名无效。
BadDirName32=文件夹名不能包含以下字符：%n%n%1
DirExistsTitle=文件夹已存在
DirExists=文件夹：%n%n%1%n%n已经存在。仍要装在这里吗？
DirDoesntExistTitle=文件夹不存在
DirDoesntExist=文件夹：%n%n%1%n%n不存在。要创建吗？

WizardSelectComponents=选择组件
SelectComponentsDesc=要安装哪些组件？
SelectComponentsLabel2=勾选要安装的组件，去掉不要的。选好后点「下一步」。
FullInstallation=完整安装
CompactInstallation=精简安装
CustomInstallation=自定义安装
NoUninstallWarningTitle=组件已存在
NoUninstallWarning=以下组件已经装在这台电脑上：%n%n%1%n%n取消勾选不会卸载它们。%n%n仍要继续吗？
ComponentSize1=%1 KB
ComponentSize2=%1 MB
ComponentsDiskSpaceGBLabel=当前选择至少需要 [gb] GB 空间。
ComponentsDiskSpaceMBLabel=当前选择至少需要 [mb] MB 空间。

WizardSelectTasks=快捷方式
SelectTasksDesc=
SelectTasksLabel2=

WizardSelectProgramGroup=选择开始菜单文件夹
SelectStartMenuFolderDesc=快捷方式放在哪里？
SelectStartMenuFolderLabel3=快捷方式将放在下面的开始菜单文件夹。
SelectStartMenuFolderBrowseLabel=点「下一步」继续；要换文件夹，点「浏览」。
MustEnterGroupName=请填写文件夹名。
GroupNameTooLong=文件夹名或路径太长。
InvalidGroupName=文件夹名无效。
BadGroupName=文件夹名不能包含以下字符：%n%n%1
NoProgramGroupCheck2=不创建开始菜单文件夹(&D)

WizardReady=准备安装
ReadyLabel1=即将在这台电脑上安装[name]。
ReadyLabel2a=点「安装」开始；要检查或修改设置，点「上一步」。
ReadyLabel2b=点「安装」开始。
ReadyMemoUserInfo=用户信息：
ReadyMemoDir=安装位置：
ReadyMemoType=安装类型：
ReadyMemoComponents=所选组件：
ReadyMemoGroup=开始菜单文件夹：
ReadyMemoTasks=附加选项：

DownloadingLabel2=正在下载文件...
ButtonStopDownload=停止下载(&S)
StopDownload=要停止下载吗？
ErrorDownloadAborted=下载已停止
ErrorDownloadFailed=下载失败：%1 %2
ErrorDownloadSizeFailed=获取大小失败：%1 %2
ErrorProgress=进度无效：%1 / %2
ErrorFileSize=文件大小不对：应为%1，实际 %2

ExtractingLabel=正在解压文件...
ButtonStopExtraction=停止解压(&S)
StopExtraction=要停止解压吗？
ErrorExtractionAborted=解压已停止
ErrorExtractionFailed=解压失败：%1

ArchiveIncorrectPassword=密码不对
ArchiveIsCorrupted=压缩包已损坏
ArchiveUnsupportedFormat=不支持这种压缩格式

WizardPreparing=准备安装
PreparingDesc=正在准备安装[name]。
PreviousInstallNotCompleted=上一个程序的安装或卸载还没完成，需要重启电脑。%n%n重启后请再运行安装程序，完成[name]的安装。
CannotContinue=无法继续安装。请点「取消」退出。
ApplicationsFound=以下程序正在使用要更新的文件，建议让安装程序自动关闭它们。
ApplicationsFound2=以下程序正在使用要更新的文件，建议让安装程序自动关闭它们。安装完成后会尝试重新打开。
CloseApplications=自动关闭这些程序(&A)
DontCloseApplications=不关闭(&D)
ErrorCloseApplications=没能自动关闭所有程序。建议先手动关闭使用这些文件的程序，再继续。
PrepareToInstallNeedsRestart=需要重启电脑。重启后请再运行安装程序，完成[name]的安装。%n%n现在重启吗？

WizardInstalling=正在安装
InstallingLabel=请稍候

FinishedHeadingLabel=安装完成
FinishedLabelNoIcons=[name]已经装好了。%n%nWindows 可能会询问是否允许 qBittorrent 联网。它是摩多的下载器，请选「允许」。
FinishedLabel=[name]已经装好了。%n%nWindows 可能会询问是否允许 qBittorrent 联网。它是摩多的下载器，请选「允许」。
ClickFinish=
FinishedRestartLabel=需要重启电脑才能完成[name]的安装。现在重启吗？
FinishedRestartMessage=需要重启电脑才能完成[name]的安装。%n%n现在重启吗？
ShowReadmeCheck=查看说明文件
YesRadio=现在重启(&Y)
NoRadio=稍后自己重启(&N)
RunEntryExec=运行%1
RunEntryShellExec=查看%1

ChangeDiskTitle=需要下一张磁盘
SelectDiskLabel2=请插入第%1张磁盘，然后点「确定」。%n%n如果这张磁盘上的文件在别的文件夹里，请填写正确的路径或点「浏览」。
PathLabel=路径(&P)：
FileNotInDir2=在「%2」里找不到文件「%1」。请插入正确的磁盘，或换一个文件夹。
SelectDirectoryLabel=请指定下一张磁盘的位置。

SetupAborted=安装没有完成。%n%n请解决问题后再运行安装程序。
AbortRetryIgnoreSelectAction=选择操作
AbortRetryIgnoreRetry=重试(&T)
AbortRetryIgnoreIgnore=忽略错误并继续(&I)
AbortRetryIgnoreCancel=取消安装
RetryCancelSelectAction=选择操作
RetryCancelRetry=重试(&T)
RetryCancelCancel=取消

StatusClosingApplications=正在关闭程序...
StatusCreateDirs=正在创建文件夹...
StatusExtractFiles=正在解压文件...
StatusDownloadFiles=正在下载文件...
StatusCreateIcons=正在创建快捷方式...
StatusCreateIniEntries=正在写入 INI 项...
StatusCreateRegistryEntries=正在写入注册表...
StatusRegisterFiles=正在注册文件...
StatusSavingUninstall=正在保存卸载信息...
StatusRunProgram=正在完成安装...
StatusRestartingApplications=正在重新打开程序...
StatusRollback=正在撤销改动...

ErrorInternal2=内部错误：%1
ErrorFunctionFailedNoCode=%1失败
ErrorFunctionFailed=%1失败，代码 %2
ErrorFunctionFailedWithMessage=%1失败，代码 %2。%n%3
ErrorExecutingProgram=无法运行文件：%n%1

ErrorRegOpenKey=打开注册表项出错：%n%1\%2
ErrorRegCreateKey=创建注册表项出错：%n%1\%2
ErrorRegWriteKey=写入注册表项出错：%n%1\%2

ErrorIniEntry=在文件「%1」里写入 INI 项出错。

FileAbortRetryIgnoreSkipNotRecommended=跳过这个文件（不建议）(&S)
FileAbortRetryIgnoreIgnoreNotRecommended=忽略错误并继续（不建议）(&I)
SourceIsCorrupted=源文件已损坏
SourceDoesntExist=源文件「%1」不存在
SourceVerificationFailed=源文件校验失败：%1
VerificationSignatureDoesntExist=签名文件「%1」不存在
VerificationSignatureInvalid=签名文件「%1」无效
VerificationKeyNotFound=签名文件「%1」用的钥匙不认识
VerificationFileNameIncorrect=文件名不对
VerificationFileTagIncorrect=文件标记不对
VerificationFileSizeIncorrect=文件大小不对
VerificationFileHashIncorrect=文件哈希不对
ExistingFileReadOnly2=现有文件是只读的，无法替换。
ExistingFileReadOnlyRetry=去掉只读属性后重试(&R)
ExistingFileReadOnlyKeepExisting=保留现有文件(&K)
ErrorReadingExistingDest=读取现有文件时出错：
FileExistsSelectAction=选择操作
FileExists2=文件已存在。
FileExistsOverwriteExisting=覆盖现有文件(&O)
FileExistsKeepExisting=保留现有文件(&K)
FileExistsOverwriteOrKeepAll=后面的冲突都这样处理(&D)
ExistingFileNewerSelectAction=选择操作
ExistingFileNewer2=现有文件比要安装的更新。
ExistingFileNewerOverwriteExisting=覆盖现有文件(&O)
ExistingFileNewerKeepExisting=保留现有文件（推荐）(&K)
ExistingFileNewerOverwriteOrKeepAll=后面的冲突都这样处理(&D)
ErrorChangingAttr=修改现有文件的属性时出错：
ErrorCreatingTemp=在安装位置创建文件时出错：
ErrorReadingSource=读取源文件时出错：
ErrorCopying=复制文件时出错：
ErrorDownloading=下载文件时出错：
ErrorExtracting=解压时出错：
ErrorReplacingExistingFile=替换现有文件时出错：
ErrorRestartReplace=重启替换失败：
ErrorRenamingTemp=在安装位置重命名文件时出错：
ErrorRegisterServer=无法注册 DLL/OCX：%1
ErrorRegSvr32Failed=RegSvr32 失败，退出码%1
ErrorRegisterTypeLib=无法注册类型库：%1

UninstallDisplayNameMark=%1（%2）
UninstallDisplayNameMarks=%1（%2，%3）
UninstallDisplayNameMark32Bit=32 位
UninstallDisplayNameMark64Bit=64 位
UninstallDisplayNameMarkAllUsers=所有用户
UninstallDisplayNameMarkCurrentUser=当前用户

ErrorOpeningReadme=打开说明文件时出错。
ErrorRestartingComputer=没能重启电脑，请手动重启。

UninstallNotFound=文件「%1」不存在，无法卸载。
UninstallOpenError=无法打开文件「%1」，无法卸载
UninstallUnsupportedVer=这个版本的卸载程序认不出卸载记录「%1」的格式，无法卸载
UninstallUnknownEntry=卸载记录里有不认识的项（%1）
ConfirmUninstall=卸载%1？下载的番剧不会删。
UninstallOnlyOnWin64=只能在 64 位 Windows 上卸载。
OnlyAdminCanUninstall=只有管理员能卸载。
UninstallStatusLabel=正在卸载%1，请稍候。
UninstalledAll=%1已卸载。下载的番剧还在原来的文件夹里。
UninstalledMost=%1已卸载。%n%n有些内容没能删除，可以手动删除。
UninstalledAndNeedsRestart=需要重启电脑才能完成%1的卸载。%n%n现在重启吗？
UninstallDataCorrupted=文件「%1」已损坏，无法卸载

ConfirmDeleteSharedFileTitle=删除共享文件？
ConfirmDeleteSharedFile2=系统显示以下共享文件已没有程序在用。要删除吗？%n%n如果还有程序在用，删除后它们可能无法正常工作。拿不准就选「否」，留着不会有影响。
SharedFileNameLabel=文件名：
SharedFileLocationLabel=位置：
WizardUninstalling=卸载状态
StatusUninstalling=正在卸载%1...

ShutdownBlockReasonInstallingApp=正在安装%1。
ShutdownBlockReasonUninstallingApp=正在卸载%1。

[CustomMessages]

NameAndVersion=%1 %2
AdditionalIcons=附加快捷方式：
CreateDesktopIcon=在桌面创建快捷方式(&D)
CreateQuickLaunchIcon=创建快速启动快捷方式(&Q)
ProgramOnTheWeb=%1网站
UninstallProgram=卸载%1
LaunchProgram=启动%1
AssocFileExtension=将 %2 文件关联到%1(&A)
AssocingFileExtension=正在将 %2 文件关联到%1...
AutoStartProgramGroupDescription=启动：
AutoStartProgram=开机启动%1
AddonHostProgramNotFound=在所选文件夹里找不到%1。%n%n仍要继续吗？
