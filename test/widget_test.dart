import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kora/app.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'KoraApp routes from splash through onboarding, auth, handle setup, and shell tabs',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: KoraApp(),
        ),
      );

      expect(find.text('Kora'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('Welcome to Kora'), findsOneWidget);

      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
      expect(find.text('Create account'), findsWidgets);

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'kaushik@example.com');
      await tester.enterText(fields.at(1), 'KoraPass1');
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();

      expect(find.text('Choose your handle'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), 'kaushik');
      await tester.tap(find.text('Claim handle & continue'));
      await tester.pumpAndSettle();

      expect(find.text('Chats'), findsWidgets);
      expect(find.text('Discover'), findsOneWidget);
      expect(find.text('Meetings'), findsOneWidget);
      expect(find.text('Alerts'), findsOneWidget);

      await tester.tap(find.text('Meetings'));
      await tester.pumpAndSettle();
      expect(find.text('New meeting'), findsOneWidget);
    },
  );
}
