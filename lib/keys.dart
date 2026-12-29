import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:basic_utils/basic_utils.dart'
    show CryptoUtils, X509Utils, Pkcs12Utils, RSAPrivateKey, RSAPublicKey;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'main.dart';
import 'screens.dart';

const _store = FlutterSecureStorage();

String _makeKeystore(String password) {
  final pair = CryptoUtils.generateRSAKeyPair();
  final private = pair.privateKey as RSAPrivateKey;
  final csr = X509Utils.generateRsaCsrPem(
      {'CN': 'PocketBuild'}, private, pair.publicKey as RSAPublicKey);
  final cert = X509Utils.generateSelfSignedCertificate(private, csr, 10000);
  return base64Encode(Pkcs12Utils.generatePkcs12(
      CryptoUtils.encodeRSAPrivateKeyToPem(private), [cert],
      password: password,
      friendlyName: 'upload',
      localKeyId: Uint8List.fromList([1])));
}

class KeyScreen extends StatefulWidget {
  const KeyScreen({super.key});
  @override
  State<KeyScreen> createState() => _KeyState();
}

class _KeyState extends State<KeyScreen> {
  String? key, password, error;
  bool busy = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    key = await _store.read(key: 'ks');
    password = await _store.read(key: 'kspass');
    if (mounted) setState(() => busy = false);
  }

  Future<void> save(String k, String p) async {
    await _store.write(key: 'ks', value: k);
    await _store.write(key: 'kspass', value: p);
    await load();
  }

  Future<void> create() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = Random.secure();
      final pass = base64UrlEncode(List.generate(18, (_) => r.nextInt(256)));
      await save(await Isolate.run(() => _makeKeystore(pass)), pass);
    } catch (e) {
      error = '$e';
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> restore() async {
    final text = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Paste your backup'),
        content: TextField(controller: text, maxLines: 5),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Restore')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final j = jsonDecode(text.text);
      base64Decode(j['keystore']);
      await save(j['keystore'], j['password']);
    } catch (_) {
      if (mounted) setState(() => error = 'That is not a PocketBuild key backup.');
    }
  }

  Future<void> remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete signing key?'),
        content: const Text('Without a backup you cannot update apps signed with it.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await _store.delete(key: 'ks');
    await _store.delete(key: 'kspass');
    await load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Signing key')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          Text(
              'Release builds are signed with this key. It is saved on this device and copied to the GitHub Secrets of each repo you release from. Back it up: uninstalling PocketBuild erases it.',
              style: soft),
          const SizedBox(height: 20),
          if (error != null) Text(error!, style: TextStyle(color: coral)),
          if (busy)
            const Center(child: CircularProgressIndicator())
          else if (key == null) ...[
            FilledButton(onPressed: create, child: const Text('Create key')),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: restore, child: const Text('Restore from backup')),
          ] else ...[
            FilledButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(
                      text: jsonEncode({'keystore': key, 'password': password})));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Copied. Paste into a password manager now.')));
                },
                child: const Text('Copy backup')),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: remove, child: const Text('Delete key')),
          ],
        ]),
      );
}
