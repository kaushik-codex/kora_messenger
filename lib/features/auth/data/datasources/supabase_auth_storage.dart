import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/storage/secure_storage_service.dart';

/// Persists Supabase auth session JSON in Android encrypted storage.
class SecureSupabaseLocalStorage extends LocalStorage {
  SecureSupabaseLocalStorage({
    required this.secureStorage,
    required this.persistSessionKey,
  });

  final SecureStorageService secureStorage;
  final String persistSessionKey;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async {
    final value = await secureStorage.read(key: persistSessionKey);
    return value != null && value.isNotEmpty;
  }

  @override
  Future<String?> accessToken() {
    return secureStorage.read(key: persistSessionKey);
  }

  @override
  Future<void> persistSession(String persistSessionString) {
    return secureStorage.write(
      key: persistSessionKey,
      value: persistSessionString,
    );
  }

  @override
  Future<void> removePersistedSession() {
    return secureStorage.delete(key: persistSessionKey);
  }
}

/// Persists PKCE code verifiers in Android encrypted storage.
class SecureGotrueAsyncStorage extends GotrueAsyncStorage {
  SecureGotrueAsyncStorage({required this.secureStorage});

  final SecureStorageService secureStorage;

  @override
  Future<String?> getItem({required String key}) {
    return secureStorage.read(key: key);
  }

  @override
  Future<void> removeItem({required String key}) {
    return secureStorage.delete(key: key);
  }

  @override
  Future<void> setItem({required String key, required String value}) {
    return secureStorage.write(key: key, value: value);
  }
}
