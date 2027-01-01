import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:zephyron/models/person/identity.dart';
import 'package:zephyron/services/security/ratchet.dart';
import 'package:zephyron/services/native/capsule.dart';
import 'support.dart';

void main() {
  setUpAll(unlock);

  final skip = Capsule.available
      ? false
      : 'Set ZEPHYRON_OQS to a desktop liboqs build to run these';

  test('key, ciphertext and secret sizes match FIPS 203', () {
    final pair = Capsule.pair();
    expect(pair.public, hasLength(Capsule.publics));
    expect(pair.secret, hasLength(Capsule.secrets));
    final sealed = Capsule.seal(pair.public);
    expect(sealed.cipher, hasLength(Capsule.ciphers));
    expect(sealed.secret, hasLength(Capsule.shared));
  }, skip: skip);

  test('both sides reach the same secret, a tampered ciphertext does not', () {
    final pair = Capsule.pair();
    final sealed = Capsule.seal(pair.public);
    expect(Capsule.open(sealed.cipher, pair.secret), sealed.secret);
    final bent = sealed.cipher.sublist(0)..[100] ^= 1;
    expect(Capsule.open(bent, pair.secret), isNot(sealed.secret));
    expect(Capsule.seal(pair.public).secret, isNot(sealed.secret));
  }, skip: skip);

  group('sessions', () {
    late Identity lead;
    late Identity follower;

    setUp(() {
      final pair = [
        Identity.parse('pq lead ${DateTime.now().microsecondsSinceEpoch}'),
        Identity.parse('pq other ${DateTime.now().microsecondsSinceEpoch}'),
      ]..sort((alpha, beta) => alpha.address.compareTo(beta.address));
      lead = pair.first;
      follower = pair.last;
    });

    test('a session is post-quantum when both sides can do it', () async {
      final bundle = await Ratchet.bundle(follower);
      expect((bundle['pq'] as String?)?.length, isNotNull);
      await Ratchet.update(follower.address, bundle);
      await Ratchet.update(lead.address, await Ratchet.bundle(lead));

      final first = await Ratchet.seal(
        lead,
        follower.address,
        utf8.encode('hi'),
      );
      expect((first['h'] as Map)['x3dh']['kem'], isA<String>());
      expect(
        utf8.decode(await Ratchet.open(follower, lead.address, first)),
        'hi',
      );
      expect((await Ratchet.session(lead, follower.address))!.quantum, isTrue);
      expect((await Ratchet.session(follower, lead.address))!.quantum, isTrue);

      final back = await Ratchet.seal(
        follower,
        lead.address,
        utf8.encode('hey'),
      );
      expect(
        utf8.decode(await Ratchet.open(lead, follower.address, back)),
        'hey',
      );
    }, skip: skip);

    test('without a post-quantum key the session stays classical', () async {
      final bundle = Map<String, dynamic>.from(await Ratchet.bundle(follower))
        ..remove('pq');
      await Ratchet.update(follower.address, bundle);
      final first = await Ratchet.seal(
        lead,
        follower.address,
        utf8.encode('hi'),
      );
      expect((first['h'] as Map)['x3dh']['kem'], isNull);
      expect(
        utf8.decode(await Ratchet.open(follower, lead.address, first)),
        'hi',
      );
      expect((await Ratchet.session(lead, follower.address))!.quantum, isFalse);
    });
  });
}
