import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import 'menu.dart';
import 'motion.dart';
import 'photo_picker.dart';

/// The pictures on a profile, three in a row. Tap one to see it large.
class ProfilePictures extends StatefulWidget {
  const ProfilePictures({
    super.key,
    required this.service,
    required this.userId,
    this.canEdit = false,
  });

  final ChatService service;
  final String userId;

  /// Your own, with a button to add one.
  final bool canEdit;

  @override
  State<ProfilePictures> createState() => _ProfilePicturesState();
}

class _ProfilePicturesState extends State<ProfilePictures> {
  /// Each one is read every time the profile opens, so they stay small.
  static const _maxBytes = 200 * 1000;

  List<ProfilePicture>? _pictures;
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final found = await widget.service.pictures(widget.userId);
      if (mounted) setState(() => _pictures = found);
    } catch (_) {
      // Not allowed or no connection. The profile works without them.
      if (mounted) setState(() => _pictures ??= const []);
    }
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _add() async {
    final source = await choosePhotoSource(context);
    if (source == null || !mounted) return;
    setState(() => _adding = true);
    try {
      final file = await ImagePicker().pickImage(
          source: source, maxWidth: 800, maxHeight: 800, imageQuality: 60);
      final bytes = await file?.readAsBytes();
      if (bytes != null && bytes.length > _maxBytes) {
        _say('That photo is too large. Try a different one.');
      } else if (bytes != null) {
        await widget.service.addPicture(bytes);
        await _load();
      }
    } catch (e) {
      _say(e is ChatException
          ? e.message
          : 'Could not add that picture. Please try again.');
    }
    if (mounted) setState(() => _adding = false);
  }

  Future<void> _open(int index) async {
    final removed = await Navigator.of(context).push(CupertinoPageRoute<String>(
      fullscreenDialog: true,
      builder: (_) => _Viewer(
          pictures: _pictures!, start: index, canRemove: widget.canEdit),
    ));
    if (removed == null || !mounted) return;
    try {
      await widget.service.removePicture(removed);
      await _load();
    } catch (e) {
      _say(e is ChatException
          ? e.message
          : 'Could not remove that picture. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final pictures = _pictures;
    if (pictures == null || (pictures.isEmpty && !widget.canEdit)) {
      return const SizedBox.shrink();
    }
    final tiles = [
      for (final (i, picture) in pictures.indexed)
        Pressable(
          label: 'Picture ${i + 1} of ${pictures.length}',
          onTap: () => _open(i),
          child: Image.memory(
            picture.bytes,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            errorBuilder: (_, __, ___) => ColoredBox(color: colors.field),
          ),
        ),
      if (widget.canEdit && pictures.length < ProfilePicture.max)
        Pressable(
          label: 'Add a picture',
          onTap: _adding ? null : _add,
          child: ColoredBox(
            color: colors.field,
            child: Center(
              child: _adding
                  ? const CupertinoActivityIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(CupertinoIcons.plus, color: colors.tint, size: 26),
                        const SizedBox(height: 4),
                        Text('Add picture',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: colors.tint)),
                      ],
                    ),
            ),
          ),
        ),
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: GridView.count(
          crossAxisCount: 3,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final tile in tiles)
              ClipRRect(borderRadius: BorderRadius.circular(14), child: tile),
          ],
        ),
      ),
    );
  }
}

/// The pictures on the whole screen. Closes with the id of one to remove.
class _Viewer extends StatefulWidget {
  const _Viewer(
      {required this.pictures, required this.start, required this.canRemove});

  final List<ProfilePicture> pictures;
  final int start;
  final bool canRemove;

  @override
  State<_Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<_Viewer> {
  late final _pages = PageController(initialPage: widget.start);
  late int _index = widget.start;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _remove() async {
    final id = widget.pictures[_index].id;
    final sure = await confirm(context,
        title: 'Remove this picture?',
        text: 'It goes away from your profile for everyone.',
        action: 'Remove');
    if (sure && mounted) Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          centerTitle: true,
          title: Text('${_index + 1} of ${widget.pictures.length}',
              style: const TextStyle(fontSize: 17, color: Colors.white)),
          actions: [
            if (widget.canRemove)
              IconButton(
                  tooltip: 'Remove picture',
                  onPressed: _remove,
                  icon: const Icon(CupertinoIcons.trash)),
          ],
        ),
        body: PageView(
          controller: _pages,
          onPageChanged: (i) => setState(() => _index = i),
          children: [
            for (final picture in widget.pictures)
              InteractiveViewer(
                maxScale: 5,
                child: SizedBox.expand(
                    child: Image.memory(picture.bytes, fit: BoxFit.contain)),
              ),
          ],
        ),
      );
}
