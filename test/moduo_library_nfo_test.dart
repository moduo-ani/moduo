import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_library_nfo.dart';

/// 片库记录第一步「读」：tvshow.nfo 和文件夹名里的 Bangumi 条目号（路线图第 5 项）。
void main() {
  group('文件夹名里的条目号', () {
    test('三种括号、两种连接符，不分大小写', () {
      expect(moBangumiIdInFolderName('药屋少女的呢喃 [bangumi-425998]'), 425998);
      expect(moBangumiIdInFolderName('药屋少女的呢喃 [bangumi=425998]'), 425998);
      expect(moBangumiIdInFolderName('药屋少女的呢喃 {bangumi-425998}'), 425998);
      expect(moBangumiIdInFolderName('药屋少女的呢喃 (Bangumi-425998)'), 425998);
      expect(moBangumiIdInFolderName('[BANGUMI = 425998] 药屋少女的呢喃'), 425998);
    });

    test('整条路径只看最后一段', () {
      expect(moBangumiIdInFolderName(r'D:\Anime\[bangumi-1]\药屋 [bangumi-425998]'), 425998);
      expect(moBangumiIdInFolderName(r'D:\Anime\[bangumi-1]\药屋'), isNull);
      expect(moBangumiIdInFolderName('/dav/番剧/药屋 [bangumi-425998]/'), 425998);
    });

    test('不认的写法', () {
      expect(moBangumiIdInFolderName('药屋 [bangumi-425998)'), isNull, reason: '括号不成对');
      expect(moBangumiIdInFolderName('药屋 [tmdbid-12345]'), isNull);
      expect(moBangumiIdInFolderName('药屋 bangumi-425998'), isNull, reason: '没有括号');
      expect(moBangumiIdInFolderName('药屋 [bangumi-0]'), isNull);
      expect(moBangumiIdInFolderName('药屋 [bangumi-abc]'), isNull);
    });
  });

  group('tvshow.nfo', () {
    test('<bangumiid>（Jellyfin 的 NFO 保存器）', () {
      const nfo = '''<?xml version="1.0" encoding="utf-8" standalone="yes"?>
<tvshow>
  <title>药屋少女的呢喃</title>
  <originaltitle>薬屋のひとりごと</originaltitle>
  <bangumiid>425998</bangumiid>
  <tmdbid>220150</tmdbid>
</tvshow>''';
      final info = moParseTvShowNfo(nfo)!;
      expect(info.bangumiId, 425998);
      expect(info.tmdbId, 220150);
      expect(info.title, '药屋少女的呢喃');
      expect(info.originalTitle, '薬屋のひとりごと');
      expect(info.searchTitles, ['药屋少女的呢喃', '薬屋のひとりごと']);
    });

    test('<uniqueid type="bangumi">（dantalian 等），type 不分大小写', () {
      const nfo = '''<tvshow>
  <title>Frieren</title>
  <uniqueid type="tmdb">209867</uniqueid>
  <uniqueid type="Bangumi" default="true">400602</uniqueid>
</tvshow>''';
      final info = moParseTvShowNfo(nfo)!;
      expect(info.bangumiId, 400602);
      expect(info.tmdbId, 209867);
    });

    test('只有 TMDB 号：没有 Bangumi 号，标题留着拿去识别', () {
      const nfo = '<tvshow><title>葬送的芙莉莲</title><uniqueid type="tmdb" default="true">209867</uniqueid></tvshow>';
      final info = moParseTvShowNfo(nfo)!;
      expect(info.bangumiId, isNull);
      expect(info.tmdbId, 209867);
      expect(info.searchTitles, ['葬送的芙莉莲']);
    });

    test('后面跟一行链接（Kodi 允许）、转义字符、CDATA', () {
      const nfo = '''<tvshow>
  <title><![CDATA[Tom & Jerry]]></title>
  <originaltitle>A &amp; B &#x3042;</originaltitle>
  <bangumiid> 12 </bangumiid>
</tvshow>
https://bgm.tv/subject/12''';
      final info = moParseTvShowNfo(nfo)!;
      expect(info.bangumiId, 12);
      expect(info.title, 'Tom & Jerry');
      expect(info.originalTitle, 'A & B あ');
    });

    test('写坏了的 XML：按标签逐个找', () {
      const nfo = '<tvshow>\n<title>坏掉的 & 文件</title>\n<uniqueid type=\'bangumi\'>777</uniqueid>\n<plot>没有闭合';
      final info = moParseTvShowNfo(nfo)!;
      expect(info.bangumiId, 777);
      expect(info.title, '坏掉的 & 文件');
    });

    test('只认第一层：集里的标题和号不算', () {
      const nfo = '''<tvshow>
  <title>作品名</title>
  <episodedetails><title>第一集</title><bangumiid>999</bangumiid></episodedetails>
</tvshow>''';
      final info = moParseTvShowNfo(nfo)!;
      expect(info.title, '作品名');
      expect(info.bangumiId, isNull);
    });

    test('不是 tvshow 的、空的、什么都没写的：null', () {
      expect(moParseTvShowNfo('<movie><title>x</title><bangumiid>1</bangumiid></movie>'), isNull);
      expect(moParseTvShowNfo(''), isNull);
      expect(moParseTvShowNfo('<tvshow></tvshow>'), isNull);
      expect(moParseTvShowNfo('https://bgm.tv/subject/12'), isNull);
    });

    test('字节：UTF-8 带 BOM、UTF-16 LE / BE 带 BOM；太大的不读', () {
      const nfo = '<tvshow><title>药屋</title><bangumiid>425998</bangumiid></tvshow>';
      expect(moParseTvShowNfoBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(nfo)])!.bangumiId, 425998);
      List<int> utf16(bool little) => [
            ...(little ? [0xFF, 0xFE] : [0xFE, 0xFF]),
            for (final u in nfo.codeUnits) ...(little ? [u & 0xFF, u >> 8] : [u >> 8, u & 0xFF]),
          ];
      expect(moParseTvShowNfoBytes(utf16(true))!.title, '药屋');
      expect(moParseTvShowNfoBytes(utf16(false))!.title, '药屋');
      expect(moParseTvShowNfoBytes(List<int>.filled(moNfoMaxBytes + 1, 0x20)), isNull);
    });
  });
}
