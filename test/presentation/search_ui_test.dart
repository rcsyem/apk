import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:local_ai_assistant/data/models.dart';
import 'package:local_ai_assistant/presentation/chat/chat_screen.dart';
import 'package:local_ai_assistant/presentation/settings/byok_section.dart';
import 'package:local_ai_assistant/presentation/settings/settings_screen.dart';
import 'package:local_ai_assistant/presentation/strings_ar.dart';
import 'package:local_ai_assistant/search/byok/api_key_store.dart';
import 'package:local_ai_assistant/search/byok/byok_provider.dart';
import 'package:local_ai_assistant/search/evidence_prompt.dart';
import 'package:local_ai_assistant/search/query_privacy.dart';
import 'package:local_ai_assistant/search/search_coordinator.dart';
import 'package:local_ai_assistant/search/search_models.dart';
import 'package:local_ai_assistant/application/app_settings.dart';
import '../helpers/fake_search.dart';
import '../helpers/fakes.dart';
import 'ui_screens_test.dart' show createTestApp;

Future<void> settle(WidgetTester tester) async {
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  group('Chat 🌐 toggle', () {
    late TestEnv env;
    setUp(() async {
      env = await TestEnv.create(
        search: (engine) => SearchCoordinator(
            generate: engine.generate, router: SearchRouter([FakeConnector()])),
      );
    });
    tearDown(() => env.dispose());

    testWidgets(
        'first use explains what leaves the device, once; toggle is per message',
        (tester) async {
      await tester.pumpWidget(createTestApp(env, const ChatScreen()));
      await settle(tester);
      final toggle = find.byKey(const Key('webSearchToggle'));
      expect(toggle, findsOneWidget);
      expect(find.text(S.webSearchArmedHint), findsNothing);

      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(S.searchNoticeTitle), findsOneWidget);
      expect(find.textContaining('عنوان IP'), findsOneWidget);
      await tester.tap(find.text(S.searchNoticeAccept));
      await settle(tester);
      expect(env.settings.searchNoticeAcknowledged, isTrue);
      expect(env.chat.searchArmed, isTrue);
      expect(find.text(S.webSearchArmedHint), findsOneWidget);

      // Off and on again: no second explanation.
      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 100));
      expect(env.chat.searchArmed, isFalse);
      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(S.searchNoticeTitle), findsNothing);
      expect(env.chat.searchArmed, isTrue);
    });

    testWidgets('declining the explanation leaves search off', (tester) async {
      await tester.pumpWidget(createTestApp(env, const ChatScreen()));
      await settle(tester);
      await tester.tap(find.byKey(const Key('webSearchToggle')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text(S.cancel));
      await settle(tester);
      expect(env.chat.searchArmed, isFalse);
      expect(env.settings.searchNoticeAcknowledged, isFalse);
    });

    testWidgets('review dialog shows reasons, allows editing, returns the edit',
        (tester) async {
      await tester.pumpWidget(createTestApp(env, const ChatScreen()));
      await settle(tester);
      final review = env.chat.reviewQuery;
      expect(review, isNotNull); // the chat screen installs the reviewer
      String? result = 'unset';
      review!(const QueryReviewRequest(
              query: 'مرض خالد',
              reasonsAr: ['يتعلق النص بشخص من محيطك وليس بموضوع عام'],
              providerNameAr: 'ويكيبيديا العربية'))
          .then((v) => result = v);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('queryReviewDialog')), findsOneWidget);
      expect(find.textContaining('شخص من محيطك'), findsOneWidget);
      expect(find.textContaining('لا يستطيع اكتشاف كل معلومة'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('queryReviewField')), 'أمراض شائعة');
      await tester.tap(find.byKey(const Key('queryReviewSend')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(result, 'أمراض شائعة');

      review(const QueryReviewRequest(
              query: 'x', reasonsAr: [], providerNameAr: 'ويكيبيديا العربية'))
          .then((v) => result = v);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text(S.searchKeepLocal));
      await tester.pump(const Duration(milliseconds: 300));
      expect(result, isNull);
    });

    testWidgets('global switch off hides 🌐', (tester) async {
      await tester.runAsync(() => env.settings.setWebSearchEnabled(false));
      await tester.pumpWidget(createTestApp(env, const ChatScreen()));
      await settle(tester);
      expect(find.byKey(const Key('webSearchToggle')), findsNothing);
    });

    testWidgets('an answer with sources shows a source card, not the raw block',
        (tester) async {
      final o = SearchOutcome.results(
          'القاهرة',
          [
            Evidence(
              sourceId: 'w:1',
              title: 'القاهرة',
              url: Uri.parse(
                  'https://ar.wikipedia.org/wiki/%D8%A7%D9%84%D9%82%D8%A7%D9%87%D8%B1%D8%A9'),
              snippet: 'x',
              retrievedAt: DateTime.utc(2026, 12, 4),
              licenseId: 'CC BY-SA 4.0',
              licenseUrl: Uri.parse(
                  'https://creativecommons.org/licenses/by-sa/4.0/deed.ar'),
              sourceType: SourceType.encyclopedia,
              providerNameAr: 'ويكيبيديا العربية',
            ),
          ],
          'ويكيبيديا العربية');
      await tester.runAsync(() async {
        final c = await env.chatRepo.createConversation(title: 'ت');
        await env.chatRepo.addMessage(
            conversationId: c.id, role: MessageRole.user, content: 'سؤال');
        await env.chatRepo.addMessage(
            conversationId: c.id,
            role: MessageRole.assistant,
            content: EvidencePrompt.append(
                'القاهرة عاصمة مصر [1].', EvidencePrompt.resultsBlock(o)));
        await env.chat.open(c);
      });
      await tester.pumpWidget(createTestApp(env, const ChatScreen()));
      await settle(tester);
      expect(find.byKey(const Key('sourcesCard')), findsOneWidget);
      expect(find.text('القاهرة عاصمة مصر [1].'), findsOneWidget);
      expect(find.text('[1] القاهرة'), findsOneWidget);
      expect(find.textContaining('CC BY-SA 4.0'), findsOneWidget);
    });

    testWidgets(
        'an answer saved in the old format gets the rewrite notice from the card',
        (tester) async {
      const m = EvidencePrompt.marker;
      await tester.runAsync(() async {
        final c = await env.chatRepo.createConversation(title: 'ت');
        await env.chatRepo.addMessage(
            conversationId: c.id, role: MessageRole.user, content: 'سؤال');
        await env.chatRepo.addMessage(
            conversationId: c.id,
            role: MessageRole.assistant,
            content: 'رد [1].\n\n${m}استُخدم بحث خارجي.\nالمصادر:\n'
                '[1] أ | https://ar.wikipedia.org/wiki/x\n'
                'تاريخ الاسترجاع: 2026-12-04 · النصوص من ويكيبيديا العربية متاحة بموجب CC BY-SA 4.0: '
                'https://creativecommons.org/licenses/by-sa/4.0/deed.ar');
        await env.chat.open(c);
      });
      await tester.pumpWidget(createTestApp(env, const ChatScreen()));
      await settle(tester);
      expect(find.byKey(const Key('sourcesCard')), findsOneWidget);
      expect(find.byKey(const Key('sourcesModifiedNotice')), findsOneWidget);
      expect(find.text(S.sourcesModifiedNotice), findsOneWidget);
    });

    testWidgets(
        'source card shows revision, authors, license URI and rewrite notice',
        (tester) async {
      final o = SearchOutcome.results(
          'القاهرة',
          [
            Evidence(
              sourceId: 'w:1',
              title: 'القاهرة',
              url: Uri.parse('https://ar.wikipedia.org/wiki/x'),
              snippet: 'x',
              retrievedAt: DateTime.utc(2026, 12, 4),
              licenseId: 'CC BY-SA 4.0',
              licenseUrl:
                  Uri.parse('https://creativecommons.org/licenses/by-sa/4.0/'),
              sourceType: SourceType.encyclopedia,
              providerNameAr: 'ويكيبيديا العربية',
              revisionId: '7',
              revisionUrl:
                  Uri.parse('https://ar.wikipedia.org/w/index.php?oldid=7'),
              historyUrl: Uri.parse(
                  'https://ar.wikipedia.org/w/index.php?title=x&action=history'),
            ),
          ],
          'ويكيبيديا العربية');
      await tester.runAsync(() async {
        final c = await env.chatRepo.createConversation(title: 'ت');
        await env.chatRepo.addMessage(
            conversationId: c.id, role: MessageRole.user, content: 'سؤال');
        await env.chatRepo.addMessage(
            conversationId: c.id,
            role: MessageRole.assistant,
            content: EvidencePrompt.append(
                'القاهرة عاصمة مصر [1].', EvidencePrompt.resultsBlock(o)));
        await env.chat.open(c);
      });
      await tester.pumpWidget(createTestApp(env, const ChatScreen()));
      await settle(tester);
      expect(find.byKey(const Key('sourceRevision1')), findsOneWidget);
      expect(find.byKey(const Key('sourceAuthors1')), findsOneWidget);
      expect(find.text('https://ar.wikipedia.org/w/index.php?oldid=7'),
          findsOneWidget);
      expect(
          find.text(
              'https://ar.wikipedia.org/w/index.php?title=x&action=history'),
          findsOneWidget);
      final footer = tester
          .widget<SelectableText>(find.byKey(const Key('sourcesFooter')))
          .data!;
      expect(
          footer, contains('https://creativecommons.org/licenses/by-sa/4.0/'));
      expect(footer, contains(EvidencePrompt.modifiedPrefix));
      // The stored notice is used; the card does not add a second one.
      expect(find.byKey(const Key('sourcesModifiedNotice')), findsNothing);
    });
  });

  group('Settings: search + BYOK', () {
    late TestEnv env;
    setUp(() async => env = await TestEnv.create(
          search: (engine) => SearchCoordinator(
              generate: engine.generate,
              router: SearchRouter([FakeConnector()])),
        ));
    tearDown(() => env.dispose());

    testWidgets('search switch persists; BYOK says no provider is eligible yet',
        (tester) async {
      await tester.pumpWidget(createTestApp(env, const SettingsScreen()));
      await settle(tester);
      final sw = find.byKey(const Key('webSearchEnabledSwitch'));
      await tester.scrollUntilVisible(sw, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(
          find.descendant(of: sw, matching: find.byType(Switch)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(S.webSearchSettingTitle), findsOneWidget);
      await tester.tap(find.descendant(of: sw, matching: find.byType(Switch)));
      await settle(tester);
      expect(env.settings.webSearchEnabled, isFalse);
      expect(env.chat.searchAvailable, isFalse);
      await tester.scrollUntilVisible(find.byKey(const Key('byokSection')), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text(S.byokNoneEligible), findsOneWidget);
      expect(find.byKey(const Key('byokUnavailableChip')), findsOneWidget);
      expect(find.textContaining('Brave Search'), findsOneWidget);
      // Nothing suggests a key can be entered, saved or used.
      final section = find.byKey(const Key('byokSection'));
      expect(find.descendant(of: section, matching: find.byType(TextField)),
          findsNothing);
      expect(find.text(S.byokSave), findsNothing);
      expect(find.text(S.byokEnable), findsNothing);
      expect(find.text(S.byokSaved), findsNothing);
      expect(find.textContaining(S.byokSavedTail), findsNothing);
    });

    testWidgets('a provider whose review is not approved renders no key controls',
        (tester) async {
      for (final review in [
        ByokReview(
            reviewedOn: DateTime.utc(2026, 12, 5),
            termsAllowClientSideKey: false, // e.g. Brave: key must stay server-side
            supportsMobileApps: true,
            costAndQuotaDocumented: true,
            securityReviewed: true),
        ByokReview(
            reviewedOn: DateTime.utc(2026, 12, 5),
            termsAllowClientSideKey: true,
            supportsMobileApps: false,
            costAndQuotaDocumented: true,
            securityReviewed: true),
        ByokReview(
            reviewedOn: DateTime.utc(2026, 12, 5),
            termsAllowClientSideKey: true,
            supportsMobileApps: true,
            costAndQuotaDocumented: false,
            securityReviewed: true),
        ByokReview(
            reviewedOn: DateTime.utc(2026, 12, 5),
            termsAllowClientSideKey: true,
            supportsMobileApps: true,
            costAndQuotaDocumented: true,
            securityReviewed: false),
      ]) {
        final provider = ByokProvider(
          id: 'pending',
          nameAr: 'مزود قيد المراجعة',
          termsUrl: Uri.parse('https://example.com/terms'),
          costNoteAr: 'x',
          dataSentNoteAr: 'y',
          createConnector: (_) => FakeConnector(),
          review: review,
        );
        await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider<AppSettings>.value(value: env.settings),
            Provider<ApiKeyStore>.value(value: MemoryApiKeyStore()),
          ],
          child: MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    child:
                        ByokSection(providers: [provider], deferred: const []))),
          ),
        ));
        await settle(tester);
        expect(find.byType(TextField), findsNothing);
        expect(find.text('مزود قيد المراجعة'), findsNothing);
        expect(find.byKey(const Key('byokUnavailableChip')), findsOneWidget);
      }
    });

    testWidgets(
        'provider tile: save hides the key, shows last 4, enabling is separate; delete clears',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final store = MemoryApiKeyStore();
      var tested = 0;
      final provider = ByokProvider(
        id: 'demo',
        nameAr: 'مزود تجريبي',
        termsUrl: Uri.parse('https://example.com/terms'),
        costNoteAr: 'التكلفة على حسابك',
        dataSentNoteAr: 'يتلقى كلمات البحث وعنوان IP',
        createConnector: (_) => FakeConnector(),
        review: ByokReview(
            reviewedOn: DateTime.utc(2026, 12, 5),
            termsAllowClientSideKey: true,
            supportsMobileApps: true,
            costAndQuotaDocumented: true,
            securityReviewed: true),
        testConnection: (k) async {
          tested++;
          return k == 'sk_demo_ABCDEFGH9876';
        },
      );
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<AppSettings>.value(value: env.settings),
          Provider<ApiKeyStore>.value(value: store),
        ],
        child: MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child:
                      ByokSection(providers: [provider], deferred: const []))),
        ),
      ));
      await settle(tester);
      final field = find.byKey(const Key('byok-field-demo'));
      expect(tester.widget<TextField>(field).obscureText, isTrue);
      final sw = find.byType(Switch);
      expect(tester.widget<Switch>(sw).onChanged,
          isNull); // no key -> cannot enable

      await tester.enterText(field, 'bad key');
      await tester.tap(find.text(S.byokSave));
      await settle(tester);
      expect(await tester.runAsync(() => store.hasKey('demo')), isFalse);

      await tester.enterText(field, 'sk_demo_ABCDEFGH9876');
      await tester.tap(find.text(S.byokSave));
      await settle(tester);
      await settle(tester);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(find.textContaining('9876'), findsOneWidget);
      expect(find.textContaining('ABCDEFGH'), findsNothing);
      expect(
          tester.widget<Switch>(sw).value, isFalse); // saving does not enable
      expect(
          await tester
              .runAsync(() => env.settings.isByokProviderEnabled('demo')),
          isFalse);

      // Connection test only after explicit confirmation.
      await tester.tap(find.text(S.byokTest));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tested, 0);
      await tester.tap(find.widgetWithText(FilledButton, S.byokTest));
      await settle(tester);
      expect(tested, 1);

      await tester.tap(find.text(S.byokDelete));
      await settle(tester);
      await settle(tester);
      expect(await tester.runAsync(() => store.hasKey('demo')), isFalse);
      expect(find.textContaining('9876'), findsNothing);
    });
  });
}
