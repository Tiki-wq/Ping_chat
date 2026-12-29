import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../screens/place_call.dart';
import '../services/chat_service.dart';
import '../theme.dart';

/// A button that rings somebody straight from a list.
class QuickCallButton extends StatelessWidget {
  const QuickCallButton({
    super.key,
    required this.service,
    required this.chat,
    required this.video,
  });

  final ChatService service;
  final Conversation chat;
  final bool video;

  @override
  Widget build(BuildContext context) {
    final name = chat.titleFor(service.me?.id ?? '');
    return IconButton(
      tooltip: '${video ? 'Video' : 'Voice'} call $name',
      onPressed: () {
        if (service.calls == null) {
          ScaffoldMessenger.of(context)
            ..clearSnackBars()
            ..showSnackBar(const SnackBar(
                content: Text('Calls need the real version of Ping.')));
          return;
        }
        placeCall(context, service, chat, video: video);
      },
      icon: Icon(video ? CupertinoIcons.video_camera : CupertinoIcons.phone,
          color: AppColors.accent, size: video ? 28 : 24),
    );
  }
}
