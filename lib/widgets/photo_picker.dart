import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Profile and group photos are downloaded often, so they stay small.
const _maxPhotoBytes = 150 * 1024;

/// A photo that was picked. An empty one means "remove the photo".
class PickedPhoto {
  const PickedPhoto(this.bytes);

  final Uint8List? bytes;
}

/// Asks for a small photo. Returns null if nothing should change.
Future<PickedPhoto?> pickSmallPhoto(BuildContext context,
    {required bool hasPhoto}) async {
  final messenger = ScaffoldMessenger.of(context);
  final choice = await showCupertinoModalPopup<String>(
    context: context,
    builder: (sheet) => CupertinoActionSheet(
      actions: [
        CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(sheet, 'camera'),
          child: const Text('Take photo'),
        ),
        CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(sheet, 'gallery'),
          child: const Text('Choose from library'),
        ),
        if (hasPhoto)
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(sheet, 'remove'),
            child: const Text('Remove photo'),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.pop(sheet),
        child: const Text('Cancel'),
      ),
    ),
  );
  if (choice == null) return null;
  if (choice == 'remove') return const PickedPhoto(null);
  try {
    final file = await ImagePicker().pickImage(
      source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 320,
      maxHeight: 320,
      imageQuality: 75,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    if (bytes.length <= _maxPhotoBytes) return PickedPhoto(bytes);
    messenger.showSnackBar(const SnackBar(
        content: Text('That photo is too large. Try a different one.')));
  } catch (_) {
    messenger.showSnackBar(
        const SnackBar(content: Text('Could not open that photo.')));
  }
  return null;
}

/// A large photo for behind a chat, or null if none was picked.
Future<Uint8List?> pickWallpaper(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1080,
      maxHeight: 1920,
      imageQuality: 65,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    // Firebase can't save more than 1 MB in one place.
    if (bytes.length <= 900 * 1024) return bytes;
    messenger.showSnackBar(const SnackBar(
        content: Text('That photo is too large. Try a different one.')));
  } catch (_) {
    messenger.showSnackBar(
        const SnackBar(content: Text('Could not open that photo.')));
  }
  return null;
}
