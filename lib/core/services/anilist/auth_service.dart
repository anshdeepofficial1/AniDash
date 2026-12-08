import 'dart:math';

import 'package:ani_dash/core/services/oauth/base_oauth_service.dart';
import 'package:ani_dash/core/utils/app_logger.dart';
import 'package:ani_dash/core/utils/env_loader.dart';

class AniListAuthService extends BaseOAuthService {
  String get _clientId =>
      isDesktop
          ? ANILIST_CLIENT_ID.split('|')[1]
          : ANILIST_CLIENT_ID.split('|')[0];

  String get _clientSecret {
    final parts = ANILIST_CLIENT_SECRET.split('|');
    return isDesktop && parts.length > 1 ? parts[1] : parts.first;
  }

  static const String _authUrl = 'https://anilist.co/api/v2/oauth/authorize';
  static const String _tokenUrl = 'https://anilist.co/api/v2/oauth/token';

  Uri buildAuthorizationUri({bool? desktop, String? state}) {
    final useDesktopFlow = desktop ?? isDesktop;
    final clientId =
        useDesktopFlow
            ? ANILIST_CLIENT_ID.split('|')[1]
            : ANILIST_CLIENT_ID.split('|')[0];
    final parameters = <String, String>{
      'client_id': clientId,
      'response_type': useDesktopFlow ? 'code' : 'token',
      // For Android implicit auth, let AniList use the redirect URI registered
      // for this client.  Overriding it with a second URI causes AniList to
      // reject the authorization request for users whose client is configured
      // with the app's callback already.  The callback scheme is still handled
      // by FlutterWebAuth2/AndroidManifest when AniList redirects back.
      if (useDesktopFlow) 'redirect_uri': redirectUri,
      if (state != null) 'state': state,
    };

    return Uri.parse(_authUrl).replace(queryParameters: parameters);
  }

  Future<String?> authenticate() async {
    final state = _randomState();
    final loginUrl = buildAuthorizationUri(state: state).toString();

    final queryParams = await performWebAuth(loginUrl);
    if (queryParams == null) return null;
    if (queryParams['state'] != state) {
      AppLogger.w('AniList OAuth state mismatch; rejecting callback.');
      return null;
    }
    if (queryParams.containsKey('access_token') &&
        queryParams['access_token']!.isNotEmpty) {
      return queryParams['access_token'];
    }
    return queryParams['code'];
  }

  String _randomState() {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final random = Random.secure();
    return List.generate(32, (_) => chars[random.nextInt(chars.length)]).join();
  }

  Future<Map<String, dynamic>?> getAccessToken(String tokenOrCode) async {
    // On mobile, authenticate() returns access_token directly from implicit flow fragment.
    if (!isDesktop) {
      return {'access_token': tokenOrCode, 'token_type': 'Bearer'};
    }

    if (_clientSecret.trim().isEmpty) {
      AppLogger.w('AniList desktop OAuth secret is not configured.');
      return null;
    }

    AppLogger.i('Exchanging code for AniList access token...');
    final body = <String, String>{
      'grant_type': 'authorization_code',
      'client_id': _clientId,
      'client_secret': _clientSecret,
      'redirect_uri': redirectUri,
      'code': tokenOrCode,
    };

    final result = await postTokenRequest(
      _tokenUrl,
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': 'application/json',
      },
      body: body,
    );

    if (result != null && result.containsKey('access_token')) {
      AppLogger.i('Successfully received AniList access token.');
    } else {
      AppLogger.w('Failed to receive AniList access token: $result');
    }
    return result;
  }
}
