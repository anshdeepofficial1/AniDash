import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:ani_dash/core/network/http_client.dart';
import 'package:ani_dash/core/services/oauth/base_oauth_service.dart';
import 'package:ani_dash/core/utils/app_logger.dart';
import 'package:ani_dash/core/utils/env_loader.dart';

@immutable
class MalOAuthConfig {
  final String clientId;
  final String clientSecret;
  final String redirectUri;

  const MalOAuthConfig({
    required this.clientId,
    required this.clientSecret,
    required this.redirectUri,
  });

  String get callbackUrlScheme =>
      redirectUri.startsWith('http://localhost:') ||
              redirectUri.startsWith('https://localhost:')
          ? Uri.parse(redirectUri).origin
          : Uri.parse(redirectUri).scheme;
}

class MyAnimeListAuthService extends BaseOAuthService {
  static const String fallbackClientId = 'dafce95c66734efefa19650c84178416';
  static const String fallbackMobileRedirectUri = 'anidash://mal-auth';
  static const String desktopRedirectUri = 'http://localhost:43824/mal-callback';

  // --- Configuration ---
  String get _clientId {
    final parts = MAL_CLIENT_ID.split('|');
    if (parts.length > 1) {
      return isDesktop ? parts[1].trim() : parts[0].trim();
    }
    return MAL_CLIENT_ID.trim();
  }

  String get _clientSecret {
    final parts = MAL_CLIENT_SECRET.split('|');
    if (parts.length > 1) {
      return isDesktop ? parts[1].trim() : parts[0].trim();
    }
    return MAL_CLIENT_SECRET.trim();
  }

  static const String _authUrl = 'https://myanimelist.net/v1/oauth2/authorize';
  static const String _tokenUrl = 'https://myanimelist.net/v1/oauth2/token';
  static const String _userProfileUrl =
      'https://api.myanimelist.net/v2/users/@me';

  // --- Secure Storage Keys ---
  static const String _codeVerifierKey = 'mal_code_verifier';
  static const String _authStateKey = 'mal_auth_state';
  static const String _activeClientIdKey = 'mal_active_client_id';
  static const String _activeClientSecretKey = 'mal_active_client_secret';
  static const String _activeRedirectUriKey = 'mal_active_redirect_uri';

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  MalOAuthConfig? _resolvedConfig;

  @override
  String get redirectUri =>
      _resolvedConfig?.redirectUri ??
      (isDesktop ? desktopRedirectUri : _normalizedDefaultRedirectUri());

  @override
  String get callbackUrlScheme =>
      _resolvedConfig?.callbackUrlScheme ??
      (isDesktop
          ? 'http://localhost:43824'
          : Uri.parse(_normalizedDefaultRedirectUri()).scheme);

  String _normalizedDefaultRedirectUri() {
    final envUri = MAL_REDIRECT_URI.trim();
    if (envUri.isNotEmpty) return envUri;
    return fallbackMobileRedirectUri;
  }

  /// Builds candidate `(clientId, clientSecret, redirectUri)` configurations in
  /// priority order so build-time `MAL_CLIENT_ID` / `MAL_REDIRECT_URI` mismatch
  /// (for instance `dafce95c66734efefa19650c84178416` paired with
  /// `shonenx://callback`, or a stale CI secret) never surfaces a 401 Basic
  /// Auth prompt to the user.
  @visibleForTesting
  static List<MalOAuthConfig> buildCandidateConfigs({
    required String configuredClientId,
    required String configuredClientSecret,
    required String configuredRedirectUri,
    required bool desktop,
  }) {
    final candidates = <MalOAuthConfig>[];
    final seen = <String>{};

    void addCandidate(String id, String secret, String redirect) {
      final cleanId = id.trim();
      final cleanRedirect = redirect.trim();
      if (cleanId.isEmpty || cleanRedirect.isEmpty) return;
      final key = '$cleanId|$cleanRedirect';
      if (seen.add(key)) {
        candidates.add(
          MalOAuthConfig(
            clientId: cleanId,
            clientSecret: secret.trim(),
            redirectUri: cleanRedirect,
          ),
        );
      }
    }

    final cleanConfiguredId = configuredClientId.trim();
    final isBuiltinPublicClient = cleanConfiguredId == fallbackClientId;
    final configuredSecret = isBuiltinPublicClient ? '' : configuredClientSecret;

    if (desktop) {
      if (cleanConfiguredId.isNotEmpty) {
        addCandidate(cleanConfiguredId, configuredSecret, desktopRedirectUri);
      }
      addCandidate(fallbackClientId, '', desktopRedirectUri);
      return candidates;
    }

    if (cleanConfiguredId.isNotEmpty) {
      if (isBuiltinPublicClient) {
        // The built-in public PKCE client is strictly registered with
        // anidash://mal-auth; sending shonenx://callback triggers MAL 401.
        addCandidate(fallbackClientId, '', fallbackMobileRedirectUri);
      } else {
        addCandidate(cleanConfiguredId, configuredSecret, configuredRedirectUri);
        for (final uri in const [
          fallbackMobileRedirectUri,
          'shonenx://callback',
          'anidash://callback',
        ]) {
          addCandidate(cleanConfiguredId, configuredSecret, uri);
        }
      }
    }

    addCandidate(fallbackClientId, '', fallbackMobileRedirectUri);
    return candidates;
  }

  @visibleForTesting
  Uri buildAuthorizationUri(
    MalOAuthConfig config, {
    required String codeChallenge,
    required String state,
  }) {
    return Uri.parse(_authUrl).replace(
      queryParameters: {
        'response_type': 'code',
        'client_id': config.clientId,
        'redirect_uri': config.redirectUri,
        'code_challenge': codeChallenge,
        'code_challenge_method': 'plain',
        'state': state,
      },
    );
  }

  /// Resolves the first candidate that MAL's `/v1/oauth2/authorize` accepts
  /// (typically HTTP 303 redirect to login instead of 401 `invalid_client`).
  @visibleForTesting
  Future<MalOAuthConfig> resolveWorkingConfig({
    List<MalOAuthConfig>? candidates,
    required String codeChallenge,
    required String state,
    Future<int> Function(Uri uri)? probeStatus,
  }) async {
    final pool =
        candidates ??
        buildCandidateConfigs(
          configuredClientId: _clientId,
          configuredClientSecret: _clientSecret,
          configuredRedirectUri: _normalizedDefaultRedirectUri(),
          desktop: isDesktop,
        );
    if (pool.isEmpty) {
      throw Exception('MyAnimeList client credentials not configured.');
    }
    if (pool.length == 1) return pool.first;

    final probe = probeStatus ?? _probeAuthorizeStatus;
    for (final candidate in pool) {
      final uri = buildAuthorizationUri(
        candidate,
        codeChallenge: codeChallenge,
        state: state,
      );
      try {
        final status = await probe(uri);
        // MAL returns 302/303 -> /login.php when client_id + redirect_uri match,
        // and 401 / 400 with WWW-Authenticate Basic when they do not.
        if (status >= 200 && status < 400) {
          return candidate;
        }
        AppLogger.w(
          'MAL OAuth preflight rejected client=${candidate.clientId} '
          'redirect=${candidate.redirectUri} (HTTP $status)',
        );
      } catch (e) {
        AppLogger.w(
          'MAL OAuth preflight error for redirect=${candidate.redirectUri}: $e',
        );
      }
    }
    return pool.last;
  }

  Future<int> _probeAuthorizeStatus(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await client.getUrl(uri).timeout(
        const Duration(seconds: 6),
      );
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 6),
      );
      await response.drain<void>();
      return response.statusCode;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> authenticate() async {
    final candidates = buildCandidateConfigs(
      configuredClientId: _clientId,
      configuredClientSecret: _clientSecret,
      configuredRedirectUri: _normalizedDefaultRedirectUri(),
      desktop: isDesktop,
    );
    if (candidates.isEmpty) {
      AppLogger.w('MyAnimeList Client ID not configured in this build.');
      throw Exception('MyAnimeList client credentials not configured.');
    }
    try {
      final codeVerifier = _generateCodeVerifier();
      final codeChallenge = _generateCodeChallenge(codeVerifier);
      final state = _generateState();

      final config = await resolveWorkingConfig(
        candidates: candidates,
        codeChallenge: codeChallenge,
        state: state,
      );
      _resolvedConfig = config;

      await _secureStorage.write(key: _codeVerifierKey, value: codeVerifier);
      await _secureStorage.write(key: _authStateKey, value: state);
      await _secureStorage.write(key: _activeClientIdKey, value: config.clientId);
      await _secureStorage.write(
        key: _activeClientSecretKey,
        value: config.clientSecret,
      );
      await _secureStorage.write(
        key: _activeRedirectUriKey,
        value: config.redirectUri,
      );

      final authUri = buildAuthorizationUri(
        config,
        codeChallenge: codeChallenge,
        state: state,
      );

      final queries = await performWebAuth(
        authUri.toString(),
        callbackUrlSchemeOverride: config.callbackUrlScheme,
      );
      if (queries == null) return null;

      final returnedState = queries['state'];
      final storedState = await _secureStorage.read(key: _authStateKey);
      final code = queries['code'];

      // Validate state to prevent CSRF attacks
      if (returnedState != storedState) {
        throw Exception("State mismatch! Potential CSRF attack.");
      }
      if (code == null) {
        throw Exception("Authorization code not received from MAL.");
      }

      AppLogger.i("MAL authorization successful, code retrieved.");
      return code;
    } catch (e, st) {
      AppLogger.e('Error during MAL authentication', e, st);
      return null;
    }
  }

  Future<MalOAuthConfig> _loadActiveTokenConfig() async {
    if (_resolvedConfig != null) return _resolvedConfig!;
    final savedId = (await _secureStorage.read(key: _activeClientIdKey))?.trim();
    final savedSecret =
        (await _secureStorage.read(key: _activeClientSecretKey))?.trim();
    final savedRedirect =
        (await _secureStorage.read(key: _activeRedirectUriKey))?.trim();

    if (savedId != null &&
        savedId.isNotEmpty &&
        savedRedirect != null &&
        savedRedirect.isNotEmpty) {
      return MalOAuthConfig(
        clientId: savedId,
        clientSecret: savedId == fallbackClientId ? '' : (savedSecret ?? ''),
        redirectUri: savedRedirect,
      );
    }
    return buildCandidateConfigs(
      configuredClientId: _clientId,
      configuredClientSecret: _clientSecret,
      configuredRedirectUri: _normalizedDefaultRedirectUri(),
      desktop: isDesktop,
    ).first;
  }

  Future<Map<String, dynamic>?> getAccessToken(String code) async {
    try {
      final codeVerifier = await _secureStorage.read(key: _codeVerifierKey);
      if (codeVerifier == null) {
        throw Exception("Code verifier was not found in secure storage.");
      }

      AppLogger.i("Exchanging code for access token...");
      final config = await _loadActiveTokenConfig();

      final body = <String, String>{
        'grant_type': 'authorization_code',
        'code': code,
        'client_id': config.clientId,
        'redirect_uri': config.redirectUri,
        'code_verifier': codeVerifier,
      };
      if (config.clientSecret.isNotEmpty) {
        body['client_secret'] = config.clientSecret;
      }

      var data = await postTokenRequest(
        _tokenUrl,
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: body,
      );
      if (data == null && config.clientSecret.isNotEmpty) {
        // Retry without client_secret in case the app was registered as a public
        // native client while a CI secret was populated in the environment.
        body.remove('client_secret');
        data = await postTokenRequest(
          _tokenUrl,
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: body,
        );
      }

      if (data != null) {
        AppLogger.i("Access token obtained and stored successfully.");
      }
      return data;
    } catch (e, st) {
      AppLogger.e('Error getting MAL access token', e, st);
      return null;
    }
  }

  Future<Map<String, dynamic>?> refreshToken(String token) async {
    try {
      AppLogger.i("Refreshing MAL access token...");
      final config = await _loadActiveTokenConfig();

      final body = <String, String>{
        'grant_type': 'refresh_token',
        'refresh_token': token,
        'client_id': config.clientId,
      };
      if (config.clientSecret.isNotEmpty) {
        body['client_secret'] = config.clientSecret;
      }

      var data = await postTokenRequest(
        _tokenUrl,
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: body,
      );
      if (data == null && config.clientSecret.isNotEmpty) {
        body.remove('client_secret');
        data = await postTokenRequest(
          _tokenUrl,
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: body,
        );
      }

      if (data != null) {
        AppLogger.i("Token refresh successful.");
      }
      return data;
    } catch (e, st) {
      AppLogger.e('Error refreshing MAL token', e, st);
      return null;
    }
  }

  Future<Map<String, dynamic>?> getUserProfile(String accessToken) async {
    try {
      AppLogger.i("Fetching MAL user profile...");

      final response = await UniversalHttpClient.instance.get(
        Uri.parse(_userProfileUrl),
        headers: {'Authorization': 'Bearer $accessToken'},
      );

      if (response.statusCode == 200) {
        AppLogger.i("MAL user profile fetched successfully.");
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        AppLogger.w('Failed to fetch MAL user profile: ${response.body}');
        return null;
      }
    } catch (e, st) {
      AppLogger.e('Error fetching MAL user profile', e, st);
      return null;
    }
  }

  // --- PKCE Helper Methods ---

  String _generateState() {
    const length = 16;
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => chars[random.nextInt(chars.length)],
    ).join();
  }

  String _generateCodeVerifier() {
    const length = 128;
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => chars[random.nextInt(chars.length)],
    ).join();
  }

  String _generateCodeChallenge(String verifier) {
    return verifier;
  }
}
