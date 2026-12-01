import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/constants/app_constants.dart';
import 'core/di/app_providers.dart';
import 'core/storage/secure_storage_service.dart';
import 'features/auth/data/datasources/supabase_auth_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final config = AppConfig.fromEnvironment();
  final secureStorage = SecureStorageService();

  if (config.hasSupabaseConfig) {
    final hostPrefix = Uri.parse(config.supabaseUrl).host.split('.').first;
    await Supabase.initialize(
      url: config.supabaseUrl,
      publishableKey: config.supabaseAnonKey,
      authOptions: FlutterAuthClientOptions(
        localStorage: SecureSupabaseLocalStorage(
          secureStorage: secureStorage,
          persistSessionKey: 'sb-$hostPrefix-auth-token',
        ),
        pkceAsyncStorage: SecureGotrueAsyncStorage(
          secureStorage: secureStorage,
        ),
        detectSessionInUriPredicate: (uri) =>
            uri.scheme == AppConstants.customUriScheme &&
            uri.host == 'auth-callback',
      ),
    );
  }

  runApp(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        secureStorageProvider.overrideWithValue(secureStorage),
      ],
      child: const KoraApp(),
    ),
  );
}
