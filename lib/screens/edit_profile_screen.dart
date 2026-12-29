import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../services/chat_service.dart';
import '../theme.dart';
import '../widgets/menu.dart';
import '../time_format.dart';
import '../widgets/emoji_text.dart';
import '../widgets/avatar.dart';
import '../widgets/banner.dart';
import '../widgets/motion.dart';
import '../widgets/photo_picker.dart';

/// Where you change your photo, name and bio.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key, required this.service});

  final ChatService service;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  late final AppUser _me = widget.service.me!;
  late final _name = EmojiTextController(text: _me.name);
  late final _bio = EmojiTextController(text: _me.bio);
  late Uint8List? _photo = _me.photo;
  late int _banner = _me.banner;
  bool _saving = false;

  bool get _changed =>
      _name.text.trim() != _me.name ||
      _bio.text.trim() != _me.bio ||
      _photo != _me.photo ||
      _banner != _me.banner;

  bool get _canSave => !_saving && _changed && _name.text.trim().isNotEmpty;

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    super.dispose();
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _editPhoto() async {
    final picked = await pickSmallPhoto(context, hasPhoto: _photo != null);
    if (picked != null && mounted) setState(() => _photo = picked.bytes);
  }

  late String _birthday = _me.birthday;
  int get _month => int.tryParse(_birthday.split('-').first) ?? 1;
  int get _day => int.tryParse(_birthday.split('-').last) ?? 1;

  /// Saved straight away, apart from the rest.
  Future<void> _editBirthday() async {
    var (month, day) = _birthday.isEmpty ? (1, 1) : (_month, _day);
    final colors = AppColors.of(context);
    Widget wheel(int count, int start, String Function(int) label,
            ValueChanged<int> onChanged) =>
        Expanded(
          child: CupertinoPicker(
            itemExtent: 38,
            looping: true,
            scrollController:
                FixedExtentScrollController(initialItem: start - 1),
            onSelectedItemChanged: (i) => onChanged(i + 1),
            children: [
              for (var i = 1; i <= count; i++)
                Center(
                    child: Text(label(i),
                        style: TextStyle(fontSize: 20, color: colors.text))),
            ],
          ),
        );
    final value = await showPingSheet<String>(
      context,
      title: 'Your birthday',
      builder: (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 180,
              child: Row(children: [
                wheel(31, day, (i) => '$i', (i) => day = i),
                wheel(12, month, monthName, (i) => month = i),
              ]),
            ),
            const SizedBox(height: 12),
            BigButton('Save', onTap: () {
              // 2024 had a 29 February. "31 Feb" becomes the last real day.
              final last = DateTime(2024, month + 1, 0).day;
              final real = day > last ? last : day;
              Navigator.pop(
                  sheet,
                  '${'$month'.padLeft(2, '0')}-'
                  '${'$real'.padLeft(2, '0')}');
            }),
            if (_birthday.isNotEmpty) ...[
              const SizedBox(height: 10),
              BigButton('Remove',
                  quiet: true, onTap: () => Navigator.pop(sheet, '')),
            ],
          ],
        ),
      ),
    );
    if (value == null || value == _birthday) return;
    try {
      await widget.service.setBirthday(value);
      if (mounted) setState(() => _birthday = value);
    } catch (_) {
      _say('Could not save your birthday. Please try again.');
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.service.updateProfile(
        name: _name.text.trim(),
        bio: _bio.text.trim(),
        photo: _photo,
        banner: _banner,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      _say(e is ChatException
          ? e.message
          : 'Could not save your profile. Please try again.');
      if (mounted) setState(() => _saving = false);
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
          icon: Icon(CupertinoIcons.xmark, size: 22, color: colors.text),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('Edit profile',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w600, color: colors.text)),
        actions: [
          TextButton(
            onPressed: _canSave ? _save : null,
            child: Text(_saving ? 'Saving…' : 'Save',
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Center(
            child: Semantics(
              button: true,
              label: 'Change photo',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: _editPhoto,
                child: Column(
                  children: [
                    Avatar(
                      name: _name.text.trim().isEmpty ? _me.name : _name.text,
                      size: 116,
                      photo: _photo,
                    ),
                    const SizedBox(height: 10),
                    Text(_photo == null ? 'Add photo' : 'Change photo',
                        style: TextStyle(
                            color: AppColors.accent,
                            fontSize: 16,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ),
          _label(colors, 'Banner'),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var i = 0; i < profileBanners.length; i++)
                Pressable(
                  label: 'Banner ${i + 1}',
                  selected: i == _banner,
                  onTap: () => setState(() => _banner = i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 72,
                    height: 46,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                          color: i == _banner
                              ? AppColors.accent
                              : Colors.transparent,
                          width: 2.5),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: ProfileBanner(i),
                    ),
                  ),
                ),
            ],
          ),
          _label(colors, 'Name'),
          _field(colors, _name, 'Your name', 40, TextCapitalization.words),
          _label(colors, 'Bio'),
          _field(colors, _bio, 'A few words about you', 120,
              TextCapitalization.sentences,
              lines: 4),
          _label(colors, 'Birthday'),
          Material(
            color: colors.field,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _editBirthday,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Text(
                    _birthday.length == 5
                        ? dayMonth(_month, _day)
                        : 'Add your birthday',
                    style: TextStyle(
                        fontSize: 17,
                        color: _birthday.isEmpty
                            ? colors.secondary
                            : colors.text)),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
                'Friends get a reminder on the day. Everyone can see it on '
                'your profile, without the year.',
                style: TextStyle(fontSize: 14, color: colors.secondary)),
          ),
          _label(colors, 'Username'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text('@${_me.username}',
                style: TextStyle(fontSize: 17, color: colors.text)),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text('Friends find you with this, so it stays the same.',
                style: TextStyle(fontSize: 14, color: colors.secondary)),
          ),
        ],
      ),
    );
  }

  Widget _label(AppColors colors, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
        child: Text(text,
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: colors.secondary)),
      );

  Widget _field(AppColors colors, TextEditingController controller, String hint,
          int max, TextCapitalization capitals,
          {int lines = 1}) =>
      TextField(
        controller: controller,
        onChanged: (_) => setState(() {}),
        maxLength: max,
        minLines: 1,
        maxLines: lines,
        textCapitalization: capitals,
        style: TextStyle(fontSize: 17, color: colors.text),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: colors.secondary),
          counterText: '',
          filled: true,
          fillColor: colors.field,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none),
        ),
      );
}
