import 'dart:convert';
import 'dart:io';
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
    expect(SpotifyService.scopes, contains('user-read-recently-played'));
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

  test(
    'surfaces Spotify profile status and error without exposing tokens',
    () async {
      const accessToken = 'test-access-token-do-not-display';
      const refreshToken = 'test-refresh-token-do-not-display';
      final now = DateTime.utc(2026, 1, 1);
      final store = _MemorySpotifyTokenStore()
        ..values['spotify_oauth_tokens_v1'] = jsonEncode({
          'access_token': accessToken,
          'refresh_token': refreshToken,
          'expires_at': now
              .add(const Duration(hours: 1))
              .millisecondsSinceEpoch,
        });
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        request.response.statusCode = HttpStatus.forbidden;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({'reason': 'Insufficient client scope: $accessToken'}),
        );
        request.response.close();
      });
      final service = SpotifyService(
        tokenStore: store,
        clientId: 'test-client-id',
        clock: () => now,
        profileEndpoint: Uri(
          scheme: 'http',
          host: '127.0.0.1',
          port: server.port,
          path: '/v1/me',
        ),
      );
      addTearDown(() {
        service.dispose();
        return server.close(force: true);
      });

      await expectLater(
        service.restoreSession(),
        throwsA(
          isA<SpotifyApiException>()
              .having((error) => error.statusCode, 'statusCode', 403)
              .having(
                (error) => error.message,
                'message',
                allOf(
                  contains('HTTP 403'),
                  contains('Insufficient client scope'),
                  isNot(contains(accessToken)),
                  isNot(contains(refreshToken)),
                ),
              ),
        ),
      );
    },
  );

  test(
    'loads devices and treats an empty playback response as no track',
    () async {
      final requests = <HttpRequest>[];
      var playbackRequests = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        requests.add(request);
        if (request.uri.path == '/v1/me/player/devices') {
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'devices': [
                {
                  'id': 'device-1',
                  'name': 'Living Room',
                  'type': 'Speaker',
                  'is_active': true,
                  'is_restricted': false,
                  'volume_percent': 40,
                },
              ],
            }),
          );
        } else if (playbackRequests++ == 0) {
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'is_playing': true,
              'progress_ms': 25000,
              'item': {
                'name': 'Test Track',
                'artists': [
                  {'name': 'EUCA Artist'},
                ],
                'album': {
                  'name': 'Test Album',
                  'images': [
                    {'url': 'https://example.test/cover.jpg'},
                  ],
                },
                'duration_ms': 180000,
              },
              'device': {
                'id': 'device-1',
                'name': 'Living Room',
                'type': 'Speaker',
                'is_active': true,
                'is_restricted': false,
                'volume_percent': 40,
              },
            }),
          );
        } else {
          request.response.statusCode = HttpStatus.noContent;
        }
        await request.response.close();
      });
      final now = DateTime.utc(2026, 1, 1);
      final store = _MemorySpotifyTokenStore()
        ..values['spotify_oauth_tokens_v1'] = jsonEncode({
          'access_token': 'api-access-token',
          'refresh_token': 'api-refresh-token',
          'expires_at': now
              .add(const Duration(hours: 1))
              .millisecondsSinceEpoch,
        });
      final service = SpotifyService(
        tokenStore: store,
        clientId: 'test-client-id',
        clock: () => now,
        apiBaseUri: Uri(
          scheme: 'http',
          host: '127.0.0.1',
          port: server.port,
          path: '/v1/',
        ),
      );
      addTearDown(() {
        service.dispose();
        return server.close(force: true);
      });

      final devices = await service.getDevices();
      final playback = await service.getPlaybackState();
      final emptyPlayback = await service.getPlaybackState();

      expect(devices, hasLength(1));
      expect(devices.single.name, 'Living Room');
      expect(devices.single.isActive, isTrue);
      expect(playback?.isPlaying, isTrue);
      expect(playback?.progressMs, 25000);
      expect(playback?.track?.name, 'Test Track');
      expect(playback?.track?.artists, ['EUCA Artist']);
      expect(playback?.track?.albumName, 'Test Album');
      expect(playback?.track?.artworkUrl, 'https://example.test/cover.jpg');
      expect(playback?.device?.name, 'Living Room');
      expect(emptyPlayback, isNull);
      expect(requests.map((request) => request.uri.path), [
        '/v1/me/player/devices',
        '/v1/me/player',
        '/v1/me/player',
      ]);
      expect(
        requests.every(
          (request) =>
              request.headers.value('authorization') ==
              'Bearer api-access-token',
        ),
        isTrue,
      );
    },
  );

  test('sends Spotify controls to the matching player endpoints', () async {
    final methods = <String>[];
    final uris = <Uri>[];
    final bodies = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      methods.add(request.method);
      uris.add(request.uri);
      bodies.add(await utf8.decoder.bind(request).join());
      request.response.statusCode = HttpStatus.noContent;
      await request.response.close();
    });
    final now = DateTime.utc(2026, 1, 1);
    final store = _MemorySpotifyTokenStore()
      ..values['spotify_oauth_tokens_v1'] = jsonEncode({
        'access_token': 'api-access-token',
        'refresh_token': 'api-refresh-token',
        'expires_at': now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
      });
    final service = SpotifyService(
      tokenStore: store,
      clientId: 'test-client-id',
      clock: () => now,
      apiBaseUri: Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: server.port,
        path: '/v1/',
      ),
    );
    addTearDown(() {
      service.dispose();
      return server.close(force: true);
    });

    await service.transferPlayback('device-1', play: true);
    await service.play(deviceId: 'device-1');
    await service.pause(deviceId: 'device-1');
    await service.skipToNext(deviceId: 'device-1');
    await service.skipToPrevious(deviceId: 'device-1');
    await service.seekTo(42000, deviceId: 'device-1');
    await service.setVolume(73, deviceId: 'device-1');

    expect(methods, ['PUT', 'PUT', 'PUT', 'POST', 'POST', 'PUT', 'PUT']);
    expect(uris.map((uri) => uri.path), [
      '/v1/me/player',
      '/v1/me/player/play',
      '/v1/me/player/pause',
      '/v1/me/player/next',
      '/v1/me/player/previous',
      '/v1/me/player/seek',
      '/v1/me/player/volume',
    ]);
    expect(
      uris
          .skip(1)
          .every((uri) => uri.queryParameters['device_id'] == 'device-1'),
      isTrue,
    );
    expect(uris[5].queryParameters['position_ms'], '42000');
    expect(uris[6].queryParameters['volume_percent'], '73');
    expect(jsonDecode(bodies.first), {
      'device_ids': ['device-1'],
      'play': true,
    });
    expect(bodies.skip(1).every((body) => body.isEmpty), isTrue);
  });

  test(
    'searches, loads queue and history, and starts a track by Spotify URI',
    () async {
      final requests = <({String method, Uri uri, String body})>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        requests.add((method: request.method, uri: request.uri, body: body));
        request.response.headers.contentType = ContentType.json;
        switch (request.uri.path) {
          case '/v1/search':
            request.response.write(
              jsonEncode({
                'tracks': {
                  'items': [
                    {
                      'id': 'track-id',
                      'uri': 'spotify:track:track-id',
                      'name': 'Search Track',
                      'artists': [
                        {'name': 'Track Artist'},
                      ],
                      'album': {
                        'name': 'Track Album',
                        'images': [
                          {'url': 'https://example.test/track.jpg'},
                        ],
                      },
                      'duration_ms': 123000,
                    },
                  ],
                },
                'artists': {
                  'items': [
                    {
                      'id': 'artist-id',
                      'uri': 'spotify:artist:artist-id',
                      'name': 'Search Artist',
                      'images': [
                        {'url': 'https://example.test/artist.jpg'},
                      ],
                    },
                  ],
                },
                'albums': {
                  'items': [
                    {
                      'id': 'album-id',
                      'uri': 'spotify:album:album-id',
                      'name': 'Search Album',
                      'artists': [
                        {'name': 'Album Artist'},
                      ],
                      'images': [
                        {'url': 'https://example.test/album.jpg'},
                      ],
                    },
                  ],
                },
              }),
            );
          case '/v1/me/player/queue':
            request.response.write(
              jsonEncode({
                'currently_playing': {
                  'uri': 'spotify:track:current-id',
                  'name': 'Current Track',
                  'artists': [
                    {'name': 'Current Artist'},
                  ],
                  'album': {'name': 'Current Album'},
                  'duration_ms': 180000,
                },
                'queue': [
                  {
                    'uri': 'spotify:track:queued-id',
                    'name': 'Queued Track',
                    'artists': [
                      {'name': 'Queued Artist'},
                    ],
                    'album': {'name': 'Queue Album'},
                    'duration_ms': 190000,
                  },
                ],
              }),
            );
          case '/v1/me/player/recently-played':
            request.response.write(
              jsonEncode({
                'items': [
                  {
                    'played_at': '2026-01-02T03:04:05.000Z',
                    'track': {
                      'uri': 'spotify:track:recent-id',
                      'name': 'Recently Played',
                      'artists': [
                        {'name': 'Recent Artist'},
                      ],
                      'album': {'name': 'Recent Album'},
                      'duration_ms': 200000,
                    },
                  },
                ],
              }),
            );
          case '/v1/me/player/play':
            request.response.statusCode = HttpStatus.noContent;
          default:
            request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });
      final now = DateTime.utc(2026, 1, 1);
      final store = _MemorySpotifyTokenStore()
        ..values['spotify_oauth_tokens_v1'] = jsonEncode({
          'access_token': 'api-access-token',
          'refresh_token': 'api-refresh-token',
          'expires_at': now
              .add(const Duration(hours: 1))
              .millisecondsSinceEpoch,
        });
      final service = SpotifyService(
        tokenStore: store,
        clientId: 'test-client-id',
        clock: () => now,
        apiBaseUri: Uri(
          scheme: 'http',
          host: '127.0.0.1',
          port: server.port,
          path: '/v1/',
        ),
      );
      addTearDown(() {
        service.dispose();
        return server.close(force: true);
      });

      final search = await service.search('  search term  ');
      final queue = await service.getQueue();
      final recent = await service.getRecentlyPlayed();
      await service.playTrack('spotify:track:track-id', deviceId: 'device-1');

      expect(search.tracks.single.name, 'Search Track');
      expect(search.tracks.single.uri, 'spotify:track:track-id');
      expect(search.tracks.single.artists, ['Track Artist']);
      expect(search.tracks.single.albumName, 'Track Album');
      expect(search.artists.single.name, 'Search Artist');
      expect(search.artists.single.imageUrl, 'https://example.test/artist.jpg');
      expect(search.albums.single.name, 'Search Album');
      expect(search.albums.single.artists, ['Album Artist']);
      expect(search.albums.single.imageUrl, 'https://example.test/album.jpg');
      expect(queue.currentlyPlaying?.name, 'Current Track');
      expect(queue.tracks.single.name, 'Queued Track');
      expect(recent.single.track.name, 'Recently Played');
      expect(recent.single.playedAt, DateTime.utc(2026, 1, 2, 3, 4, 5));
      expect(requests.map((request) => request.uri.path), [
        '/v1/search',
        '/v1/me/player/queue',
        '/v1/me/player/recently-played',
        '/v1/me/player/play',
      ]);
      expect(requests.first.uri.queryParameters, {
        'q': 'search term',
        'type': 'track,artist,album',
        'limit': '10',
      });
      expect(requests.first.method, 'GET');
      expect(requests[1].method, 'GET');
      expect(requests[2].uri.queryParameters['limit'], '20');
      expect(requests.last.method, 'PUT');
      expect(requests.last.uri.queryParameters['device_id'], 'device-1');
      expect(jsonDecode(requests.last.body), {
        'uris': ['spotify:track:track-id'],
      });
      expect(
        requests.every((request) => request.uri.path != '/v1/audio'),
        isTrue,
      );
    },
  );

  test('returns empty queue and history for no-content responses', () async {
    final requests = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests.add(request.uri.path);
      request.response.statusCode = HttpStatus.noContent;
      await request.response.close();
    });
    final now = DateTime.utc(2026, 1, 1);
    final store = _MemorySpotifyTokenStore()
      ..values['spotify_oauth_tokens_v1'] = jsonEncode({
        'access_token': 'api-access-token',
        'refresh_token': 'api-refresh-token',
        'expires_at': now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
      });
    final service = SpotifyService(
      tokenStore: store,
      clientId: 'test-client-id',
      clock: () => now,
      apiBaseUri: Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: server.port,
        path: '/v1/',
      ),
    );
    addTearDown(() {
      service.dispose();
      return server.close(force: true);
    });

    expect((await service.getQueue()).tracks, isEmpty);
    expect(await service.getRecentlyPlayed(), isEmpty);
    expect(await service.search('  '), const SpotifySearchResults.empty());
    expect(requests, ['/v1/me/player/queue', '/v1/me/player/recently-played']);
  });

  test('surfaces permission errors from Spotify feature endpoints', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.statusCode = HttpStatus.forbidden;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'error': {'status': 403, 'message': 'Insufficient client scope'},
        }),
      );
      await request.response.close();
    });
    final now = DateTime.utc(2026, 1, 1);
    final store = _MemorySpotifyTokenStore()
      ..values['spotify_oauth_tokens_v1'] = jsonEncode({
        'access_token': 'api-access-token',
        'refresh_token': 'api-refresh-token',
        'expires_at': now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
      });
    final service = SpotifyService(
      tokenStore: store,
      clientId: 'test-client-id',
      clock: () => now,
      apiBaseUri: Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: server.port,
        path: '/v1/',
      ),
    );
    addTearDown(() {
      service.dispose();
      return server.close(force: true);
    });

    await expectLater(
      service.getRecentlyPlayed(),
      throwsA(
        isA<SpotifyApiException>()
            .having((error) => error.statusCode, 'statusCode', 403)
            .having(
              (error) => error.message,
              'message',
              contains('Insufficient client scope'),
            ),
      ),
    );
  });

  test('refreshes a 401 and surfaces 429 retry information safely', () async {
    const oldAccessToken = 'old-access-secret';
    const oldRefreshToken = 'old-refresh-secret';
    const newAccessToken = 'new-access-secret';
    const newRefreshToken = 'new-refresh-secret';
    final now = DateTime.utc(2026, 1, 1);
    final store = _MemorySpotifyTokenStore()
      ..values['spotify_oauth_tokens_v1'] = jsonEncode({
        'access_token': oldAccessToken,
        'refresh_token': oldRefreshToken,
        'expires_at': now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
      });
    var apiRequests = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (request.uri.path == '/oauth/token') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'access_token': newAccessToken,
            'refresh_token': newRefreshToken,
            'expires_in': 3600,
          }),
        );
      } else {
        apiRequests++;
        if (apiRequests == 1) {
          request.response.statusCode = HttpStatus.unauthorized;
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'error': {'status': 401, 'message': 'expired'},
            }),
          );
        } else {
          request.response.statusCode = HttpStatus.tooManyRequests;
          request.response.headers.set(HttpHeaders.retryAfterHeader, '12');
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'error': {'status': 429, 'message': 'Try again, $newAccessToken'},
            }),
          );
        }
      }
      await request.response.close();
    });
    final baseUri = Uri(scheme: 'http', host: '127.0.0.1', port: server.port);
    final service = SpotifyService(
      tokenStore: store,
      clientId: 'test-client-id',
      clock: () => now,
      apiBaseUri: baseUri.resolve('/v1/'),
      tokenEndpoint: baseUri.resolve('/oauth/token'),
    );
    addTearDown(() {
      service.dispose();
      return server.close(force: true);
    });

    await expectLater(
      service.getDevices(),
      throwsA(
        isA<SpotifyApiException>()
            .having((error) => error.statusCode, 'statusCode', 429)
            .having((error) => error.retryAfterSeconds, 'retryAfterSeconds', 12)
            .having(
              (error) => error.message,
              'message',
              allOf(
                contains('HTTP 429'),
                isNot(contains(oldAccessToken)),
                isNot(contains(oldRefreshToken)),
                isNot(contains(newAccessToken)),
                isNot(contains(newRefreshToken)),
              ),
            ),
      ),
    );

    expect(apiRequests, 2);
    final savedTokens = jsonDecode(
      store.values['spotify_oauth_tokens_v1']!,
    ) as Map<String, dynamic>;
    expect(savedTokens['access_token'], newAccessToken);
    expect(savedTokens['refresh_token'], newRefreshToken);
  });
}
