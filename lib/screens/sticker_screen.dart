import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../own_stickers.dart';
import '../theme.dart';
import '../widgets/feedback_button.dart' show ChoicePill;
import '../widgets/menu.dart';
import '../widgets/own_sticker.dart';
import '../widgets/photo_picker.dart';

/// Asks for a photo and opens the page that turns it into a sticker. Returns
/// null if you change your mind.
Future<OwnSticker?> createSticker(BuildContext context) async {
  final navigator = Navigator.of(context);
  // In front of the stickers, which would cover a message at the bottom.
  void say(String text) {
    if (!context.mounted) return;
    showPingSheet<void>(context,
        title: text,
        builder: (sheet) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
              child: BigButton('OK', onTap: () => Navigator.pop(sheet)),
            ));
  }

  if (OwnStickers.instance.isFull) {
    say('You have ${OwnStickers.most} stickers. Press and hold one to delete '
        'it first.');
    return null;
  }
  final source = await choosePhotoSource(context);
  if (source == null) return null;
  final Uint8List photo;
  try {
    final file = await ImagePicker().pickImage(
        source: source, maxWidth: 400, maxHeight: 400, imageQuality: 75);
    if (file == null) return null;
    photo = await file.readAsBytes();
  } catch (_) {
    say('Could not open that photo.');
    return null;
  }
  if (photo.length > OwnStickers.maxBytes) {
    say('That picture is too large. Try a different one.');
    return null;
  }
  return navigator.push(CupertinoPageRoute<OwnSticker>(
      fullscreenDialog: true, builder: (_) => StickerScreen(photo: photo)));
}

class StickerScreen extends StatefulWidget {
  const StickerScreen({super.key, required this.photo});

  final Uint8List photo;

  @override
  State<StickerScreen> createState() => _StickerScreenState();
}

class _StickerScreenState extends State<StickerScreen> {
  static const _size = 250.0;
  final _words = TextEditingController();
  var _look = const StickerLook();
  double _zoomBefore = 1;
  bool _busy = false;

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _move(ScaleUpdateDetails d) => setState(() {
        final zoom = _zoomBefore * d.scale;
        _look = _look.copyWith(
          zoom: zoom,
          x: _look.x - d.focalPointDelta.dx / (_size * 0.45 * _look.zoom),
          y: _look.y - d.focalPointDelta.dy / (_size * 0.45 * _look.zoom),
        );
      });

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      navigator.pop(await OwnStickers.instance.add(
          _look.copyWith(words: _words.text.trim().replaceAll('|', ' ')),
          widget.photo));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Could not save your sticker. Please try again.')));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        leading: IconButton(
          tooltip: 'Close',
          icon: Icon(CupertinoIcons.xmark, color: colors.text, size: 24),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('New sticker',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w600, color: colors.text)),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
            16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          Center(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: (_) => _zoomBefore = _look.zoom,
              onScaleUpdate: _move,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: OwnStickerView(
                    look: _look.copyWith(words: _words.text.trim()),
                    photo: widget.photo,
                    size: _size),
              ),
            ),
          ),
          Text('Drag the photo to move it',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: colors.secondary)),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(CupertinoIcons.photo, size: 17, color: colors.secondary),
              Expanded(
                child: Slider(
                  value: _look.zoom,
                  min: 1,
                  max: StickerLook.maxZoom,
                  label: 'Zoom',
                  semanticFormatterCallback: (v) =>
                      'Zoom ${v.toStringAsFixed(1)}',
                  activeColor: AppColors.accent,
                  onChanged: (v) =>
                      setState(() => _look = _look.copyWith(zoom: v)),
                ),
              ),
              Icon(CupertinoIcons.photo, size: 25, color: colors.secondary),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final shape in StickerShape.values)
                ChoicePill(shape.label,
                    selected: shape == _look.shape,
                    onTap: () =>
                        setState(() => _look = _look.copyWith(shape: shape))),
            ],
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _words,
            maxLength: StickerLook.maxWords,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            style: TextStyle(fontSize: 16.5, color: colors.text),
            decoration: InputDecoration(
              hintText: 'Words on it, such as “Omo!” (optional)',
              hintStyle: TextStyle(color: colors.secondary),
              counterText: '',
              filled: true,
              fillColor: colors.field,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none),
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            ),
          ),
          const SizedBox(height: 14),
          BigButton(_busy ? 'Saving…' : 'Save and send',
              onTap: _busy ? null : _save),
        ],
      ),
    );
  }
}
