import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../nicknames.dart';
import '../people.dart';
import '../seen_stories.dart';
import '../theme.dart';
import 'emoji_text.dart';
import 'avatar.dart';
import 'motion.dart';
import 'note_bubble.dart';

/// Everyone's stories, across the top of the chat list.
class StoryRow extends StatelessWidget {
  const StoryRow({
    super.key,
    required this.me,
    required this.stories,
    required this.nameOf,
    required this.onAdd,
    required this.onOpen,
    this.people = const {},
    this.onNote,
    this.onProfile,
  });

  final AppUser me;
  final List<Story> stories;
  final String Function(String userId) nameOf;
  final VoidCallback onAdd;

  /// Friends and people you follow, whose notes are shown here too.
  final Set<String> people;

  /// Changes your own note.
  final VoidCallback? onNote;
  final ValueChanged<String>? onProfile;

  /// Everyone whose stories come one after another, and who to begin with.
  final void Function(List<List<Story>> people, int start) onOpen;

  static bool _isNew(List<Story> list) =>
      list.any((s) => !SeenStories.instance.contains(s.id));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([SeenStories.instance, People.instance]),
      builder: (context, _) => _row(AppColors.of(context)),
    );
  }

  Widget _row(AppColors colors) {
    final byOwner = <String, List<Story>>{};
    for (final s in stories) {
      if (!s.isExpired) (byOwner[s.ownerId] ??= []).add(s);
    }
    final mine = byOwner.remove(me.id);
    // New ones first, then the latest.
    final others = byOwner.entries.toList()
      ..sort((a, b) {
        final newA = _isNew(a.value);
        if (newA != _isNew(b.value)) return newA ? -1 : 1;
        return b.value.last.createdAt.compareTo(a.value.last.createdAt);
      });

    // Notes from people without a story come last.
    String noteOf(String id) => People.instance.find(id)?.noteNow ?? '';
    final onlyNote = [
      for (final id in people)
        if (!byOwner.containsKey(id) && noteOf(id).isNotEmpty) id,
    ];

    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _person(
              colors,
              id: me.id,
              name: me.name,
              label: 'Your story',
              ring: mine == null ? null : colors.divider,
              onTap: mine == null ? onAdd : () => onOpen([mine], 0),
              note: me.noteNow.isEmpty ? 'Add a note' : me.noteNow,
              isHint: me.noteNow.isEmpty,
              onNote: onNote,
              badge: _addButton(colors),
            ),
            for (final (i, entry) in others.indexed)
              _person(
                colors,
                id: entry.key,
                name: nameOf(entry.key),
                label: shortName(entry.key, nameOf(entry.key)),
                ring: _isNew(entry.value) ? AppColors.accent : colors.divider,
                onTap: () => onOpen([for (final e in others) e.value], i),
                note: noteOf(entry.key),
              ),
            for (final id in onlyNote)
              _person(
                colors,
                id: id,
                name: nameOf(id),
                label: shortName(id, nameOf(id)),
                ring: null,
                hint: '${shortName(id, nameOf(id))}’s profile',
                onTap: () => onProfile?.call(id),
                note: noteOf(id),
              ),
          ],
        ),
      ),
    );
  }

  Widget _addButton(AppColors colors) => Semantics(
        button: true,
        label: 'Add to your story',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onAdd,
          child: Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.accent,
              border: Border.all(color: colors.background, width: 2.5),
            ),
            child:
                const Icon(CupertinoIcons.add, color: Colors.white, size: 14),
          ),
        ),
      );

  Widget _person(
    AppColors colors, {
    required String id,
    required String name,
    required String label,
    required Color? ring,
    required VoidCallback onTap,
    Widget? badge,
    String note = '',
    bool isHint = false,
    String? hint,
    VoidCallback? onNote,
  }) {
    return SizedBox(
      width: 80,
      child: Column(
        children: [
          SizedBox(
            height: 38,
            child: note.isEmpty
                ? null
                : Align(
                    alignment: Alignment.bottomCenter,
                    child: Pressable(
                      label: isHint ? note : 'Note: $note',
                      onTap: onNote ?? onTap,
                      child: NoteBubble(note, isHint: isHint, maxWidth: 78),
                    )),
          ),
          const SizedBox(height: 3),
          SizedBox.square(
            dimension: 66,
            child: Stack(
              children: [
                Semantics(
                  button: true,
                  label: badge == null ? hint ?? '$label’s story' : label,
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: onTap,
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: ring ?? Colors.transparent, width: 2.5),
                      ),
                      child: Avatar(name: name, size: 56, userId: id),
                    ),
                  ),
                ),
                if (badge != null)
                  Positioned(right: 0, bottom: 0, child: badge),
              ],
            ),
          ),
          const SizedBox(height: 4),
          EmojiText(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: colors.text)),
        ],
      ),
    );
  }
}
