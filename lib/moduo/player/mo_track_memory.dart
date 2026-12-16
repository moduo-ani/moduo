import 'package:nipaplay/player_abstraction/player_abstraction.dart' show Player;

/// 记住手动选的轨道时以 mpv 实际的状态为准。
///
/// mpv 接管播放时（[mpvConfirms]）：
/// - 用户手动选音轨、字幕时只留一个「刚手动选了」的记号（[noteIntent]），不马上记；
/// - 摩多每 300 毫秒看一次 mpv 的 `aid` / `sid`（MoNativeVideo 的轮询），看到真的变了、而且有这一集的记号，才按 mpv
///   自己的 `track-list` 取那条轨道的标题、语言（外挂的取文件名）去记（[takeIntent]、[moMpvTrackList]）；
/// - 恢复、自动选不留记号，mpv 变了也不记；记号过了 [intentWindow] 还没等到 mpv 变就作废：宁可这一次不记，也不记错的；
/// - 只在 mpv 自己的界面里切（不经摩多，摩多的 uosc 菜单和快捷键都经摩多）的也没有记号：摩多的当前轨道跟上，不记。
/// 不是 mpv 接管时（旧播放路径）照旧：摩多自己的状态就是播放器的状态，选了马上记。
abstract final class MoTrackMemory {
  /// 现在是不是 mpv 接管播放：MoNativeVideo 绑定播放状态时接上（[MoNativeVideo.ownsWindow]），测试里可以换。
  static bool Function() mpvConfirmsOf = () => false;
  static bool get mpvConfirms => mpvConfirmsOf();

  /// 手动选了以后等 mpv 确认的最长时间（mpv 换轨道属性是马上的，远程文件慢的是之后的读数据，不影响这个属性）。
  static const Duration intentWindow = Duration(seconds: 4);

  static final Map<String, ({String video, DateTime at})> _intents = {};

  /// 这一集手动选过的（kind → 视频）：打开时的恢复（这一集记住的、同一部番的）来得晚时不再改掉它。WebDAV 上字幕
  /// 自动加载要列目录，恢复排在它后面，开片几秒后才到；用户在这之前已经从菜单选了的，以用户选的为准。
  static final Map<String, String> _manual = {};

  /// 用户手动选了 [kind]（`audio` / `sub`）。
  static void noteIntent(String kind, String? video, {DateTime? now}) {
    if (video == null) return;
    _intents[kind] = (video: video, at: now ?? DateTime.now());
    _manual[kind] = video;
  }

  /// 手动选了、摩多自己马上记了的（外挂字幕）：只记「这一集手动选过」。
  static void noteManual(String kind, String? video) {
    if (video != null) _manual[kind] = video;
  }

  /// 这一集的 [kind] 手动选过没有（恢复时看）。
  static bool pickedManually(String kind, String? video) => video != null && _manual[kind] == video;

  /// mpv 的 [kind] 变了：这一集是不是刚手动选过（最后一次手动选在 [intentWindow] 内）。不取走记号：连着按几下时
  /// mpv 每变一次都按它当时的状态记，最后记下的就是 mpv 最后停在的那条。换了集、过了时间的不算。
  static bool takeIntent(String kind, String? video, {DateTime? now}) {
    final i = _intents[kind];
    if (i == null || video == null) return false;
    if (i.video != video || (now ?? DateTime.now()).difference(i.at) > intentWindow) {
      _intents.remove(kind);
      return false;
    }
    return true;
  }

  /// 摩多已经自己记了（挂外挂字幕）：之前的记号作废，免得挂的过程中 mpv 的 `sid` 先变成 no 被当成「关」记下。
  static void drop(String kind) => _intents.remove(kind);

  static void clear() {
    _intents.clear();
    _manual.clear();
  }
}

/// mpv `track-list` 里的一条。
class MoMpvTrack {
  const MoMpvTrack({
    required this.type,
    required this.id,
    this.title,
    this.lang,
    this.selected = false,
    this.external = false,
    this.externalFilename,
    this.codec,
    this.channels,
  });

  /// `audio` / `sub` / `video`。
  final String type;
  final int id;
  final String? title;
  final String? lang;
  final bool selected;
  final bool external;
  final String? externalFilename;
  final String? codec;

  /// 音轨的声道数（`demux-channel-count`）。
  final int? channels;

  @override
  String toString() => 'MoMpvTrack($type #$id ${title ?? ''} ${lang ?? ''}${selected ? ' 选中' : ''}${external ? ' 外挂' : ''})';
}

/// 读 mpv 的 `track-list`（一条一条按属性读：`track-list/N/type` 这些）。读不到（不是 mpv 内核）返回 null。
Future<List<MoMpvTrack>?> moMpvTrackList(Player player) async {
  Future<String?> get(String name) async {
    final v = (await player.getLiveProperty(name))?.trim();
    if (v == null) return null;
    return v.length >= 2 && v.startsWith('"') && v.endsWith('"') ? v.substring(1, v.length - 1) : v;
  }

  final count = int.tryParse(await get('track-list/count') ?? '');
  if (count == null) return null;
  final out = <MoMpvTrack>[];
  for (var i = 0; i < count; i++) {
    final type = await get('track-list/$i/type');
    final id = int.tryParse(await get('track-list/$i/id') ?? '');
    if (type == null || id == null) continue;
    String? text(String? v) => v == null || v.isEmpty ? null : v;
    bool yes(String? v) => v == 'yes' || v == 'true';
    out.add(MoMpvTrack(
      type: type,
      id: id,
      title: text(await get('track-list/$i/title')),
      lang: text(await get('track-list/$i/lang')),
      selected: yes(await get('track-list/$i/selected')),
      external: yes(await get('track-list/$i/external')),
      externalFilename: text(await get('track-list/$i/external-filename')),
      codec: text(await get('track-list/$i/codec')),
      channels: type == 'audio' ? int.tryParse(await get('track-list/$i/demux-channel-count') ?? '') : null,
    ));
  }
  return out;
}

/// 音轨菜单的一行（MoPlayerActions.moAudioOptions）。
class MoAudioOption {
  const MoAudioOption({
    required this.index,
    this.title,
    this.language,
    this.codec,
    this.channels,
    this.external = false,
    this.active = false,
  });

  final int index;
  final String? title;
  final String? language;
  final String? codec;
  final int? channels;
  final bool external;
  final bool active;
}
