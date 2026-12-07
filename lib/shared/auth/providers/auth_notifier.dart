import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:ani_dash/main.dart';
import 'package:ani_dash/shared/providers/anilist_service_provider.dart';
import 'package:ani_dash/core/services/anilist/auth_service.dart';
import 'package:ani_dash/core/services/myanimelist/auth_service.dart';
import 'package:ani_dash/core/services/auth_provider_enum.dart';
import 'package:commentum_client/commentum_client.dart';
import 'package:ani_dash/core/commentum/commentum_client.dart';
import 'package:ani_dash/core/models/auth/user.dart';
import 'package:ani_dash/core/services/remote_push_service.dart';
import 'package:ani_dash/core/utils/app_logger.dart';

part 'auth_notifier.g.dart';

@immutable
class AuthState {
  static const Object _unset = Object();
  final bool anilistLoading;
  final bool malLoading;
  final String? anilistAccessToken;
  final String? malAccessToken;
  final AuthUser? anilistUser;
  final AuthUser? malUser;
  final AuthPlatform activePlatform;

  const AuthState({
    this.anilistLoading = false,
    this.malLoading = false,
    this.anilistAccessToken,
    this.malAccessToken,
    this.anilistUser,
    this.malUser,
    this.activePlatform = AuthPlatform.anilist,
  });

  AuthState copyWith({
    bool? anilistLoading,
    bool? malLoading,
    Object? anilistAccessToken = _unset,
    Object? malAccessToken = _unset,
    Object? anilistUser = _unset,
    Object? malUser = _unset,
    AuthPlatform? activePlatform,
  }) {
    return AuthState(
      anilistLoading: anilistLoading ?? this.anilistLoading,
      malLoading: malLoading ?? this.malLoading,
      anilistAccessToken:
          identical(anilistAccessToken, _unset)
              ? this.anilistAccessToken
              : anilistAccessToken as String?,
      malAccessToken:
          identical(malAccessToken, _unset)
              ? this.malAccessToken
              : malAccessToken as String?,
      anilistUser:
          identical(anilistUser, _unset)
              ? this.anilistUser
              : anilistUser as AuthUser?,
      malUser: identical(malUser, _unset) ? this.malUser : malUser as AuthUser?,
      activePlatform: activePlatform ?? this.activePlatform,
    );
  }

  bool get isAniListAuthenticated => anilistAccessToken?.isNotEmpty == true;
  bool get isMalAuthenticated => malAccessToken?.isNotEmpty == true;

  bool isAuthenticatedFor(AuthPlatform platform) {
    return switch (platform) {
      AuthPlatform.anilist => isAniListAuthenticated,
      AuthPlatform.mal => isMalAuthenticated,
    };
  }

  AuthUser? userFor(AuthPlatform platform) {
    return switch (platform) {
      AuthPlatform.anilist => anilistUser,
      AuthPlatform.mal => malUser,
    };
  }

  bool isLoadingFor(AuthPlatform platform) {
    return switch (platform) {
      AuthPlatform.anilist => anilistLoading,
      AuthPlatform.mal => malLoading,
    };
  }
}

@Riverpod(keepAlive: true)
class Auth extends _$Auth {
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();

  AniListAuthService get _anilistAuthService => AniListAuthService();
  MyAnimeListAuthService get _malAuthService => MyAnimeListAuthService();

  Future<bool>? _malRefreshFuture;

  @override
  AuthState build() {
    _init();
    return const AuthState();
  }

  Future<void> _init() async {
    await Future.wait([_loadAnilistToken(), _loadMalToken()]);
    await RemotePushService.identifyAniListUser(state.anilistUser?.id);
    await commentumClient.init();
    commentumClient.setActiveProvider(
      state.activePlatform == AuthPlatform.anilist
          ? CommentumProvider.anilist
          : CommentumProvider.myanimelist,
    );
  }

  AuthUser _buildAnilistUser(Map<String, dynamic> data) =>
      AuthUser.fromJson(data);

  AuthUser _buildMalUser(Map<String, dynamic> data) => AuthUser(
    id: data['id'].toString(),
    name: data['name'],
    avatarUrl: data['picture'],
  );

  Future<void> updateAnilistProfile({required String about}) async {
    try {
      await ref.read(anilistServiceProvider).updateUser(about: about);

      if (state.anilistUser != null) {
        final token = state.anilistAccessToken;
        if (token != null) {
          final userData = await ref
              .read(anilistServiceProvider)
              .getUserProfile(token);
          state = state.copyWith(anilistUser: _buildAnilistUser(userData));
        }
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<void> _loadAnilistToken() async {
    final token = await _secureStorage.read(key: 'anilist-token');
    if (token?.isNotEmpty != true) return;

    // Immediately restore cached profile offline
    final cachedUserJson = sharedPrefs.getString('anilist-user-cache');
    if (cachedUserJson != null && cachedUserJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(cachedUserJson) as Map<String, dynamic>;
        state = state.copyWith(
          anilistAccessToken: token,
          anilistUser: _buildAnilistUser(decoded),
        );
      } catch (_) {}
    } else {
      state = state.copyWith(anilistAccessToken: token);
    }

    state = state.copyWith(anilistLoading: true);
    try {
      final userData = await ref
          .read(anilistServiceProvider)
          .getUserProfile(token!);
      await sharedPrefs.setString('anilist-user-cache', jsonEncode(userData));
      state = state.copyWith(
        anilistAccessToken: token,
        anilistUser: _buildAnilistUser(userData),
      );
    } catch (e) {
      final errStr = e.toString().toLowerCase();
      // Only delete credentials if explicitly 401 Unauthorized / Invalid Token
      if (errStr.contains('401') ||
          errStr.contains('unauthorized') ||
          errStr.contains('invalid token')) {
        await _secureStorage.delete(key: 'anilist-token');
        await sharedPrefs.remove('anilist-user-cache');
        state = state.copyWith(anilistAccessToken: null, anilistUser: null);
      }
    } finally {
      state = state.copyWith(anilistLoading: false);
    }
  }

  Future<void> _loginWithAnilist() async {
    state = state.copyWith(
      anilistLoading: true,
      activePlatform: AuthPlatform.anilist,
    );
    try {
      final code = await _anilistAuthService.authenticate();
      if (code == null) {
        AppLogger.w('[AniList] Authentication aborted or returned no code.');
        return;
      }

      final tokenData = await _anilistAuthService.getAccessToken(code);
      if (tokenData == null) {
        AppLogger.e('[AniList] Failed to obtain access token from AniList.');
        return;
      }

      final token = tokenData['access_token'] as String?;
      if (token == null || token.isEmpty) {
        AppLogger.e('[AniList] Access token was empty in token response.');
        return;
      }

      await _secureStorage.write(key: 'anilist-token', value: token);
      final userData = await ref
          .read(anilistServiceProvider)
          .getUserProfile(token);
      if (userData.isEmpty) {
        // AniList can temporarily reject the profile query while the OAuth
        // token itself is already valid (rate limiting, a short GraphQL
        // outage, or a mobile network transition). Keep the token so the
        // user is not forced through the browser login again; the profile is
        // refreshed on the next auth restore.
        state = state.copyWith(
          anilistAccessToken: token,
          activePlatform: AuthPlatform.anilist,
        );
        await sharedPrefs.setBool('is_onboarded', true);
        AppLogger.w(
          '[AniList] Token accepted; profile temporarily unavailable. '
          'Will retry profile restore later.',
        );
        return;
      }
      await sharedPrefs.setString('anilist-user-cache', jsonEncode(userData));
      await sharedPrefs.setBool('is_onboarded', true);

      // Login to Commentum
      try {
        await commentumClient.login(CommentumProvider.anilist, token);
      } catch (e) {
        debugPrint('Failed to login to Commentum with AniList: $e');
      }

      state = state.copyWith(
        anilistAccessToken: token,
        anilistUser: _buildAnilistUser(userData),
        activePlatform: AuthPlatform.anilist,
      );
      await RemotePushService.identifyAniListUser(state.anilistUser?.id);
      AppLogger.success('[AniList] Successfully connected to AniList account.');
    } catch (e, st) {
      AppLogger.e('[AniList] Unexpected error during login flow', e, st);
    } finally {
      state = state.copyWith(anilistLoading: false);
    }
  }

  Future<void> _loadMalToken() async {
    final token = await _secureStorage.read(key: 'mal-token');
    if (token?.isNotEmpty != true) return;

    // Restore the last known profile immediately. A temporary MAL outage must
    // not make an existing account appear signed out or erase its credentials.
    final cachedUserJson = sharedPrefs.getString('mal-user-cache');
    if (cachedUserJson != null && cachedUserJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(cachedUserJson) as Map<String, dynamic>;
        state = state.copyWith(
          malAccessToken: token,
          malUser: _buildMalUser(decoded),
        );
      } catch (_) {
        state = state.copyWith(malAccessToken: token);
      }
    } else {
      state = state.copyWith(malAccessToken: token);
    }

    state = state.copyWith(malLoading: true);
    try {
      final profile = await _malAuthService.getUserProfile(token!);
      if (profile != null) {
        await sharedPrefs.setString('mal-user-cache', jsonEncode(profile));
        state = state.copyWith(
          malAccessToken: token,
          malUser: _buildMalUser(profile),
        );
      } else {
        // Token might be expired, attempt refresh
        final refreshed = await refreshMalToken();
        if (refreshed && state.malAccessToken != null) {
          final retryProfile = await _malAuthService.getUserProfile(
            state.malAccessToken!,
          );
          if (retryProfile != null) {
            await sharedPrefs.setString(
              'mal-user-cache',
              jsonEncode(retryProfile),
            );
            state = state.copyWith(malUser: _buildMalUser(retryProfile));
          }
        }
      }
    } catch (error, stack) {
      AppLogger.w(
        '[MAL] Could not validate the saved session; keeping it for retry.',
        error,
        stack,
      );
    } finally {
      state = state.copyWith(malLoading: false);
    }
  }

  /// Ensures that a saved MAL session is usable before a cross-device
  /// operation (such as AniDash Go pairing) sends it to the verified backend.
  ///
  /// MAL access tokens are short-lived.  The normal startup validation already
  /// refreshes them, but a user can open Devices while that work is still in
  /// flight or after the token has expired during a long-running session.  A
  /// successful refresh updates secure storage and [state]; a temporary MAL
  /// outage leaves the existing session untouched so other local features are
  /// not signed out unnecessarily.
  Future<bool> ensureMalSession() async {
    final token = state.malAccessToken;
    if (token?.isNotEmpty != true) return false;

    final profile = await _malAuthService.getUserProfile(token!);
    if (profile != null) {
      await sharedPrefs.setString('mal-user-cache', jsonEncode(profile));
      state = state.copyWith(malUser: _buildMalUser(profile));
      return true;
    }

    final refreshed = await refreshMalToken();
    final refreshedToken = state.malAccessToken;
    if (!refreshed || refreshedToken?.isNotEmpty != true) return false;

    final refreshedProfile = await _malAuthService.getUserProfile(
      refreshedToken!,
    );
    if (refreshedProfile == null) return false;
    await sharedPrefs.setString('mal-user-cache', jsonEncode(refreshedProfile));
    state = state.copyWith(malUser: _buildMalUser(refreshedProfile));
    return true;
  }

  Future<void> _loginWithMal() async {
    state = state.copyWith(malLoading: true, activePlatform: AuthPlatform.mal);
    try {
      final code = await _malAuthService.authenticate();
      if (code == null) return;

      final tokenData = await _malAuthService.getAccessToken(code);
      if (tokenData == null) return;

      final accessToken = tokenData['access_token']?.toString();
      if (accessToken == null || accessToken.isEmpty) {
        AppLogger.e('[MAL] Access token was empty in token response.');
        return;
      }

      await _secureStorage.write(key: 'mal-token', value: accessToken);
      final refreshToken = tokenData['refresh_token']?.toString();
      if (refreshToken?.isNotEmpty == true) {
        await _secureStorage.write(
          key: 'mal-refresh-token',
          value: refreshToken,
        );
      }

      // Keep the valid OAuth session even if the profile endpoint is briefly
      // unavailable. The profile is enriched now or during the next startup.
      state = state.copyWith(
        malAccessToken: accessToken,
        activePlatform: AuthPlatform.mal,
      );

      final profile = await _malAuthService.getUserProfile(accessToken);
      if (profile != null) {
        await sharedPrefs.setString('mal-user-cache', jsonEncode(profile));
        await sharedPrefs.setBool('is_onboarded', true);
        // Login to Commentum
        try {
          await commentumClient.login(
            CommentumProvider.myanimelist,
            accessToken,
          );
        } catch (e) {
          debugPrint('Failed to login to Commentum with MAL: $e');
        }

        state = state.copyWith(
          malAccessToken: accessToken,
          malUser: _buildMalUser(profile),
          activePlatform: AuthPlatform.mal,
        );
      }
    } catch (error, stack) {
      AppLogger.e('[MAL] Unexpected error during login flow', error, stack);
    } finally {
      state = state.copyWith(malLoading: false);
    }
  }

  Future<void> reLoginCommentum(AuthPlatform platform) async {
    if (platform == AuthPlatform.anilist) {
      commentumClient.login(
        CommentumProvider.anilist,
        state.anilistAccessToken!,
      );
    } else if (platform == AuthPlatform.mal) {
      commentumClient.login(
        CommentumProvider.myanimelist,
        state.malAccessToken!,
      );
    }
  }

  Future<void> login(AuthPlatform platform) async {
    return switch (platform) {
      AuthPlatform.anilist => _loginWithAnilist(),
      AuthPlatform.mal => _loginWithMal(),
    };
  }

  Future<void> logout(AuthPlatform platform) async {
    switch (platform) {
      case AuthPlatform.anilist:
        await _secureStorage.delete(key: 'anilist-token');
        await sharedPrefs.remove('anilist-user-cache');
        await commentumClient.logout(CommentumProvider.anilist);
        state = state.copyWith(anilistAccessToken: null, anilistUser: null);
        await RemotePushService.identifyAniListUser(null);
        break;
      case AuthPlatform.mal:
        await _secureStorage.delete(key: 'mal-token');
        await _secureStorage.delete(key: 'mal-refresh-token');
        await sharedPrefs.remove('mal-user-cache');
        await commentumClient.logout(CommentumProvider.myanimelist);
        state = state.copyWith(malAccessToken: null, malUser: null);
        break;
    }

    if (state.activePlatform == platform) {
      // Logic for handling null platform if needed
    }
  }

  Future<bool> refreshMalToken() async {
    if (_malRefreshFuture != null) {
      return _malRefreshFuture!;
    }

    _malRefreshFuture = _performMalTokenRefresh();
    try {
      final result = await _malRefreshFuture!;
      return result;
    } finally {
      _malRefreshFuture = null;
    }
  }

  Future<bool> _performMalTokenRefresh() async {
    try {
      final refreshToken = await _secureStorage.read(key: 'mal-refresh-token');
      if (refreshToken == null) {
        return false;
      }

      final tokenData = await _malAuthService.refreshToken(refreshToken);
      if (tokenData != null) {
        state = state.copyWith(malAccessToken: tokenData['access_token']);
        await _secureStorage.write(
          key: 'mal-token',
          value: tokenData['access_token'],
        );
        await _secureStorage.write(
          key: 'mal-refresh-token',
          value: tokenData['refresh_token'],
        );
        return true;
      } else {
        return false;
      }
    } catch (e) {
      AppLogger.w('[MAL] Token refresh failed; retaining saved session: $e');
      return false;
    }
  }

  void changePlatform(AuthPlatform platform) {
    state = state.copyWith(activePlatform: platform);
    commentumClient.setActiveProvider(
      platform == AuthPlatform.anilist
          ? CommentumProvider.anilist
          : CommentumProvider.myanimelist,
    );
  }
}
