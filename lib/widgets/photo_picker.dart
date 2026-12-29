import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'menu.dart';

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
  final choice = await showPingMenu<String>(
    context,
    items: [
      const MenuItem('camera', 'Take photo', CupertinoIcons.camera),
      const MenuItem(
          'gallery', 'Choose from library', CupertinoIcons.photo_on_rectangle),
      if (hasPhoto)
        const MenuItem('remove', 'Remove photo', CupertinoIcons.trash,
            danger: true),
    ],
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

/// Asks whether to take a new photo or use one that is there already.
Future<ImageSource?> choosePhotoSource(BuildContext context) =>
    showPingMenu<ImageSource>(context, items: const [
      MenuItem(ImageSource.camera, 'Take photo', CupertinoIcons.camera),
      MenuItem(ImageSource.gallery, 'Choose from library',
          CupertinoIcons.photo_on_rectangle),
    ]);
