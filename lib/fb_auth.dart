import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'playlist_share.dart';

/// Login anonim Firebase lewat REST (tanpa SDK).
const _apiKey = 'AIzaSyCCvRupYIblQrYGjUsYBSZCjiUn9021Y8w';

String? fbUid;
String? _token;
DateTime _expires = DateTime(0);
Future<void>? _pending;

/// Alamat data playlist, lengkap dengan token login.
Future<Uri> fbUri(String code) => fbPath('playlists/$code');

Future<Uri> fbPath(String path, [String query = '']) async {
  if (_token == null || DateTime.now().isAfter(_expires)) {
    // Satu proses login saja walau dipanggil bersamaan.
    await (_pending ??= _login().whenComplete(() => _pending = null));
  }
  return Uri.parse('$playlistDbUrl/$path.json?auth=$_token$query');
}

Future<void> _login() async {
  final p = await SharedPreferences.getInstance();
  final refresh = p.getString('fb_refresh');
  final res = await (refresh == null
          ? http.post(
              Uri.parse(
                  'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=$_apiKey'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'returnSecureToken': true}))
          : http.post(
              Uri.parse(
                  'https://securetoken.googleapis.com/v1/token?key=$_apiKey'),
              body: {'grant_type': 'refresh_token', 'refresh_token': refresh}))
      .timeout(const Duration(seconds: 8));
  if (res.statusCode != 200) throw 'Login gagal (${res.statusCode}).';
  final j = jsonDecode(res.body) as Map<String, dynamic>;
  _token = (j['idToken'] ?? j['id_token']) as String;
  fbUid = (j['localId'] ?? j['user_id']) as String;
  final seconds = int.parse('${j['expiresIn'] ?? j['expires_in']}');
  _expires = DateTime.now().add(Duration(seconds: seconds - 60));
  await p.setString(
      'fb_refresh', (j['refreshToken'] ?? j['refresh_token']) as String);
}
