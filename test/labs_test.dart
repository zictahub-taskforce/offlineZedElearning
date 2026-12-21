import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:school_platform_windows/data/labs.dart';

/// Every local file a page refers to: scripts, styles, images.
Iterable<String> localReferences(String html) sync* {
  final ref = RegExp(
    r'''<(?:script|link|img)\b[^>]*?\b(?:src|href)\s*=\s*["']([^"'#?]+)''',
    caseSensitive: false,
  );
  for (final m in ref.allMatches(html)) {
    final url = m[1]!;
    if (url.startsWith('data:') ||
        url.contains('//') ||
        url.contains('{') ||
        url.contains(r'$')) {
      continue; // remote, or built by the page's script
    }
    yield url;
  }
}

void main() {
  test(
    'website lab links resolve to the installed lab, including encoded filenames',
    () {
      const labs = [
        Lab(
          id: 'photosynthesis',
          subject: 'Biology',
          title: 'Photosynthesis',
          description: '',
          file: 'Rate of Photosynthesis Lab.html',
        ),
      ];
      for (final url in [
        'https://elearningzambia.com/lab-viewer/biology/photosynthesis',
        '/lab-viewer/biology/photosynthesis?from=lesson',
        '/public_html/Rate%20of%20Photosynthesis%20Lab.html',
      ]) {
        expect(LabLibrary.offlineRoute(url, labs), '/lab/0');
      }
      expect(
        LabLibrary.offlineRoute('/lab-viewer/physics/photosynthesis', labs),
        '/labs',
      );
      expect(LabLibrary.offlineRoute('/virtual-labs', labs), '/labs');
      expect(
        LabLibrary.offlineRoute(
          'https://other.example/lab-viewer/biology/photosynthesis',
          labs,
        ),
        isNull,
      );
    },
  );
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('labs_test');
    File(p.join(temp.path, 'labs.json')).writeAsStringSync(
      jsonEncode([
        {
          'id': 'a',
          'subject': 'Physics',
          'title': 'A',
          'description': '',
          'file': 'a lab.html',
        },
        {
          'id': 'gone',
          'subject': 'Physics',
          'title': 'Gone',
          'description': '',
          'file': 'missing.html',
        },
      ]),
    );
    File(p.join(temp.path, 'a lab.html')).writeAsStringSync('<p>hi</p>');
    File(p.join(temp.path, 'vendor.js')).writeAsStringSync('1');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('lists labs whose files exist, and serves them locally', () async {
    final library = await LabLibrary.load(extraRoot: temp.path);
    addTearDown(library.close);
    expect(library.labs.map((l) => l.id), ['a']);

    final page = await library.address(library.labs.single);
    expect(page.host, '127.0.0.1');
    final client = HttpClient();
    addTearDown(client.close);

    Future<HttpClientResponse> get(String path) async =>
        (await client.getUrl(page.replace(path: path))).close();

    final html = await get(page.path);
    expect(html.statusCode, 200);
    expect(html.headers.contentType?.mimeType, 'text/html');
    expect(
      (await get('/vendor.js')).headers.contentType?.mimeType,
      'text/javascript',
    );
    expect((await get('/nothing.js')).statusCode, 404);
    // Nothing outside the labs folder can be read.
    expect((await get('/../labs_test.dart')).statusCode, 404);
    expect((await get('/%2e%2e/%2e%2e/windows/win.ini')).statusCode, 404);
  });

  test('without labs the feature is hidden', () async {
    final library = await LabLibrary.load(extraRoot: p.join(temp.path, 'no'));
    expect(library.isEmpty, isTrue);
  });

  final built = Directory('offline_labs');
  test(
    'every built lab has its local files',
    () async {
      final library = await LabLibrary.load(extraRoot: built.path);
      expect(library.labs.length, greaterThanOrEqualTo(40));
      final missing = <String>[];
      for (final lab in library.labs) {
        final page = File(p.join(built.path, lab.file));
        final html = page.readAsStringSync(encoding: latin1);
        for (final ref in localReferences(html)) {
          final file = File(p.join(page.parent.path, Uri.decodeFull(ref)));
          if (!file.existsSync()) missing.add('${lab.file}: $ref');
        }
        // Libraries that used to come from the internet are now local.
        expect(
          html,
          isNot(contains('src="https://code.jquery.com')),
          reason: lab.file,
        );
        expect(
          html,
          isNot(contains('href="https://cdnjs.cloudflare.com')),
          reason: lab.file,
        );
      }
      expect(missing, isEmpty);
    },
    skip: built.existsSync() ? false : 'run tool/build_labs.py first',
  );
}
