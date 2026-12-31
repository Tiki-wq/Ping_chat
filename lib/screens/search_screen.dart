import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../chat_themes.dart';
import '../models.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/emoji_text.dart';
import '../time_format.dart';
import '../widgets/message_bubble.dart';

/// Finds words in one chat. Messages are downloaded in steps, newest first,
/// so searching a long chat doesn't use a lot of data at once.
class SearchScreen extends StatefulWidget {
  const SearchScreen(
      {super.key, required this.service, required this.conversation});

  final ChatService service;
  final Conversation conversation;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const _step = 200;

  final List<Message> _messages = [];
  String _query = '';
  bool _loading = false;
  bool _hasMore = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final more = await widget.service.history(widget.conversation.id,
          before: _messages.isEmpty ? null : _messages.last, count: _step);
      if (!mounted) return;
      setState(() {
        _messages.addAll(more);
        _hasMore = more.length == _step;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  String _name(String id) =>
      id == widget.service.me!.id ? 'You' : widget.conversation.shortNameOf(id);

  void _open(Message message) {
    final all = _messages.where((m) => !m.isExpired).toList(growable: false);
    Navigator.of(context).push(CupertinoPageRoute<void>(
      builder: (_) => _AroundMessage(
        service: widget.service,
        conversation: widget.conversation,
        messages: all,
        index: all.indexWhere((m) => m.id == message.id),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final q = _query.trim().toLowerCase();
    final found = q.isEmpty
        ? const <Message>[]
        : _messages
            .where((m) =>
                !m.isNotice && !m.isExpired && m.text.toLowerCase().contains(q))
            .toList();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(CupertinoIcons.back, color: colors.tint, size: 30),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: CupertinoSearchTextField(
            autofocus: true,
            placeholder: 'Search this chat',
            onChanged: (value) => setState(() => _query = value),
            backgroundColor: colors.field,
            borderRadius: BorderRadius.circular(23),
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
            prefixInsets: const EdgeInsets.only(left: 14),
            style: TextStyle(
                color: colors.text, fontSize: 17, fontFamily: appFont),
          ),
        ),
      ),
      body: ListView.builder(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: found.length + 1,
        itemBuilder: (_, i) => i == found.length
            ? _footer(colors, q, found.length)
            : _result(colors, found[i], q),
      ),
    );
  }

  Widget _footer(AppColors colors, String q, int count) {
    final String text;
    if (_failed) {
      text = 'Could not load messages.';
    } else if (_loading) {
      text = 'Loading messages…';
    } else if (q.isEmpty) {
      text = 'Type a word to find it in this chat.';
    } else {
      final where = _hasMore
          ? 'in the last ${_messages.length} messages'
          : 'in this chat';
      text = count == 0 ? 'Nothing found $where.' : '$count found $where.';
    }
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: colors.secondary)),
          if (!_loading && (_failed || (_hasMore && q.isNotEmpty)))
            TextButton(
              onPressed: _loadMore,
              child: Text(_failed ? 'Try again' : 'Search older messages'),
            ),
        ],
      ),
    );
  }

  Widget _result(AppColors colors, Message message, String q) {
    return InkWell(
      onTap: () => _open(message),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: EmojiText(_name(message.senderId),
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.text)),
                ),
                Text(listTime(message.sentAt),
                    style: TextStyle(fontSize: 13, color: colors.secondary)),
              ],
            ),
            const SizedBox(height: 2),
            Text.rich(
              _marked(colors, message.text, q),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  /// The text with the found words in bold, starting near the first one.
  TextSpan _marked(AppColors colors, String text, String q) {
    final plain = TextStyle(fontSize: 16, height: 1.3, color: colors.text);
    final bold =
        plain.copyWith(color: AppColors.accent, fontWeight: FontWeight.w700);
    // Lower-casing changes the length of a few rare letters.
    final low = text.toLowerCase();
    if (low.length != text.length) {
      return TextSpan(style: plain, children: emojiSpans(text, 16));
    }
    final spans = <InlineSpan>[];
    TextSpan part(String text, TextStyle style) =>
        TextSpan(style: style, children: emojiSpans(text, 16));
    final first = low.indexOf(q);
    var at = 0;
    if (first > 70) {
      final space = text.indexOf(' ', first - 40);
      at = space < 0 || space > first ? first : space + 1;
      spans.add(TextSpan(text: '…', style: plain));
    }
    while (true) {
      final next = low.indexOf(q, at);
      if (next < 0) break;
      spans
        ..add(part(text.substring(at, next), plain))
        ..add(part(text.substring(next, next + q.length), bold));
      at = next + q.length;
    }
    spans.add(part(text.substring(at), plain));
    return TextSpan(children: spans);
  }
}

/// Shows a found message with the ones before and after it.
class _AroundMessage extends StatelessWidget {
  const _AroundMessage({
    required this.service,
    required this.conversation,
    required this.messages,
    required this.index,
  });

  final ChatService service;
  final Conversation conversation;

  /// Newest first.
  final List<Message> messages;
  final int index;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    const middle = ValueKey('found');
    return Scaffold(
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(CupertinoIcons.back, color: colors.tint, size: 30),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(dayLabel(messages[index].sentAt),
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w600, color: colors.text)),
      ),
      body: ChatWallpaper(
        theme: ChatTheme.byId(conversation.themeId),
        child: CustomScrollView(
          center: middle,
          anchor: 0.35,
          slivers: [
            // Grows upwards: older messages.
            SliverList.builder(
              itemCount: messages.length - index - 1,
              itemBuilder: (context, i) =>
                  _row(context, colors, messages[index + 1 + i]),
            ),
            // Starts with the found message, then newer ones.
            SliverList.builder(
              key: middle,
              itemCount: index + 1,
              itemBuilder: (context, i) =>
                  _row(context, colors, messages[index - i], found: i == 0),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, AppColors colors, Message message,
      {bool found = false}) {
    final isMine = message.senderId == service.me!.id;
    final name = isMine ? 'You' : conversation.shortNameOf(message.senderId);
    if (message.isNotice) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
        child: EmojiText('$name ${message.text}',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: colors.secondary)),
      );
    }
    return Container(
      color: found ? AppColors.accent.withAlpha(36) : null,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Column(
        crossAxisAlignment:
            isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 2),
            child: EmojiText('$name, ${clock(message.sentAt)}',
                style: TextStyle(fontSize: 12, color: colors.secondary)),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: min(MediaQuery.sizeOf(context).width * 0.74, 520)),
            child: MessageBubble(
              message: message,
              isMine: isMine,
              showTail: true,
              theme: ChatTheme.byId(conversation.themeId),
              loadVoice: () => service.loadVoice(conversation.id, message),
              replyName: message.replySenderId == null
                  ? null
                  : message.replySenderId == service.me!.id
                      ? 'You'
                      : conversation
                          .nameOf(message.replySenderId!)
                          .split(' ')
                          .first,
            ),
          ),
        ],
      ),
    );
  }
}
