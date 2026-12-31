import 'dart:io';
import 'package:http/http.dart' as http;

/// Perantara lokal untuk video MV: permintaan pemutar diteruskan ke YouTube
/// per potongan kecil (parameter `range`), sama seperti sumber audio.
class MvProxy {
  static const _chunk = 1024 * 1024;
  static final _client = http.Client();
  static final _items = <String, (Uri, Map<String, String>, int)>{};
  static Future<HttpServer>? _server;
  static int _next = 0;

  static Future<Uri> wrap(Uri url, Map<String, String> headers) async {
    final total = int.tryParse(url.queryParameters['clen'] ?? '') ?? 0;
    if (total <= 0) return url; // ukuran tidak diketahui: pakai langsung
    final server = await (_server ??=
        HttpServer.bind(InternetAddress.loopbackIPv4, 0).then((s) {
      s.listen(_handle);
      return s;
    }));
    final key = '${_next++}';
    _items[key] = (url, headers, total);
    return Uri.parse('http://127.0.0.1:${server.port}/$key');
  }

  static Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    var closed = false;
    res.done.then((_) => closed = true, onError: (_) => closed = true);
    try {
      final item =
          _items[req.uri.pathSegments.isEmpty ? '' : req.uri.pathSegments.first];
      if (item == null) {
        res.statusCode = HttpStatus.notFound;
        await res.close();
        return;
      }
      final (url, headers, total) = item;
      final range = req.headers.value(HttpHeaders.rangeHeader);
      final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range ?? '');
      var pos = m == null ? 0 : int.parse(m[1]!);
      var end = int.tryParse(m?[2] ?? '') ?? total - 1;
      if (end >= total) end = total - 1;
      var first = true;
      while (pos <= end && !closed) {
        final stop = pos + _chunk - 1 < end ? pos + _chunk - 1 : end;
        final upstream = http.Request(
            'GET',
            url.replace(queryParameters: {
              ...url.queryParameters,
              'range': '$pos-$stop',
            }))
          ..headers.addAll(headers);
        final r =
            await _client.send(upstream).timeout(const Duration(seconds: 8));
        if (r.statusCode != 200 && r.statusCode != 206) {
          await r.stream.listen(null).cancel();
          if (first) res.statusCode = r.statusCode;
          break;
        }
        if (first) {
          res.statusCode =
              range == null ? HttpStatus.ok : HttpStatus.partialContent;
          res.headers
            ..set(HttpHeaders.contentTypeHeader, 'video/mp4')
            ..set(HttpHeaders.acceptRangesHeader, 'bytes');
          if (range != null) {
            res.headers.set(
                HttpHeaders.contentRangeHeader, 'bytes $pos-$end/$total');
          }
          res.contentLength = end - pos + 1;
          res.bufferOutput = false;
          first = false;
        }
        await res.addStream(r.stream);
        pos = stop + 1;
      }
      await res.close();
    } catch (_) {
      try {
        await res.close();
      } catch (_) {}
    }
  }
}
