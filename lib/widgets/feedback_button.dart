import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../feedback.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import 'menu.dart';
import 'motion.dart';

/// Floats above the tabs. Only its icon is left while you scroll down.
class FeedbackButton extends StatelessWidget {
  const FeedbackButton({super.key, required this.isSmall, required this.onTap});

  final bool isSmall;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      label: 'Feedback',
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        // The wide layout has no page around it to give text its style.
        child: Material(
            type: MaterialType.transparency,
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: AppColors.accent,
                borderRadius: BorderRadius.circular(24),
                boxShadow: const [
                  BoxShadow(
                      color: Color(0x40000000),
                      blurRadius: 14,
                      offset: Offset(0, 5)),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(CupertinoIcons.text_bubble_fill,
                      size: 20, color: Colors.white),
                  AnimatedSize(
                    duration: Duration(milliseconds: still ? 1 : 220),
                    curve: Curves.easeOut,
                    child: isSmall
                        ? const SizedBox(height: 20)
                        : const Padding(
                            padding: EdgeInsets.only(left: 8),
                            child: Text('Feedback',
                                maxLines: 1,
                                textScaler: TextScaler.noScaling,
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700)),
                          ),
                  ),
                ],
              ),
            )),
      ),
    );
  }
}

/// [page] is the tab it was opened from, which often says where to look.
Future<void> giveFeedback(
    BuildContext context, ChatService service, String page) async {
  final messenger = ScaffoldMessenger.of(context);
  final sent = await showPingSheet<bool>(
    context,
    title: 'Send feedback',
    builder: (sheet) => _FeedbackForm(service: service, page: page),
  );
  if (sent != true) return;
  messenger.showSnackBar(
      const SnackBar(content: Text('Thank you! Your feedback was sent.')));
}

class _FeedbackForm extends StatefulWidget {
  const _FeedbackForm({required this.service, required this.page});

  final ChatService service;
  final String page;

  @override
  State<_FeedbackForm> createState() => _FeedbackFormState();
}

class _FeedbackFormState extends State<_FeedbackForm> {
  /// Kept if the sheet is closed by accident.
  static String _draft = '';

  final _text = TextEditingController(text: _draft);
  FeedbackKind _kind = FeedbackKind.problem;
  Uint8List? _photo;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final file = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1080,
          maxHeight: 1920,
          imageQuality: 60);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        final fits = bytes.length <= 700 * 1024;
        _photo = fits ? bytes : _photo;
        _error = fits ? null : 'That picture is too large. Try another one.';
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not open that picture.');
    }
  }

  String _device() {
    final size = MediaQuery.sizeOf(context);
    final system = switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'iPhone or iPad',
      TargetPlatform.android => 'Android',
      TargetPlatform.macOS => 'Mac',
      TargetPlatform.windows => 'Windows',
      _ => 'Linux',
    };
    return '${widget.page} page, ${kIsWeb ? 'web app' : 'installed app'}, '
        '$system, ${size.width.round()} x ${size.height.round()}, '
        '${AppColors.of(context).isDark ? 'dark' : 'light'}';
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (_busy) return;
    if (text.length < 3) {
      setState(() => _error = 'Write a few words first.');
      return;
    }
    final navigator = Navigator.of(context);
    final note =
        NewFeedback(kind: _kind, text: text, device: _device(), photo: _photo);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service
          .sendFeedback(note)
          .timeout(const Duration(seconds: 20));
      _draft = '';
      if (mounted) navigator.pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'That did not go through. Check your connection and try '
            'again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final photo = _photo;
    final error = _error;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final kind in FeedbackKind.values)
                ChoicePill(kind.label,
                    selected: kind == _kind,
                    onTap: () => setState(() => _kind = kind)),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _text,
            minLines: 4,
            maxLines: 8,
            maxLength: NewFeedback.maxText,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (text) => _draft = text,
            decoration: InputDecoration(
              hintText: _kind.hint,
              hintStyle: TextStyle(color: colors.secondary),
              counterText: '',
              filled: true,
              fillColor: colors.field,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 10),
          if (photo == null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _busy ? null : _pick,
                icon: const Icon(CupertinoIcons.photo, size: 20),
                label: const Text('Add a screenshot'),
              ),
            )
          else
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(photo,
                      width: 64, height: 64, fit: BoxFit.cover),
                ),
                const SizedBox(width: 12),
                Expanded(
                    child: Text('Screenshot added',
                        style: TextStyle(fontSize: 15, color: colors.text))),
                IconButton(
                  tooltip: 'Remove screenshot',
                  onPressed: _busy ? null : () => setState(() => _photo = null),
                  icon: Icon(CupertinoIcons.xmark_circle_fill,
                      color: colors.secondary),
                ),
              ],
            ),
          const SizedBox(height: 8),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(error,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.danger)),
            ),
          BigButton(_busy ? 'Sending…' : 'Send', onTap: _busy ? null : _send),
          const SizedBox(height: 10),
          Text(
            'Only the maker of Ping can read this. Your name and the kind of '
            'device you use are sent with it.',
            textAlign: TextAlign.center,
            style:
                TextStyle(fontSize: 13, height: 1.35, color: colors.secondary),
          ),
        ],
      ),
    );
  }
}

/// One of a few choices next to each other.
class ChoicePill extends StatelessWidget {
  const ChoicePill(this.label,
      {super.key, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Pressable(
      selected: selected,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? AppColors.accent : colors.field,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : colors.text)),
      ),
    );
  }
}
