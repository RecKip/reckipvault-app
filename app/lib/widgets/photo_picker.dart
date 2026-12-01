import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/theme.dart';
import 'ui.dart';

sealed class PhotoChoice {}

class PhotoPicked extends PhotoChoice {
  PhotoPicked(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

class PhotoRemoved extends PhotoChoice {}

/// Asks for a profile picture: camera or gallery on phones, a file on the
/// web; plus "Remove photo" when there is one. Null if cancelled.
Future<PhotoChoice?> choosePhoto(BuildContext context, {bool canRemove = false}) async {
  final action = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.only(bottom: 12), child: Text('Profile picture', style: Theme.of(c).textTheme.titleLarge)),
          Group(children: [
            if (!kIsWeb) ...[
              AppRow(leading: const IconTile(icon: Icons.photo_camera_rounded, size: 34), title: 'Take photo', onTap: () => Navigator.pop(c, 'camera')),
              AppRow(leading: const IconTile(icon: Icons.photo_library_rounded, size: 34), title: 'Choose from gallery', onTap: () => Navigator.pop(c, 'gallery')),
            ] else
              AppRow(leading: const IconTile(icon: Icons.image_rounded, size: 34), title: 'Choose an image', onTap: () => Navigator.pop(c, 'file')),
            if (canRemove)
              AppRow(
                leading: const IconTile(icon: Icons.delete_outline_rounded, size: 34, danger: true),
                title: 'Remove photo',
                titleColor: c.c.bad,
                onTap: () => Navigator.pop(c, 'remove'),
              ),
          ]),
        ]),
      ),
    ),
  );
  switch (action) {
    case 'camera':
    case 'gallery':
      final x = await ImagePicker().pickImage(
        source: action == 'camera' ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 900,
        maxHeight: 900,
        imageQuality: 85,
      );
      if (x == null) return null;
      return PhotoPicked(x.name.contains('.') ? x.name : '${x.name}.jpg', await x.readAsBytes());
    case 'file':
      final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
      final f = res?.files.firstOrNull;
      if (f?.bytes == null) return null;
      return PhotoPicked(f!.name, f.bytes!);
    case 'remove':
      return PhotoRemoved();
  }
  return null;
}

/// Big avatar with a small camera badge, used on edit screens.
class EditableAvatar extends StatelessWidget {
  const EditableAvatar({super.key, required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Center(
      child: GestureDetector(
        onTap: onTap,
        child: Stack(clipBehavior: Clip.none, children: [
          child,
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle, border: Border.all(color: c.bg, width: 3)),
              child: Icon(Icons.photo_camera_rounded, size: 16, color: c.onAccent),
            ),
          ),
        ]),
      ),
    );
  }
}
