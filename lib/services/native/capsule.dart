import 'dart:developer' as developer;
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';

typedef Pairing = Int32 Function(Pointer<Uint8>, Pointer<Uint8>);
typedef Paired = int Function(Pointer<Uint8>, Pointer<Uint8>);
typedef Sealing =
    Int32 Function(Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>);
typedef Sealed = int Function(Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>);

class Capsule {
  static const int publics = 1184;
  static const int secrets = 2400;
  static const int ciphers = 1088;
  static const int shared = 32;

  static String? path = Platform.environment['ZEPHYRON_OQS'];

  static DynamicLibrary? ready;
  static bool attempted = false;

  static DynamicLibrary? get library {
    if (attempted) return ready;
    attempted = true;
    try {
      ready = DynamicLibrary.open(
        path ??
            (Platform.isWindows
                ? 'liboqs.dll'
                : Platform.isMacOS || Platform.isIOS
                ? 'liboqs.dylib'
                : 'liboqs.so'),
      );
    } catch (error) {
      developer.log(
        'liboqs is not available here; sessions stay classical',
        name: 'Kem.library',
        level: 800,
        error: error,
      );
    }
    return ready;
  }

  static bool get available => library != null;

  static Uint8List take(Pointer<Uint8> memory, int count) {
    final copy = Uint8List.fromList(memory.asTypedList(count));
    memory.asTypedList(count).fillRange(0, count, 0);
    calloc.free(memory);
    return copy;
  }

  static Pointer<Uint8> copy(Uint8List bytes) {
    final memory = calloc<Uint8>(bytes.length);
    memory.asTypedList(bytes.length).setAll(0, bytes);
    return memory;
  }

  static ({Uint8List public, Uint8List secret}) pair() {
    final public = calloc<Uint8>(publics);
    final secret = calloc<Uint8>(secrets);
    final status = library!.lookupFunction<Pairing, Paired>(
      'OQS_KEM_ml_kem_768_keypair',
    )(public, secret);
    final result = (
      public: take(public, publics),
      secret: take(secret, secrets),
    );
    if (status != 0) throw StateError('ML-KEM key generation failed');
    return result;
  }

  static ({Uint8List cipher, Uint8List secret}) seal(Uint8List public) {
    if (public.length != publics) throw ArgumentError('Wrong ML-KEM key size');
    final key = copy(public);
    final cipher = calloc<Uint8>(ciphers);
    final secret = calloc<Uint8>(shared);
    final status = library!.lookupFunction<Sealing, Sealed>(
      'OQS_KEM_ml_kem_768_encaps',
    )(cipher, secret, key);
    calloc.free(key);
    final result = (
      cipher: take(cipher, ciphers),
      secret: take(secret, shared),
    );
    if (status != 0) throw StateError('ML-KEM encapsulation failed');
    return result;
  }

  static Uint8List open(Uint8List cipher, Uint8List secret) {
    if (cipher.length != ciphers || secret.length != secrets) {
      throw ArgumentError('Wrong ML-KEM sizes');
    }
    final sealed = copy(cipher);
    final key = copy(secret);
    final output = calloc<Uint8>(shared);
    final status = library!.lookupFunction<Sealing, Sealed>(
      'OQS_KEM_ml_kem_768_decaps',
    )(output, sealed, key);
    calloc.free(sealed);
    key.asTypedList(secrets).fillRange(0, secrets, 0);
    calloc.free(key);
    final result = take(output, shared);
    if (status != 0) throw StateError('ML-KEM decapsulation failed');
    return result;
  }
}
