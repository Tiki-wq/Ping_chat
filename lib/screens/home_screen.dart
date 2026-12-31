import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../chat_locks.dart';
import '../keep_native.dart' if (dart.library.js_interop) '../keep_web.dart';
import '../models.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/create_button.dart';
import '../widgets/feedback_button.dart';
import '../widgets/menu.dart';
import 'calls_screen.dart';
import 'chats_screen.dart';
import 'friends_screen.dart';
import 'me_screen.dart';
import 'profile_screen.dart';

/// The four tabs of Ping.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.service, this.addUsername});

  final ChatService service;

  /// Set when Ping was opened with somebody's invite link.
  final String? addUsername;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _chats = ValueNotifier<List<Conversation>>(const []);
  int _tab = 0;

  /// The feedback button makes room while you scroll down.
  bool _smallButton = false;

  /// Tabs are only built once you open them, and stay alive after that.
  final Set<int> _opened = {0};

  /// So one link opens one profile, not one after every sign-in.
  static bool _usedLink = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _openLink());
    keepStorage();
  }

  @override
  void dispose() {
    _chats.dispose();
    super.dispose();
  }

  Future<void> _openLink() async {
    final username = widget.addUsername;
    if (username == null || _usedLink) return;
    _usedLink = true;
    try {
      final user = await widget.service.findByUsername(username);
      if (!mounted) return;
      if (user == null) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Nobody has that username.')));
      } else if (user.id != widget.service.me?.id) {
        openProfile(context, widget.service, user);
      }
    } catch (_) {}
  }

  void _open(int tab) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _tab = tab;
      _smallButton = false;
      _opened.add(tab);
    });
  }

  Future<void> _create() async {
    await showCreateMenu(context, widget.service, _chats.value);
    // A new note shows right away.
    if (mounted) setState(() {});
  }

  bool _scrolled(UserScrollNotification scroll) {
    if (scroll.metrics.axis != Axis.vertical) return false;
    final small = switch (scroll.direction) {
      ScrollDirection.reverse => true,
      ScrollDirection.forward => false,
      ScrollDirection.idle => _smallButton,
    };
    if (small != _smallButton) setState(() => _smallButton = small);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final myId = widget.service.me?.id;
    final screens = [
      ChatsScreen(service: widget.service, chats: _chats, onCreate: _create),
      FriendsScreen(service: widget.service, chats: _chats),
      CallsScreen(service: widget.service),
      MeScreen(service: widget.service),
    ];
    final still = MediaQuery.disableAnimationsOf(context);
    final pages = Stack(
      fit: StackFit.expand,
      children: [
        for (final (i, screen) in screens.indexed)
          if (_opened.contains(i))
            // Fades between tabs, and keeps the hidden ones where they were.
            ExcludeFocus(
              excluding: i != _tab,
              child: IgnorePointer(
                ignoring: i != _tab,
                child: ExcludeSemantics(
                  excluding: i != _tab,
                  child: AnimatedOpacity(
                    opacity: i == _tab ? 1 : 0,
                    duration: Duration(milliseconds: still ? 0 : 200),
                    child: AnimatedScale(
                      scale: i == _tab ? 1 : 0.985,
                      duration: Duration(milliseconds: still ? 0 : 200),
                      curve: Curves.easeOut,
                      child: TickerMode(enabled: i == _tab, child: screen),
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
    final body = Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<UserScrollNotification>(
            onNotification: _scrolled, child: pages),
        Builder(
          // Above the bar, which floats over the page.
          builder: (context) => Positioned(
            right: 16,
            bottom: 14 + MediaQuery.paddingOf(context).bottom,
            child: FeedbackButton(
              isSmall: _smallButton,
              onTap: () =>
                  giveFeedback(context, widget.service, _NavBar._tabs[_tab].$1),
            ),
          ),
        ),
      ],
    );
    final bar = ListenableBuilder(
      listenable: Listenable.merge(
          [_chats, widget.service.friends, ChatLocks.instance]),
      builder: (context, _) => _NavBar(
        tab: _tab,
        onTab: _open,
        unread: _chats.value
            .where((c) =>
                (c.unread[myId] ?? 0) > 0 &&
                !c.archivedBy.contains(myId) &&
                !ChatLocks.instance.isHidden(c.id))
            .length,
        requests: widget.service.friends.value.incoming.length,
        isSide: MediaQuery.sizeOf(context).width >= 760,
      ),
    );
    if (MediaQuery.sizeOf(context).width >= 760) {
      return ColoredBox(
        color: colors.background,
        child: Row(children: [bar, Expanded(child: body)]),
      );
    }
    return Scaffold(extendBody: true, body: body, bottomNavigationBar: bar);
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({
    required this.tab,
    required this.onTab,
    required this.unread,
    required this.requests,
    required this.isSide,
  });

  final int tab;
  final ValueChanged<int> onTab;
  final int unread;
  final int requests;

  /// On the left on wide screens, at the bottom on phones.
  final bool isSide;

  static const _tabs = [
    ('Chats', CupertinoIcons.chat_bubble_2, CupertinoIcons.chat_bubble_2_fill),
    ('Friends', CupertinoIcons.person_2, CupertinoIcons.person_2_fill),
    ('Calls', CupertinoIcons.phone, CupertinoIcons.phone_fill),
    (
      'Me',
      CupertinoIcons.person_crop_circle,
      CupertinoIcons.person_crop_circle_fill
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final items = [
      for (final (i, (label, icon, filled)) in _tabs.indexed)
        _item(context, colors, i, label, i == tab ? filled : icon, _badge(i)),
    ];
    if (!isSide) {
      return SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Container(
          height: 66,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colors.isDark ? colors.incoming : colors.text,
            borderRadius: BorderRadius.circular(33),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x3D111318),
                  blurRadius: 28,
                  offset: Offset(0, 10)),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            // Gets smaller as a whole on the narrowest phones.
            child: LayoutBuilder(builder: (context, space) {
              final narrow = space.maxWidth < 330;
              return FittedBox(
                child: SizedBox(
                  width: narrow ? 304 : space.maxWidth,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final (i, (label, icon, filled)) in _tabs.indexed)
                        _pill(context, i, label, i == tab ? filled : icon,
                            _badge(i),
                            narrow: narrow),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      );
    }
    return Material(
      color: colors.field,
      child: SafeArea(
        right: false,
        child: SizedBox(
          width: 92,
          child: Column(
            children: [
              const SizedBox(height: 18),
              Image.asset('assets/logo.png',
                  width: 40, height: 40, excludeFromSemantics: true),
              const SizedBox(height: 22),
              for (final item in items) SizedBox(height: 74, child: item),
            ],
          ),
        ),
      ),
    );
  }

  int _badge(int i) => switch (i) { 0 => unread, 1 => requests, _ => 0 };

  /// One tab of the floating bar. Only the open one shows its name.
  Widget _pill(
      BuildContext context, int i, String label, IconData icon, int badge,
      {required bool narrow}) {
    final selected = i == tab;
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      selected: selected,
      label: badge > 0 ? '$label, $badge new' : label,
      excludeSemantics: true,
      onTap: () => onTab(i),
      child: InkWell(
        onTap: () => onTab(i),
        borderRadius: BorderRadius.circular(25),
        child: AnimatedContainer(
          duration: Duration(milliseconds: still ? 0 : 220),
          curve: Curves.easeOut,
          height: 50,
          constraints: BoxConstraints(minWidth: narrow ? 54 : 62),
          padding: EdgeInsets.symmetric(horizontal: narrow ? 14 : 18),
          decoration: BoxDecoration(
            color: selected ? AppColors.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(25),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Badge(
                isLabelVisible: badge > 0 && !selected,
                backgroundColor: AppColors.danger,
                textColor: Colors.white,
                label: Text(badge > 99 ? '99+' : '$badge'),
                child: Icon(icon,
                    size: 24,
                    color: selected ? Colors.white : const Color(0xFFC3C8D6)),
              ),
              AnimatedSize(
                duration: Duration(milliseconds: still ? 1 : 220),
                curve: Curves.easeOut,
                child: selected
                    ? Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(label,
                            maxLines: 1,
                            // The bar can't grow, so very large text stops here.
                            textScaler: MediaQuery.textScalerOf(context)
                                .clamp(maxScaleFactor: 1.15),
                            style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Colors.white)),
                      )
                    : const SizedBox(height: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(BuildContext context, AppColors colors, int i, String label,
      IconData icon, int badge) {
    final selected = i == tab;
    final color = selected ? iconTint(colors) : colors.secondary;
    return Semantics(
      button: true,
      selected: selected,
      label: badge > 0 ? '$label, $badge new' : label,
      excludeSemantics: true,
      onTap: () => onTab(i),
      child: InkResponse(
        onTap: () => onTab(i),
        radius: 40,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedScale(
              scale: selected ? 1.12 : 1,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutBack,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.accent.withAlpha(colors.isDark ? 60 : 30)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Badge(
                  isLabelVisible: badge > 0,
                  backgroundColor: AppColors.danger,
                  textColor: Colors.white,
                  label: Text(badge > 99 ? '99+' : '$badge'),
                  child: Icon(icon, size: 24, color: color),
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(label,
                maxLines: 1,
                // The bar can't grow, so very large text stops here.
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: 1.15),
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: color)),
          ],
        ),
      ),
    );
  }
}
