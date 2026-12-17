import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nipaplay/services/dandanplay_http_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const api = 'https://api.dandanplay.net';

  test('every dandanplay API request is refused before the network', () async {
    var requests = 0;
    final client = DandanplayHttpClient(
      authorization: () => {'Authorization': 'Bearer account-token'},
      inner: MockClient((_) async {
        requests++;
        return http.Response('{}', 200);
      }),
    );
    for (final path in [
      'comment/123',
      'match',
      'search/anime',
      'bangumi/shin',
      'trending/all/hot/week',
      'favorite',
      'login/renew',
    ]) {
      await expectLater(client.get(Uri.parse('$api/api/v2/$path')),
          throwsA(isA<DandanplayServiceDisabled>()));
    }
    for (final path in ['login', 'register']) {
      await expectLater(client.post(Uri.parse('$api/api/v2/$path'), body: '{}'),
          throwsA(isA<DandanplayServiceDisabled>()));
    }
    expect(requests, 0);
    client.close();
  });

  test('third-party compatible APIs and Bangumi work anonymously', () async {
    final seen = <http.Request>[];
    final client = DandanplayHttpClient(
      authorization: () => {},
      inner: MockClient((request) async {
        seen.add(request);
        return http.Response('{}', 200);
      }),
    );
    for (final url in [
      'https://third-party.example/api/v2/match',
      'https://third-party.example/api/v2/comment/123',
      'https://api.bgm.tv/v0/subjects/1',
      'https://assets.anixplayer.net/poster/example.jpg',
    ]) {
      await client.get(Uri.parse(url));
    }
    expect(seen.length, 4);
    expect(seen.every((r) => !r.headers.containsKey('authorization')), isTrue);
    client.close();
  });

  test('the dandanplay account token never goes to other providers', () async {
    final seen = <http.Request>[];
    final client = DandanplayHttpClient(
      authorization: () => {'Authorization': 'Bearer account-token'},
      inner: MockClient((request) async {
        seen.add(request);
        return http.Response('{}', 200);
      }),
    );
    await client.get(Uri.parse('https://third-party.example/dandanplay/api/v2/comment/123'),
        headers: {'Authorization': 'Bearer account-token'});
    await client.get(Uri.parse('https://unrelated.example/api/v2/comment/123'),
        headers: {'Authorization': 'Bearer account-token'});
    await client.get(Uri.parse('https://api.bgm.tv/v0/me'),
        headers: {'Authorization': 'Bearer bangumi-token'});
    expect(seen[0].headers.containsKey('authorization'), isFalse);
    expect(seen[1].headers.containsKey('authorization'), isFalse);
    expect(seen[2].headers['authorization'], 'Bearer bangumi-token');
    client.close();
  });

  test('Web/image relay URLs cannot bypass the refusal', () async {
    var requests = 0;
    final client = DandanplayHttpClient(
      authorization: () => {},
      inner: MockClient((_) async {
        requests++;
        return http.Response('{}', 200);
      }),
    );
    for (final relay in ['web_proxy', 'image_proxy']) {
      final uri = Uri.parse('http://localhost:8080/api/$relay').replace(
        queryParameters: {'url': '$api/api/v2/comment/123'},
      );
      await expectLater(
          client.get(uri), throwsA(isA<DandanplayServiceDisabled>()));
    }
    expect(requests, 0);
    client.close();
  });

  test('base64 image relay URLs cannot bypass the refusal', () async {
    final client = DandanplayHttpClient(
      authorization: () => {},
      inner: MockClient((_) async => fail('Must not reach the network')),
    );
    final uri = Uri.parse('http://localhost:8080/api/image_proxy').replace(
      queryParameters: {
        'url': base64Url.encode(utf8.encode('$api/api/v2/comment/123')),
      },
    );
    await expectLater(
        client.get(uri), throwsA(isA<DandanplayServiceDisabled>()));
    client.close();
  });

  test('dropping a stale account header for another provider never throws',
      () async {
    final seen = <http.Request>[];
    final client = DandanplayHttpClient(
      authorization: () => {'Authorization': 'Bearer account-token'},
      inner: MockClient((request) async {
        seen.add(request);
        return http.Response('{}', 200);
      }),
    );
    await client.get(
      Uri.parse('https://third-party.example/api/v2/comment/123'),
      headers: {'Authorization': 'Bearer account-token', 'X-Other': 'kept'},
    );
    expect(seen.single.headers.containsKey('authorization'), isFalse);
    expect(seen.single.headers['X-Other'], 'kept');
    client.close();
  });
}
