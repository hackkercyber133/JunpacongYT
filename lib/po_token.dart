import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:webview_flutter/webview_flutter.dart';
import 'innertube.dart';

/// visitorData + PO token yang saling terikat (dipakai bersama).
class PoCreds {
  final String visitorData;
  final String token;
  const PoCreds(this.visitorData, this.token);
}

/// Membuat "PO token" lewat BotGuard yang dijalankan di WebView
/// tersembunyi, sama seperti cara Auralys / NewPipe.
///
/// Alur: ambil challenge dari YouTube -> jalankan BotGuard di WebView ->
/// kirim hasilnya ke YouTube (GenerateIT) -> dapat integrity token ->
/// minta WebView mencetak PO token untuk visitorData kita.
/// Kalau ada langkah yang gagal, [get] mengembalikan null dan app tetap
/// jalan seperti biasa tanpa PO token.
class PoTokenService {
  static final instance = PoTokenService._();
  PoTokenService._();

  static const _requestKey = 'O43z0dpjhgX20SCx4KAo';
  static const _apiKey = 'AIzaSyDyT5W0Jh49F30Pqqtyfdf7pDLFKLJoAnw'; // kunci publik BotGuard
  static const _base = 'https://www.youtube.com/api/jnn/v1';
  static const _webUa =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  /// Status terakhir (untuk ditampilkan di pesan error).
  String status = 'belum dicoba';

  PoCreds? _creds;
  DateTime _expires = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _failedAt;
  Future<PoCreds>? _inflight;

  final _waiters = <String, Completer<String>>{};
  WebViewController? _wv;

  /// Token siap pakai, atau null kalau gagal / belum bisa dibuat.
  Future<PoCreds?> get() async {
    final now = DateTime.now();
    if (_creds != null && now.isBefore(_expires)) return _creds;
    final f = _failedAt;
    if (f != null && now.difference(f) < const Duration(minutes: 1)) {
      return null;
    }
    try {
      final fut = _inflight ??= _create().whenComplete(() => _inflight = null);
      return await fut.timeout(const Duration(seconds: 30));
    } catch (e) {
      status = 'gagal: $e';
      _failedAt = DateTime.now();
      return null;
    }
  }

  Future<PoCreds> _create() async {
    // 1. visitorData
    final vd = await InnerTube.fetchVisitorData();
    if (vd == null || vd.isEmpty) throw Exception('visitorData kosong');

    // 2. challenge BotGuard
    final createRaw = await _jnn('Create', [_requestKey]);
    final challenge = _parseChallenge(createRaw);
    final script = (challenge[1] is List)
        ? (challenge[1] as List).firstWhere(
            (e) => e is String && e.isNotEmpty,
            orElse: () => null)
        : null;
    final program = challenge[4];
    final globalName = challenge[5];
    if (script == null || program == null || globalName == null) {
      throw Exception('challenge tidak lengkap');
    }

    // 3. WebView
    final wv = await _newWebView();

    // 4. jalankan BotGuard
    final data = jsonEncode({
      'interpreterJavascript': {
        'privateDoNotAccessOrElseSafeScriptWrappedValue': script,
      },
      'globalName': globalName,
      'program': program,
    });
    final bgResponse = await _run(
      wv,
      'bg',
      '(async function(){try{var r=await runBotGuard($data);window.__bg=r;'
          'PoToken.postMessage(JSON.stringify({t:"bg",v:r.botguardResponse}));}'
          'catch(e){PoToken.postMessage(JSON.stringify({t:"err",v:String(e)}));}})();',
    );

    // 5. GenerateIT -> integrity token
    final it = await _jnn('GenerateIT', [_requestKey, bgResponse]);
    if (it is! List || it.isEmpty || it[0] is! String) {
      throw Exception('GenerateIT tidak valid');
    }
    final itBytes = _b64(it[0] as String);
    final ttl = (it.length > 1 && it[1] is num) ? (it[1] as num).toInt() : 21600;

    // 6. buat minter (sekali saja)
    await _run(
      wv,
      'minter',
      '(async function(){try{await createPoTokenMinter(window.__bg.webPoSignalOutput,'
          'new Uint8Array([${itBytes.join(",")}]));'
          'PoToken.postMessage(JSON.stringify({t:"minter",v:"ok"}));}'
          'catch(e){PoToken.postMessage(JSON.stringify({t:"err",v:String(e)}));}})();',
    );

    // 7. cetak PO token untuk visitorData
    final idBytes = utf8.encode(vd);
    final tokRaw = await _run(
      wv,
      'tok',
      '(async function(){try{var u=await obtainPoToken(new Uint8Array([${idBytes.join(",")}]));'
          'PoToken.postMessage(JSON.stringify({t:"tok",v:Array.prototype.join.call(u,",")}));}'
          'catch(e){PoToken.postMessage(JSON.stringify({t:"err",v:String(e)}));}})();',
    );
    final tokBytes = tokRaw.split(',').map(int.parse).toList();
    final token = base64Url.encode(tokBytes);

    final keep = ttl > 1200 ? ttl - 600 : ttl ~/ 2;
    _expires = DateTime.now().add(Duration(seconds: keep));
    _creds = PoCreds(vd, token);
    status = 'ok';
    return _creds!;
  }

  // ── HTTP ke endpoint BotGuard YouTube ─────────────────────
  Future<dynamic> _jnn(String method, List body) async {
    final r = await http
        .post(
          Uri.parse('$_base/$method'),
          headers: {
            'Content-Type': 'application/json+protobuf',
            'Accept': 'application/json',
            'x-goog-api-key': _apiKey,
            'x-user-agent': 'grpc-web-javascript/0.1',
            'User-Agent': _webUa,
            'Origin': 'https://www.youtube.com',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('$method HTTP ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  List _parseChallenge(dynamic raw) {
    if (raw is List && raw.length > 1 && raw[1] is String) {
      final bytes = _b64(raw[1] as String).map((b) => (b + 97) & 0xFF).toList();
      return jsonDecode(utf8.decode(bytes)) as List;
    }
    if (raw is List && raw.isNotEmpty && raw[0] is List) {
      return raw[0] as List;
    }
    throw Exception('format challenge tidak dikenal');
  }

  List<int> _b64(String s) =>
      base64.decode(base64.normalize(s.replaceAll('-', '+').replaceAll('_', '/')));

  // ── WebView ───────────────────────────────────────────────
  Future<WebViewController> _newWebView() async {
    final html = await rootBundle.loadString('assets/po_token.html');
    final loaded = Completer<void>();
    final wv = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(_webUa)
      ..addJavaScriptChannel('PoToken', onMessageReceived: (m) => _onMsg(m.message))
      ..setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
        if (!loaded.isCompleted) loaded.complete();
      }));
    await wv.loadHtmlString(html, baseUrl: 'https://www.youtube.com');
    await loaded.future.timeout(const Duration(seconds: 10));
    _wv = wv; // tahan referensi supaya tidak dibuang
    return wv;
  }

  void _onMsg(String message) {
    try {
      final m = jsonDecode(message) as Map<String, dynamic>;
      final t = m['t'] as String;
      final v = '${m['v']}';
      if (t == 'err') {
        final ws = _waiters.values.toList();
        _waiters.clear();
        for (final c in ws) {
          if (!c.isCompleted) c.completeError(Exception(v));
        }
      } else {
        _waiters.remove(t)?.complete(v);
      }
    } catch (_) {}
  }

  Future<String> _run(WebViewController wv, String type, String js) async {
    final c = Completer<String>();
    _waiters[type] = c;
    await wv.runJavaScript(js);
    return c.future.timeout(const Duration(seconds: 20));
  }
}
