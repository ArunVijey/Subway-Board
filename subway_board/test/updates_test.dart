import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:subwayboard/services/updates.dart';

const _sha = 'c1d1c11b21a9b708f06af387a065a9dd6349288011fb745ab6c7f4b81d92cc58';

Map<String, dynamic> _api({
  String tag = 'v2.9.0',
  String? digest,
  String body = 'A speed release.\n\n## Install\n…',
}) => {
  'tag_name': tag,
  'body': body,
  'assets': [
    {'name': 'SubwayBoard-2.9.0.apk.sha256', 'browser_download_url': 'https://x/sha', 'size': 100},
    {
      'name': 'SubwayBoard-2.9.0.apk',
      'browser_download_url': 'https://github.com/ArunVijey/Subway-Board/releases/download/$tag/SubwayBoard-2.9.0.apk',
      'size': 20475346,
      'digest': ?digest,
    },
  ],
};

void main() {
  test('versions compare by number, not text', () {
    expect(compareVersions('2.10.0', '2.9.3'), greaterThan(0));
    expect(compareVersions('v2.8.0', '2.8.0'), 0);
    expect(compareVersions('2.8.0+17', '2.8.0'), 0);
    expect(compareVersions('2.8', '2.8.1'), lessThan(0));
    expect(compareVersions('3.0.0', '2.99.99'), greaterThan(0));
  });

  test('a release from the API: version, APK, size, first paragraph of notes', () {
    final r = releaseFromApi(_api(digest: 'sha256:$_sha'))!;
    expect(r.version, '2.9.0');
    expect(r.apk.path, endsWith('/SubwayBoard-2.9.0.apk'));
    expect(r.size, 20475346);
    expect(r.sha256, _sha);
    expect(r.notes, 'A speed release.');
  });

  test('without GitHub\'s digest, the checksum comes from the notes', () {
    final r = releaseFromApi(_api(body: 'Notes.\n\nSHA-256: `${_sha.toUpperCase()}`'))!;
    expect(r.sha256, _sha);
  });

  test('a release without an APK is no update', () {
    expect(releaseFromApi({'tag_name': 'v3.0.0', 'assets': <Object>[]}), isNull);
  });

  test('the tag comes from the latest-release redirect', () {
    expect(tagFromLocation('https://github.com/ArunVijey/Subway-Board/releases/tag/v2.9.0'), 'v2.9.0');
    expect(tagFromLocation(null), isNull);
    expect(tagFromLocation('https://github.com/login'), isNull);
  });

  test('the API is asked first', () async {
    final asked = <String>[];
    final c = MockClient((req) async {
      asked.add(req.url.host);
      expect(req.headers['User-Agent'], 'SubwayBoard-app');
      return http.Response.bytes(
        utf8.encode(jsonEncode(_api(digest: 'sha256:$_sha'))),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final r = await latestRelease(c);
    expect(r.version, '2.9.0');
    expect(asked, ['api.github.com']);
  });

  test('when the API refuses (rate limit), the releases page is read instead', () async {
    final c = MockClient((req) async {
      if (req.url.host == 'api.github.com') return http.Response('{"message":"API rate limit exceeded"}', 403);
      if (req.url.path.endsWith('/releases/latest')) {
        return http.Response(
          '',
          302,
          headers: {'location': 'https://github.com/ArunVijey/Subway-Board/releases/tag/v2.9.0'},
        );
      }
      if (req.url.path.endsWith('.apk.sha256')) return http.Response('$_sha  SubwayBoard-2.9.0.apk\n', 200);
      return http.Response('', 404);
    });
    final r = await latestRelease(c);
    expect(r.version, '2.9.0');
    expect(
      r.apk.toString(),
      'https://github.com/ArunVijey/Subway-Board/releases/download/v2.9.0/SubwayBoard-2.9.0.apk',
    );
    expect(r.sha256, _sha);
  });

  test('offline: a clear error, no crash', () async {
    final c = MockClient((req) async => throw const SocketException('no network'));
    await expectLater(latestRelease(c), throwsA(isA<UpdateError>()));
  });

  test('the download lands in its folder, reporting progress to 100%', () async {
    final bytes = List<int>.generate(300000, (i) => i % 251);
    final c = MockClient.streaming((req, _) async {
      return http.StreamedResponse(
        Stream.fromIterable([bytes.sublist(0, 100000), bytes.sublist(100000)]),
        200,
        contentLength: bytes.length,
      );
    });
    final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}subwayboard-update-test');
    final seen = <double>[];
    final r = Release(version: '2.9.0', apk: Uri.parse('https://x/SubwayBoard-2.9.0.apk'));
    final f = await downloadRelease(c, r, dir, onProgress: seen.add);
    expect(f.lengthSync(), bytes.length);
    expect(f.path, endsWith('SubwayBoard-2.9.0.apk'));
    expect(seen.last, 1.0);
    dir.deleteSync(recursive: true);
  });

  test('a failed download says so', () async {
    final c = MockClient((req) async => http.Response('', 404));
    final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}subwayboard-update-test2');
    await expectLater(
      downloadRelease(c, Release(version: '2.9.0', apk: Uri.parse('https://x/a.apk')), dir),
      throwsA(isA<UpdateError>()),
    );
    dir.deleteSync(recursive: true);
  });

  test('a download that stops sending fails as stalled and leaves no partial file', () async {
    final c = MockClient.streaming((req, _) async {
      final ctl = StreamController<List<int>>();
      ctl.add(List<int>.filled(1000, 7)); // then nothing more, ever
      return http.StreamedResponse(ctl.stream, 200, contentLength: 300000);
    });
    final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}subwayboard-update-test3');
    final seen = <double>[];
    await expectLater(
      downloadRelease(
        c,
        Release(version: '2.9.0', apk: Uri.parse('https://x/a.apk')),
        dir,
        onProgress: seen.add,
        idle: const Duration(milliseconds: 200),
      ),
      throwsA(isA<UpdateError>().having((e) => e.message, 'message', 'download stalled')),
    );
    expect(seen, isNotEmpty, reason: 'it had started');
    expect(dir.listSync(), isEmpty, reason: 'the partial file is gone');
    dir.deleteSync(recursive: true);
  });
}
