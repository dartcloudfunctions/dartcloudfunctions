import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jose/jose.dart';
import 'package:test/test.dart';
import 'package:dartcloudfunctions_api/modules/suite/google_workload_identity.dart';

void main() {
  final key = JsonWebKey.fromJson({
    ...JsonWebKey.generate('RS256', keyBitLength: 2048).toJson(),
    'kid': 'test-key',
  });
  final public = {
    'kty': 'RSA',
    'kid': 'test-key',
    'alg': 'RS256',
    'use': 'sig',
    'n': key['n'],
    'e': key['e'],
  };
  final now = DateTime.utc(2026, 9, 28);
  const audience = 'https://product.example.invalid';
  const subject = '123456789012345678901';
  const email = 'suite-worker@example-project.iam.gserviceaccount.com';
  Map<String, Object> claims([Map<String, Object> changes = const {}]) => {
    'iss': 'https://accounts.google.com',
    'aud': audience,
    'sub': subject,
    'email': email,
    'email_verified': true,
    'iat': now.millisecondsSinceEpoch ~/ 1000,
    'exp': now.millisecondsSinceEpoch ~/ 1000 + 3600,
    ...changes,
  };
  String sign(
    Map<String, Object> claims, {
    String? header,
    String? value,
    JsonWebKey? signer,
  }) {
    final builder = JsonWebSignatureBuilder()..jsonContent = claims;
    if (header != null) builder.setProtectedHeader(header, value);
    builder.addRecipient(signer ?? key, algorithm: 'RS256');
    return builder.build().toCompactSerialization();
  }

  GoogleWorkloadIdentity verifier({
    http.Client Function()? factory,
    DateTime Function()? clock,
  }) => GoogleWorkloadIdentity(
    audience: audience,
    subject: subject,
    email: email,
    clock: clock ?? () => now,
    clientFactory:
        factory ??
        () => MockClient((r) async {
          expect(
            r.url.toString(),
            'https://www.googleapis.com/oauth2/v3/certs',
          );
          expect(r.followRedirects, isFalse);
          return http.Response(
            jsonEncode({
              'keys': [public],
            }),
            200,
          );
        }),
  );
  test(
    'accepts a real signature only for the exact workload and audience',
    () async {
      final auth = verifier();
      expect(await auth.verify(sign(claims())), isTrue);
      for (final change in <Map<String, Object>>[
        {'aud': 'https://other.example.invalid'},
        {
          'aud': [audience],
        },
        {'sub': '999999999999999999999'},
        {'email': 'attacker@example.com'},
        {'email_verified': false},
        {'iss': 'https://securetoken.google.com/example-project'},
        {'exp': now.millisecondsSinceEpoch ~/ 1000},
        {'iat': now.millisecondsSinceEpoch ~/ 1000 + 60},
        {'exp': now.millisecondsSinceEpoch ~/ 1000 + 7200},
        {'nbf': now.millisecondsSinceEpoch ~/ 1000 + 5},
      ]) {
        expect(
          await auth.verify(sign(claims(change))),
          isFalse,
          reason: change.keys.first,
        );
      }
    },
  );
  test(
    'rejects tampering, unsigned tokens and attacker-selected key URLs',
    () async {
      final auth = verifier();
      final valid = sign(claims());
      final pieces = valid.split('.');
      pieces[1] = base64Url
          .encode(
            utf8.encode(jsonEncode(claims({'sub': '999999999999999999999'}))),
          )
          .replaceAll('=', '');
      expect(await auth.verify(pieces.join('.')), isFalse);
      final unsigned =
          '${base64Url.encode(utf8.encode('{"alg":"none","kid":"test-key"}')).replaceAll('=', '')}.${valid.split('.')[1]}.';
      expect(await auth.verify(unsigned), isFalse);
      expect(
        await auth.verify(
          sign(claims(), header: 'jku', value: 'https://attacker.invalid/keys'),
        ),
        isFalse,
      );
      expect(await auth.verify('x' * 8193), isFalse);
    },
  );
  test(
    'concurrent verification shares one key refresh and unknown keys are throttled',
    () async {
      var calls = 0;
      final auth = verifier(
        factory: () => MockClient((_) async {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return http.Response(
            jsonEncode({
              'keys': [public],
            }),
            200,
          );
        }),
      );
      final token = sign(claims());
      expect(
        await Future.wait(List.generate(12, (_) => auth.verify(token))),
        everyElement(isTrue),
      );
      expect(calls, 1);
      final other = JsonWebKey.fromJson({...key.toJson(), 'kid': 'unknown'});
      expect(await auth.verify(sign(claims(), signer: other)), isFalse);
      expect(calls, 1);
    },
  );
  test(
    'expired verification keys are not used when their refresh fails',
    () async {
      var current = now;
      var status = 200;
      final auth = verifier(
        clock: () => current,
        factory: () => MockClient(
          (_) async => http.Response(
            jsonEncode({
              'keys': [public],
            }),
            status,
          ),
        ),
      );
      final token = sign(claims());
      expect(await auth.verify(token), isTrue);
      current = current.add(const Duration(minutes: 11));
      status = 503;
      await expectLater(
        auth.verify(token),
        throwsA(isA<WorkloadKeysUnavailable>()),
      );
    },
  );
}
