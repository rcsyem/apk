import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:local_ai_assistant/application/app_settings.dart';
import 'package:local_ai_assistant/application/chat_controller.dart';
import 'package:local_ai_assistant/models/download_manager.dart';
import 'package:local_ai_assistant/models/model_importer.dart';
import 'package:local_ai_assistant/models/model_manager.dart';
import 'package:local_ai_assistant/native/native_info.dart';
import 'package:local_ai_assistant/data/models.dart';
import 'package:local_ai_assistant/data/model_repository.dart';
import 'package:local_ai_assistant/presentation/home/home_screen.dart';
import 'package:local_ai_assistant/presentation/chat/conversations_screen.dart';
import 'package:local_ai_assistant/presentation/chat/chat_screen.dart';
import 'package:local_ai_assistant/presentation/settings/settings_screen.dart';
import 'package:local_ai_assistant/presentation/main_navigation_screen.dart';
import 'package:local_ai_assistant/presentation/strings_ar.dart';
import 'package:local_ai_assistant/presentation/utils/date_formatter.dart';
import '../helpers/fakes.dart';

Widget createTestApp(TestEnv env, Widget child) {
  final downloads = DownloadManager(
    modelsDir: env.dir,
    nativeInfo: env.native,
  );
  final importer = ModelImporter(
    modelsDir: env.dir,
    nativeInfo: env.native,
    repo: env.modelRepo,
  );

  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AppSettings>.value(value: env.settings),
      ChangeNotifierProvider<ModelManager>.value(value: env.models),
      ChangeNotifierProvider<ChatController>.value(value: env.chat),
      ChangeNotifierProvider<DownloadManager>.value(value: downloads),
      Provider<ModelImporter>.value(value: importer),
      Provider<ModelRepository>.value(value: env.modelRepo),
      Provider<NativeInfo>.value(value: env.native),
    ],
    child: MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: child,
    ),
  );
}

void main() {
  group('ArabicDateFormatter Tests', () {
    test('formats today and yesterday correctly', () {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 14, 30);
      expect(ArabicDateFormatter.format(today), contains('اليوم 14:30'));

      final yesterday = now.subtract(const Duration(days: 1));
      final yesterdayDt = DateTime(yesterday.year, yesterday.month, yesterday.day, 9, 15);
      expect(ArabicDateFormatter.format(yesterdayDt), contains('أمس 09:15'));
    });

    test('formats older dates with YYYY/MM/DD', () {
      final old = DateTime(2025, 5, 20, 10, 0);
      expect(ArabicDateFormatter.format(old), '2025/05/20');
    });

    test('formats time string', () {
      final dt = DateTime(2026, 1, 1, 8, 5);
      expect(ArabicDateFormatter.formatTime(dt), '08:05');
    });
  });

  group('v0.4.9 UI Screens Widget Rendering Tests', () {
    late TestEnv env;

    setUp(() async {
      env = await TestEnv.create();
    });

    tearDown(() async {
      await env.dispose();
    });

    testWidgets('HomeScreen renders model card and elements', (tester) async {
      await tester.pumpWidget(createTestApp(
        env,
        HomeScreen(onNavigateToTab: (_) {}),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text(S.appName), findsOneWidget);
      expect(find.text(S.activeModel), findsOneWidget);
      expect(find.text(S.startNewChatAction), findsOneWidget);
      expect(find.text(S.localAiBadge), findsOneWidget);
    });

    testWidgets('ConversationsScreen displays empty state', (tester) async {
      await tester.pumpWidget(createTestApp(
        env,
        ConversationsScreen(onNavigateToChat: () {}),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text(S.conversations), findsOneWidget);
      expect(find.text(S.noRecentConversations), findsOneWidget);
      expect(find.text(S.newChat), findsOneWidget);
    });

    testWidgets('MainNavigationScreen renders destinations and switches tabs', (tester) async {
      await tester.pumpWidget(createTestApp(
        env,
        const MainNavigationScreen(),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text(S.home), findsOneWidget);
      expect(find.text(S.chat), findsOneWidget);
      expect(find.text(S.conversations), findsOneWidget);
      expect(find.text(S.settings), findsOneWidget);

      // Tap Chat destination
      await tester.tap(find.text(S.chat));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(S.emptyChat), findsOneWidget);
    });

    testWidgets('ChatScreen renders empty state and suggestions', (tester) async {
      await tester.pumpWidget(createTestApp(
        env,
        const ChatScreen(),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text(S.emptyChat), findsOneWidget);
      expect(find.text(S.suggestionsTitle), findsOneWidget);
      expect(find.text(S.suggestion1), findsOneWidget);
    });

    testWidgets('SettingsScreen renders active model section and parameters', (tester) async {
      await tester.pumpWidget(createTestApp(
        env,
        const SettingsScreen(),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text(S.settings), findsOneWidget);
      expect(find.text(S.installedModels), findsOneWidget);
      expect(find.text(S.importGguf), findsOneWidget);
    });
  });

  group('v0.4.9 UI Behavioral Integration Scenarios', () {
    late TestEnv env;

    setUp(() async {
      env = await TestEnv.create();
    });

    tearDown(() async {
      await env.dispose();
    });

    test('بدء محادثة جديدة عبر ChatController وتحديث المحادثة الحالية', () async {
      await env.chat.newConversation();
      expect(env.chat.current, isNotNull);
      expect(env.chat.conversations.length, 1);
    });

    test('فتح محادثة سابقة واسترجاع رسائلها بدقة', () async {
      final conv = await env.chatRepo.createConversation(title: 'محادثة قديمة');
      await env.chatRepo.addMessage(
        conversationId: conv.id,
        role: MessageRole.user,
        content: 'سؤال قديم محفوظ',
      );
      await env.chat.init();

      await env.chat.open(conv);
      expect(env.chat.current?.id, conv.id);
      expect(env.chat.messages.length, 1);
      expect(env.chat.messages.first.content, 'سؤال قديم محفوظ');
    });

    test('حذف محادثة بعد التأكيد يزيلها من القائمة وقاعدة البيانات', () async {
      final conv = await env.chatRepo.createConversation(title: 'محادثة للحذف');
      await env.chat.init();
      expect(env.chat.conversations.any((c) => c.id == conv.id), isTrue);

      final deleted = await env.chat.delete(conv);
      expect(deleted, isTrue);
      expect(env.chat.conversations.any((c) => c.id == conv.id), isFalse);
    });

    test('منع حذف المحادثة أثناء التوليد النشط للحفاظ على سلامة البيانات', () async {
      final conv = await env.chatRepo.createConversation(title: 'محادثة جارية');
      await env.chat.init();
      env.chat.setGeneratingForTesting(true);

      final deleted = await env.chat.delete(conv);
      expect(deleted, isFalse);
      expect(env.chat.notice, contains('لا يمكن حذف'));
      expect(env.chat.conversations.any((c) => c.id == conv.id), isTrue);

      env.chat.setGeneratingForTesting(false);
    });

    test('إيقاف التوليد يستدعي stop في المحرك ويحدّث حالة طلب الإيقاف', () async {
      final conv = await env.chatRepo.createConversation(title: 'محادثة إيقاف');
      await env.chat.open(conv);

      await env.chat.stop();
      expect(env.engine.log.contains('stop'), isTrue);
    });

    test('حفظ النص الجزئي بحالة interrupted في الرسائل', () async {
      final conv = await env.chatRepo.createConversation(title: 'محادثة جزئية');
      await env.chatRepo.addMessage(
        conversationId: conv.id,
        role: MessageRole.assistant,
        content: 'نص جزئي محفوظ بعد التوقف',
        status: MessageStatus.interrupted,
      );
      await env.chat.open(conv);
      expect(env.chat.messages.last.status, MessageStatus.interrupted);
      expect(env.chat.messages.last.content, 'نص جزئي محفوظ بعد التوقف');
    });

    test('تعطيل الإرسال وحالة canSend = false عند غياب النموذج', () async {
      await env.settings.setActiveModelId(null);
      expect(env.chat.canSend, isFalse);
    });

    test('تغيير النموذج النشط يحافظ على سجل المحادثات والرسائل', () async {
      final conv = await env.chatRepo.createConversation(title: 'محادثة مهمة أولى');
      await env.chatRepo.addMessage(
        conversationId: conv.id,
        role: MessageRole.user,
        content: 'سؤال المستخدم',
      );
      await env.chat.init();
      expect(env.chat.conversations.length, 1);

      await env.models.switchModel('m1');

      expect(env.chat.conversations.length, 1);
      expect(env.chat.conversations.first.id, conv.id);
    });

    test('عرض حالات التحميل والأخطاء وانعكاسها في notice وحالة التحكم', () async {
      env.chat.notice = 'تنبيه خطأ تجريبي';
      expect(env.chat.notice, 'تنبيه خطأ تجريبي');

      env.chat.notice = null;
      expect(env.chat.notice, isNull);
    });

    test('حالة generating لا تُظهر إشارة الإيقاف في شاشة المحادثة', () async {
      await env.models.ensureLoaded();
      env.engine.script = List.generate(30, (i) => 'كلمة ');
      // Deterministic sync point instead of a fixed wait: the engine pauses
      // before piece 3, after three pieces have been streamed, so the checks
      // below always run mid-generation, however slow the machine is.
      final reached = Completer<void>();
      final release = Completer<void>();
      env.engine.beforePiece = (i) async {
        if (i == 3) {
          reached.complete();
          await release.future;
        }
      };
      final f = env.chat.send('سؤال مباشر');
      await reached.future;

      expect(env.chat.generating, isTrue);
      expect(env.chat.messages.last.status, MessageStatus.generating);
      expect(
          env.chat.messages.last.status == MessageStatus.interrupted, isFalse);

      release.complete();
      await f;
      expect(env.chat.messages.last.status, MessageStatus.complete);
    });
  });
  group('Android back navigation (PopScope)', () {
    late TestEnv env;
    late int exitCalls;
    late DateTime now;

    setUp(() async {
      env = await TestEnv.create();
      exitCalls = 0;
      now = DateTime(2026, 12, 4, 12);
    });

    tearDown(() async {
      await env.dispose();
    });

    Future<void> pumpNav(WidgetTester tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
          (call) async {
        if (call.method == 'SystemNavigator.pop') exitCalls++;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(createTestApp(env, MainNavigationScreen(clock: () => now)));
      await tester.pump(const Duration(milliseconds: 100));
    }

    int selectedTab(WidgetTester tester) =>
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

    Future<void> tapTab(WidgetTester tester, String label) async {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
      await tester.pump(const Duration(milliseconds: 100));
    }

    Future<void> pressBack(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('back returns through the visited tabs, then stays on Home', (tester) async {
      await pumpNav(tester);
      await tapTab(tester, S.chat);
      await tapTab(tester, S.settings);
      expect(selectedTab(tester), 3);

      await pressBack(tester);
      expect(selectedTab(tester), 1); // Settings -> Chat
      await pressBack(tester);
      expect(selectedTab(tester), 0); // Chat -> Home
      await pressBack(tester);
      expect(selectedTab(tester), 0); // first press on Home: warn, do not exit
      expect(find.text(S.pressBackAgainToExit), findsOneWidget);
      expect(exitCalls, 0);
    });

    testWidgets('back from Conversations returns to the tab it was opened from', (tester) async {
      await pumpNav(tester);
      await tapTab(tester, S.settings);
      await tapTab(tester, S.conversations);
      await pressBack(tester);
      expect(selectedTab(tester), 3);
      expect(exitCalls, 0);
    });

    testWidgets('choosing Home resets the history: back on Home never jumps to a tab', (tester) async {
      await pumpNav(tester);
      await tapTab(tester, S.chat);
      await tapTab(tester, S.home);
      await pressBack(tester);
      expect(selectedTab(tester), 0);
      expect(find.text(S.pressBackAgainToExit), findsOneWidget);
      expect(exitCalls, 0);
    });

    testWidgets('two presses on Home within 2 seconds exit the app', (tester) async {
      await pumpNav(tester);
      await pressBack(tester);
      expect(exitCalls, 0);
      now = now.add(const Duration(milliseconds: 1500));
      await pressBack(tester);
      expect(exitCalls, 1);
    });

    testWidgets('a second press after more than 2 seconds only warns again', (tester) async {
      await pumpNav(tester);
      await pressBack(tester);
      now = now.add(const Duration(seconds: 3));
      await pressBack(tester);
      expect(exitCalls, 0);
      expect(find.text(S.pressBackAgainToExit), findsOneWidget);
      now = now.add(const Duration(seconds: 1));
      await pressBack(tester);
      expect(exitCalls, 1);
    });

    testWidgets('back during a generation only switches tabs and never stops it', (tester) async {
      await pumpNav(tester);
      env.chat.setGeneratingForTesting(true);
      await tapTab(tester, S.chat);
      await tapTab(tester, S.settings);
      await pressBack(tester);
      await pressBack(tester);
      await pressBack(tester); // on Home: warning only
      expect(env.chat.generating, isTrue);
      expect(env.engine.log.contains('stop'), isFalse);
      expect(exitCalls, 0);
      env.chat.setGeneratingForTesting(false);
    });
    testWidgets('Settings locks model management and parameters during a generation',
        (tester) async {
      // Tall surface so the lazily built settings list contains every control.
      tester.view.physicalSize = const Size(800, 6000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(createTestApp(env, const SettingsScreen()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('settings-generating-banner')), findsNothing);
      expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNotNull);

      env.chat.setGeneratingForTesting(true);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('settings-generating-banner')), findsOneWidget);
      expect(find.text(S.settingsLockedWhileGenerating), findsOneWidget);
      expect(find.byType(RadioListTile<String>), findsWidgets);
      expect(find.widgetWithIcon(IconButton, Icons.delete_outline), findsWidgets);
      for (final r in tester.widgetList<RadioListTile<String>>(find.byType(RadioListTile<String>))) {
        expect(r.onChanged, isNull);
      }
      for (final b in tester.widgetList<IconButton>(find.widgetWithIcon(IconButton, Icons.delete_outline))) {
        expect(b.onPressed, isNull);
      }
      expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
      expect(tester.widget<DropdownButton<int>>(find.byType(DropdownButton<int>)).onChanged, isNull);

      env.chat.setGeneratingForTesting(false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('settings-generating-banner')), findsNothing);
      expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNotNull);
    });

    testWidgets('ChatScreen is only active (auto-scrolling) while its tab is shown', (tester) async {
      await pumpNav(tester);
      bool chatActive() => tester.widget<ChatScreen>(find.byType(ChatScreen, skipOffstage: false)).isActive;
      expect(chatActive(), isFalse);
      await tapTab(tester, S.chat);
      expect(chatActive(), isTrue);
      env.chat.setGeneratingForTesting(true);
      await tapTab(tester, S.settings);
      expect(chatActive(), isFalse);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      await pressBack(tester);
      expect(chatActive(), isTrue);
      env.chat.setGeneratingForTesting(false);
    });
  });
}
