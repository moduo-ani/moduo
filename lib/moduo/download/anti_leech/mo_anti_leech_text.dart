import 'package:nipaplay/moduo/download/components/mo_component_ui.dart';

/// 反吸血的文案（12.18「反吸血页」）。「PeerBanHelper」只出现在开启确认、从文件导入、「版本」一组和关于页。
/// 「版本」一组和导入对话框里和下载器一样的话在 [MoComponentText]。
abstract final class MoAlText {
  static const title = '反吸血';
  static const lead = '自动封禁只下载、不上传的客户端';
  static const navOff = '未开启';
  static const navUpdate = '有更新';

  // 最上面那一行
  static const off = '没有开启';
  static const offDownloaded = '关着时不封禁任何人';
  static String downloading(int i, int n) => '正在下载，第 $i 项，共 $n 项';
  static const verifying = '正在校验和解压…';
  static const starting = '正在启动…';
  static const applying = '正在应用…';
  static const stopping = '正在停止…';
  static const updating = '正在更新…';
  static String downloadFailed(String host) =>
      host.isEmpty ? '下载失败。多半是网络问题，或者需要代理' : '下载失败：连不上 $host。多半是网络问题，或者需要代理';
  static const verifyFailed = '下载的文件校验没有通过，已删除';
  static const installBlocked = '解压失败：文件写不进去，可能被安全软件拦住了。在安全软件里允许摩多，再点「重试」';
  static String startFailed(String reason) => '启动失败：$reason';
  static String running(String mem) => mem.isEmpty ? '在运行' : '在运行 · 占用内存 $mem';
  static const unreachable = '在运行，但连不上下载器';
  static const waiting = '下载器启动后开始工作';
  static const blockedInTest = '测试配置下不自动启动';
  static String note(String size) => '由开源程序 PeerBanHelper 完成，开启时另外下载，约 $size。运行时常驻内存约 300–550 MB';

  // 启动失败的原因
  static const errFiles = '组件的文件不全，删除后重新下载可以恢复';
  static const errExited = '程序没能运行起来';
  static const errTimeout = '启动后没有响应';
  static const errPort = '端口被别的程序占用';
  static const errLocked = '另一个摩多正在使用它';
  static const errDownloader = '连不上下载器';

  // 键
  static const cancel = MoComponentText.cancel;
  static const retry = MoComponentText.retry;
  static const redownload = '重新下载';
  static const netSettings = MoComponentText.netSettings;
  static const importFile = MoComponentText.importFile;
  static const start = '启动';
  static const delete = '删除';

  // 卡片的其他行
  static const banList = '封禁列表';
  static String banCounts(int now, int total) => '现在封着 $now 个地址 · 累计封过 $total 次';
  static const components = '已下载的组件';
  static String componentsDesc(String pbh, String size) =>
      size.isEmpty ? 'PeerBanHelper $pbh 和 Java 运行时' : 'PeerBanHelper $pbh 和 Java 运行时 · 占用 $size';
  static const alertOk = '知道了';

  // 封禁哪些
  static const gWhat = '封禁哪些';
  static const progressCheat = '谎报进度';
  static const progressCheatDesc = '报的进度和实际下载量对不上';
  static const clientList = '吸血客户端名单';
  static const clientListDesc = '按客户端的名称和 PeerID 识别';
  static const behavior = '吸血客户端的行为特征';
  static const behaviorDesc = '改了名称也能认出来';
  static const multiDial = '同一网段多个地址';
  static const multiDialDesc = '同一网段有多个地址在下同一个种子';
  static const rangeBan = '连带封禁同一网段';
  static const rangeBanDesc = '封了一个地址，同网段的其他地址一起封';
  static const idle = '占着连接不传输';

  // 怎么封
  static const gHow = '怎么封';
  static const banDuration = '最长封禁时长';
  static const banDurationDesc = '有的规则更短，到时间自动解封';
  static String days(int d) => '$d 天';
  static const ignorePrivate = '不检查私有种子';
  static const ignorePrivateDesc = 'PT 站的种子不做反吸血';

  // 需要联网的功能
  static const gNet = '需要联网的功能';
  static const subscription = '订阅封禁名单';
  static const subscriptionOff = '每 4 小时从 bcr.pbh-btn.com 下载一份名单';
  static String subscriptionOn(String ago, int n) => ago.isEmpty ? '$n 个地址' : '$ago更新 · $n 个地址';
  static String subscriptionFailed(String ago) =>
      ago.isEmpty ? '更新失败：连不上 bcr.pbh-btn.com。名单是空的' : '更新失败：连不上 bcr.pbh-btn.com。还在用$ago的名单';
  static const updateNow = '立即更新';
  static const geo = '显示地址的归属地';
  static const geoDesc = '从 github.com 下载 IP 库，45 天更新一次';
  static const btn = 'BTN 情报网络';
  static const btnDesc = '和其他用户交换封禁情报，会上传这里的连接情况';
  static const btnOn = '已开启';
  static const btnSettings = '设置';
  static const netNote = '这三项默认关着，都关着时反吸血不联网。开了任意一项，它每小时还会访问一次 qq.com 和 google.com，'
      '检查网络是否通。联网走设置 → 在线服务里的代理';

  // 版本
  static const gVersion = MoComponentText.gVersion;
  static String versionTitle(String v) => 'PeerBanHelper $v';
  static const upToDate = MoComponentText.upToDate;
  static const checking = MoComponentText.checking;
  static const available = MoComponentText.available;
  static const updatingTo = MoComponentText.updatingTo;
  static const swapping = MoComponentText.swapping;
  static const updateFailed = MoComponentText.updateFailed;
  static const checkFailed = MoComponentText.checkFailed;
  static const checkUpdate = MoComponentText.checkUpdate;
  static const releaseNotes = MoComponentText.releaseNotes;
  static const update = MoComponentText.update;
  static const autoCheck = MoComponentText.autoCheck;
  static const autoCheckDesc = MoComponentText.autoCheckDesc;
  static const versionNote = '和摩多本体的更新分开。更新时反吸血会停一小会儿';
  static String updated(String v) => '反吸血已更新到 $v';

  // 开启前确认
  static const confirmTitle = '开启反吸血';
  static const confirmBody = '反吸血由开源程序 PeerBanHelper 完成。它不随摩多安装，开启前要下载：';
  static String confirmPbh(String v) => 'PeerBanHelper $v';
  static String confirmJre(String v) => 'Java 运行时 ${v.split('.').first}';
  static const confirmFoot = '装好后占用磁盘约 260 MB，运行时常驻内存约 300–550 MB。';
  static const confirmImport = '从本地文件导入…';
  static const confirmOk = '下载并开启';

  // 从本地文件导入
  static const importTitle = MoComponentText.importTitle;
  static const importBody = '选 PeerBanHelper 的 Windows 便携版压缩包（文件名以 Portable.zip 结尾，自带 Java 运行时）。'
      '也可以同时选 PeerBanHelper 和 Java 运行时两个压缩包。';
  static const importFileRow = MoComponentText.importFileRow;
  static const importPick = MoComponentText.importPick;
  static const importNone = MoComponentText.importNone;
  static const importChecking = MoComponentText.importChecking;
  static const importVerified = MoComponentText.importVerified;
  static const importUnverified = MoComponentText.importUnverified;
  static const importOlder = MoComponentText.importOlder;
  static const importNotPbh = '这不是 PeerBanHelper 或 Java 运行时的压缩包';
  static const importMissingJre = '还缺 Java 运行时，把它的压缩包一起选上';
  static const importMissingPbh = '还缺 PeerBanHelper，把它的压缩包一起选上';
  static const importOk = '导入并开启';
  static const importUpdate = MoComponentText.importUpdate;

  // 删除组件
  static const deleteTitle = '删除反吸血组件？';
  static String deleteBody(String size) =>
      '会删掉 PeerBanHelper、Java 运行时和封禁记录${size.isEmpty ? '' : '，约 $size'}。以后再开启要重新下载。';

  // 封禁列表
  static const back = '反吸血';
  static const search = '搜索地址或客户端';
  static const unbanAll = '全部解封';
  static const colAddress = '地址';
  static const colClient = '客户端';
  static const colReason = '原因';
  static const colUnban = '解封';
  static const unban = '解封';
  static const noClient = '没有报名称';
  static const empty = '现在没有封禁任何地址';
  static const noMatch = '没有匹配的地址';
  static const autoUnban = '到时间自动解封';
  static String pager(int page, int pages, int total) => '第 $page 页，共 $pages 页 · $total 个';
  static const prev = '上一页';
  static const next = '下一页';
  static const unbanAllTitle = '全部解封？';
  static String unbanAllBody(int n) => '$n 个地址会马上解封，再吸血时会重新被封。';
  static const subRule = '订阅封禁名单';

  // BTN
  static const btnTitle = 'BTN 情报网络';
  static const btnBody = '开启后，这里的连接情况会上传给 BTN，并从它那里下载别人的封禁情报。账号在 BTN 的网站上用 GitHub 登录后取得。';
  static const btnAppId = 'App ID';
  static const btnSecret = 'App Secret';
  static const btnTerms = '服务条款和隐私政策';
  static const btnEnable = '开启';
  static const btnSave = '保存';
  static const btnOff = '关闭 BTN';

  // 下载页中栏脚
  static const reminderOff = '反吸血没有开启';
  static const reminderFailed = '反吸血启动失败';
  static const reminderEnable = '开启';
  static const reminderView = '查看';
}
