// Checking GitHub for a newer release of the app, and fetching it.
//
// Only when the user taps "Check for updates": nothing runs in the
// background. GitHub's API is asked first (it gives the notes, size and
// checksum). It allows 60 calls an hour per network without signing in, so
// when it says no, the public releases page is read instead: its "latest"
// link redirects to the newest tag, and every release carries its APK and a
// .sha256 file under fixed names.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/json.dart';

const kRepo = 'ArunVijey/Subway-Board';
final kReleasesPage = Uri.parse('https://github.com/$kRepo/releases');

/// GitHub asks API callers to name themselves; nothing about the user is sent.
const _headers = {'User-Agent': 'SubwayBoard-app', 'Accept': 'application/vnd.github+json'};

class Release {
  final String version; // "2.8.0"
  final Uri apk;
  final String? sha256; // lowercase hex, when the release gives one
  final int? size; // bytes, when known
  final String notes; // the release's first paragraph, plain text
  const Release({required this.version, required this.apk, this.sha256, this.size, this.notes = ''});
}

class UpdateError implements Exception {
  final String message;
  const UpdateError(this.message);
  @override
  String toString() => 'UpdateError: $message';
}

/// Compares dotted versions numerically ("2.10.0" > "2.9.3"). A leading "v"
/// and anything after "+" or "-" are ignored.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v
      .replaceFirst(RegExp('^[vV]'), '')
      .split(RegExp('[+-]'))
      .first
      .split('.')
      .map((p) => int.tryParse(p) ?? 0)
      .toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0).compareTo(i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

final _hex64 = RegExp('[0-9a-fA-F]{64}');

String _apkName(String version) => 'SubwayBoard-$version.apk';
Uri _apkUrl(String tag, String version) =>
    Uri.parse('https://github.com/$kRepo/releases/download/$tag/${_apkName(version)}');

/// A release from the API's JSON, or null if it has no APK.
Release? releaseFromApi(Map<String, Object?> j) {
  final tag = j.str('tag_name') ?? '';
  final version = tag.replaceFirst(RegExp('^[vV]'), '');
  final assets = j.maps('assets').toList();
  final apk = assets.where((a) => (a.str('name') ?? '').endsWith('.apk')).firstOrNull;
  if (version.isEmpty || apk == null) return null;
  final body = j.str('body') ?? '';
  // The checksum: GitHub's own digest of the file, else the one in the notes.
  final digest = (apk.str('digest') ?? '').replaceFirst('sha256:', '');
  final inNotes = RegExp('SHA-256[^0-9a-fA-F]*([0-9a-fA-F]{64})').firstMatch(body)?[1];
  return Release(
    version: version,
    apk: Uri.parse(apk['browser_download_url']! as String),
    sha256: (_hex64.hasMatch(digest) ? digest : inNotes)?.toLowerCase(),
    size: apk.integer('size'),
    notes: body.split(RegExp(r'\r?\n\s*\r?\n')).first.trim(),
  );
}

/// The tag a "releases/latest" redirect points at ("…/releases/tag/v2.8.0").
String? tagFromLocation(String? location) =>
    location == null ? null : RegExp(r'/releases/tag/([^/?#]+)').firstMatch(location)?[1];

/// The newest release. Throws [UpdateError] when GitHub can't be reached.
Future<Release> latestRelease(http.Client client) async {
  try {
    final res = await client
        .get(Uri.parse('https://api.github.com/repos/$kRepo/releases/latest'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 200) {
      final r = releaseFromApi(jsonDecode(res.body) as Map<String, Object?>);
      if (r != null) return r;
    }
  } on Exception catch (_) {
    // Fall through to the releases page.
  }
  return _latestFromPage(client);
}

Future<Release> _latestFromPage(http.Client client) async {
  try {
    final req = http.Request('GET', Uri.parse('https://github.com/$kRepo/releases/latest'))
      ..followRedirects = false
      ..headers.addAll(_headers);
    final res = await client.send(req).timeout(const Duration(seconds: 15));
    await res.stream.drain<void>();
    final tag = tagFromLocation(res.headers['location']);
    if (tag == null) throw UpdateError('no latest release (HTTP ${res.statusCode})');
    final version = tag.replaceFirst(RegExp('^[vV]'), '');
    final apk = _apkUrl(tag, version);
    String? sha;
    final s = await client.get(Uri.parse('$apk.sha256'), headers: _headers).timeout(const Duration(seconds: 15));
    if (s.statusCode == 200) sha = _hex64.firstMatch(s.body)?[0]?.toLowerCase();
    return Release(version: version, apk: apk, sha256: sha);
  } on UpdateError {
    rethrow;
  } on Exception catch (e) {
    throw UpdateError('$e'); // shown by the update check, which records it
  }
}

/// How long a download may go without a byte before it gives up.
const kDownloadIdle = Duration(seconds: 30);

/// Downloads [r]'s APK into [dir] (emptied first), reporting progress 0-1
/// when the size is known. A download that gets no bytes for [idle] fails
/// with 'download stalled' (a dead network would otherwise hang the bar
/// until the app is closed); a failed one leaves no partial file behind.
Future<File> downloadRelease(
  http.Client client,
  Release r,
  Directory dir, {
  void Function(double)? onProgress,
  Duration idle = kDownloadIdle,
}) async {
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  dir.createSync(recursive: true);
  final file = File('${dir.path}/${_apkName(r.version)}');
  final http.StreamedResponse res;
  try {
    res = await client.send(http.Request('GET', r.apk)..headers.addAll(_headers)).timeout(idle);
  } on TimeoutException catch (_) {
    throw const UpdateError('download stalled');
  }
  if (res.statusCode != 200) {
    await res.stream.drain<void>();
    throw UpdateError('download failed (HTTP ${res.statusCode})');
  }
  final total = res.contentLength ?? r.size;
  final sink = file.openWrite();
  var got = 0;
  var ok = false;
  try {
    await for (final chunk in res.stream.timeout(idle)) {
      sink.add(chunk);
      got += chunk.length;
      if (total != null && total > 0) onProgress?.call(got / total);
    }
    ok = true;
  } on TimeoutException catch (_) {
    throw const UpdateError('download stalled');
  } finally {
    await sink.close();
    if (!ok && file.existsSync()) file.deleteSync();
  }
  return file;
}
