import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../nicknames.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import 'avatar.dart';
import 'emoji_text.dart';
import 'menu.dart';
import 'motion.dart';
import 'verified.dart';

/// One person in a list, with room for buttons on the right.
class PersonTile extends StatelessWidget {
  const PersonTile({
    super.key,
    required this.id,
    required this.name,
    required this.detail,
    this.onTap,
    this.trailing = const [],
  });

  final String id;
  final String name;
  final String detail;
  final VoidCallback? onTap;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final name = Nicknames.instance.value[id] ?? this.name;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
        child: Row(
          children: [
            Avatar(name: name, size: 50, userId: id),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  VerifiedName(
                      userId: id,
                      size: 17,
                      child: EmojiText(name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              color: colors.text))),
                  const SizedBox(height: 1),
                  EmojiText(detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: colors.secondary)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ...trailing,
          ],
        ),
      ),
    );
  }
}

/// A small button with rounded ends.
class PillButton extends StatelessWidget {
  const PillButton(this.label,
      {super.key, required this.onTap, this.icon, this.quiet = false});

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final color = quiet ? colors.text : Colors.white;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        constraints: const BoxConstraints(minHeight: 38),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: quiet ? colors.soft : AppColors.accent,
          borderRadius: BorderRadius.circular(19),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
            ],
            Text(label,
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w600, color: color)),
          ],
        ),
      ),
    );
  }
}

/// Add, Accept, Requested or Friends, whichever is right for this person.
class FriendButton extends StatefulWidget {
  const FriendButton({super.key, required this.service, required this.user});

  final ChatService service;
  final AppUser user;

  @override
  State<FriendButton> createState() => _FriendButtonState();
}

class _FriendButtonState extends State<FriendButton> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() work) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await work();
    } catch (_) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
            content: Text(widget.service.friends.value.isRefused
                ? 'Friends are not switched on yet. Publish the new '
                    'Firestore rules.'
                : 'That did not go through. Please try again.')));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _remove() async {
    final sure = await confirm(context,
        title: 'Remove ${widget.user.name} as a friend?',
        text: 'You can still message each other. They aren’t told.',
        action: 'Remove friend');
    if (sure) await _run(() => widget.service.removeFriend(widget.user.id));
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.user.id;
    return ValueListenableBuilder<Friends>(
      valueListenable: widget.service.friends,
      builder: (_, friends, __) {
        void Function()? tap(void Function() work) => _busy ? null : work;
        return switch (friends.stateOf(id)) {
          FriendState.none => PillButton('Add',
              icon: CupertinoIcons.person_add_solid,
              onTap: tap(() => _run(() => widget.service.addFriend(id)))),
          FriendState.askedMe => PillButton('Accept',
              icon: CupertinoIcons.checkmark_alt,
              onTap: tap(() => _run(() => widget.service.addFriend(id)))),
          FriendState.asked => PillButton('Requested',
              quiet: true,
              onTap: tap(() => _run(() => widget.service.dropRequest(id)))),
          FriendState.friends => PillButton('Friends',
              quiet: true,
              icon: CupertinoIcons.person_crop_circle_badge_checkmark,
              onTap: tap(_remove)),
        };
      },
    );
  }
}

/// Follow, Follow back or Following, whichever is right for this person.
class FollowButton extends StatefulWidget {
  const FollowButton(
      {super.key,
      required this.service,
      required this.user,
      this.quiet = false});

  final ChatService service;
  final AppUser user;

  /// Grey, beside a button that matters more.
  final bool quiet;

  @override
  State<FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends State<FollowButton> {
  bool _busy = false;

  Future<void> _tap(bool isFollowing) async {
    final messenger = ScaffoldMessenger.of(context);
    final id = widget.user.id;
    setState(() => _busy = true);
    try {
      await (isFollowing
          ? widget.service.unfollow(id)
          : widget.service.follow(id));
    } catch (_) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
            content: Text(widget.service.follows.value.isRefused
                ? 'Followers are not switched on yet. Publish the new '
                    'Firestore rules.'
                : 'That did not go through. Please try again.')));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Follows>(
        valueListenable: widget.service.follows,
        builder: (_, follows, __) {
          final isFollowing = follows.following.contains(widget.user.id);
          return PillButton(
              isFollowing
                  ? 'Following'
                  : follows.followers.containsKey(widget.user.id)
                      ? 'Follow back'
                      : 'Follow',
              quiet: isFollowing || widget.quiet,
              onTap: _busy ? null : () => _tap(isFollowing));
        },
      );
}
