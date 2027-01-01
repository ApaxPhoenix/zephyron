import 'dart:convert';
import 'dart:typed_data';
import 'package:base32/base32.dart';
import 'package:bip39/bip39.dart' as bip39;
import 'package:crypto/crypto.dart';
import 'package:ed25519_edwards/ed25519_edwards.dart' as ed25519;
import 'package:zephyron/services/security/keccak.dart';

class Identity {
  String address;
  String public;
  String private;
  String name;
  DateTime date;

  Identity({
    required this.address,
    required this.public,
    required this.private,
    required this.name,
    required this.date,
  });

  factory Identity.parse(String input, {String name = 'Default'}) {
    var key = ed25519.newKeyFromSeed(
      bip39.validateMnemonic(input.trim())
          ? Uint8List.fromList(
              bip39.mnemonicToSeed(input.trim()).sublist(0, 32),
            )
          : Uint8List.fromList(sha256.convert(utf8.encode(input.trim())).bytes),
    );
    var public = Uint8List.fromList(ed25519.public(key).bytes);

    return Identity(
      address: onion(public),
      public: public
          .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
          .join(),
      private: Uint8List.fromList(
        key.bytes,
      ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(),
      name: name,
      date: DateTime.now(),
    );
  }

  static String onion(List<int> public) => encode(public, Keccak.digest);

  static String legacy(List<int> public) =>
      encode(public, (data) => sha256.convert(data).bytes);

  static String encode(List<int> public, List<int> Function(List<int>) digest) {
    return '${base32.encode(Uint8List.fromList([
      ...public,
      ...digest([...utf8.encode('.onion checksum'), ...public, 3]).sublist(0, 2),
      3,
    ])).toLowerCase()}.onion';
  }

  static Uint8List key(String address) {
    return Uint8List.fromList(
      base32
          .decode(
            address.trim().toLowerCase().replaceAll('.onion', '').toUpperCase(),
          )
          .sublist(0, 32),
    );
  }

  static List<int>? unpack(String address) {
    final text = address.trim().toLowerCase();
    if (!RegExp(r'^[a-z2-7]{56}\.onion$').hasMatch(text)) return null;
    try {
      final bytes = base32.decode(text.substring(0, 56).toUpperCase());
      if (bytes.length != 35 || bytes[34] != 3) return null;
      return bytes.sublist(0, 32);
    } catch (_) {
      return null;
    }
  }

  static bool valid(String address) {
    final public = unpack(address);
    return public != null && onion(public) == address.trim().toLowerCase();
  }

  static String restore(String address) {
    final text = address.trim().toLowerCase();
    final public = unpack(text);
    if (public == null || legacy(public) != text) return address;
    return onion(public);
  }

  factory Identity.fromJson(Map<String, dynamic> fields) {
    return Identity(
      address: fields['address'] as String? ?? '',
      public: fields['public'] as String? ?? '',
      private: fields['private'] as String? ?? '',
      name: fields['name'] as String? ?? '',
      date: fields['date'] != null
          ? DateTime.parse(fields['date'] as String)
          : DateTime.now(),
    );
  }
}
