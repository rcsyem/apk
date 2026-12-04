import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'chat/chat_screen.dart';
import 'chat/conversations_screen.dart';
import 'home/home_screen.dart';
import 'settings/settings_screen.dart';
import 'strings_ar.dart';

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key, this.clock = DateTime.now});

  /// Time source for the double-press-to-exit window (replaceable in tests).
  final DateTime Function() clock;

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  static const int _homeIndex = 0;
  static const Duration _exitWindow = Duration(seconds: 2);

  int _currentIndex = _homeIndex;

  /// Tabs visited before the current one, most recent last. Each tab appears at
  /// most once, so the history never grows beyond the number of tabs.
  final List<int> _tabHistory = [];
  DateTime? _lastBackOnHome;

  void _setTab(int index) {
    if (_currentIndex == index) return;
    setState(() {
      if (index == _homeIndex) {
        _tabHistory.clear(); // Home is the root: back from Home asks before exiting
      } else {
        _tabHistory
          ..remove(index)
          ..remove(_currentIndex)
          ..add(_currentIndex);
      }
      _currentIndex = index;
      _lastBackOnHome = null;
    });
  }

  /// Android back: only changes the visible tab, it never stops or cancels a
  /// generation (the chat state lives in ChatController, not in this widget).
  /// 1. previous tab from the history, if any;
  /// 2. otherwise go to Home;
  /// 3. on Home: exit only on a second press within [_exitWindow].
  void _handleBack() {
    if (_tabHistory.isNotEmpty) {
      setState(() {
        _currentIndex = _tabHistory.removeLast();
        _lastBackOnHome = null;
      });
      return;
    }
    if (_currentIndex != _homeIndex) {
      setState(() {
        _currentIndex = _homeIndex;
        _lastBackOnHome = null;
      });
      return;
    }
    final now = widget.clock();
    final last = _lastBackOnHome;
    if (last != null && now.difference(last) <= _exitWindow) {
      _lastBackOnHome = null;
      SystemNavigator.pop();
      return;
    }
    _lastBackOnHome = now;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text(S.pressBackAgainToExit),
        duration: _exitWindow,
      ));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        body: IndexedStack(
          index: _currentIndex,
          children: [
            HomeScreen(onNavigateToTab: _setTab),
            ChatScreen(
              isActive: _currentIndex == 1,
              onNavigateToSettings: () => _setTab(3),
            ),
            ConversationsScreen(onNavigateToChat: () => _setTab(1)),
            const SettingsScreen(),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: _setTab,
          elevation: 3,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: S.home,
            ),
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline),
              selectedIcon: Icon(Icons.chat_bubble),
              label: S.chat,
            ),
            NavigationDestination(
              icon: Icon(Icons.forum_outlined),
              selectedIcon: Icon(Icons.forum),
              label: S.conversations,
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: S.settings,
            ),
          ],
        ),
      ),
    );
  }
}
