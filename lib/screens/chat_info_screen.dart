import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../chat_themes.dart';
import '../models.dart';
import '../nicknames.dart';
import '../people.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../wallpapers.dart';
import '../widgets/avatar.dart';
import '../widgets/emoji_text.dart';
import '../widgets/photo_picker.dart';
import '../widgets/safety.dart';
import 'new_chat_screen.dart';
import 'search_screen.dart';

const vanishChoices = <(String, Duration?)>[
  ('Off', null),
  ('24 hours', Duration(hours: 24)),
  ('7 days', Duration(days: 7)),
  ('30 days', Duration(days: 30)),
];

/// The theme and disappearing messages of one chat.
class ChatInfoScreen extends StatefulWidget {
  const ChatInfoScreen({
    super.key,
    required this.service,
    required this.conversation,
  });

  final ChatService service;
  final Conversation conversation;

  @override
  State<ChatInfoScreen> createState() => _ChatInfoScreenState();
}

class _ChatInfoScreenState extends State<ChatInfoScreen> {
  late final Stream<Conversation?> _stream =
      widget.service.conversation(widget.conversation.id);
  late final String _myId = widget.service.me!.id;

  @override
  void initState() {
    super.initState();
    // Show the latest photo and bio.
    final chat = widget.conversation;
    if (!chat.isGroup) {
      People.instance.refresh(chat.othersThan(_myId).first);
    }
  }

  Future<void> _change(
      Conversation chat, Future<void> Function() save, String notice) async {
    try {
      await save();
      await widget.service.sendMessage(chat, Draft.notice(notice));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('That did not go through. Please try again.')));
    }
  }

  Future<void> _nickname(Conversation chat, String userId) async {
    final given = Nicknames.instance.value[userId];
    final real = chat.names[userId] ?? '';
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(start: given ?? real, real: real),
    );
    if (name == null) return;
    // Typing their own name again is the same as having no other name.
    await _try(
        () => widget.service.setNickname(userId, name == real ? '' : name));
    if (mounted) setState(() {});
  }

  bool _savingWall = false;

  Future<void> _pickWallpaper(Conversation chat) async {
    final photo = await pickWallpaper(context);
    if (photo == null || !mounted) return;
    setState(() => _savingWall = true);
    await _try(() => widget.service.setWallpaper(chat.id, photo));
    if (mounted) setState(() => _savingWall = false);
  }

  Widget _wallpaper(AppColors colors, Conversation chat, ChatTheme theme) {
    final photo = Wallpapers.instance.find(chat.id);
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: 72,
            height: 104,
            child: ColoredBox(
              color: colors.field,
              child: ChatWallpaper(
                theme: theme,
                photo: photo,
                child: _savingWall
                    ? const Center(child: CupertinoActivityIndicator())
                    : const SizedBox.expand(),
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextButton(
                onPressed: _savingWall ? null : () => _pickWallpaper(chat),
                child: Text(photo == null ? 'Choose a photo' : 'Change photo',
                    style: const TextStyle(fontSize: 17)),
              ),
              if (photo != null)
                TextButton(
                  onPressed: _savingWall
                      ? null
                      : () => _try(
                          () => widget.service.setWallpaper(chat.id, null)),
                  child: const Text('Remove photo',
                      style: TextStyle(fontSize: 17, color: AppColors.danger)),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<bool> _try(Future<void> Function() work) async {
    try {
      await work();
      return true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('That did not go through. Please try again.')));
      }
      return false;
    }
  }

  Future<void> _groupPhoto(Conversation chat) async {
    final picked =
        await pickSmallPhoto(context, hasPhoto: chat.photoAt != null);
    if (picked == null) return;
    await _change(chat, () => widget.service.setGroupPhoto(chat, picked.bytes),
        '${picked.bytes == null ? 'removed' : 'changed'} the group photo');
  }

  Future<void> _rename(Conversation chat) async {
    final name = TextEditingController(text: chat.title);
    final title = await showCupertinoDialog<String>(
      context: context,
      builder: (dialog) => CupertinoAlertDialog(
        title: const Text('Group name'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: name,
            autofocus: true,
            maxLength: 40,
            style: TextStyle(color: AppColors.of(dialog).text),
            onSubmitted: (value) => Navigator.pop(dialog, value),
          ),
        ),
        actions: [
          CupertinoDialogAction(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel')),
          CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(dialog, name.text),
              child: const Text('Save')),
        ],
      ),
    );
    final value = title?.trim() ?? '';
    if (value.isEmpty || value == chat.title) return;
    await _change(chat, () => widget.service.renameGroup(chat, value),
        'named the group “$value”');
  }

  Future<void> _addPeople(Conversation chat) async {
    var suggested = <AppUser>[];
    try {
      final people = await widget.service.suggestedPeople([chat]);
      suggested = [for (final s in people) s.user];
    } catch (_) {}
    if (!mounted) return;
    final people =
        await Navigator.of(context).push(CupertinoPageRoute<List<AppUser>>(
      fullscreenDialog: true,
      builder: (_) => NewChatScreen(
          service: widget.service, suggested: suggested, addingTo: chat),
    ));
    if (people == null || people.isEmpty) return;
    await _change(chat, () => widget.service.addToGroup(chat, people),
        'added ${people.map((u) => u.name).join(', ')}');
  }

  Future<void> _remove(Conversation chat, String id) async {
    final name = chat.nameOf(id);
    final sure = await confirm(context,
        title: 'Remove $name?',
        text: 'They won’t see new messages in this group.',
        action: 'Remove');
    if (!sure) return;
    await _change(
        chat, () => widget.service.removeFromGroup(chat, id), 'removed $name');
  }

  Future<void> _leave(Conversation chat) async {
    final sure = await confirm(context,
        title: 'Leave this group?',
        text: 'You won’t see its messages any more. Somebody in the group '
            'can add you again.',
        action: 'Leave');
    if (!sure || !mounted) return;
    final navigator = Navigator.of(context);
    final left = await _try(() async {
      // Said first, because afterwards you can't write in the group.
      await widget.service
          .sendMessage(chat, const Draft.notice('left the group'));
      await widget.service.leaveGroup(chat);
    });
    if (left) navigator.pop(true);
  }

  void _setTheme(Conversation chat, ChatTheme theme) {
    if (chat.themeId == theme.id) return;
    _change(chat, () => widget.service.setTheme(chat.id, theme.id),
        'changed the theme to ${theme.name}');
  }

  void _setVanish(Conversation chat, String label, Duration? value) {
    if (chat.vanishAfter == value) return;
    _change(
        chat,
        () => widget.service.setVanishAfter(chat.id, value),
        value == null
            ? 'turned off disappearing messages'
            : 'set new messages to disappear after $label');
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(CupertinoIcons.back,
              color: AppColors.accent, size: 30),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: StreamBuilder<Conversation?>(
        stream: _stream,
        builder: (context, snapshot) =>
            _content(colors, snapshot.data ?? widget.conversation),
      ),
    );
  }

  Widget _content(AppColors colors, Conversation chat) {
    final title = chat.titleFor(_myId);
    final theme = ChatTheme.byId(chat.themeId);
    final other = chat.isGroup ? null : chat.othersThan(_myId).first;

    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 28, 4, 10),
          child: Text(text,
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: colors.text)),
        );
    Widget note(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text(text,
              style: TextStyle(fontSize: 14, color: colors.secondary)),
        );

    return ListView(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        Center(
          child: GestureDetector(
            onTap: chat.isGroup ? () => _groupPhoto(chat) : null,
            child: Avatar.chat(chat, _myId, size: 96),
          ),
        ),
        if (chat.isGroup)
          Center(
            child: TextButton(
              onPressed: () => _groupPhoto(chat),
              child: Text(chat.photoAt == null ? 'Add photo' : 'Change photo'),
            ),
          ),
        SizedBox(height: chat.isGroup ? 0 : 12),
        Text(title,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 24, fontWeight: FontWeight.w700, color: colors.text)),
        if (other != null) ...[
          _about(colors, other),
          Center(
            child: TextButton(
              onPressed: () => _nickname(chat, other),
              child: const Text('Edit name'),
            ),
          ),
        ],
        if (chat.isGroup)
          Center(
            child: TextButton(
              onPressed: () => _rename(chat),
              child: const Text('Change name'),
            ),
          ),
        const SizedBox(height: 16),
        _box(colors, [
          _row(colors, CupertinoIcons.search, 'Search this chat', () {
            Navigator.of(context).push(CupertinoPageRoute<void>(
              builder: (_) =>
                  SearchScreen(service: widget.service, conversation: chat),
            ));
          }),
          _row(
              colors,
              chat.pinnedBy.contains(_myId)
                  ? CupertinoIcons.pin_slash
                  : CupertinoIcons.pin,
              chat.pinnedBy.contains(_myId) ? 'Unpin chat' : 'Pin to the top',
              () => _try(() => widget.service
                  .setPinned(chat.id, !chat.pinnedBy.contains(_myId)))),
        ]),
        if (chat.isGroup) ...[
          heading('${chat.members.length} people'),
          _box(colors, [
            if (chat.members.length < 50)
              _row(colors, CupertinoIcons.person_add, 'Add people',
                  () => _addPeople(chat)),
            for (final id in chat.members) _member(colors, chat, id),
          ]),
          note('People you add can see earlier messages in this group.'),
        ],
        heading('Theme'),
        Wrap(
          spacing: 12,
          runSpacing: 14,
          children: [
            for (final option in ChatTheme.all)
              _swatch(colors, option, option.id == theme.id,
                  () => _setTheme(chat, option)),
          ],
        ),
        note('Everyone in this chat sees the same theme.'),
        heading('Wallpaper'),
        ListenableBuilder(
          listenable: Wallpapers.instance,
          builder: (context, _) => _wallpaper(colors, chat, theme),
        ),
        note('Only you see your wallpaper. It covers the pattern of the '
            'theme.'),
        heading('Disappearing messages'),
        Container(
          decoration: BoxDecoration(
            color: colors.field,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              for (final (label, value) in vanishChoices)
                CupertinoButton(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  onPressed: () => _setVanish(chat, label, value),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(label,
                            style: TextStyle(fontSize: 17, color: colors.text)),
                      ),
                      if (chat.vanishAfter == value)
                        const Icon(CupertinoIcons.checkmark,
                            size: 20,
                            color: AppColors.accent,
                            semanticLabel: 'Selected'),
                    ],
                  ),
                ),
            ],
          ),
        ),
        note('This applies to new messages from everyone here. People can '
            'still save or screenshot a message before it goes.'),
        const SizedBox(height: 28),
        if (other != null)
          ValueListenableBuilder<Map<String, String>>(
            valueListenable: widget.service.blocked,
            builder: (_, blocked, __) {
              final user =
                  AppUser(id: other, name: chat.nameOf(other), username: '');
              final first = user.name.split(' ').first;
              return _box(colors, [
                blocked.containsKey(other)
                    ? _row(colors, CupertinoIcons.hand_raised, 'Unblock $first',
                        () => _try(() => widget.service.unblock(other)))
                    : _row(colors, CupertinoIcons.hand_raised, 'Block $first',
                        () => askToBlock(context, widget.service, user),
                        danger: true),
                _row(
                    colors,
                    CupertinoIcons.flag,
                    'Report $first',
                    () => askToReport(context, widget.service,
                        user: user, conversationId: chat.id),
                    danger: true),
              ]);
            },
          )
        else
          _box(colors, [
            _row(colors, CupertinoIcons.square_arrow_right, 'Leave group',
                () => _leave(chat),
                danger: true),
          ]),
      ],
    );
  }

  Widget _box(AppColors colors, List<Widget> rows) => Container(
        decoration: BoxDecoration(
          color: colors.field,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(children: rows),
      );

  Widget _row(AppColors colors, IconData icon, String label, VoidCallback onTap,
      {bool danger = false}) {
    final color = danger ? AppColors.danger : colors.text;
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      onPressed: onTap,
      child: Row(
        children: [
          Icon(icon, size: 22, color: color),
          const SizedBox(width: 14),
          Expanded(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 17, color: color)),
          ),
        ],
      ),
    );
  }

  Widget _member(AppColors colors, Conversation chat, String id) {
    final isMe = id == _myId;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 7, 8, 7),
      child: Row(
        children: [
          Avatar(name: chat.nameOf(id), size: 38, userId: id),
          const SizedBox(width: 12),
          Expanded(
            child: Text(isMe ? 'You' : chat.nameOf(id),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 17, color: colors.text)),
          ),
          if (id == chat.adminId)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text('Admin',
                  style: TextStyle(fontSize: 14, color: colors.secondary)),
            )
          else if (chat.adminId == _myId)
            TextButton(
              onPressed: () => _remove(chat, id),
              child: const Text('Remove',
                  style: TextStyle(color: AppColors.danger)),
            ),
        ],
      ),
    );
  }

  Widget _about(AppColors colors, String userId) => ListenableBuilder(
        listenable: People.instance,
        builder: (context, _) {
          final user = People.instance.find(userId);
          if (user == null) return const SizedBox(height: 22);
          return Column(
            children: [
              const SizedBox(height: 3),
              if (Nicknames.instance.value.containsKey(userId))
                Text(user.name,
                    style: TextStyle(fontSize: 15, color: colors.secondary)),
              Text('@${user.username}',
                  style: TextStyle(fontSize: 15, color: colors.secondary)),
              if (user.bio.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: EmojiText(user.bio,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 16, height: 1.35, color: colors.text)),
                ),
            ],
          );
        },
      );

  Widget _swatch(
      AppColors colors, ChatTheme option, bool selected, VoidCallback onTap) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${option.name} theme',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          children: [
            Container(
              width: 74,
              height: 96,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                    color: selected ? AppColors.accent : colors.divider,
                    width: selected ? 3 : 1),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: ChatWallpaper(
                  theme: option,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Align(
                            alignment: Alignment.centerLeft,
                            child:
                                _pill(34, [colors.incoming, colors.incoming])),
                        const SizedBox(height: 6),
                        Align(
                            alignment: Alignment.centerRight,
                            child: _pill(40, [option.top, option.bottom])),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(option.name,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: colors.text)),
          ],
        ),
      ),
    );
  }

  Widget _pill(double width, List<Color> shades) => Container(
        width: width,
        height: 18,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: shades),
        ),
      );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.start, required this.real});

  final String start;
  final String real;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.start);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_name.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Edit name'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              maxLength: 40,
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) => _save(),
              decoration:
                  InputDecoration(hintText: widget.real, counterText: ''),
            ),
            const SizedBox(height: 12),
            const Text('Only you see this name. Leave it empty to use '
                'theirs.'),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel')),
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}
