import 'dart:async';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../admin.dart';
import '../models.dart';
import '../people.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../time_format.dart';
import '../widgets/avatar.dart';
import '../widgets/card_list.dart';
import '../widgets/emoji_text.dart';
import '../widgets/feedback_button.dart' show ChoicePill;
import '../widgets/menu.dart';
import '../widgets/motion.dart';
import '../widgets/person_tile.dart';
import '../widgets/pull_to_refresh.dart';
import '../widgets/settings_list.dart';
import '../widgets/verified.dart';
import 'announce_screen.dart';
import 'feedback_screen.dart';
import 'profile_screen.dart';

PreferredSizeWidget _bar(BuildContext context, String title) {
  final colors = AppColors.of(context);
  return AppBar(
    backgroundColor: colors.background,
    surfaceTintColor: Colors.transparent,
    centerTitle: true,
    leading: IconButton(
      tooltip: 'Back',
      icon: Icon(CupertinoIcons.back, color: colors.tint, size: 30),
      onPressed: () => Navigator.of(context).pop(),
    ),
    title: Text(title,
        style: TextStyle(
            fontSize: 17, fontWeight: FontWeight.w600, color: colors.text)),
  );
}

/// How Ping is doing, and what needs you. The database refuses everyone who
/// is not listed under "admins".
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, required this.service});

  final ChatService service;

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> with WidgetsBindingObserver {
  static const _every = Duration(seconds: 10);

  /// The pages that open from here follow it too.
  final _live = ValueNotifier<AdminView?>(null);
  Timer? _timer;
  bool _failed = false;
  bool _busy = false;

  /// Null if it is not known.
  bool? _closed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _timer = Timer.periodic(_every, (_) {
      // Nobody is looking while Ping is in the background.
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) _load();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _live.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy) return;
    _busy = true;
    try {
      final view =
          await widget.service.adminView().timeout(const Duration(seconds: 15));
      if (!mounted) return;
      _live.value = view;
      if (_failed) setState(() => _failed = false);
      final closed = await widget.service
          .isUpdating()
          .then<bool?>((v) => v)
          .catchError((Object _) => null);
      if (mounted && closed != _closed) setState(() => _closed = closed);
    } catch (_) {
      if (mounted && !_failed) setState(() => _failed = true);
    } finally {
      _busy = false;
    }
  }

  Future<void> _setClosed(bool closed) async {
    final messenger = ScaffoldMessenger.of(context);
    if (closed) {
      final sure = await confirm(context,
          title: 'Close Ping for now?',
          text: 'Everybody but the admins sees “Ping is getting an update”, '
              'and nobody can write or sign up until you open it again.',
          action: 'Close Ping');
      if (!sure || !mounted) return;
    }
    try {
      await widget.service.setUpdating(closed);
      if (mounted) setState(() => _closed = closed);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  Future<void> _push(Widget screen) async {
    await Navigator.of(context)
        .push(CupertinoPageRoute<void>(builder: (_) => screen));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
      valueListenable: _live, builder: (context, view, _) => _page(view));

  Widget _page(AdminView? view) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: _bar(context, 'Admin'),
      body: view == null
          ? Center(
              child: _failed
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Could not load this page.',
                            style: TextStyle(
                                fontSize: 16, color: colors.secondary)),
                        const SizedBox(height: 14),
                        PillButton('Try again', onTap: _load),
                      ],
                    )
                  : const CupertinoActivityIndicator())
          : PullToRefresh(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.only(
                    bottom: 24 + MediaQuery.paddingOf(context).bottom),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Column(
                      children: [
                        Row(children: [
                          _count(colors, view.people, 'People',
                              onTap: () => _push(_EveryoneScreen(
                                  service: widget.service, live: _live))),
                          const SizedBox(width: 10),
                          _count(colors, view.online, 'Online now',
                              list: _Who.online),
                        ]),
                        const SizedBox(height: 10),
                        IntrinsicHeight(
                            child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                              _count(colors, view.today, 'Active in 24 hours',
                                  list: _Who.active),
                              const SizedBox(width: 10),
                              _count(colors, view.fresh, 'New in 7 days',
                                  list: _Who.joined),
                            ])),
                      ],
                    ),
                  ),
                  if (view.who case final who?) ...[
                    _joined(colors, who.joined),
                    _activity(colors, who.activity),
                  ],
                  SettingsGroup(
                      rows: [
                        SettingsRow(
                          icon: CupertinoIcons.speaker_2_fill,
                          color: const Color(0xFF7A4DF3),
                          label: 'Write to everybody',
                          onTap: () => _push(AnnounceScreen(
                              service: widget.service, people: view.people)),
                        ),
                        SettingsRow(
                          icon: CupertinoIcons.flag_fill,
                          color: const Color(0xFFD4303A),
                          label: 'Reports',
                          value: view.openReports == 0
                              ? null
                              : '${view.openReports}',
                          onTap: () => _push(_ReportsScreen(
                              service: widget.service, live: _live)),
                        ),
                        SettingsRow(
                          icon: CupertinoIcons.text_bubble_fill,
                          color: const Color(0xFF1B8549),
                          label: 'Feedback',
                          value: view.feedback == 0 ? null : '${view.feedback}',
                          onTap: () =>
                              _push(FeedbackScreen(service: widget.service)),
                        ),
                        SettingsRow(
                          icon: CupertinoIcons.checkmark_seal_fill,
                          color: const Color(0xFF2F6BFF),
                          label: 'Verified people',
                          value: '${view.verified.length}',
                          onTap: () => _push(_BadgesScreen(
                              service: widget.service, live: _live)),
                        ),
                      ],
                      note: _failed
                          ? 'No connection. These numbers may be old.'
                          : 'Only you can see this page. It keeps itself up to '
                              'date, and never shows what people write to each '
                              'other.'),
                  if (_closed case final closed?)
                    SettingsGroup(
                        rows: [
                          SettingsRow(
                            icon: CupertinoIcons.wrench_fill,
                            color: const Color(0xFFB35900),
                            label: 'Closed for an update',
                            isOn: closed,
                            onChanged: _setClosed,
                          ),
                        ],
                        note: closed
                            ? 'Only admins can use Ping now. Don’t forget to '
                                'open it again.'
                            : 'Shows everybody “Ping is getting an update”.'),
                ],
              ),
            ),
    );
  }

  Widget _activity(AppColors colors, Map<String, int> activity) {
    Widget row(String key, String label, IconData icon, int color) =>
        SettingsRow(
            icon: icon,
            color: Color(color),
            label: label,
            value: '${activity[key] ?? 0}',
            onTap: () => _push(_WeekScreen(
                service: widget.service,
                live: _live,
                what: key,
                title: label)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 0),
          child: Text('In the last 24 hours',
              style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: colors.text)),
        ),
        SettingsGroup(rows: [
          row('messages', 'Messages sent', CupertinoIcons.chat_bubble_fill,
              0xFF2F6BFF),
          row('chats', 'Chats in use', CupertinoIcons.person_2_fill,
              0xFF7A4DF3),
          row('calls', 'Calls', CupertinoIcons.phone_fill, 0xFF1B8549),
          row('games', 'Games started', CupertinoIcons.game_controller_solid,
              0xFFC2500F),
        ]),
      ],
    );
  }

  void _show(_Who list) =>
      _push(_PeopleScreen(service: widget.service, live: _live, list: list));

  Widget _joined(AppColors colors, List<AdminPerson> people) => Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 10, 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Just joined',
                        style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: colors.text)),
                  ),
                  if (people.length > 3)
                    TextButton(
                        onPressed: () => _show(_Who.joined),
                        child: const Text('See all',
                            style: TextStyle(
                                fontSize: 15.5, fontWeight: FontWeight.w600)))
                  else
                    const SizedBox(height: 40),
                ],
              ),
            ),
            if (people.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Text(_Who.joined.empty,
                    style: TextStyle(fontSize: 15, color: colors.secondary)),
              )
            else
              CardGroup(children: [
                for (final p in people.take(3))
                  _PersonRow(
                      key: ValueKey(p.id), service: widget.service, person: p),
              ]),
          ],
        ),
      );

  Widget _count(AppColors colors, int value, String label,
      {_Who? list, VoidCallback? onTap}) {
    final canOpen = _live.value?.who != null;
    final card = _number(colors, value, label, canOpen);
    return Expanded(
        child: canOpen
            ? Pressable(
                label: '$value $label',
                onTap: onTap ?? () => _show(list!),
                child: card)
            : card);
  }

  Widget _number(AppColors colors, int value, String label, bool canOpen) =>
      MergeSemantics(
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
          decoration: BoxDecoration(
              color: colors.field, borderRadius: BorderRadius.circular(24)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('$value',
                        style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: colors.text)),
                  ),
                  if (canOpen)
                    Icon(CupertinoIcons.chevron_right,
                        size: 16, color: colors.secondary),
                ],
              ),
              Text(label,
                  style: TextStyle(fontSize: 14, color: colors.secondary)),
            ],
          ),
        ),
      );
}

enum _Who {
  online('Online now', 'Nobody else is online right now.'),
  active('Active in 24 hours', 'Nobody was here in the last 24 hours.'),
  joined('Just joined', 'Nobody joined in the last 7 days.');

  const _Who(this.title, this.empty);

  final String title;
  final String empty;

  List<AdminPerson> of(AdminPeople who) => switch (this) {
        online => who.online,
        active => who.active,
        joined => who.joined,
      };
}

class _PersonRow extends StatelessWidget {
  const _PersonRow(
      {super.key,
      required this.service,
      required this.person,
      this.isOnline = false});

  final ChatService service;
  final AdminPerson person;
  final bool isOnline;

  @override
  Widget build(BuildContext context) => PersonTile(
        id: person.id,
        name: person.name,
        detail: [
          '@${person.username}',
          if (isOnline) 'Online' else if (person.at case final at?) agoText(at),
        ].join(' · '),
        onTap: () => openProfile(
            context,
            service,
            AppUser(
                id: person.id, name: person.name, username: person.username)),
        trailing: [
          if (isOnline)
            Container(
              width: 11,
              height: 11,
              margin: const EdgeInsets.only(right: 8),
              decoration: const BoxDecoration(
                  color: Color(0xFF22A559), shape: BoxShape.circle),
            ),
        ],
      );
}

/// The people behind one of the numbers. It follows along while it is open.
class _PeopleScreen extends StatelessWidget {
  const _PeopleScreen(
      {required this.service, required this.live, required this.list});

  final ChatService service;
  final ValueListenable<AdminView?> live;
  final _Who list;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: _bar(context, list.title),
      body: ValueListenableBuilder(
        valueListenable: live,
        builder: (context, view, _) {
          final who = view?.who;
          final people = who == null ? const <AdminPerson>[] : list.of(who);
          final online = {...?who?.online.map((p) => p.id)};
          if (people.isEmpty) {
            return Center(
                child: Text(list.empty,
                    style: TextStyle(fontSize: 16, color: colors.secondary)));
          }
          return ListView(
            padding: EdgeInsets.only(
                top: 6, bottom: 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              CardGroup(children: [
                for (final p in people)
                  _PersonRow(
                      key: ValueKey(p.id),
                      service: service,
                      person: p,
                      isOnline: list != _Who.joined && online.contains(p.id)),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
                child: Text(
                    list == _Who.joined
                        ? 'People who came over from the old Ping are not in '
                            'this list.'
                        : 'People who hide when they are online are not in '
                            'this list.',
                    style: TextStyle(fontSize: 14, color: colors.secondary)),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// One number, day by day.
class _WeekScreen extends StatefulWidget {
  const _WeekScreen(
      {required this.service,
      required this.live,
      required this.what,
      required this.title});

  final ChatService service;
  final ValueListenable<AdminView?> live;
  final String what;
  final String title;

  @override
  State<_WeekScreen> createState() => _WeekScreenState();
}

class _WeekScreenState extends State<_WeekScreen> {
  List<int>? _days;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
    // Whenever the numbers on the page before this one are new.
    widget.live.addListener(_load);
  }

  @override
  void dispose() {
    widget.live.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final days = await widget.service.adminWeek(widget.what);
      if (mounted) {
        setState(() {
          _days = days;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final days = _days;
    final now = DateTime.now();
    return Scaffold(
      appBar: _bar(context, widget.title),
      body: days == null
          ? Center(
              child: _failed
                  ? PillButton('Try again', onTap: _load)
                  : const CupertinoActivityIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  decoration: BoxDecoration(
                      color: colors.field,
                      borderRadius: BorderRadius.circular(24)),
                  child: Column(
                    children: [
                      for (var i = days.length - 1; i >= 0; i--)
                        _day(
                            colors,
                            dayLabel(
                                DateTime(now.year, now.month,
                                    now.day - (days.length - 1 - i)),
                                now: now),
                            days[i],
                            days.reduce(max)),
                    ],
                  ),
                ),
                if (widget.what == 'messages' || widget.what == 'chats')
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
                    child: Text('Messages that disappeared are not counted.',
                        style:
                            TextStyle(fontSize: 14, color: colors.secondary)),
                  ),
              ],
            ),
    );
  }

  Widget _day(AppColors colors, String label, int value, int most) =>
      MergeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            children: [
              SizedBox(
                width: 82,
                child: Text(label,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: label == 'Today'
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: colors.text)),
              ),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: most == 0 ? 0.02 : max(0.02, value / most),
                    child: Container(
                      height: 14,
                      decoration: BoxDecoration(
                          color: value == 0 ? colors.soft : AppColors.accent,
                          borderRadius: BorderRadius.circular(7)),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 54,
                child: Text('$value',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.text)),
              ),
            ],
          ),
        ),
      );
}

/// Everybody on Ping, with a search. More load as you scroll.
class _EveryoneScreen extends StatefulWidget {
  const _EveryoneScreen({required this.service, required this.live});

  final ChatService service;
  final ValueListenable<AdminView?> live;

  @override
  State<_EveryoneScreen> createState() => _EveryoneScreenState();
}

class _EveryoneScreenState extends State<_EveryoneScreen> {
  static const _page = 100;

  final _people = <String, AdminPerson>{};
  String _query = '';
  Timer? _wait;
  bool _busy = false;
  bool _isAll = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _more();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _search(String text) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || text.trim() == _query) return;
      setState(() {
        _query = text.trim();
        _people.clear();
        _busy = _isAll = false;
      });
      _more();
    });
  }

  Future<void> _more() async {
    if (_busy || _isAll) return;
    final asked = _query;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final found = await widget.service.adminEveryone(asked, _people.length);
      if (!mounted || asked != _query) return;
      final before = _people.length;
      for (final p in found) {
        _people[p.id] = p;
      }
      _isAll = found.length < _page || _people.length == before;
    } catch (_) {
      if (!mounted || asked != _query) return;
      _failed = true;
    }
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: _bar(context, 'People'),
      body: ValueListenableBuilder(
        valueListenable: widget.live,
        builder: (context, view, _) {
          final online = {...?view?.who?.online.map((p) => p.id)};
          final people = _people.values.toList();
          return NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.extentAfter < 600 && !_failed) _more();
              return false;
            },
            child: ListView.builder(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.only(
                  bottom: 24 + MediaQuery.paddingOf(context).bottom),
              itemCount: people.length + 2,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: CupertinoSearchTextField(
                      placeholder: 'Name or username',
                      autocorrect: false,
                      onChanged: _search,
                      backgroundColor: colors.field,
                      borderRadius: BorderRadius.circular(23),
                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
                      prefixInsets: const EdgeInsets.only(left: 14),
                      style: TextStyle(
                          color: colors.text,
                          fontSize: 17,
                          fontFamily: appFont),
                    ),
                  );
                }
                if (i <= people.length) {
                  final p = people[i - 1];
                  return Material(
                    key: ValueKey(p.id),
                    color: colors.background,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: _PersonRow(
                          service: widget.service,
                          person: p,
                          isOnline: online.contains(p.id)),
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: _busy
                        ? const CupertinoActivityIndicator()
                        : _failed
                            ? PillButton('Try again', onTap: _more)
                            : people.isEmpty
                                ? Text('Nobody found.',
                                    style: TextStyle(
                                        fontSize: 16, color: colors.secondary))
                                : const SizedBox.shrink(),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// Gives the blue badge, and takes it away.
class _BadgesScreen extends StatefulWidget {
  const _BadgesScreen({required this.service, required this.live});

  final ChatService service;
  final ValueListenable<AdminView?> live;

  @override
  State<_BadgesScreen> createState() => _BadgesScreenState();
}

class _BadgesScreenState extends State<_BadgesScreen> {
  /// What you changed here, which counts before the next update comes in.
  final _changed = <String, bool>{};

  Set<String> get _verified {
    final all = {...?widget.live.value?.verified};
    _changed.forEach((id, has) => has ? all.add(id) : all.remove(id));
    return all;
  }

  List<AppUser>? _found;
  String _query = '';
  Timer? _wait;
  String? _busy;

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _search(String text) {
    _wait?.cancel();
    setState(() {
      _query = text.trim();
      _found = null;
    });
    if (_query.isEmpty) return;
    final asked = _query;
    _wait = Timer(const Duration(milliseconds: 300), () async {
      List<AppUser> found;
      try {
        final me = widget.service.me;
        final name = asked.toLowerCase().replaceFirst('@', '');
        found = [
          // The search leaves you out.
          if (me != null &&
              (me.username.startsWith(name) ||
                  me.name.toLowerCase().startsWith(name)))
            me,
          ...await widget.service.searchUsers(asked),
        ];
      } catch (_) {
        found = const [];
      }
      if (mounted && asked == _query) setState(() => _found = found);
    });
  }

  Future<void> _change(AppUser user) async {
    final messenger = ScaffoldMessenger.of(context);
    final give = !_verified.contains(user.id);
    final sure = await confirm(context,
        title: give
            ? 'Give ${user.name} the blue badge?'
            : 'Take the badge from ${user.name}?',
        text: give
            ? 'Everyone will trust that this is really them.'
            : 'It goes away for everyone.',
        action: give ? 'Give the badge' : 'Take it away',
        danger: !give);
    if (!sure || !mounted) return;
    setState(() => _busy = user.id);
    try {
      await widget.service.setVerified(user.id, give);
      _changed[user.id] = give;
      await People.instance.refresh(user.id);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
    if (mounted) setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final found = _found;
    Widget note(String text) => Padding(
          padding: const EdgeInsets.all(28),
          child: Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15.5, color: colors.secondary)),
        );
    return Scaffold(
      appBar: _bar(context, 'Verified people'),
      body: ListenableBuilder(
        listenable: Listenable.merge([People.instance, widget.live]),
        builder: (context, _) {
          final people = _query.isEmpty
              ? [
                  for (final id in _verified)
                    People.instance.find(id) ??
                        AppUser(id: id, name: '…', username: ''),
                ]
              : found ?? const <AppUser>[];
          return ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.only(
                bottom: 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: CupertinoSearchTextField(
                  placeholder: 'Find somebody by name or username',
                  autocorrect: false,
                  onChanged: _search,
                  backgroundColor: colors.field,
                  borderRadius: BorderRadius.circular(23),
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
                  prefixInsets: const EdgeInsets.only(left: 14),
                  style: TextStyle(
                      color: colors.text, fontSize: 17, fontFamily: appFont),
                ),
              ),
              if (_query.isNotEmpty && found == null)
                const Padding(
                    padding: EdgeInsets.all(28),
                    child: CupertinoActivityIndicator())
              else if (people.isEmpty)
                note(_query.isEmpty
                    ? 'Nobody has the badge yet. Search for somebody you know.'
                    : 'Nobody found with that name.')
              else
                CardGroup(children: [for (final p in people) _tile(p)]),
            ],
          );
        },
      ),
    );
  }

  Widget _tile(AppUser user) {
    final has = _verified.contains(user.id);
    return PersonTile(
      key: ValueKey(user.id),
      id: user.id,
      name: user.name,
      detail: user.username.isEmpty ? '' : '@${user.username}',
      onTap: () => openProfile(context, widget.service, user),
      trailing: [
        PillButton(has ? 'Remove' : 'Verify',
            quiet: has,
            onTap: _busy != null || user.username.isEmpty
                ? null
                : () => _change(user)),
      ],
    );
  }
}

/// What people reported.
class _ReportsScreen extends StatefulWidget {
  const _ReportsScreen({required this.service, required this.live});

  final ChatService service;
  final ValueListenable<AdminView?> live;

  @override
  State<_ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<_ReportsScreen> {
  /// What you marked here, which counts before the next update comes in.
  final _marked = <String, bool>{};
  bool _done = false;

  bool _isDone(Report report) => _marked[report.id] ?? report.isDone;

  Future<void> _mark(Report report) async {
    final messenger = ScaffoldMessenger.of(context);
    final done = !_isDone(report);
    setState(() => _marked[report.id] = done);
    try {
      await widget.service.setReportDone(report.id, done);
    } catch (_) {
      if (mounted) setState(() => _marked[report.id] = !done);
      messenger.showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
      valueListenable: widget.live,
      builder: (context, view, _) => _page(view?.reports ?? const []));

  Widget _page(List<Report> reports) {
    final colors = AppColors.of(context);
    final shown = [
      for (final r in reports)
        if (_isDone(r) == _done) r,
    ];
    final open = reports.where((r) => !_isDone(r)).length;
    return Scaffold(
      appBar: _bar(context, 'Reports'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Wrap(
              spacing: 8,
              children: [
                ChoicePill(open == 0 ? 'To do' : 'To do  $open',
                    selected: !_done,
                    onTap: () => setState(() => _done = false)),
                ChoicePill('Done',
                    selected: _done, onTap: () => setState(() => _done = true)),
              ],
            ),
          ),
          Expanded(
            child: shown.isEmpty
                ? Center(
                    child: Text(
                        _done
                            ? 'Nothing is marked as done yet.'
                            : 'No reports. That is good news.',
                        style:
                            TextStyle(fontSize: 16, color: colors.secondary)))
                : ListenableBuilder(
                    listenable: People.instance,
                    builder: (context, _) => ListView(
                      padding: EdgeInsets.only(
                          bottom: 24 + MediaQuery.paddingOf(context).bottom),
                      children: [for (final r in shown) _card(colors, r)],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _card(AppColors colors, Report report) {
    final about = People.instance.find(report.about);
    final from = People.instance.find(report.from);
    return Padding(
      key: ValueKey(report.id),
      padding: const EdgeInsets.only(bottom: 10),
      child: CardGroup(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Avatar(
                        name: about?.name ?? '',
                        size: 42,
                        userId: report.about),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          VerifiedName(
                            userId: report.about,
                            size: 16,
                            child: EmojiText(about?.name ?? 'Somebody',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w700,
                                    color: colors.text)),
                          ),
                          Text(report.reason,
                              style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.danger)),
                        ],
                      ),
                    ),
                    Text(listTime(report.at),
                        style:
                            TextStyle(fontSize: 13, color: colors.secondary)),
                  ],
                ),
                if (report.text.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                        color: colors.background,
                        borderRadius: BorderRadius.circular(16)),
                    child: EmojiText(report.text,
                        style: TextStyle(
                            fontSize: 15.5, height: 1.35, color: colors.text)),
                  ),
                const SizedBox(height: 10),
                EmojiText('Reported by ${from?.name ?? 'somebody'}',
                    style: TextStyle(fontSize: 14, color: colors.secondary)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PillButton(_isDone(report) ? 'Move back' : 'Mark as done',
                        onTap: () => _mark(report)),
                    if (about != null)
                      PillButton('View profile',
                          quiet: true,
                          onTap: () =>
                              openProfile(context, widget.service, about)),
                    if (from != null && from.id != widget.service.me?.id)
                      PillButton('Message ${from.name.split(' ').first}',
                          quiet: true,
                          onTap: () =>
                              openChatWith(context, widget.service, from)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
