import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart' as hashing;
import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';
import 'package:zephyron/services/security/ratchet.dart';
import 'package:zephyron/services/store/ledger.dart';

class Keeper {
  static final Keeper instance = Keeper._();

  Keeper._();

  static const int limit = 500;
  static const int share = 100;
  static const int largest = 64 * 1024;

  SimplePublicKey? lock;

  int messages = 0;

  bool alerts = true;
  int count = 0;
  final Set<String> seen = {};
  final Map<String, int> senders = {};

  static Future<Directory> folder() async {
    return Directory('${(await getApplicationSupportDirectory()).path}/held');
  }

  static Future<File> file(String address) async {
    return File(
      '${(await folder()).path}/${hashing.sha256.convert(utf8.encode(address)).toString()}.held',
    );
  }

  Future<void> load() async {
    var saved = await Ledger.read('holding');
    if (saved == null) {
      final pair = await X25519().newKeyPair();
      final public = await pair.extractPublicKey();
      saved = {
        'secret': base64.encode(await pair.extractPrivateKeyBytes()),
        'public': base64.encode(public.bytes),
      };
      await Ledger.write('holding', saved);
    }
    lock = SimplePublicKey(
      base64.decode(saved['public'] as String),
      type: KeyPairType.x25519,
    );
  }

  void start() {
    seen.clear();
    senders.clear();
    count = 0;
    messages = 0;
  }

  Future<bool?> hold(String address, Map<String, dynamic> frame) async {
    final key = lock;
    final id = frame['id'];
    final from = frame['from'];
    if (key == null || id is! String || from is! String) return false;
    if (seen.contains(id)) return null;
    final text = jsonEncode(frame);
    if (text.length > largest) return false;
    if (count >= limit || (senders[from] ?? 0) >= share) return false;
    final sealed = await seal(key, utf8.encode(text));
    final target = await file(address);
    await target.parent.create(recursive: true);
    await target.writeAsString('$sealed\n', mode: FileMode.append, flush: true);
    seen.add(id);
    senders[from] = (senders[from] ?? 0) + 1;
    count += 1;
    if (frame['kind'] == 'message') messages += 1;
    return true;
  }

  static Future<String> seal(SimplePublicKey key, List<int> clear) async {
    final ephemeral = await X25519().newKeyPair();
    final public = await ephemeral.extractPublicKey();
    final secret = await Ratchet.derive(
      await (await X25519().sharedSecretKey(
        keyPair: ephemeral,
        remotePublicKey: key,
      )).extractBytes(),
      salt: public.bytes,
      data: 'zephyron/held',
    );
    final box = await AesGcm.with256bits().encrypt(
      clear,
      secretKey: SecretKey(secret),
    );
    return jsonEncode({
      'e': base64.encode(public.bytes),
      'n': base64.encode(box.nonce),
      'd': base64.encode([...box.cipherText, ...box.mac.bytes]),
    });
  }

  static Future<List<int>?> open(SimpleKeyPair pair, String sealed) async {
    try {
      final data = jsonDecode(sealed) as Map;
      final ephemeral = SimplePublicKey(
        base64.decode(data['e'] as String),
        type: KeyPairType.x25519,
      );
      final secret = await Ratchet.derive(
        await (await X25519().sharedSecretKey(
          keyPair: pair,
          remotePublicKey: ephemeral,
        )).extractBytes(),
        salt: ephemeral.bytes,
        data: 'zephyron/held',
      );
      final bytes = base64.decode(data['d'] as String);
      return await AesGcm.with256bits().decrypt(
        SecretBox(
          bytes.sublist(0, bytes.length - 16),
          nonce: base64.decode(data['n'] as String),
          mac: Mac(bytes.sublist(bytes.length - 16)),
        ),
        secretKey: SecretKey(secret),
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> release(String address) async {
    final target = await file(address);
    if (!await target.exists()) return const [];
    final saved = await Ledger.read('holding');
    final frames = <Map<String, dynamic>>[];
    if (saved != null) {
      final public = SimplePublicKey(
        base64.decode(saved['public'] as String),
        type: KeyPairType.x25519,
      );
      final pair = SimpleKeyPairData(
        base64.decode(saved['secret'] as String),
        publicKey: public,
        type: KeyPairType.x25519,
      );
      for (final line in await target.readAsLines()) {
        if (line.trim().isEmpty) continue;
        final clear = await open(pair, line);
        if (clear == null) continue;
        try {
          final frame = jsonDecode(utf8.decode(clear));
          if (frame is Map<String, dynamic>) frames.add(frame);
        } catch (_) {}
      }
    }
    await target.delete();
    return frames;
  }

  static Future<void> erase() async {
    final directory = await folder();
    if (await directory.exists()) await directory.delete(recursive: true);
  }
}
