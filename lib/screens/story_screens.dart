import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../models.dart';
import '../seen_stories.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/emoji_text.dart';
import '../time_format.dart';
import '../widgets/avatar.dart';

/// Backgrounds for a story with words only, from top left to bottom right.
/// White text is readable on all. A story saves the position in this list, so
/// only add new ones at the end.
const storyBackgrounds = [
  [Color(0xFF2359F0), Color(0xFF2359F0)],
  [Color(0xFF166238), Color(0xFF166238)],
  [Color(0xFF86206F), Color(0xFF86206F)],
  [Color(0xFFB3402A), Color(0xFFB3402A)],
  [Color(0xFF5535BE), Color(0xFF5535BE)],
  [Color(0xFF22283A), Color(0xFF22283A)],
  [Color(0xFF7A2BC4), Color(0xFFC2255C)],
  [Color(0xFF0B5C8A), Color(0xFF16703F)],
  [Color(0xFFB02A37), Color(0xFFA34A00)],
  [Color(0xFF141E46), Color(0xFF5B2A86)],
];

BoxDecoration _backgroundOf(int color) => BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: storyBackgrounds[color.abs() % storyBackgrounds.length],
      ),
    );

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

  final _text = EmojiTextController();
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

  Future<void> _choosePhoto() async {
    final source = await showCupertinoModalPopup<ImageSource>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(sheet, ImageSource.camera),
            child: const Text('Take photo'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(sheet, ImageSource.gallery),
            child: const Text('Choose from library'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(sheet),
          child: const Text('Cancel'),
        ),
      ),
    );
    if (source != null) await _pickPhoto(source);
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final file = await ImagePicker()
          .pickImage(source: source, maxWidth: 1080, imageQuality: 60);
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

  bool get _isEmpty => _photo == null && _text.text.trim().isEmpty;

  /// Asks first if there is something to lose.
  Future<void> _close() async {
    if (_sending) return;
    if (!_isEmpty) {
      final sure = await showCupertinoDialog<bool>(
        context: context,
        builder: (dialog) => CupertinoAlertDialog(
          title: const Text('Throw this story away?'),
          actions: [
            CupertinoDialogAction(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Keep editing')),
            CupertinoDialogAction(
                isDestructiveAction: true,
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Throw away')),
          ],
        ),
      );
      if (sure != true) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _post() async {
    // Some emojis count as many letters, and Firestore refuses more than 300.
    if (_text.text.trim().runes.length > 300) {
      _say('That is too long. Use fewer words or emojis.');
      return;
    }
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
    return PopScope(
      canPop: _isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          decoration: photo == null
              ? _backgroundOf(_color)
              : const BoxDecoration(color: Colors.black),
          child: SafeArea(
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Close',
                      onPressed: _close,
                      icon:
                          const Icon(CupertinoIcons.xmark, color: Colors.white),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip:
                          photo == null ? 'Add a photo' : 'Remove the photo',
                      onPressed: photo == null
                          ? _choosePhoto
                          : () => setState(() => _photo = null),
                      icon: Icon(
                          photo == null
                              ? CupertinoIcons.photo
                              : CupertinoIcons.trash,
                          color: Colors.white),
                    ),
                  ],
                ),
                Expanded(
                  child: photo == null
                      ? Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 28),
                            child:
                                _field('Type your story', 30, TextAlign.center),
                          ),
                        )
                      : Image.memory(photo, fit: BoxFit.contain),
                ),
                if (photo != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: _field('Add a caption', 17, TextAlign.start),
                  ),
                if (photo == null) _backgrounds(),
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
        ),
      ),
    );
  }

  Widget _backgrounds() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            for (var i = 0; i < storyBackgrounds.length; i++)
              Semantics(
                button: true,
                selected: i == _color,
                label: 'Background ${i + 1}',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _color = i),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: _backgroundOf(i).copyWith(
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: i == _color ? Colors.white : Colors.white54,
                            width: i == _color ? 3 : 1.5),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );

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

/// The stories of one person, oldest first.
class StoryPerson {
  const StoryPerson({required this.name, required this.stories});

  final String name;
  final List<Story> stories;
}

/// Shows stories one after another, then goes on to the next person. Tap the
/// right side for the next one, the left side to go back, and hold to pause.
/// On a computer the arrow keys, space and Esc work too.
class StoryViewer extends StatefulWidget {
  const StoryViewer({
    super.key,
    required this.service,
    required this.people,
    this.start = 0,
    this.onReply,
  });

  final ChatService service;
  final List<StoryPerson> people;

  /// Who to begin with.
  final int start;

  /// Sends a reply to the chat with this person. Null hides the reply box.
  final Future<void> Function(Story story, String text)? onReply;

  @override
  State<StoryViewer> createState() => _StoryViewerState();
}

/// Why a story is standing still. It goes on once there is no reason left.
enum _Wait { loading, typing, holding, key, sheet }

class _StoryViewerState extends State<StoryViewer>
    with SingleTickerProviderStateMixin {
  // "Preserve", because a phone set to reduce animations would otherwise rush
  // through every story in a fraction of a second.
  late final AnimationController _progress = AnimationController(
      vsync: this, animationBehavior: AnimationBehavior.preserve)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) _go(1);
    });

  late final List<List<Story>> _stories = [
    for (final person in widget.people) [...person.stories],
  ];
  late int _person = widget.start;
  int _index = 0;
  final Set<_Wait> _waits = {};
  final Map<String, Uint8List> _photos = {};
  final Map<String, Future<Uint8List?>> _loading = {};
  List<String>? _viewers;
  bool _viewersFailed = false;
  bool _photoFailed = false;
  final _reply = EmojiTextController();
  final _replyFocus = FocusNode();
  final _keys = FocusNode();

  /// Shown for a moment after a reply was sent.
  String? _sent;
  Timer? _sentTimer;

  List<Story> get _list => _stories[_person];
  String get _name => widget.people[_person].name;
  Story get _now => _list[_index];
  bool get _isMine => _now.ownerId == widget.service.me?.id;

  @override
  void initState() {
    super.initState();
    _replyFocus.addListener(() {
      if (_replyFocus.hasFocus) {
        _pause(_Wait.typing);
      } else {
        _resume(_Wait.typing);
        _keys.requestFocus(); // So the arrow keys work again.
      }
    });
    _index = _firstNew();
    // After the first frame, because the seen list redraws the screen below.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _open();
    });
  }

  @override
  void dispose() {
    _sentTimer?.cancel();
    _reply.dispose();
    _replyFocus.dispose();
    _keys.dispose();
    _progress.dispose();
    super.dispose();
  }

  int _firstNew() {
    final i = _list.indexWhere((s) => !SeenStories.instance.contains(s.id));
    return i < 0 ? 0 : i;
  }

  void _pause(_Wait why) {
    _progress.stop();
    if (_waits.add(why) && mounted) setState(() {});
  }

  void _resume(_Wait why) {
    if (!mounted) return;
    if (_waits.remove(why)) setState(() {});
    if (_waits.isEmpty) _progress.forward();
  }

  /// Enough time to read the words, between 5 and 15 seconds.
  static Duration _timeFor(Story story) => Duration(
      milliseconds: (3500 + story.text.length * 60).clamp(5000, 15000));

  Future<Uint8List?> _load(Story story) async {
    final ready = _photos[story.id];
    if (ready != null) return ready;
    try {
      final photo =
          await (_loading[story.id] ??= widget.service.loadStoryPhoto(story));
      if (photo != null) _photos[story.id] = photo;
      return photo;
    } catch (_) {
      return null;
    } finally {
      _loading.remove(story.id)?.ignore();
    }
  }

  Future<void> _open() async {
    final story = _now;
    _pause(_Wait.loading);
    _progress
      ..duration = _timeFor(story)
      ..value = 0;
    setState(() {
      _viewers = null;
      _viewersFailed = false;
      _photoFailed = false;
    });
    if (_isMine) _loadViewers(story);
    if (story.hasPhoto) {
      final photo = await _load(story);
      if (!mounted || story.id != _now.id) return;
      setState(() => _photoFailed = photo == null);
    }
    // A photo that did not load has not been seen.
    if (!_photoFailed && !SeenStories.instance.contains(story.id)) {
      widget.service.markStorySeen(story).ignore();
      SeenStories.instance.add(story.id);
    }
    _resume(_Wait.loading);
    // Get the next photo ready, so there is no waiting.
    final next = _index + 1 < _list.length
        ? _list[_index + 1]
        : _person + 1 < _stories.length
            ? _stories[_person + 1].first
            : null;
    if (next != null && next.hasPhoto) _load(next).ignore();
  }

  Future<void> _loadViewers(Story story) async {
    try {
      final names = await widget.service.storyViewers(story);
      if (mounted && story.id == _now.id) setState(() => _viewers = names);
    } catch (_) {
      if (mounted && story.id == _now.id) setState(() => _viewersFailed = true);
    }
  }

  void _go(int step) {
    if (!mounted) return;
    _waits.remove(_Wait.key);
    final next = _index + step;
    if (next >= 0 && next < _list.length) {
      _index = next;
    } else if (step > 0) {
      if (_person + 1 >= _stories.length) {
        Navigator.of(context).pop();
        return;
      }
      _person++;
      _index = _firstNew();
      _reply.clear();
    } else if (_person > 0) {
      _person--;
      _index = _list.length - 1;
      _reply.clear();
    }
    _open();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (_replyFocus.hasFocus) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) {
        _waits.contains(_Wait.key) ? _resume(_Wait.key) : _pause(_Wait.key);
      }
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowRight) {
      _go(1);
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      _go(-1);
    } else if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Future<void> _delete() async {
    _pause(_Wait.sheet);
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
      _resume(_Wait.sheet);
      return;
    }
    try {
      await widget.service.deleteStory(story);
      if (!mounted) return;
      if (_list.length == 1) {
        Navigator.of(context).pop();
        return;
      }
      // Carry on with the ones that are left.
      _list.remove(story);
      if (_index >= _list.length) _index = _list.length - 1;
      _waits.remove(_Wait.sheet);
      _open();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not delete it. Try again.')));
      _resume(_Wait.sheet);
    }
  }

  Future<void> _showViewers() async {
    final names = _viewers;
    if (_viewersFailed) {
      setState(() => _viewersFailed = false);
      _loadViewers(_now);
      return;
    }
    if (names == null || names.isEmpty) return;
    _pause(_Wait.sheet);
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
                title: EmojiText(name,
                    style: TextStyle(color: AppColors.of(sheet).text)),
              ),
          ],
        ),
      ),
    );
    _resume(_Wait.sheet);
  }

  @override
  Widget build(BuildContext context) {
    final story = _now;
    final held = _waits.contains(_Wait.holding);
    return Focus(
      focusNode: _keys,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Container(
          decoration: story.hasPhoto ? null : _backgroundOf(story.color),
          child: GestureDetector(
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
            onLongPressStart: (_) => _pause(_Wait.holding),
            onLongPressEnd: (_) => _resume(_Wait.holding),
            onLongPressCancel: () => _resume(_Wait.holding),
            onVerticalDragEnd: (drag) {
              if ((drag.primaryVelocity ?? 0) > 200)
                Navigator.of(context).pop();
            },
            child: SafeArea(
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  // Out of the way while you hold to look.
                  _fade(
                      hidden: held,
                      child: Column(children: [_bars(), _header(story)])),
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        story.hasPhoto ? _photo(story) : _words(story),
                        _sentNote(),
                      ],
                    ),
                  ),
                  if (story.hasPhoto && story.text.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(18),
                      child: EmojiText(story.text,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 17)),
                    ),
                  if (_isMine)
                    _fade(hidden: held, child: _seenBy())
                  else if (widget.onReply != null)
                    // Missing a button here must not skip the story.
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {},
                      child: _fade(hidden: held, child: _replyBox()),
                    )
                  else
                    const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _fade({required bool hidden, required Widget child}) =>
      AnimatedOpacity(
        opacity: hidden ? 0 : 1,
        duration: const Duration(milliseconds: 150),
        child: child,
      );

  Widget _sentNote() {
    final text = _sent;
    return IgnorePointer(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: text == null
              ? const SizedBox.shrink()
              : Semantics(
                  key: ValueKey(text),
                  liveRegion: true,
                  child: Container(
                    margin: const EdgeInsets.all(12),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: EmojiText(text,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 15)),
                  ),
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
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Could not load this photo.',
                    style: TextStyle(color: Colors.white)),
                CupertinoButton(
                  onPressed: _open,
                  child: const Text('Try again',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w600)),
                ),
              ],
            )
          : const CupertinoActivityIndicator(color: Colors.white),
    );
  }

  Future<void> _sendReply(String text) async {
    if (text.trim().isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final story = _now;
    final isTyped = _reply.text.isNotEmpty && text == _reply.text;
    if (isTyped) _reply.clear();
    _replyFocus.unfocus();
    try {
      await widget.onReply!(story, text.trim());
      if (!mounted) return;
      setState(() => _sent = isTyped ? 'Reply sent' : 'Sent $text');
      _sentTimer?.cancel();
      _sentTimer = Timer(const Duration(milliseconds: 1600), () {
        if (mounted) setState(() => _sent = null);
      });
    } catch (_) {
      // Give the words back, so they don't have to be written again.
      if (isTyped && mounted && story.id == _now.id && _reply.text.isEmpty) {
        _reply.text = text;
      }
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
                hintText: 'Reply to ${_name.split(' ').first}',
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
              _viewersFailed
                  ? 'Could not load views. Tap to try again.'
                  : viewers == null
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
            Avatar(name: _name, size: 38, userId: story.ownerId),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EmojiText(_isMine ? 'Your story' : _name,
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
