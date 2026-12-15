import 'package:ani_dash/core/services/myanimelist/auth_service.dart';
import 'package:ani_dash/core/utils/env_loader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MyAnimeList OAuth configuration', () {
    test('build-time defaults pair public PKCE client with anidash scheme', () {
      expect(MAL_CLIENT_ID, 'dafce95c66734efefa19650c84178416');
      expect(MAL_REDIRECT_URI, 'anidash://mal-auth');
      expect(MAL_CLIENT_SECRET, isEmpty);
    });

    test('built-in client always resolves to anidash://mal-auth without secret', () {
      final mobile = MyAnimeListAuthService.buildCandidateConfigs(
        configuredClientId: MyAnimeListAuthService.fallbackClientId,
        configuredClientSecret: 'stale-secret',
        configuredRedirectUri: 'shonenx://callback',
        desktop: false,
      );

      expect(mobile, hasLength(1));
      expect(mobile.first.clientId, MyAnimeListAuthService.fallbackClientId);
      expect(mobile.first.clientSecret, isEmpty);
      expect(mobile.first.redirectUri, 'anidash://mal-auth');
      expect(mobile.first.callbackUrlScheme, 'anidash');

      final desktop = MyAnimeListAuthService.buildCandidateConfigs(
        configuredClientId: MyAnimeListAuthService.fallbackClientId,
        configuredClientSecret: 'stale-secret',
        configuredRedirectUri: 'shonenx://callback',
        desktop: true,
      );

      expect(desktop, hasLength(1));
      expect(desktop.first.redirectUri, MyAnimeListAuthService.desktopRedirectUri);
      expect(desktop.first.callbackUrlScheme, 'http://localhost:43824');
      expect(desktop.first.clientSecret, isEmpty);
    });

    test('custom CI client keeps built-in client as fallback candidate', () {
      final candidates = MyAnimeListAuthService.buildCandidateConfigs(
        configuredClientId: 'custom_ci_client',
        configuredClientSecret: 'custom_secret',
        configuredRedirectUri: 'shonenx://callback',
        desktop: false,
      );

      expect(candidates.first.clientId, 'custom_ci_client');
      expect(candidates.first.redirectUri, 'shonenx://callback');
      expect(candidates.first.clientSecret, 'custom_secret');
      expect(candidates.last.clientId, MyAnimeListAuthService.fallbackClientId);
      expect(candidates.last.redirectUri, 'anidash://mal-auth');
      expect(candidates.last.clientSecret, isEmpty);
    });

    test('resolveWorkingConfig skips 401 rejected candidate and picks 303', () async {
      final service = MyAnimeListAuthService();
      final probedRedirects = <String>[];
      const candidates = [
        MalOAuthConfig(
          clientId: 'bad_ci_client',
          clientSecret: 'bad_secret',
          redirectUri: 'anidash://mal-auth',
        ),
        MalOAuthConfig(
          clientId: MyAnimeListAuthService.fallbackClientId,
          clientSecret: '',
          redirectUri: 'anidash://mal-auth',
        ),
      ];

      final chosen = await service.resolveWorkingConfig(
        candidates: candidates,
        codeChallenge: 'test_verifier_value_012345678901234567890123',
        state: 'test_state',
        probeStatus: (uri) async {
          probedRedirects.add('${uri.queryParameters['client_id']}|${uri.queryParameters['redirect_uri']}');
          return uri.queryParameters['client_id'] == 'bad_ci_client' ? 401 : 303;
        },
      );

      expect(chosen.clientId, MyAnimeListAuthService.fallbackClientId);
      expect(chosen.redirectUri, 'anidash://mal-auth');
      expect(probedRedirects, [
        'bad_ci_client|anidash://mal-auth',
        '${MyAnimeListAuthService.fallbackClientId}|anidash://mal-auth',
      ]);
    });
  });
}
