import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/emoji_text.dart';
import '../widgets/avatar.dart';
import '../widgets/verified.dart';

/// Pick one person for a chat, or several for a group.
class NewChatScreen extends StatefulWidget {
  const NewChatScreen({
    super.key,
    required this.service,
    this.suggest,
    this.addingTo,
    this.isGroup = false,
  });

  final ChatService service;

  /// Shown until the user starts typing a name.
  final Future<List<Suggestion>> Function()? suggest;

  /// Set when adding people to a group. The screen then returns the people
  /// instead of opening a chat.
  final Conversation? addingTo;

  /// Asks for a name from the start, and for at least two people.
  final bool isGroup;

  @override
  State<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends State<NewChatScreen> {
  static const _maxPeople = 50; // You included, as in the rules.

  final _groupName = EmojiTextController();
  final List<AppUser> _selected = [];
  List<AppUser> _results = [];
  String _query = '';
  Timer? _debounce;
  int _searchId = 0;
  bool _searching = false;
  bool _busy = false;
  String? _error;
  List<AppUser> _suggested = [];

  @override
  void initState() {
    super.initState();
    _suggest();
  }

  Future<void> _suggest() async {
    try {
      final people = await widget.suggest?.call() ?? const [];
      if (mounted)
        setState(() => _suggested = [for (final s in people) s.user]);
    } catch (_) {
      // Suggestions are an extra, so everything works without them.
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _groupName.dispose();
    super.dispose();
  }

  void _queryChanged(String value) {
    setState(() {
      _query = value;
      _searching = true;
    });
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _search);
  }

  Future<void> _search() async {
    final id = ++_searchId; // Ignore answers to older searches.
    try {
      final results = await widget.service.searchUsers(_query);
      if (!mounted || id != _searchId) return;
      setState(() {
        _results = results;
        _searching = false;
        _error = null;
      });
    } catch (_) {
      if (mounted && id == _searchId) {
        setState(() {
          _searching = false;
          _error = 'Search failed. Check your connection.';
        });
      }
    }
  }

  bool _isSelected(AppUser user) => _selected.any((u) => u.id == user.id);

  void _toggle(AppUser user) {
    setState(() {
      if (_isSelected(user)) {
        _selected.removeWhere((u) => u.id == user.id);
      } else if (_selected.length <
          _maxPeople - (widget.addingTo?.members.length ?? 1)) {
        _selected.add(user);
      }
    });
  }

  Future<void> _start() async {
    if (widget.addingTo != null) {
      Navigator.of(context).pop(List.of(_selected));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await widget.service.openConversation(
        List.of(_selected),
        title: _selected.length > 1 ? _groupName.text.trim() : '',
      );
      if (mounted) Navigator.of(context).pop(id);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not start the chat. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final searching = _query.trim().isNotEmpty;
    final group = widget.addingTo;
    final people = (searching ? _results : _suggested)
        .where((u) => !(group?.members.contains(u.id) ?? false))
        .toList();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(CupertinoIcons.xmark, size: 22),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
            group != null
                ? 'Add people'
                : widget.isGroup || _selected.length > 1
                    ? 'New group'
                    : 'New chat',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        actions: [
          TextButton(
            onPressed: _selected.length < (widget.isGroup ? 2 : 1) || _busy
                ? null
                : _start,
            child: Text(group == null ? 'Start' : 'Add',
                style: const TextStyle(fontSize: 17)),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: CupertinoSearchTextField(
              autofocus: true,
              placeholder: 'Search by name or username',
              onChanged: _queryChanged,
              backgroundColor: colors.field,
              borderRadius: BorderRadius.circular(23),
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
              prefixInsets: const EdgeInsets.only(left: 14),
              style: TextStyle(
                  color: colors.text, fontSize: 17, fontFamily: appFont),
            ),
          ),
          // In a new group it is always there, so the list doesn't jump.
          if (widget.isGroup || _selected.isNotEmpty)
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final user in _selected)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: InputChip(
                        label: EmojiText(user.name),
                        onDeleted: () => _toggle(user),
                      ),
                    ),
                  if (widget.isGroup && _selected.length < 2)
                    Center(
                      child: Text(
                          _selected.isEmpty
                              ? 'Choose at least two people.'
                              : 'Add one more.',
                          style: TextStyle(color: colors.secondary)),
                    ),
                ],
              ),
            ),
          if ((widget.isGroup || _selected.length > 1) && group == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                controller: _groupName,
                maxLength: 40,
                decoration: const InputDecoration(
                    labelText: 'Group name (optional)', counterText: ''),
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(_error!,
                  style: const TextStyle(color: AppColors.danger)),
            ),
          if (!searching && people.isNotEmpty)
            Container(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: Text('Suggested',
                  style: TextStyle(
                      fontWeight: FontWeight.w600, color: colors.secondary)),
            ),
          Expanded(
            child: searching && people.isEmpty && _error == null
                ? Align(
                    alignment: const Alignment(0, -0.7),
                    child: _searching
                        ? const CupertinoActivityIndicator()
                        : Text('Nobody found with that name.',
                            style: TextStyle(
                                fontSize: 16, color: colors.secondary)),
                  )
                : ListView.builder(
                    itemCount: people.length,
                    itemBuilder: (_, i) => _person(colors, people[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _person(AppColors colors, AppUser user) {
    final selected = _isSelected(user);
    return InkWell(
      onTap: () => _toggle(user),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        child: Row(
          children: [
            Avatar(name: user.name, size: 44, userId: user.id),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  VerifiedName(
                      userId: user.id,
                      size: 16,
                      child: EmojiText(user.name,
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w500,
                              color: colors.text))),
                  Text('@${user.username}',
                      style: TextStyle(color: colors.secondary)),
                ],
              ),
            ),
            Icon(
              selected
                  ? CupertinoIcons.checkmark_circle_fill
                  : CupertinoIcons.circle,
              color: selected ? colors.tint : colors.divider,
              semanticLabel: selected ? 'Selected' : 'Not selected',
            ),
          ],
        ),
      ),
    );
  }
}
