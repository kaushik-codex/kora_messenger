import 'package:flutter_test/flutter_test.dart';
import 'package:kora/core/config/app_config.dart';

void main() {
  test('AppConfig.normalizeSupabaseUrl strips /rest/v1/ and trailing slashes',
      () {
    expect(
      AppConfig.normalizeSupabaseUrl(
        'https://rfptgqcagsjkpbvczyxr.supabase.co/rest/v1/',
      ),
      'https://rfptgqcagsjkpbvczyxr.supabase.co',
    );
    expect(
      AppConfig.normalizeSupabaseUrl(
        'https://rfptgqcagsjkpbvczyxr.supabase.co///',
      ),
      'https://rfptgqcagsjkpbvczyxr.supabase.co',
    );
  });
}
