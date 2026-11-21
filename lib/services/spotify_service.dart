import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';

const String spotifyClientId = String.fromEnvironment('SPOTIFY_CLIENT_ID');

const _spotifyRedirectUri = 'http://127.0.0.1:8888/callback';
const _spotifyAuthorizationEndpoint = 'https://accounts.spotify.com/authorize';
const _spotifyTokenEndpoint = 'https://accounts.spotify.com/api/token';
const _spotifyProfileEndpoint = 'https://api.spotify.com/v1/me';
const _tokenStorageKey = 'spotify_oauth_tokens_v1';
const _authorizationTimeout = Duration(minutes: 3);
const _requestTimeout = Duration(seconds: 20);
const _refreshSkew = Duration(seconds: 60);
const _spotifyScopes = [
  'user-read-private',
  'user-read-playback-state',
  'user-read-currently-playing',
  'user-read-recently-played',
  'user-modify-playback-state',
];

class SpotifyAccount {
  const SpotifyAccount({
    required this.id,
    required this.displayName,
    required this.isPremium,
  });

  final String id;
  final String displayName;
  final bool isPremium;
}

class SpotifyDevice {
  const SpotifyDevice({
    required this.id,
    required this.name,
    required this.type,
    required this.isActive,
    required this.isRestricted,
    required this.volumePercent,
  });

  factory SpotifyDevice.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final type = json['type'];
    final isActive = json['is_active'];
    final isRestricted = json['is_restricted'];
    final volumePercent = json['volume_percent'];
    if ((id != null && id is! String) ||
        name is! String ||
        type is! String ||
        (isActive != null && isActive is! bool) ||
        (isRestricted != null && isRestricted is! bool) ||
        (volumePercent != null && volumePercent is! int)) {
      throw const FormatException('Spotify returned an invalid device.');
    }
    return SpotifyDevice(
      id: id as String?,
      name: name,
      type: type,
      isActive: isActive == true,
      isRestricted: isRestricted == true,
      volumePercent: volumePercent as int?,
    );
  }

  final String? id;
  final String name;
  final String type;
  final bool isActive;
  final bool isRestricted;
  final int? volumePercent;
}

class SpotifyTrack {
  const SpotifyTrack({
    required this.name,
    required this.artists,
    required this.albumName,
    required this.artworkUrl,
    required this.durationMs,
    this.id,
    this.uri,
  });

  factory SpotifyTrack.fromJson(Map<String, dynamic> json) {
    final name = json['name'];
    final artistsJson = json['artists'];
    final albumJson = json['album'];
    final showJson = json['show'];
    final id = json['id'];
    final uri = json['uri'];
    if (name is! String ||
        (artistsJson != null && artistsJson is! List) ||
        (albumJson != null && albumJson is! Map) ||
        (showJson != null && showJson is! Map) ||
        (id != null && id is! String) ||
        (uri != null && uri is! String)) {
      throw const FormatException('Spotify returned an invalid track.');
    }

    final artists = (artistsJson is List ? artistsJson : const [])
        .whereType<Map>()
        .map((artist) => artist['name'])
        .whereType<String>()
        .toList(growable: false);
    String? albumName;
    String? artworkUrl;
    final collectionJson = albumJson is Map ? albumJson : showJson;
    if (collectionJson is Map) {
      final album = Map<String, dynamic>.from(collectionJson);
      albumName = album['name'] is String ? album['name'] as String : null;
      final images = album['images'];
      if (images is List) {
        for (final image in images.whereType<Map>()) {
          final url = image['url'];
          if (url is String && url.isNotEmpty) {
            artworkUrl = url;
            break;
          }
        }
      }
    }
    final durationMs = json['duration_ms'];
    if (durationMs != null && durationMs is! int) {
      throw const FormatException(
        'Spotify returned an invalid track duration.',
      );
    }
    return SpotifyTrack(
      name: name,
      artists: artists,
      albumName: albumName ?? 'Unknown album',
      artworkUrl: artworkUrl,
      durationMs: durationMs as int? ?? 0,
      id: id as String?,
      uri: uri as String?,
    );
  }

  final String name;
  final List<String> artists;
  final String albumName;
  final String? artworkUrl;
  final int durationMs;
  final String? id;
  final String? uri;
}

class SpotifyArtist {
  const SpotifyArtist({
    required this.name,
    required this.imageUrl,
    this.id,
    this.uri,
  });

  factory SpotifyArtist.fromJson(Map<String, dynamic> json) {
    final name = json['name'];
    final id = json['id'];
    final uri = json['uri'];
    if (name is! String ||
        (id != null && id is! String) ||
        (uri != null && uri is! String)) {
      throw const FormatException('Spotify returned an invalid artist.');
    }
    return SpotifyArtist(
      name: name,
      imageUrl: _firstImageUrl(json['images']),
      id: id as String?,
      uri: uri as String?,
    );
  }

  final String name;
  final String? imageUrl;
  final String? id;
  final String? uri;
}

class SpotifyAlbum {
  const SpotifyAlbum({
    required this.name,
    required this.artists,
    required this.imageUrl,
    this.id,
    this.uri,
  });

  factory SpotifyAlbum.fromJson(Map<String, dynamic> json) {
    final name = json['name'];
    final artistsJson = json['artists'];
    final id = json['id'];
    final uri = json['uri'];
    if (name is! String ||
        (artistsJson != null && artistsJson is! List) ||
        (id != null && id is! String) ||
        (uri != null && uri is! String)) {
      throw const FormatException('Spotify returned an invalid album.');
    }
    final artists = (artistsJson is List ? artistsJson : const [])
        .whereType<Map>()
        .map(
          (artist) =>
              SpotifyArtist.fromJson(Map<String, dynamic>.from(artist)).name,
        )
        .toList(growable: false);
    return SpotifyAlbum(
      name: name,
      artists: artists,
      imageUrl: _firstImageUrl(json['images']),
      id: id as String?,
      uri: uri as String?,
    );
  }

  final String name;
  final List<String> artists;
  final String? imageUrl;
  final String? id;
  final String? uri;
}

class SpotifySearchResults {
  const SpotifySearchResults({
    required this.tracks,
    required this.artists,
    required this.albums,
  });

  const SpotifySearchResults.empty()
    : tracks = const [],
      artists = const [],
      albums = const [];

  factory SpotifySearchResults.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> itemsFor(String key) {
      final collection = json[key];
      if (collection is! Map || collection['items'] is! List) {
        throw FormatException('Spotify returned invalid $key search results.');
      }
      final items = collection['items'] as List;
      if (items.any((item) => item is! Map)) {
        throw FormatException('Spotify returned invalid $key search items.');
      }
      return items
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList(growable: false);
    }

    return SpotifySearchResults(
      tracks: itemsFor('tracks')
          .map(SpotifyTrack.fromJson)
          .toList(growable: false),
      artists: itemsFor('artists')
          .map(SpotifyArtist.fromJson)
          .toList(growable: false),
      albums: itemsFor('albums')
          .map(SpotifyAlbum.fromJson)
          .toList(growable: false),
    );
  }

  final List<SpotifyTrack> tracks;
  final List<SpotifyArtist> artists;
  final List<SpotifyAlbum> albums;
}

class SpotifyQueue {
  const SpotifyQueue({required this.currentlyPlaying, required this.tracks});

  const SpotifyQueue.empty() : currentlyPlaying = null, tracks = const [];

  factory SpotifyQueue.fromJson(Map<String, dynamic> json) {
    final currentlyPlayingJson = json['currently_playing'];
    final queueJson = json['queue'];
    if ((currentlyPlayingJson != null && currentlyPlayingJson is! Map) ||
        queueJson is! List ||
        queueJson.any((item) => item is! Map)) {
      throw const FormatException(
        'Spotify returned an invalid playback queue.',
      );
    }
    return SpotifyQueue(
      currentlyPlaying: currentlyPlayingJson is Map
          ? SpotifyTrack.fromJson(
              Map<String, dynamic>.from(currentlyPlayingJson),
            )
          : null,
      tracks: queueJson
          .map(
            (item) =>
                SpotifyTrack.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .toList(growable: false),
    );
  }

  final SpotifyTrack? currentlyPlaying;
  final List<SpotifyTrack> tracks;
}

class SpotifyRecentlyPlayedTrack {
  const SpotifyRecentlyPlayedTrack({
    required this.track,
    required this.playedAt,
  });

  factory SpotifyRecentlyPlayedTrack.fromJson(Map<String, dynamic> json) {
    final trackJson = json['track'];
    final playedAtJson = json['played_at'];
    if (trackJson is! Map ||
        (playedAtJson != null && playedAtJson is! String)) {
      throw const FormatException(
        'Spotify returned an invalid recently played track.',
      );
    }
    return SpotifyRecentlyPlayedTrack(
      track: SpotifyTrack.fromJson(Map<String, dynamic>.from(trackJson)),
      playedAt: playedAtJson is String ? DateTime.tryParse(playedAtJson) : null,
    );
  }

  final SpotifyTrack track;
  final DateTime? playedAt;
}

String? _firstImageUrl(dynamic imagesJson) {
  if (imagesJson is! List) {
    return null;
  }
  for (final image in imagesJson.whereType<Map>()) {
    final url = image['url'];
    if (url is String && url.isNotEmpty) {
      return url;
    }
  }
  return null;
}

class SpotifyPlaybackState {
  const SpotifyPlaybackState({
    required this.isPlaying,
    required this.progressMs,
    required this.track,
    required this.device,
    required this.fetchedAt,
  });

  factory SpotifyPlaybackState.fromJson(
    Map<String, dynamic> json, {
    required DateTime fetchedAt,
  }) {
    final isPlaying = json['is_playing'];
    final progressMs = json['progress_ms'];
    final item = json['item'];
    final deviceJson = json['device'];
    if ((isPlaying != null && isPlaying is! bool) ||
        (progressMs != null && progressMs is! int) ||
        (item != null && item is! Map) ||
        (deviceJson != null && deviceJson is! Map)) {
      throw const FormatException(
        'Spotify returned an invalid playback state.',
      );
    }
    final track = item is Map
        ? SpotifyTrack.fromJson(Map<String, dynamic>.from(item))
        : null;
    final device = deviceJson is Map
        ? SpotifyDevice.fromJson(Map<String, dynamic>.from(deviceJson))
        : null;
    return SpotifyPlaybackState(
      isPlaying: isPlaying == true,
      progressMs: progressMs as int? ?? 0,
      track: track,
      device: device,
      fetchedAt: fetchedAt,
    );
  }

  final bool isPlaying;
  final int progressMs;
  final SpotifyTrack? track;
  final SpotifyDevice? device;
  final DateTime fetchedAt;
}

sealed class SpotifyServiceException implements Exception {
  const SpotifyServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

final class SpotifyConfigurationException extends SpotifyServiceException {
  const SpotifyConfigurationException(super.message);
}

final class SpotifyAuthorizationException extends SpotifyServiceException {
  const SpotifyAuthorizationException(super.message);
}

final class SpotifyStorageException extends SpotifyServiceException {
  const SpotifyStorageException(super.message);
}

final class SpotifyNetworkException extends SpotifyServiceException {
  const SpotifyNetworkException(super.message);
}

final class SpotifyApiException extends SpotifyServiceException {
  const SpotifyApiException(
    super.message, {
    required this.statusCode,
    this.errorCode,
    this.retryAfterSeconds,
  });

  final int statusCode;
  final String? errorCode;
  final int? retryAfterSeconds;
}

abstract interface class SpotifyTokenStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureSpotifyTokenStore implements SpotifyTokenStore {
  SecureSpotifyTokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class SpotifyService {
  SpotifyService({
    SpotifyTokenStore? tokenStore,
    HttpClient? httpClient,
    Future<bool> Function(Uri uri)? openExternal,
    String clientId = spotifyClientId,
    DateTime Function()? clock,
    Random? random,
    Uri? profileEndpoint,
    Uri? apiBaseUri,
    Uri? tokenEndpoint,
  }) : _tokenStore = tokenStore ?? SecureSpotifyTokenStore(),
       _httpClient = httpClient ?? HttpClient(),
       _ownsHttpClient = httpClient == null,
       _openExternal =
           openExternal ??
           ((uri) => launchUrl(uri, mode: LaunchMode.externalApplication)),
       _clientId = clientId.trim(),
       _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure(),
       _profileEndpoint = profileEndpoint ?? Uri.parse(_spotifyProfileEndpoint),
       _apiBaseUri = apiBaseUri ?? Uri.parse('https://api.spotify.com/v1/'),
       _tokenEndpoint = tokenEndpoint ?? Uri.parse(_spotifyTokenEndpoint);

  final SpotifyTokenStore _tokenStore;
  final HttpClient _httpClient;
  final bool _ownsHttpClient;
  final Future<bool> Function(Uri uri) _openExternal;
  final String _clientId;
  final DateTime Function() _clock;
  final Random _random;
  final Uri _profileEndpoint;
  final Uri _apiBaseUri;
  final Uri _tokenEndpoint;

  bool get isConfigured => _clientId.isNotEmpty;

  static const List<String> scopes = _spotifyScopes;

  static String createCodeVerifier({Random? random}) {
    final secureRandom = random ?? Random.secure();
    final bytes = List<int>.generate(64, (_) => secureRandom.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  static String createCodeChallenge(String verifier) => base64Url
      .encode(sha256.convert(ascii.encode(verifier)).bytes)
      .replaceAll('=', '');

  static Uri createAuthorizationUri({
    required String clientId,
    required String state,
    required String codeChallenge,
  }) => Uri.parse(_spotifyAuthorizationEndpoint).replace(
    queryParameters: {
      'client_id': clientId,
      'response_type': 'code',
      'redirect_uri': _spotifyRedirectUri,
      'code_challenge_method': 'S256',
      'code_challenge': codeChallenge,
      'state': state,
      'scope': scopes.join(' '),
    },
  );

  Future<SpotifyAccount?> restoreSession() async {
    final tokens = await _readTokens();
    if (tokens == null) {
      return null;
    }

    _requireConfigured();
    final accessToken = await _freshAccessToken(tokens);
    return _loadAccount(
      accessToken,
      retryUnauthorized: true,
      sensitiveValues: {tokens.refreshToken},
    );
  }

  Future<SpotifyAccount> connect() async {
    _requireConfigured();

    final verifier = createCodeVerifier(random: _random);
    final challenge = createCodeChallenge(verifier);
    final state = _randomValue();
    final authorizationUri = createAuthorizationUri(
      clientId: _clientId,
      state: state,
      codeChallenge: challenge,
    );
    final server = await _startCallbackServer();
    final callback = Completer<Uri>();
    final subscription = server.listen((request) {
      final isCallback =
          request.method == 'GET' &&
          request.uri.path == '/callback' &&
          request.connectionInfo?.remoteAddress.address == '127.0.0.1';
      request.response.statusCode = isCallback
          ? HttpStatus.ok
          : HttpStatus.notFound;
      request.response.headers.contentType = ContentType.html;
      request.response.write(
        isCallback
            ? '<!doctype html><title>EUCA Player</title>'
                  '<p>Spotify authorization received. Return to EUCA Player '
                  'while sign-in finishes.</p>'
            : '<!doctype html><title>Not found</title>',
      );
      unawaited(request.response.close());
      if (isCallback && !callback.isCompleted) {
        callback.complete(request.uri);
      }
    });

    try {
      final opened = await _openExternal(authorizationUri);
      if (!opened) {
        throw const SpotifyAuthorizationException(
          'Could not open the system browser for Spotify sign-in.',
        );
      }

      late final Uri callbackUri;
      try {
        callbackUri = await callback.future.timeout(_authorizationTimeout);
      } on TimeoutException {
        throw const SpotifyAuthorizationException(
          'Spotify sign-in timed out. Please try connecting again.',
        );
      }

      final callbackState = callbackUri.queryParameters['state'];
      if (callbackState != state) {
        throw const SpotifyAuthorizationException(
          'Spotify sign-in could not be verified. Please try again.',
        );
      }

      final oauthError = callbackUri.queryParameters['error'];
      if (oauthError != null) {
        throw const SpotifyAuthorizationException(
          'Spotify authorization was not granted.',
        );
      }

      final code = callbackUri.queryParameters['code'];
      if (code == null || code.isEmpty) {
        throw const SpotifyAuthorizationException(
          'Spotify did not return an authorization code.',
        );
      }

      final tokenResponse = await _postForm(_tokenEndpoint, {
        'client_id': _clientId,
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': _spotifyRedirectUri,
        'code_verifier': verifier,
      });
      final tokens = _parseTokens(tokenResponse);
      await _writeTokens(tokens);
      return await _loadAccount(
        tokens.accessToken,
        retryUnauthorized: true,
        sensitiveValues: {tokens.refreshToken},
      );
    } on SocketException {
      throw const SpotifyAuthorizationException(
        'Could not listen for the Spotify callback on 127.0.0.1:8888. '
        'Check whether the port is already in use.',
      );
    } on PlatformException {
      throw const SpotifyAuthorizationException(
        'Could not open the system browser for Spotify sign-in.',
      );
    } finally {
      await subscription.cancel();
      await server.close(force: true);
    }
  }

  Future<void> disconnect() async {
    try {
      await _tokenStore.delete(_tokenStorageKey);
    } on PlatformException {
      throw const SpotifyStorageException(
        'Could not remove the saved Spotify session from secure storage.',
      );
    }
  }

  Future<List<SpotifyDevice>> getDevices() async {
    final response = await _sendAuthenticated(
      'GET',
      _apiUri('me/player/devices'),
    );
    if (response.statusCode == HttpStatus.noContent) {
      return const [];
    }
    final payload = _decodeJson(response, 'Could not load Spotify devices.');
    final rawDevices = payload['devices'];
    if (rawDevices is! List) {
      throw SpotifyApiException(
        'Spotify returned an invalid device list (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      return rawDevices
          .whereType<Map>()
          .map(
            (device) =>
                SpotifyDevice.fromJson(Map<String, dynamic>.from(device)),
          )
          .toList(growable: false);
    } on FormatException catch (error) {
      throw SpotifyApiException(
        'Could not read Spotify devices: ${error.message}',
        statusCode: response.statusCode,
      );
    }
  }

  Future<SpotifyPlaybackState?> getPlaybackState() async {
    final response = await _sendAuthenticated('GET', _apiUri('me/player'));
    if (response.statusCode == HttpStatus.noContent) {
      return null;
    }
    final payload = _decodeJson(
      response,
      'Could not load Spotify playback state.',
    );
    try {
      return SpotifyPlaybackState.fromJson(payload, fetchedAt: _clock());
    } on FormatException catch (error) {
      throw SpotifyApiException(
        'Could not read Spotify playback state: ${error.message}',
        statusCode: response.statusCode,
      );
    }
  }

  Future<SpotifySearchResults> search(String query, {int limit = 10}) async {
    if (limit < 1 || limit > 10) {
      throw RangeError.range(limit, 1, 10, 'limit');
    }
    final normalizedQuery = query.trim();
    if (normalizedQuery.isEmpty) {
      return const SpotifySearchResults.empty();
    }
    final response = await _sendAuthenticated(
      'GET',
      _apiUri(
        'search',
        query: {
          'q': normalizedQuery,
          'type': 'track,artist,album',
          'limit': '$limit',
        },
      ),
    );
    final payload = _decodeJson(response, 'Could not search Spotify.');
    try {
      return SpotifySearchResults.fromJson(payload);
    } on FormatException catch (error) {
      throw SpotifyApiException(
        'Could not read Spotify search results: ${error.message}',
        statusCode: response.statusCode,
      );
    }
  }

  Future<SpotifyQueue> getQueue() async {
    final response = await _sendAuthenticated(
      'GET',
      _apiUri('me/player/queue'),
    );
    if (response.statusCode == HttpStatus.noContent) {
      return const SpotifyQueue.empty();
    }
    final payload = _decodeJson(response, 'Could not load the Spotify queue.');
    try {
      return SpotifyQueue.fromJson(payload);
    } on FormatException catch (error) {
      throw SpotifyApiException(
        'Could not read the Spotify queue: ${error.message}',
        statusCode: response.statusCode,
      );
    }
  }

  Future<List<SpotifyRecentlyPlayedTrack>> getRecentlyPlayed({
    int limit = 20,
  }) async {
    if (limit < 1 || limit > 50) {
      throw RangeError.range(limit, 1, 50, 'limit');
    }
    final response = await _sendAuthenticated(
      'GET',
      _apiUri('me/player/recently-played', query: {'limit': '$limit'}),
    );
    if (response.statusCode == HttpStatus.noContent) {
      return const [];
    }
    final payload = _decodeJson(
      response,
      'Could not load recently played Spotify tracks.',
    );
    final itemsJson = payload['items'];
    if (itemsJson is! List || itemsJson.any((item) => item is! Map)) {
      throw SpotifyApiException(
        'Spotify returned an invalid recently played track list.',
        statusCode: response.statusCode,
      );
    }
    try {
      return itemsJson
          .map(
            (item) => SpotifyRecentlyPlayedTrack.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList(growable: false);
    } on FormatException catch (error) {
      throw SpotifyApiException(
        'Could not read recently played Spotify tracks: ${error.message}',
        statusCode: response.statusCode,
      );
    }
  }

  Future<void> transferPlayback(String deviceId, {bool play = false}) async {
    if (deviceId.isEmpty) {
      throw ArgumentError.value(deviceId, 'deviceId', 'Must not be empty.');
    }
    final response = await _sendAuthenticated(
      'PUT',
      _apiUri('me/player'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'device_ids': [deviceId],
        'play': play,
      }),
    );
    _checkCommandResponse(response, 'Could not transfer Spotify playback.');
  }

  Future<void> play({String? deviceId}) async {
    final response = await _sendAuthenticated(
      'PUT',
      _playerActionUri('play', deviceId: deviceId),
    );
    _checkCommandResponse(response, 'Could not start Spotify playback.');
  }

  Future<void> playTrack(String trackUri, {String? deviceId}) async {
    if (!trackUri.startsWith('spotify:track:') ||
        trackUri.substring('spotify:track:'.length).isEmpty) {
      throw ArgumentError.value(
        trackUri,
        'trackUri',
        'Must be a Spotify track URI.',
      );
    }
    final response = await _sendAuthenticated(
      'PUT',
      _playerActionUri('play', deviceId: deviceId),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'uris': [trackUri],
      }),
    );
    _checkCommandResponse(response, 'Could not play the Spotify track.');
  }

  Future<void> pause({String? deviceId}) async {
    final response = await _sendAuthenticated(
      'PUT',
      _playerActionUri('pause', deviceId: deviceId),
    );
    _checkCommandResponse(response, 'Could not pause Spotify playback.');
  }

  Future<void> skipToNext({String? deviceId}) async {
    final response = await _sendAuthenticated(
      'POST',
      _playerActionUri('next', deviceId: deviceId),
    );
    _checkCommandResponse(response, 'Could not skip to the next track.');
  }

  Future<void> skipToPrevious({String? deviceId}) async {
    final response = await _sendAuthenticated(
      'POST',
      _playerActionUri('previous', deviceId: deviceId),
    );
    _checkCommandResponse(response, 'Could not skip to the previous track.');
  }

  Future<void> seekTo(int positionMs, {String? deviceId}) async {
    if (positionMs < 0) {
      throw ArgumentError.value(
        positionMs,
        'positionMs',
        'Must not be negative.',
      );
    }
    final response = await _sendAuthenticated(
      'PUT',
      _playerActionUri(
        'seek',
        deviceId: deviceId,
        query: {'position_ms': '$positionMs'},
      ),
    );
    _checkCommandResponse(response, 'Could not seek Spotify playback.');
  }

  Future<void> setVolume(int volumePercent, {String? deviceId}) async {
    if (volumePercent < 0 || volumePercent > 100) {
      throw RangeError.range(volumePercent, 0, 100, 'volumePercent');
    }
    final response = await _sendAuthenticated(
      'PUT',
      _playerActionUri(
        'volume',
        deviceId: deviceId,
        query: {'volume_percent': '$volumePercent'},
      ),
    );
    _checkCommandResponse(response, 'Could not set Spotify volume.');
  }

  void dispose() {
    if (_ownsHttpClient) {
      _httpClient.close(force: true);
    }
  }

  void _requireConfigured() {
    if (!isConfigured) {
      throw const SpotifyConfigurationException(
        'Spotify is not configured. Start EUCA Player with '
        '--dart-define=SPOTIFY_CLIENT_ID=your_client_id.',
      );
    }
  }

  Uri _apiUri(String path, {Map<String, String> query = const {}}) {
    final baseUri = _apiBaseUri.path.endsWith('/')
        ? _apiBaseUri
        : _apiBaseUri.replace(path: '${_apiBaseUri.path}/');
    final uri = baseUri.resolve(path);
    return query.isEmpty ? uri : uri.replace(queryParameters: query);
  }

  Uri _playerActionUri(
    String action, {
    String? deviceId,
    Map<String, String> query = const {},
  }) {
    final parameters = {...query};
    if (deviceId != null && deviceId.isNotEmpty) {
      parameters['device_id'] = deviceId;
    }
    return _apiUri('me/player/$action', query: parameters);
  }

  Future<_SpotifyHttpResponse> _sendAuthenticated(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
  }) async {
    _requireConfigured();
    final tokens = await _readTokens();
    if (tokens == null) {
      throw const SpotifyAuthorizationException(
        'Spotify is not connected. Connect your account to continue.',
      );
    }

    final accessToken = await _freshAccessToken(tokens);
    Future<_SpotifyHttpResponse> sendWithToken(
      String token,
      String refreshToken,
    ) => _send(
      method,
      uri,
      headers: {...headers, 'Authorization': 'Bearer $token'},
      sensitiveValues: {token, refreshToken},
      body: body,
    );

    var response = await sendWithToken(accessToken, tokens.refreshToken);
    if (response.statusCode == HttpStatus.unauthorized) {
      final currentTokens = await _readTokens();
      if (currentTokens == null) {
        throw const SpotifyAuthorizationException(
          'Spotify authorization expired. Please connect again.',
        );
      }
      final refreshedTokens = await _refreshTokens(currentTokens);
      response = await sendWithToken(
        refreshedTokens.accessToken,
        refreshedTokens.refreshToken,
      );
    }
    return response;
  }

  void _checkCommandResponse(
    _SpotifyHttpResponse response,
    String fallbackMessage,
  ) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }
    _decodeJson(response, fallbackMessage);
  }

  Future<HttpServer> _startCallbackServer() async {
    _requireConfigured();
    try {
      return await HttpServer.bind(InternetAddress.loopbackIPv4, 8888);
    } on SocketException {
      throw const SpotifyAuthorizationException(
        'Could not listen for the Spotify callback on 127.0.0.1:8888. '
        'Check whether the port is already in use.',
      );
    }
  }

  String _randomValue() {
    final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  Future<_SpotifyTokens?> _readTokens() async {
    try {
      final encoded = await _tokenStore.read(_tokenStorageKey);
      if (encoded == null) {
        return null;
      }
      final decoded = jsonDecode(encoded);
      if (decoded is! Map) {
        throw const FormatException('Stored Spotify tokens must be an object.');
      }
      final values = Map<String, dynamic>.from(decoded);
      final accessToken = values['access_token'];
      final refreshToken = values['refresh_token'];
      final expiresAt = values['expires_at'];
      if (accessToken is! String ||
          accessToken.isEmpty ||
          refreshToken is! String ||
          refreshToken.isEmpty ||
          expiresAt is! int) {
        throw const FormatException('Stored Spotify tokens are incomplete.');
      }
      return _SpotifyTokens(
        accessToken: accessToken,
        refreshToken: refreshToken,
        expiresAt: DateTime.fromMillisecondsSinceEpoch(expiresAt),
      );
    } on PlatformException {
      throw const SpotifyStorageException(
        'Could not read the Spotify session from secure storage.',
      );
    } on FormatException {
      throw const SpotifyStorageException(
        'The saved Spotify session is invalid. Disconnect and connect again.',
      );
    }
  }

  Future<void> _writeTokens(_SpotifyTokens tokens) async {
    try {
      await _tokenStore.write(_tokenStorageKey, jsonEncode(tokens.toJson()));
    } on PlatformException {
      throw const SpotifyStorageException(
        'Could not save the Spotify session to secure storage.',
      );
    }
  }

  Future<String> _freshAccessToken(_SpotifyTokens tokens) async {
    if (tokens.expiresAt.isAfter(_clock().add(_refreshSkew))) {
      return tokens.accessToken;
    }
    return (await _refreshTokens(tokens)).accessToken;
  }

  Future<_SpotifyTokens> _refreshTokens(_SpotifyTokens current) async {
    late final _SpotifyHttpResponse response;
    try {
      response = await _postForm(_tokenEndpoint, {
        'client_id': _clientId,
        'grant_type': 'refresh_token',
        'refresh_token': current.refreshToken,
      });
    } on SpotifyApiException catch (error) {
      if (error.errorCode == 'invalid_grant' ||
          error.statusCode == HttpStatus.unauthorized) {
        await disconnect();
        throw const SpotifyAuthorizationException(
          'Spotify authorization expired. Please connect again.',
        );
      }
      rethrow;
    }
    final refreshed = _parseTokens(
      response,
      refreshTokenFallback: current.refreshToken,
    );
    await _writeTokens(refreshed);
    return refreshed;
  }

  Future<SpotifyAccount> _loadAccount(
    String accessToken, {
    required bool retryUnauthorized,
    Set<String> sensitiveValues = const {},
  }) async {
    final response = await _send(
      'GET',
      _profileEndpoint,
      headers: {'Authorization': 'Bearer $accessToken'},
      sensitiveValues: {...sensitiveValues, accessToken},
    );
    if (response.statusCode == HttpStatus.unauthorized && retryUnauthorized) {
      final tokens = await _readTokens();
      if (tokens == null) {
        throw const SpotifyAuthorizationException(
          'Spotify authorization expired. Please connect again.',
        );
      }
      final refreshed = await _refreshTokens(tokens);
      return _loadAccount(
        refreshed.accessToken,
        retryUnauthorized: false,
        sensitiveValues: {refreshed.refreshToken},
      );
    }

    final profile = _decodeJson(
      response,
      'Could not load the Spotify account.',
    );
    final id = profile['id'];
    final displayName = profile['display_name'];
    if (id is! String || id.isEmpty) {
      throw const SpotifyApiException(
        'Spotify returned an invalid account profile.',
        statusCode: HttpStatus.ok,
      );
    }
    return SpotifyAccount(
      id: id,
      displayName: displayName is String && displayName.trim().isNotEmpty
          ? displayName.trim()
          : id,
      isPremium: profile['product'] == 'premium',
    );
  }

  _SpotifyTokens _parseTokens(
    _SpotifyHttpResponse response, {
    String? refreshTokenFallback,
  }) {
    final values = _decodeJson(response, 'Spotify token request failed.');
    final accessToken = values['access_token'];
    final refreshToken = values['refresh_token'] ?? refreshTokenFallback;
    final expiresIn = values['expires_in'];
    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty ||
        expiresIn is! int ||
        expiresIn <= 0) {
      throw const SpotifyAuthorizationException(
        'Spotify returned an incomplete token response. Please connect again.',
      );
    }
    return _SpotifyTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: _clock().add(Duration(seconds: expiresIn)),
    );
  }

  Map<String, dynamic> _decodeJson(
    _SpotifyHttpResponse response,
    String fallbackMessage,
  ) {
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw _apiException(response, fallbackMessage);
      }
      throw SpotifyApiException(
        '$fallbackMessage (HTTP ${response.statusCode}: invalid JSON response)',
        statusCode: response.statusCode,
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _apiException(response, fallbackMessage, decoded: decoded);
    }
    if (decoded is! Map) {
      throw SpotifyApiException(
        '$fallbackMessage (HTTP ${response.statusCode}: unexpected response)',
        statusCode: response.statusCode,
      );
    }
    return Map<String, dynamic>.from(decoded);
  }

  SpotifyApiException _apiException(
    _SpotifyHttpResponse response,
    String fallbackMessage, {
    Object? decoded,
  }) {
    String? errorCode;
    String? message;
    if (decoded is Map) {
      final values = Map<String, dynamic>.from(decoded);
      final error = values['error'];
      if (error is String) {
        errorCode = error;
      } else if (error is Map) {
        final nested = Map<String, dynamic>.from(error);
        final status = nested['status'];
        if (status is int) {
          errorCode = status.toString();
        }
        final nestedMessage = nested['message'];
        if (nestedMessage is String) {
          message = nestedMessage;
        }
      }
      final description = values['error_description'];
      if (description is String) {
        message = description;
      }
    }
    final safeErrorCode = errorCode == null
        ? null
        : _redactSensitive(errorCode, response.sensitiveValues);
    final safeMessage = message == null
        ? null
        : _redactSensitive(message, response.sensitiveValues);
    final codeDetail =
        safeErrorCode == null || safeErrorCode == response.statusCode.toString()
        ? ''
        : ' ($safeErrorCode)';
    final safeBody = _redactSensitive(response.body, response.sensitiveValues);
    final detail = safeMessage != null && safeMessage.trim().isNotEmpty
        ? safeMessage
        : safeBody.isNotEmpty
        ? safeBody
        : fallbackMessage;
    return SpotifyApiException(
      'Spotify API request failed (HTTP ${response.statusCode}$codeDetail): '
      '$detail',
      statusCode: response.statusCode,
      errorCode: safeErrorCode,
      retryAfterSeconds: response.retryAfterSeconds,
    );
  }

  String _redactSensitive(String value, Set<String> sensitiveValues) {
    var redacted = value;
    for (final sensitiveValue in sensitiveValues) {
      if (sensitiveValue.isNotEmpty) {
        redacted = redacted.replaceAll(sensitiveValue, '[redacted]');
        redacted = redacted.replaceAll(
          Uri.encodeQueryComponent(sensitiveValue),
          '[redacted]',
        );
      }
    }
    redacted = redacted.replaceAll(
      RegExp(
        r'''["']?(access_token|refresh_token|client_secret|code_verifier|authorization_code|code)["']?\s*[:=]\s*["']?[^&,\s"'<>]+''',
        caseSensitive: false,
      ),
      r'$1=[redacted]',
    );
    redacted = redacted.replaceAll(
      RegExp(r'Bearer\s+[^\s,;]+', caseSensitive: false),
      'Bearer [redacted]',
    );
    redacted = redacted.replaceAll(RegExp(r'<[^>]*>'), ' ');
    redacted = redacted.replaceAll(RegExp(r'[\r\n\t]+'), ' ');
    redacted = redacted.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    if (redacted.length > 240) {
      return '${redacted.substring(0, 240)}...';
    }
    return redacted;
  }

  Future<_SpotifyHttpResponse> _postForm(Uri uri, Map<String, String> values) {
    const secretFormFields = {
      'code',
      'code_verifier',
      'refresh_token',
      'access_token',
      'client_secret',
    };
    final sensitiveValues = values.entries
        .where((entry) => secretFormFields.contains(entry.key))
        .map((entry) => entry.value)
        .toSet();
    return _send(
      'POST',
      uri,
      headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
      sensitiveValues: sensitiveValues,
      body: values.entries
          .map(
            (entry) =>
                '${Uri.encodeQueryComponent(entry.key)}='
                '${Uri.encodeQueryComponent(entry.value)}',
          )
          .join('&'),
    );
  }

  Future<_SpotifyHttpResponse> _send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    Set<String> sensitiveValues = const {},
    String? body,
  }) async {
    try {
      final request = await _httpClient
          .openUrl(method, uri)
          .timeout(_requestTimeout);
      headers.forEach(request.headers.set);
      if (body != null) {
        request.write(body);
      }
      final response = await request.close().timeout(_requestTimeout);
      final responseBody = await utf8.decoder
          .bind(response)
          .join()
          .timeout(_requestTimeout);
      final allSensitiveValues = {...sensitiveValues};
      for (final entry in headers.entries) {
        if (entry.key.toLowerCase() == 'authorization') {
          allSensitiveValues.add(
            entry.value.replaceFirst(
              RegExp(r'^Bearer\s+', caseSensitive: false),
              '',
            ),
          );
        }
      }
      return _SpotifyHttpResponse(
        response.statusCode,
        responseBody,
        sensitiveValues: allSensitiveValues,
        retryAfterSeconds: int.tryParse(
          response.headers.value(HttpHeaders.retryAfterHeader) ?? '',
        ),
      );
    } on SocketException {
      throw const SpotifyNetworkException(
        'Could not reach Spotify. Check your internet connection.',
      );
    } on HttpException {
      throw const SpotifyNetworkException(
        'Spotify returned an invalid network response.',
      );
    } on IOException {
      throw const SpotifyNetworkException(
        'Could not complete the request to Spotify.',
      );
    } on TimeoutException {
      throw const SpotifyNetworkException(
        'The Spotify request timed out. Please try again.',
      );
    }
  }
}

class _SpotifyTokens {
  const _SpotifyTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;

  Map<String, Object> toJson() => {
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'expires_at': expiresAt.millisecondsSinceEpoch,
  };
}

class _SpotifyHttpResponse {
  _SpotifyHttpResponse(
    this.statusCode,
    this.body, {
    this.sensitiveValues = const {},
    this.retryAfterSeconds,
  });

  final int statusCode;
  final String body;
  final Set<String> sensitiveValues;
  final int? retryAfterSeconds;
}
