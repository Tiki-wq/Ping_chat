import 'package:flutter/cupertino.dart';

import '../people.dart';
import '../theme.dart';

/// A name with a blue badge behind it, if Ping verified this person. Only the
/// database can hand out the badge.
class VerifiedName extends StatelessWidget {
  const VerifiedName(
      {super.key,
      required this.userId,
      required this.child,
      this.size = 17,
      this.isCentered = false});

  /// Null for a group.
  final String? userId;
  final Widget child;
  final double size;
  final bool isCentered;

  @override
  Widget build(BuildContext context) {
    final id = userId;
    if (id == null) return child;
    return ListenableBuilder(
      listenable: People.instance,
      child: child,
      builder: (context, child) => !(People.instance.find(id)?.isVerified ??
              false)
          ? child!
          : Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: isCentered
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Flexible(child: child!),
                SizedBox(width: size * 0.25),
                Icon(CupertinoIcons.checkmark_seal_fill,
                    size: size,
                    color: Color(
                        AppColors.of(context).isDark ? 0xFF6F9BFF : 0xFF2F6BFF),
                    semanticLabel: 'Verified'),
              ],
            ),
    );
  }
}
