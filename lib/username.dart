import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'fb_auth.dart';
import 'theme.dart';

/// Nama pengguna, tampil di bawah salam di beranda.
final username = ValueNotifier<String>('');

Future<void> saveUsername(String value) async {
  username.value = value.trim();
  final p = await SharedPreferences.getInstance();
  await p.setString('username', username.value);
  registerUser();
}

/// Catat username di Firebase (users/<uid>) agar jumlah pengguna terlihat.
/// Gagal (mis. offline) diabaikan; dicoba lagi saat aplikasi dibuka.
Future<void> registerUser() async {
  if (username.value.isEmpty) return;
  try {
    await fbPath('users'); // login dulu supaya fbUid terisi
    await http
        .put(await fbPath('users/$fbUid'),
            body: jsonEncode({
              'name': username.value,
              't': {'.sv': 'timestamp'},
            }))
        .timeout(const Duration(seconds: 8));
  } catch (_) {}
}

/// Minta username sekali saja (saat pertama dipakai), lalu buka aplikasi.
class UserGate extends StatefulWidget {
  const UserGate({super.key, required this.child});
  final Widget child;
  @override
  State<UserGate> createState() => _UserGateState();
}

class _UserGateState extends State<UserGate> {
  final _text = TextEditingController();
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      username.value = p.getString('username') ?? '';
      registerUser();
      if (mounted) setState(() => _loaded = true);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    if (_text.text.trim().isNotEmpty) saveUsername(_text.text);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const ColoredBox(color: C.bg);
    return ValueListenableBuilder<String>(
      valueListenable: username,
      builder: (context, name, _) {
        if (name.isNotEmpty) return widget.child;
        return Scaffold(
          backgroundColor: C.bg,
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Buat username kamu',
                        style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            color: C.text)),
                    const SizedBox(height: 8),
                    const Text('Username disimpan di server pembuat aplikasi.',
                        style: TextStyle(color: C.muted)),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _text,
                      maxLength: 20,
                      style: const TextStyle(color: C.text, fontSize: 18),
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _submit(),
                      decoration: const InputDecoration(
                          hintText: 'Username',
                          hintStyle: TextStyle(color: C.muted)),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                        onPressed: _submit, child: const Text('Lanjut')),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
