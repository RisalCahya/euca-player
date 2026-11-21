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
  });

  final int statusCode;
  final String? errorCode;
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
  }) : _tokenStore = tokenStore ?? SecureSpotifyTokenStore(),
       _httpClient = httpClient ?? HttpClient(),
       _ownsHttpClient = httpClient == null,
       _openExternal =
           openExternal ??
           ((uri) => launchUrl(uri, mode: LaunchMode.externalApplication)),
       _clientId = clientId.trim(),
       _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure();

  final SpotifyTokenStore _tokenStore;
  final HttpClient _httpClient;
  final bool _ownsHttpClient;
  final Future<bool> Function(Uri uri) _openExternal;
  final String _clientId;
  final DateTime Function() _clock;
  final Random _random;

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
    return _loadAccount(accessToken, retryUnauthorized: true);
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
                  '<p>Spotify sign-in finished. You can return to EUCA Player.</p>'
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
        throw SpotifyAuthorizationException(
          'Spotify authorization was not granted ($oauthError).',
        );
      }

      final code = callbackUri.queryParameters['code'];
      if (code == null || code.isEmpty) {
        throw const SpotifyAuthorizationException(
          'Spotify did not return an authorization code.',
        );
      }

      final tokenResponse = await _postForm(Uri.parse(_spotifyTokenEndpoint), {
        'client_id': _clientId,
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': _spotifyRedirectUri,
        'code_verifier': verifier,
      });
      final tokens = _parseTokens(tokenResponse);
      await _writeTokens(tokens);
      return await _loadAccount(tokens.accessToken, retryUnauthorized: true);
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
      response = await _postForm(Uri.parse(_spotifyTokenEndpoint), {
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
  }) async {
    final response = await _send(
      'GET',
      Uri.parse(_spotifyProfileEndpoint),
      headers: {'Authorization': 'Bearer $accessToken'},
    );
    if (response.statusCode == HttpStatus.unauthorized && retryUnauthorized) {
      final tokens = await _readTokens();
      if (tokens == null) {
        throw const SpotifyAuthorizationException(
          'Spotify authorization expired. Please connect again.',
        );
      }
      final refreshed = await _refreshTokens(tokens);
      return _loadAccount(refreshed.accessToken, retryUnauthorized: false);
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
        fallbackMessage,
        statusCode: response.statusCode,
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _apiException(response, fallbackMessage, decoded: decoded);
    }
    if (decoded is! Map) {
      throw SpotifyApiException(
        fallbackMessage,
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
    return SpotifyApiException(
      message ?? fallbackMessage,
      statusCode: response.statusCode,
      errorCode: errorCode,
    );
  }

  Future<_SpotifyHttpResponse> _postForm(Uri uri, Map<String, String> values) =>
      _send(
        'POST',
        uri,
        headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
        body: values.entries
            .map(
              (entry) =>
                  '${Uri.encodeQueryComponent(entry.key)}='
                  '${Uri.encodeQueryComponent(entry.value)}',
            )
            .join('&'),
      );

  Future<_SpotifyHttpResponse> _send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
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
      return _SpotifyHttpResponse(response.statusCode, responseBody);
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
  const _SpotifyHttpResponse(this.statusCode, this.body);

  final int statusCode;
  final String body;
}
