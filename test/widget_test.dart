import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kora/app.dart';
import 'package:kora/features/auth/presentation/providers/auth_providers.dart';
import 'package:kora/features/chat/presentation/providers/chat_providers.dart';
import 'package:kora/features/profile/presentation/providers/profile_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'unit/auth_controller_test.dart';
import 'unit/chat_controller_test.dart';
import 'unit/profile_controller_test.dart';

void main() {
  testWidgets(
    'KoraApp auth, handle claim, discovery, profile, and private chat messaging flow',
    (WidgetTester tester) async {
      final mockAuthRepo = MockAuthRepository();
      final mockProfileRepo = MockProfileRepository();
      final mockChatRepo = MockChatRepository();
      addTearDown(() {
        mockAuthRepo.dispose();
        mockChatRepo.dispose();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(mockAuthRepo),
            profileRepositoryProvider.overrideWithValue(mockProfileRepo),
            chatRepositoryProvider.overrideWithValue(mockChatRepo),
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

      await tester.enterText(find.byType(TextFormField), 'kaushik');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Claim handle & continue'));
      await tester.pumpAndSettle();

      expect(find.text('Ananya Rao'), findsOneWidget);

      await tester.tap(find.text('Discover'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ananya Rao'));
      await tester.pumpAndSettle();
      expect(find.text('https://kora.app/u/ananya'), findsOneWidget);

      await tester.tap(find.text('Message'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Hello Ananya!');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();

      expect(find.text('Hello Ananya!'), findsOneWidget);

      // Navigate back to Chats and create a group conversation.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chats'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('New group'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Kora Core');
      await tester.tap(find.widgetWithText(FilledButton, 'Create group'));
      await tester.pumpAndSettle();

      expect(find.text('Kora Core'), findsOneWidget);
      await tester.tap(find.byTooltip('Group info'));
      await tester.pumpAndSettle();
      expect(find.text('Leave group'), findsOneWidget);
    },
  );
}
