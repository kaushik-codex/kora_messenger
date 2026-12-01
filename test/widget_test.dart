import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kora/app.dart';
import 'package:kora/features/auth/presentation/providers/auth_providers.dart';
import 'package:kora/features/profile/presentation/providers/profile_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'unit/auth_controller_test.dart';
import 'unit/profile_controller_test.dart';

void main() {
  testWidgets(
    'KoraApp full auth, handle reservation, discovery, search, and profile flow',
    (WidgetTester tester) async {
      final mockAuthRepo = MockAuthRepository();
      final mockProfileRepo = MockProfileRepository();
      addTearDown(mockAuthRepo.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(mockAuthRepo),
            profileRepositoryProvider.overrideWithValue(mockProfileRepo),
          ],
          child: const KoraApp(),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Welcome to Kora'), findsOneWidget);

      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Kaushik Kalyan');
      await tester.enterText(fields.at(1), 'kaushik@example.com');
      await tester.enterText(fields.at(2), 'KoraPass1');
      await tester.enterText(fields.at(3), 'KoraPass1');

      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();
      expect(find.text('Verify your email'), findsOneWidget);

      mockAuthRepo.currentUser =
          mockAuthRepo.currentUser!.copyWith(emailConfirmed: true);
      await tester.tap(find.text('I verified my email'));
      await tester.pumpAndSettle();

      expect(find.text('Choose your handle'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'kaushik');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('@kaushik is available'), findsOneWidget);

      await tester.tap(find.text('Claim handle & continue'));
      await tester.pumpAndSettle();
      expect(find.text('Chats'), findsWidgets);

      await tester.tap(find.text('Discover'));
      await tester.pumpAndSettle();
      expect(find.text('Ananya Rao'), findsOneWidget);

      await tester.tap(find.text('Ananya Rao'));
      await tester.pumpAndSettle();
      expect(find.text('https://kora.app/u/ananya'), findsOneWidget);
    },
  );
}
