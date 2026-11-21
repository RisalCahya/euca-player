import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:euca_player/services/spotify_service.dart';

class _MemorySpotifyTokenStore implements SpotifyTokenStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

void main() {
  test('generates the RFC 7636 S256 code challenge', () {
    const verifier = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';

    expect(
      SpotifyService.createCodeChallenge(verifier),
      'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
    );
  });

  test(
    'creates a PKCE verifier within the supported character and length set',
    () {
      final verifier = SpotifyService.createCodeVerifier(random: Random(1));

      expect(verifier.length, inInclusiveRange(43, 128));
      expect(verifier, matches(RegExp(r'^[A-Za-z0-9._~-]+$')));
    },
  );

  test('authorization URL requests the configured redirect and scopes', () {
    final uri = SpotifyService.createAuthorizationUri(
      clientId: 'client-id',
      state: 'csrf-state',
      codeChallenge: 'challenge',
    );

    expect(uri.host, 'accounts.spotify.com');
    expect(uri.path, '/authorize');
    expect(uri.queryParameters['client_id'], 'client-id');
    expect(
      uri.queryParameters['redirect_uri'],
      'http://127.0.0.1:8888/callback',
    );
    expect(uri.queryParameters['response_type'], 'code');
    expect(uri.queryParameters['code_challenge_method'], 'S256');
    expect(uri.queryParameters['code_challenge'], 'challenge');
    expect(uri.queryParameters['state'], 'csrf-state');
    expect(uri.queryParameters['scope']!.split(' '), SpotifyService.scopes);
  });

  test('does not start OAuth without a configured client ID', () async {
    var openedBrowser = false;
    final service = SpotifyService(
      tokenStore: _MemorySpotifyTokenStore(),
      clientId: '',
      openExternal: (_) async {
        openedBrowser = true;
        return true;
      },
    );
    addTearDown(service.dispose);

    await expectLater(
      service.connect(),
      throwsA(isA<SpotifyConfigurationException>()),
    );
    expect(openedBrowser, isFalse);
  });
}
