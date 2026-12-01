import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kora/app.dart';
import 'package:kora/features/auth/presentation/providers/auth_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'unit/auth_controller_test.dart';

void main() {
  testWidgets(
    'KoraApp auth flow routes through verification, handle setup, shell tabs, and sign out',
    (WidgetTester tester) async {
      final mockRepo = MockAuthRepository();
      addTearDown(mockRepo.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(mockRepo),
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

      // Simulate user confirming their email link.
      mockRepo.currentUser = mockRepo.currentUser!.copyWith(emailConfirmed: true);
      await tester.tap(find.text('I verified my email'));
      await tester.pumpAndSettle();

      expect(find.text('Choose your handle'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), 'kaushik');
      await tester.tap(find.text('Claim handle & continue'));
      await tester.pumpAndSettle();

      expect(find.text('Chats'), findsWidgets);
      expect(find.text('Meetings'), findsOneWidget);

      await tester.tap(find.byTooltip('Account settings'));
      await tester.pumpAndSettle();
      expect(find.text('@kaushik'), findsOneWidget);

      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to Kora'), findsOneWidget);
    },
  );
}
