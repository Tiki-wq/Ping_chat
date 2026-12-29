import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../nicknames.dart';
import '../models.dart';
import '../seen_stories.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../time_format.dart';
import '../widgets/avatar.dart';
import '../widgets/emoji_text.dart';

/// Backgrounds for a story with words only. White text is readable on all.
const storyColors = [
  Color(0xFF2359F0),
  Color(0xFF166238),
  Color(0xFF86206F),
  Color(0xFFB3402A),
  Color(0xFF5535BE),
  Color(0xFF22283A),
];

/// Where you write a story or add a photo.
class NewStoryScreen extends StatefulWidget {
  const NewStoryScreen({super.key, required this.service, required this.chats});

  final ChatService service;
  final List<Conversation> chats;

  @override
  State<NewStoryScreen> createState() => _NewStoryScreenState();
}

class _NewStoryScreenState extends State<NewStoryScreen> {
  static const _maxPhotoBytes = 800 * 1024;

  final _text = TextEditingController();
  int _color = 0;
  Uint8List? _photo;
  bool _sending = false;

  bool get _canPost =>
      !_sending && (_photo != null || _text.text.trim().isNotEmpty);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _pickPhoto() async {
    try {
      final file = await ImagePicker().pickImage(
          source: ImageSource.gallery, maxWidth: 1080, imageQuality: 60);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > _maxPhotoBytes) {
        _say('That photo is too large. Try a smaller one.');
      } else if (mounted) {
        setState(() => _photo = bytes);
      }
    } catch (_) {
      _say('Could not open that photo.');
    }
  }

  Future<void> _post() async {
    setState(() => _sending = true);
    try {
      await widget.service.postStory(widget.chats,
          text: _text.text.trim(), color: _color, photo: _photo);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      _say('Could not post your story. Please try again.');
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    return Scaffold(
      backgroundColor: photo == null ? storyColors[_color] : Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(CupertinoIcons.xmark, color: Colors.white),
                ),
                const Spacer(),
                IconButton(
                  tooltip: photo == null ? 'Add a photo' : 'Remove the photo',
                  onPressed: photo == null
                      ? _pickPhoto
                      : () => setState(() => _photo = null),
                  icon: Icon(
                      photo == null
                          ? CupertinoIcons.photo
                          : CupertinoIcons.trash,
                      color: Colors.white),
                ),
                if (photo == null)
                  IconButton(
                    tooltip: 'Change the colour',
                    onPressed: () => setState(
                        () => _color = (_color + 1) % storyColors.length),
                    icon: const Icon(CupertinoIcons.paintbrush,
                        color: Colors.white),
                  ),
              ],
            ),
            Expanded(
              child: photo == null
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: _field('Type your story', 30, TextAlign.center),
                      ),
                    )
                  : Image.memory(photo, fit: BoxFit.contain),
            ),
            if (photo != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _field('Add a caption', 17, TextAlign.start),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Column(
                children: [
                  const Text(
                    'People you have messaged can see this for 24 hours.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF111318),
                        disabledBackgroundColor: Colors.white24,
                        disabledForegroundColor: Colors.white,
                      ),
                      onPressed: _canPost ? _post : null,
                      child: Text(_sending ? 'Posting…' : 'Post story',
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(String hint, double size, TextAlign align) => TextField(
        controller: _text,
        onChanged: (_) => setState(() {}),
        autofocus: _photo == null,
        minLines: 1,
        maxLines: 6,
        maxLength: 280,
        textAlign: align,
        textCapitalization: TextCapitalization.sentences,
        cursorColor: Colors.white,
        style: TextStyle(
            color: Colors.white,
            fontSize: size,
            height: 1.3,
            fontWeight: FontWeight.w600),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: Colors.white70),
          counterText: '',
          border: InputBorder.none,
        ),
      );
}

/// Shows one person's stories one after another. Tap the right side for the
/// next one, the left side to go back, and hold to pause.
class StoryViewer extends StatefulWidget {
  const StoryViewer({
    super.key,
    required this.service,
    required this.name,
    required this.stories,
    this.onReply,
  });

  final ChatService service;
  final String name;
  final List<Story> stories;

  /// Sends a reply to the chat with this person. Null hides the reply box.
  final Future<void> Function(Story story, String text)? onReply;

  @override
  State<StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends State<StoryViewer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress =
      AnimationController(vsync: this, duration: const Duration(seconds: 6))
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _go(1);
        });

  late final List<Story> _list = [...widget.stories];
  late int _index;
  final Map<String, Uint8List> _photos = {};
  List<String>? _viewers;
  bool _photoFailed = false;
  final _reply = TextEditingController();
  final _replyFocus = FocusNode();

  Story get _now => _list[_index];
  bool get _isMine => _now.ownerId == widget.service.me?.id;

  @override
  void initState() {
    super.initState();
    _replyFocus.addListener(() {
      // Wait while somebody is writing.
      _replyFocus.hasFocus ? _progress.stop() : _progress.forward();
    });
    final firstNew =
        _list.indexWhere((s) => !SeenStories.instance.contains(s.id));
    _index = firstNew < 0 ? 0 : firstNew;
    // After the first frame, because the seen list redraws the screen below.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _open();
    });
  }

  @override
  void dispose() {
    _reply.dispose();
    _replyFocus.dispose();
    _progress.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final story = _now;
    _progress
      ..stop()
      ..value = 0;
    setState(() {
      _viewers = null;
      _photoFailed = false;
    });
    if (_isMine) _loadViewers(story);
    if (story.hasPhoto && !_photos.containsKey(story.id)) {
      Uint8List? photo;
      try {
        photo = await widget.service.loadStoryPhoto(story);
      } catch (_) {}
      if (!mounted || story != _now) return;
      setState(() {
        if (photo == null) {
          _photoFailed = true;
        } else {
          _photos[story.id] = photo;
        }
      });
    }
    if (!SeenStories.instance.contains(story.id)) {
      widget.service.markStorySeen(story).ignore();
      SeenStories.instance.add(story.id);
    }
    _progress.forward();
  }

  Future<void> _loadViewers(Story story) async {
    try {
      final names = await widget.service.storyViewers(story);
      if (mounted && story == _now) setState(() => _viewers = names);
    } catch (_) {}
  }

  void _go(int step) {
    if (!mounted) return;
    final next = _index + step;
    if (next >= _list.length) {
      Navigator.of(context).pop();
      return;
    }
    _index = next < 0 ? 0 : next;
    _open();
  }

  Future<void> _delete() async {
    _progress.stop();
    final story = _now;
    final sure = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialog) => CupertinoAlertDialog(
        title: const Text('Delete this story?'),
        actions: [
          CupertinoDialogAction(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
          CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (!mounted) return;
    if (sure != true) {
      _progress.forward();
      return;
    }
    try {
      await widget.service.deleteStory(story);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not delete it. Try again.')));
      _progress.forward();
    }
  }

  Future<void> _showViewers() async {
    final names = _viewers;
    if (names == null || names.isEmpty) return;
    _progress.stop();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.of(context).background,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 14),
          children: [
            for (final name in names)
              ListTile(
                leading: Avatar(name: name, size: 38),
                title: Text(name,
                    style: TextStyle(color: AppColors.of(sheet).text)),
              ),
          ],
        ),
      ),
    );
    if (mounted) _progress.forward();
  }

  @override
  Widget build(BuildContext context) {
    final story = _now;
    return Scaffold(
      backgroundColor: story.hasPhoto
          ? Colors.black
          : storyColors[story.color.abs() % storyColors.length],
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (tap) {
          if (_replyFocus.hasFocus) {
            _replyFocus.unfocus();
            return;
          }
          _go(tap.localPosition.dx < MediaQuery.sizeOf(context).width / 3
              ? -1
              : 1);
        },
        onLongPressStart: (_) => _progress.stop(),
        onLongPressEnd: (_) => _progress.forward(),
        onVerticalDragEnd: (drag) {
          if ((drag.primaryVelocity ?? 0) > 200) Navigator.of(context).pop();
        },
        child: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 8),
              _bars(),
              _header(story),
              Expanded(child: story.hasPhoto ? _photo(story) : _words(story)),
              if (story.hasPhoto && story.text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: EmojiText(story.text,
                      textAlign: TextAlign.center,
                      style:
                          const TextStyle(color: Colors.white, fontSize: 17)),
                ),
              if (_isMine)
                _seenBy()
              else if (widget.onReply != null)
                _replyBox()
              else
                const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _words(Story story) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: EmojiText(story.text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  height: 1.3,
                  fontWeight: FontWeight.w600)),
        ),
      );

  Widget _photo(Story story) {
    final photo = _photos[story.id];
    if (photo != null) {
      return Image.memory(photo,
          fit: BoxFit.contain,
          width: double.infinity,
          semanticLabel: 'Photo story');
    }
    return Center(
      child: _photoFailed
          ? const Text('Could not load this photo.',
              style: TextStyle(color: Colors.white))
          : const CupertinoActivityIndicator(color: Colors.white),
    );
  }

  Future<void> _sendReply(String text) async {
    if (text.trim().isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final story = _now;
    _reply.clear();
    _replyFocus.unfocus();
    try {
      await widget.onReply!(story, text.trim());
      messenger
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(
            duration: Duration(seconds: 2), content: Text('Reply sent.')));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Could not send your reply. Please try again.')));
    }
  }

  Widget _replyBox() => Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final emoji in const ['❤️', '😂', '🔥', '😮', '😢', '👏'])
                  Semantics(
                    button: true,
                    label: 'Send $emoji',
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _sendReply(emoji),
                      child: SizedBox.square(
                        dimension: 46,
                        child: Center(
                            child: EmojiText(emoji,
                                style: const TextStyle(fontSize: 27))),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _reply,
              focusNode: _replyFocus,
              maxLength: 1000,
              textInputAction: TextInputAction.send,
              onSubmitted: _sendReply,
              textCapitalization: TextCapitalization.sentences,
              cursorColor: Colors.white,
              style: const TextStyle(color: Colors.white, fontSize: 16),
              decoration: InputDecoration(
                hintText:
                    'Reply to ${shortName(widget.stories.first.ownerId, widget.name)}',
                hintStyle: const TextStyle(color: Colors.white),
                counterText: '',
                filled: true,
                fillColor: Colors.black26,
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none),
              ),
            ),
          ],
        ),
      );

  Widget _seenBy() {
    final viewers = _viewers;
    return CupertinoButton(
      onPressed: _showViewers,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(CupertinoIcons.eye, color: Colors.white, size: 20),
          const SizedBox(width: 8),
          Text(
              viewers == null
                  ? '…'
                  : viewers.isEmpty
                      ? 'No views yet'
                      : 'Seen by ${viewers.length}',
              style: const TextStyle(color: Colors.white, fontSize: 15)),
        ],
      ),
    );
  }

  Widget _bars() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: AnimatedBuilder(
          animation: _progress,
          builder: (_, __) => Row(
            children: [
              for (var i = 0; i < _list.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        minHeight: 3,
                        value: i < _index
                            ? 1
                            : i == _index
                                ? _progress.value
                                : 0,
                        color: Colors.white,
                        backgroundColor: Colors.white30,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );

  Widget _header(Story story) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 6, 0),
        child: Row(
          children: [
            Avatar(name: widget.name, size: 38, userId: story.ownerId),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_isMine ? 'Your story' : widget.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600)),
                  Text('${dayLabel(story.createdAt)} ${clock(story.createdAt)}',
                      style:
                          const TextStyle(color: Colors.white, fontSize: 13)),
                ],
              ),
            ),
            if (_isMine)
              IconButton(
                tooltip: 'Delete story',
                onPressed: _delete,
                icon: const Icon(CupertinoIcons.trash,
                    color: Colors.white, size: 21),
              ),
            IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(CupertinoIcons.xmark,
                  color: Colors.white, size: 22),
            ),
          ],
        ),
      );
}
