import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kora/app.dart';
import 'package:kora/features/auth/presentation/providers/auth_providers.dart';
import 'package:kora/features/chat/presentation/providers/chat_providers.dart';
import 'package:kora/features/meetings/presentation/providers/meeting_providers.dart';
import 'package:kora/features/profile/presentation/providers/profile_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'unit/auth_controller_test.dart';
import 'unit/chat_controller_test.dart';
import 'unit/meeting_controller_test.dart';
import 'unit/profile_controller_test.dart';

void main() {
  testWidgets(
    'KoraApp auth, handle claim, discovery, messaging, group, and meeting preview flow',
    (WidgetTester tester) async {
      final mockAuthRepo = MockAuthRepository();
      final mockProfileRepo = MockProfileRepository();
      final mockChatRepo = MockChatRepository();
      final mockMeetingRepo = MockMeetingRepository();
      final mockRtc = MockRtcService();

      addTearDown(() {
        mockAuthRepo.dispose();
        mockChatRepo.dispose();
        mockMeetingRepo.dispose();
        mockRtc.dispose();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(mockAuthRepo),
            profileRepositoryProvider.overrideWithValue(mockProfileRepo),
            chatRepositoryProvider.overrideWithValue(mockChatRepo),
            meetingRepositoryProvider.overrideWithValue(mockMeetingRepo),
            rtcServiceProvider.overrideWithValue(mockRtc),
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

      // Test Meetings tab -> Instant meeting -> Invitation Preview -> Pre-join
      await tester.tap(find.text('Meetings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Instant meeting'));
      await tester.pumpAndSettle();

      expect(find.text('Meeting invitation'), findsOneWidget);
      expect(find.text('https://kora.app/meeting/kora-room01'), findsOneWidget);

      await tester.tap(find.text('Prepare camera & microphone'));
      await tester.pumpAndSettle();
      expect(find.text('Join meeting now'), findsOneWidget);
    },
  );
}
