import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../games_open.dart';
import '../data_saver.dart';
import '../mentions.dart';
import '../models.dart';
import '../ongoing_call.dart';
import '../services/mic_error.dart';
import '../services/voice_recorder.dart';
import '../theme.dart';
import '../truth_or_dare.dart';
import 'emoji_text.dart';
import '../voice_player.dart';
import 'event.dart';
import 'menu.dart';
import 'motion.dart';
import 'poll.dart';
import 'sticker_sheet.dart';
import 'voice_bubble.dart';

/// Recording a voice message. "Held" lasts while your finger is down;
/// "locked" keeps going after a short tap until you send or delete it.
enum _Voice { off, starting, held, locked }

/// The text box at the bottom of a chat.
class Composer extends StatefulWidget {
  const Composer({
    super.key,
    required this.onSend,
    required this.onTyping,
    required this.focusNode,
    this.replyName,
    this.replyText,
    this.onCancelReply,
    this.editing,
    this.onCancelEdit,
    this.draft = '',
    this.onDraft,
    this.onGames,
    this.onSchedule,
    this.people = const [],
  });

  final ValueChanged<Draft> onSend;
  final ValueChanged<bool> onTyping;
  final FocusNode focusNode;
  final String? replyName;
  final String? replyText;
  final VoidCallback? onCancelReply;

  /// The message being changed, or null when writing a new one.
  final Message? editing;
  final VoidCallback? onCancelEdit;

  /// What was typed here before, and where to keep it when this closes.
  final String draft;
  final ValueChanged<String>? onDraft;

  final VoidCallback? onGames;
  final void Function(String text, DateTime at)? onSchedule;

  /// First names of the others in a group, to mention with an @.
  final List<String> people;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  // Firestore documents can't be larger than 1 MB, so photos stay below that.
  static const _maxImageBytes = 800 * 1024;

  final _text = EmojiTextController();
  Uint8List? _image;

  /// The photo can be opened one time only.
  bool _once = false;

  /// Put aside while you change an older message.
  String _keptText = '';
  Uint8List? _keptImage;
  Timer? _idle;
  DateTime? _typingSentAt;

  VoiceRecorder? _recorder;
  _Voice _voice = _Voice.off;
  DateTime _pressedAt = DateTime.now();
  double _slide = 0;
  static const _cancelAt = -90.0;

  bool get _canSend => _text.text.trim().isNotEmpty || _image != null;

  @override
  void initState() {
    super.initState();
    _text.text = widget.draft;
  }

  @override
  void dispose() {
    widget.onDraft?.call(widget.editing == null ? _text.text : _keptText);
    _stopTyping();
    _recorder?.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(Composer old) {
    super.didUpdateWidget(old);
    final editing = widget.editing;
    if (editing?.id == old.editing?.id) return;
    if (old.editing == null) {
      _keptText = _text.text;
      _keptImage = _image;
    }
    _image = editing == null ? _keptImage : null;
    final text = editing?.text ?? _keptText;
    _text.value = TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
  }

  void _changed(String value) {
    setState(() {});
    if (value.isEmpty) {
      _stopTyping();
      return;
    }
    // Tell the others at most once every five seconds, not on every key.
    final last = _typingSentAt;
    if (last == null ||
        DateTime.now().difference(last) > const Duration(seconds: 5)) {
      _typingSentAt = DateTime.now();
      widget.onTyping(true);
    }
    _idle?.cancel();
    _idle = Timer(const Duration(seconds: 5), _stopTyping);
  }

  void _stopTyping() {
    _idle?.cancel();
    if (_typingSentAt == null) return;
    _typingSentAt = null;
    widget.onTyping(false);
  }

  Future<void> _pick(ImageSource source) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await ImagePicker().pickImage(
          source: source,
          maxWidth: DataSaver.instance.photoWidth,
          imageQuality: DataSaver.instance.photoQuality);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > _maxImageBytes) {
        messenger.showSnackBar(const SnackBar(
            content: Text('That photo is too large. Try a smaller one.')));
        return;
      }
      if (mounted) setState(() => _image = bytes);
    } catch (_) {
      messenger.showSnackBar(
          const SnackBar(content: Text('Could not open that photo.')));
    }
  }

  Future<void> _attach() async {
    final choice = await showPingMenu<String>(context, items: [
      const MenuItem('camera', 'Take photo', CupertinoIcons.camera),
      const MenuItem(
          'gallery', 'Choose from library', CupertinoIcons.photo_on_rectangle),
      if (widget.onGames != null)
        MenuItem('games', 'Games', CupertinoIcons.game_controller,
            detail: gamesAreOpen ? null : 'Coming soon'),
      const MenuItem('game', 'Truth or dare', CupertinoIcons.question_circle),
      const MenuItem('poll', 'Poll', CupertinoIcons.chart_bar_alt_fill),
      const MenuItem('event', 'Event', CupertinoIcons.calendar),
      if (widget.onSchedule != null)
        const MenuItem('later', 'Send later', CupertinoIcons.clock),
    ]);
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'camera':
        await _pick(ImageSource.camera);
      case 'gallery':
        await _pick(ImageSource.gallery);
      case 'games':
        widget.onGames!();
      case 'game':
        widget.onSend(
            const Draft(text: 'Truth or dare?', game: GameCard(GameStep.ask)));
      case 'poll':
        final poll = await askForPoll(context);
        if (poll != null && mounted) widget.onSend(Draft(poll: poll));
      case 'event':
        final event = await askForEvent(context);
        if (event != null && mounted) widget.onSend(Draft(event: event));
      case 'later':
        await _later();
    }
  }

  /// Uses the words in the box, or asks for some.
  Future<void> _later() async {
    var text = _text.text.trim();
    final typed = text.isNotEmpty;
    if (!typed) {
      final asked = await askForText(context,
          title: 'Send later', value: '', maxLength: 1000, action: 'Next');
      text = asked?.trim() ?? '';
      if (text.isEmpty || !mounted) return;
    }
    final at = await pickTime(context,
        title: 'When should it go out?',
        message: 'Ping sends it from this device, so keep Ping open around '
            'that time. If it is closed, it goes out when you open it.',
        start: nextHour(),
        action: 'Schedule');
    if (at == null || !mounted) return;
    if (typed) {
      _stopTyping();
      setState(_text.clear);
    }
    widget.onSchedule!(text, at);
  }

  /// Names that fit the @ you are typing.
  List<String> get _mentions {
    if (widget.people.isEmpty) return const [];
    final typing = typingMention(_text.text, _text.selection.baseOffset);
    if (typing == null) return const [];
    return [
      for (final name in {everyone, ...widget.people})
        if (name.toLowerCase().startsWith(typing.toLowerCase())) name,
    ];
  }

  void _mention(String name) {
    final cursor = _text.selection.baseOffset;
    final start = _text.text.lastIndexOf('@', cursor - 1);
    final before = '${_text.text.substring(0, start)}@$name ';
    _text.value = TextEditingValue(
        text: before + _text.text.substring(cursor),
        selection: TextSelection.collapsed(offset: before.length));
    setState(() {});
    widget.focusNode.requestFocus();
  }

  Widget _mentionBar(AppColors colors, List<String> names) => SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(10, 0, 0, 8),
          children: [
            for (final name in names)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Pressable(
                  onTap: () => _mention(name),
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                        color: colors.field,
                        borderRadius: BorderRadius.circular(18)),
                    child: EmojiText('@$name',
                        style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: colors.tint)),
                  ),
                ),
              ),
          ],
        ),
      );

  void _send() {
    if (!_canSend) return;
    final text = _text.text.trim();
    final image = _image;
    final once = _once && image != null;
    _idle?.cancel();
    _typingSentAt = null; // Sending a message also clears the typing state.
    setState(() {
      _text.clear();
      _image = null;
      _once = false;
    });
    widget.onSend(Draft(text: text, image: image, isOnce: once));
  }

  Future<void> _sticker() async {
    final draft = await showStickerSheet(context);
    if (draft != null && mounted) widget.onSend(draft);
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _startVoice({bool locked = false}) async {
    if (_voice != _Voice.off) return;
    if (OngoingCall.instance.isActive) {
      _say('You can record again when your call is over.');
      return;
    }
    _pressedAt = DateTime.now();
    _slide = 0;
    setState(() => _voice = _Voice.starting);
    VoicePlayer.instance.stop();
    final recorder = _recorder ??= VoiceRecorder();
    var allowed = false;
    try {
      await recorder.start();
      allowed = true;
    } on MicException catch (e) {
      _say(e.message);
    } catch (e) {
      _say('Could not start the microphone. ($e)');
    }
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    setState(() => _voice = !allowed
        ? _Voice.off
        // If the finger is already up, the permission box probably got in
        // the way, so keep recording and show the buttons.
        : locked || !_fingerDown
            ? _Voice.locked
            : _Voice.held);
  }

  bool _fingerDown = false;

  void _micDown(PointerDownEvent _) {
    if (_voice != _Voice.off) return;
    _fingerDown = true;
    _startVoice();
  }

  void _micMove(PointerMoveEvent event) {
    if (_voice != _Voice.held) return;
    setState(() => _slide = (_slide + event.delta.dx).clamp(-140.0, 0.0));
    if (_slide <= _cancelAt) _cancelVoice();
  }

  void _micUp(PointerEvent event) {
    if (!_fingerDown) return;
    _fingerDown = false;
    if (_voice != _Voice.held) return;
    final held = DateTime.now().difference(_pressedAt);
    if (event is PointerCancelEvent ||
        held < const Duration(milliseconds: 400)) {
      setState(() => _voice = _Voice.locked);
    } else {
      _sendVoice();
    }
  }

  Future<void> _cancelVoice() async {
    HapticFeedback.lightImpact();
    setState(() => _voice = _Voice.off);
    await _recorder?.cancel();
  }

  Future<void> _sendVoice() async {
    setState(() => _voice = _Voice.off);
    final recording = await _recorder?.stop();
    if (!mounted) return;
    if (recording == null) {
      _say('Hold the microphone to record.');
    } else {
      widget.onSend(Draft(voice: recording));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final mentions = _mentions;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (mentions.isNotEmpty) _mentionBar(colors, mentions),
            if (widget.editing != null)
              _bar(colors, CupertinoIcons.pencil, 'Editing message',
                  widget.editing!.text, 'Cancel edit', widget.onCancelEdit)
            else if (widget.replyText != null)
              _bar(
                  colors,
                  CupertinoIcons.reply,
                  'Replying to ${widget.replyName ?? ''}',
                  widget.replyText!,
                  'Cancel reply',
                  widget.onCancelReply),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (_voice == _Voice.off && widget.editing == null)
                  Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: IconButton(
                      tooltip: 'Add something',
                      onPressed: _attach,
                      style: IconButton.styleFrom(
                        fixedSize: const Size.square(48),
                        backgroundColor: colors.field,
                      ),
                      icon: Icon(CupertinoIcons.add,
                          size: 24, color: colors.text),
                    ),
                  ),
                Expanded(
                  child: _voice != _Voice.off
                      ? _recordingBar(colors)
                      : Container(
                          constraints: const BoxConstraints(minHeight: 48),
                          decoration: BoxDecoration(
                            color: colors.field,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_image != null) _photoPreview(colors),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Expanded(child: _field(colors)),
                                  if (_canSend)
                                    _sendButton()
                                  else if (widget.editing == null)
                                    Semantics(
                                      button: true,
                                      label: 'Stickers and GIFs',
                                      excludeSemantics: true,
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: _sticker,
                                        child: SizedBox.square(
                                          dimension: 48,
                                          child: Icon(CupertinoIcons.smiley,
                                              color: colors.secondary,
                                              size: 25),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                ),
                if (!_canSend && widget.editing == null) _micButton(colors),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _micButton(AppColors colors) {
    final locked = _voice == _Voice.locked;
    return Padding(
      // The key keeps this button alive while the rest of the row changes, so
      // it still notices when the finger lifts.
      key: const ValueKey('mic'),
      padding: const EdgeInsets.only(left: 7),
      child: Semantics(
        button: true,
        label: locked ? 'Send voice message' : 'Record a voice message',
        excludeSemantics: true,
        onTap: locked ? _sendVoice : () => _startVoice(locked: true),
        child: GestureDetector(
          onTap: locked ? _sendVoice : null,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _micDown,
            onPointerMove: _micMove,
            onPointerUp: _micUp,
            onPointerCancel: _micUp,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.accent,
              ),
              child: Icon(
                  locked ? CupertinoIcons.arrow_up : CupertinoIcons.mic_fill,
                  size: 22,
                  color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }

  Widget _recordingBar(AppColors colors) {
    final recorder = _recorder!;
    return ListenableBuilder(
      listenable: recorder,
      builder: (context, _) => Container(
        height: 48,
        padding: const EdgeInsets.only(right: 14),
        decoration: BoxDecoration(
          color: colors.field,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          children: [
            if (_voice == _Voice.locked)
              IconButton(
                tooltip: 'Delete recording',
                onPressed: _cancelVoice,
                icon: const Icon(CupertinoIcons.trash,
                    color: AppColors.danger, size: 21),
              )
            else
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 14),
                child: Icon(Icons.circle, color: AppColors.danger, size: 12),
              ),
            Text(shortLength(recorder.length),
                style: TextStyle(
                    color: colors.text,
                    fontSize: 16,
                    fontFeatures: const [FontFeature.tabularFigures()])),
            const SizedBox(width: 12),
            Expanded(
              child: _voice == _Voice.held
                  ? Opacity(
                      opacity: (1 + _slide / 110).clamp(0.2, 1.0),
                      child: Transform.translate(
                        offset: Offset(_slide * 0.4, 0),
                        child: Text('‹ Slide to cancel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: colors.secondary, fontSize: 15)),
                      ),
                    )
                  : recorder.isFull
                      ? Text('Time is up. Send it?',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(color: colors.secondary, fontSize: 15))
                      : CustomPaint(
                          size: const Size(double.infinity, 26),
                          painter: BarsPainter([
                            for (var i = 40; i > 0; i--)
                              recorder.levels.length >= i
                                  ? recorder.levels[recorder.levels.length - i]
                                  : 0,
                          ], 1, AppColors.accent),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(AppColors colors) {
    return TextField(
      controller: _text,
      focusNode: widget.focusNode,
      onChanged: _changed,
      minLines: 1,
      maxLines: 6,
      maxLength: 4000,
      textCapitalization: TextCapitalization.sentences,
      style: TextStyle(fontSize: 16.5, color: colors.text),
      decoration: InputDecoration(
        hintText: 'Message',
        hintStyle: TextStyle(color: colors.secondary),
        border: InputBorder.none,
        counterText: '',
        isDense: true,
        contentPadding: const EdgeInsets.fromLTRB(18, 12, 6, 12),
      ),
    );
  }

  Widget _sendButton() {
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Semantics(
        button: true,
        label: 'Send',
        child: GestureDetector(
          onTap: _send,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.accent,
              shape: BoxShape.circle,
            ),
            child: const Icon(CupertinoIcons.arrow_up,
                size: 20, color: Colors.white),
          ),
        ),
      ),
    );
  }

  Widget _photoPreview(AppColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.memory(_image!,
                    width: 120, height: 120, fit: BoxFit.cover),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: GestureDetector(
                  onTap: () => setState(() {
                    _image = null;
                    _once = false;
                  }),
                  child: const Icon(CupertinoIcons.xmark_circle_fill,
                      color: Colors.white, size: 26, semanticLabel: 'Remove'),
                ),
              ),
            ],
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Semantics(
              button: true,
              toggled: _once,
              child: GestureDetector(
                onTap: () => setState(() => _once = !_once),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    color: _once ? AppColors.accent : colors.background,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.looks_one_outlined,
                          size: 21, color: _once ? Colors.white : colors.text),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text('View once',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: _once ? Colors.white : colors.text)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bar(AppColors colors, IconData icon, String title, String text,
      String cancel, VoidCallback? onCancel) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 0, 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: colors.secondary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(title,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.text)),
                EmojiText(text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: colors.secondary)),
              ],
            ),
          ),
          IconButton(
            tooltip: cancel,
            onPressed: onCancel,
            icon: Icon(CupertinoIcons.xmark, size: 18, color: colors.secondary),
          ),
        ],
      ),
    );
  }
}
