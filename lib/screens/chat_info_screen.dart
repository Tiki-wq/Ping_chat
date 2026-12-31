import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../chat_locks.dart';
import '../chat_themes.dart';
import '../models.dart';
import '../people.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../wallpapers.dart';
import '../widgets/emoji_text.dart';
import '../widgets/avatar.dart';
import '../widgets/menu.dart';
import '../widgets/photo_picker.dart';
import '../widgets/pin_pad.dart';
import '../widgets/motion.dart';
import '../widgets/safety.dart';
import 'new_chat_screen.dart';
import 'profile_screen.dart';
import 'search_screen.dart';
import '../widgets/verified.dart';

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
    final title = await askForText(context,
        title: 'Group name', value: chat.title, maxLength: 40);
    final value = title?.trim() ?? '';
    if (value.isEmpty || value == chat.title) return;
    await _change(chat, () => widget.service.renameGroup(chat, value),
        'named the group “$value”');
  }

  Future<void> _addPeople(Conversation chat) async {
    final people =
        await Navigator.of(context).push(CupertinoPageRoute<List<AppUser>>(
      fullscreenDialog: true,
      builder: (_) => NewChatScreen(
          service: widget.service,
          suggest: () => widget.service.suggestedPeople([chat]),
          addingTo: chat),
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
        chat,
        () => widget.service.removeFromGroup(chat, id),
        // Everybody reads this, so not the name you gave them.
        'removed ${chat.names[id] ?? 'somebody'}');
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

  Future<void> _ownPhoto(Conversation chat) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));
    try {
      final file = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1080,
          maxHeight: 1600,
          imageQuality: 55);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > Wallpapers.maxPhotoBytes) {
        say('That photo is too large. Try a smaller one.');
        return;
      }
      if (!await Wallpapers.instance.choose(chat.id, Wallpaper(photo: bytes))) {
        say('There is no room to save this photo, so it goes away when you '
            'close Ping.');
      }
    } catch (_) {
      say('Could not open that photo.');
    }
  }

  Widget _backgrounds(AppColors colors, Conversation chat, ChatTheme theme) =>
      ListenableBuilder(
        listenable: Wallpapers.instance,
        builder: (context, _) {
          final own = Wallpapers.instance.of(chat.id);
          void choose(Wallpaper? wall) =>
              Wallpapers.instance.choose(chat.id, wall);
          return Wrap(
            spacing: 12,
            runSpacing: 14,
            children: [
              _wall(colors, 'From theme', theme, null, own == null,
                  () => choose(null)),
              _wall(
                  colors,
                  'Plain',
                  theme,
                  const Wallpaper(),
                  own != null && own.photo == null && own.pattern == null,
                  () => choose(const Wallpaper())),
              for (final pattern in WallPattern.values)
                _wall(
                    colors,
                    pattern.label,
                    theme,
                    Wallpaper(pattern: pattern),
                    own?.pattern == pattern,
                    () => choose(Wallpaper(pattern: pattern))),
              _wall(
                  colors,
                  'My photo',
                  theme,
                  own?.photo == null ? const Wallpaper() : own,
                  own?.photo != null,
                  () => _ownPhoto(chat),
                  icon: CupertinoIcons.photo),
            ],
          );
        },
      );

  Widget _wall(AppColors colors, String label, ChatTheme theme, Wallpaper? wall,
          bool selected, VoidCallback onTap,
          {IconData? icon}) =>
      Pressable(
        label: '$label background',
        selected: selected,
        onTap: onTap,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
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
                  theme: theme,
                  own: wall,
                  child: Center(
                      child: icon == null
                          ? null
                          : Icon(icon, color: colors.text, size: 25)),
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(label, style: TextStyle(fontSize: 13, color: colors.text)),
          ],
        ),
      );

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
          icon: Icon(CupertinoIcons.back, color: colors.tint, size: 30),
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
    final locks = ChatLocks.instance;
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
        VerifiedName(
            userId: other,
            size: 22,
            isCentered: true,
            child: EmojiText(title,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: colors.text))),
        if (other != null) _about(colors, other),
        if (chat.isGroup)
          Center(
            child: TextButton(
              onPressed: () => _rename(chat),
              child: const Text('Change name'),
            ),
          ),
        const SizedBox(height: 16),
        _box(colors, [
          if (other != null)
            _row(colors, CupertinoIcons.pencil, 'Edit name', () async {
              await editNickname(
                  context, widget.service, other, chat.names[other] ?? '');
              if (mounted) setState(() {});
            }),
          if (other != null)
            _row(
                colors,
                CupertinoIcons.person_crop_circle,
                'View profile',
                () => openProfile(
                    context,
                    widget.service,
                    People.instance.find(other) ??
                        AppUser(
                            id: other,
                            name: chat.names[other] ?? title,
                            username: ''))),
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
          _row(
              colors,
              chat.mutedBy.contains(_myId)
                  ? CupertinoIcons.bell
                  : CupertinoIcons.bell_slash,
              chat.mutedBy.contains(_myId) ? 'Turn sounds on' : 'Mute',
              () => _try(() => widget.service
                  .setMuted(chat.id, !chat.mutedBy.contains(_myId)))),
          _row(
              colors,
              CupertinoIcons.archivebox,
              chat.archivedBy.contains(_myId)
                  ? 'Move back to chats'
                  : 'Archive',
              () => _try(() => widget.service
                  .setArchived(chat.id, !chat.archivedBy.contains(_myId)))),
          _row(
              colors,
              locks.isLocked(chat.id)
                  ? CupertinoIcons.lock_open
                  : CupertinoIcons.lock,
              locks.isLocked(chat.id) ? 'Remove the lock' : 'Lock with a PIN',
              () async {
            await _try(() =>
                toggleLocked(context, widget.service, chat, stayOpen: true));
            if (mounted) setState(() {});
          }),
          _row(
              colors,
              locks.isHidden(chat.id)
                  ? CupertinoIcons.eye
                  : CupertinoIcons.eye_slash,
              locks.isHidden(chat.id) ? 'Stop hiding' : 'Hide chat', () async {
            await _try(() =>
                toggleHidden(context, widget.service, chat, stayOpen: true));
            if (mounted) setState(() {});
          }),
        ]),
        note('One PIN opens your locked and hidden chats, on all your '
            'devices.'),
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
        heading('Background'),
        _backgrounds(colors, chat, theme),
        note('Only you see this background. Photos also show on your other '
            'devices.'),
        heading('Disappearing messages'),
        Container(
          decoration: BoxDecoration(
            color: colors.field,
            borderRadius: BorderRadius.circular(24),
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
                        Icon(CupertinoIcons.checkmark,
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
          borderRadius: BorderRadius.circular(24),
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
            child: VerifiedName(
                userId: id,
                size: 16,
                child: EmojiText(isMe ? 'You' : chat.nameOf(id),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 17, color: colors.text))),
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
