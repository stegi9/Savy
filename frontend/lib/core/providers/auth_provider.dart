import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:savy_frontend/core/services/storage_helper.dart';

/// Auth state provider
final authStateProvider =
    StateNotifierProvider<AuthStateNotifier, AuthState>((ref) {
  return AuthStateNotifier();
});

/// Auth state
class AuthState {
  final bool isAuthenticated;
  final String? userId;
  final String? token;
  final bool isLoading;

  const AuthState({
    this.isAuthenticated = false,
    this.userId,
    this.token,
    this.isLoading = true,
  });

  AuthState copyWith({
    bool? isAuthenticated,
    String? userId,
    String? token,
    bool? isLoading,
  }) {
    return AuthState(
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      userId: userId ?? this.userId,
      token: token ?? this.token,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

/// Auth state notifier
class AuthStateNotifier extends StateNotifier<AuthState> {
  final FlutterSecureStorage _storage = StorageHelper.instance;

  AuthStateNotifier() : super(const AuthState()) {
    _checkAuthStatus();
  }

  /// Check if user is authenticated on app start
  Future<void> _checkAuthStatus() async {
    try {
      final token = await _storage.read(key: 'access_token');
      final userId = await _storage.read(key: 'user_id');

      state = state.copyWith(
        isAuthenticated: token != null && token.isNotEmpty,
        userId: userId,
        token: token,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false);
    }
  }

  /// Registra la sessione dopo un accesso riuscito.
  ///
  /// Il refresh token è ciò che permette di rinnovare l'accesso senza
  /// chiedere di nuovo la password: il backend lo emetteva già, ma il client
  /// lo buttava via, e alla scadenza l'utente veniva disconnesso pur avendone
  /// uno valido.
  Future<void> login(String token, String userId,
      {String? refreshToken}) async {
    await _storage.write(key: 'access_token', value: token);
    await _storage.write(key: 'user_id', value: userId);
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await _storage.write(key: 'refresh_token', value: refreshToken);
    }

    state = state.copyWith(
      isAuthenticated: true,
      userId: userId,
      token: token,
      isLoading: false,
    );
  }

  /// Logout user
  Future<void> logout() async {
    await _storage.delete(key: 'access_token');
    await _storage.delete(key: 'refresh_token');
    await _storage.delete(key: 'user_id');

    state = const AuthState(isAuthenticated: false, isLoading: false);
  }

  /// Refresh auth status
  Future<void> refresh() async {
    await _checkAuthStatus();
  }
}
