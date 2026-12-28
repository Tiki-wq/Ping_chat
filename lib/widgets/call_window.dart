import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../ongoing_call.dart';
import '../theme.dart';
import 'emoji_text.dart';
import 'motion.dart';

/// Puts the ongoing call on top of the whole app: over everything, or as a
/// small window you can drag around.
class CallHost extends StatefulWidget {
  const CallHost({super.key, required this.child});

  final Widget child;

  @override
  State<CallHost> createState() => _CallHostState();
}

class _CallHostState extends State<CallHost> {
  static const _margin = 10.0;

  final _call = OngoingCall.instance;

  /// Top left corner of the small window. Null until you move it.
  Offset? _at;
  bool _wasSmall = false;
  bool _wasActive = false;

  /// Only these moves are animated, so resizing a browser window is not.
  bool _moving = false;

  @override
  void initState() {
    super.initState();
    _call.addListener(_changed);
  }

  @override
  void dispose() {
    _call.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {
      if (_call.isActive && !_wasActive) {
        _at = null;
        FocusManager.instance.primaryFocus?.unfocus();
      }
      if (_call.isActive && _wasActive) _moving = true;
      if (!_call.isSmall && _wasSmall) {
        FocusManager.instance.primaryFocus?.unfocus();
      }
      _wasSmall = _call.isSmall;
      _wasActive = _call.isActive;
    });
  }

  @override
  Widget build(BuildContext context) {
    final covered = _call.isActive && !_call.isSmall;
    final still = MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: covered,
          child: ExcludeSemantics(excluding: covered, child: widget.child),
        ),
        AnimatedSwitcher(
          duration: Duration(milliseconds: still ? 0 : 260),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (current, previous) => Stack(
              fit: StackFit.expand,
              children: [...previous, if (current != null) current]),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.06), end: Offset.zero)
                  .animate(animation),
              child: child,
            ),
          ),
          child: _call.isActive
              ? KeyedSubtree(
                  key: ValueKey(_call.navigator), child: _layer(still))
              : null,
        ),
      ],
    );
  }

  Widget _layer(bool still) => LayoutBuilder(builder: (context, box) {
        final full = box.biggest;
        final small = _call.isSmall;
        final media = MediaQuery.of(context);
        final size =
            _call.hasPicture ? const Size(116, 164) : const Size(236, 68);
        // Stays clear of the notch and the keyboard.
        final top = media.padding.top + _margin;
        final bottom = full.height -
            size.height -
            _margin -
            max(media.padding.bottom, media.viewInsets.bottom);
        final right = full.width - size.width - _margin;
        Offset fit(Offset at) => Offset(
            at.dx.clamp(_margin, max(_margin, right)).toDouble(),
            at.dy.clamp(top, max(top, bottom)).toDouble());
        // Below the top bar of a chat to begin with.
        final at = fit(_at ?? Offset(right, media.padding.top + 104));
        final area =
            small ? at & size : Offset.zero & full; // Where the call is drawn.
        return Stack(
          children: [
            AnimatedPositioned.fromRect(
              rect: area,
              duration: Duration(milliseconds: _moving && !still ? 280 : 0),
              curve: Curves.easeOutCubic,
              onEnd: () {
                if (mounted && _moving) setState(() => _moving = false);
              },
              child: GestureDetector(
                onTap: small ? _call.expand : null,
                onPanStart:
                    small ? (_) => setState(() => _moving = false) : null,
                onPanUpdate: small
                    ? (d) => setState(() => _at = fit((_at ?? at) + d.delta))
                    : null,
                onPanEnd: small
                    ? (d) => setState(() {
                          // Goes to the nearest side, or where you throw it.
                          final now = fit(_at ?? at);
                          final aim = now.dx +
                              size.width / 2 +
                              d.velocity.pixelsPerSecond.dx * 0.15;
                          _moving = true;
                          _at = Offset(
                              aim < full.width / 2 ? _margin : right, now.dy);
                        })
                    : null,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(small ? 22 : 0),
                    boxShadow: [
                      if (small)
                        const BoxShadow(
                            color: Color(0x59000000),
                            blurRadius: 22,
                            offset: Offset(0, 6)),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(small ? 22 : 0),
                    child: Container(
                      // A thin edge, to stand out on dark pages.
                      foregroundDecoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(small ? 22 : 0),
                        border: Border.all(
                            color: small
                                ? const Color(0x33FFFFFF)
                                : Colors.transparent),
                      ),
                      color: small
                          ? const Color(0xFF1B2342)
                          : const Color(0xFF0E1224),
                      child: _pages(full, small),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      });

  /// While it grows, the big page is already laid out at its full size.
  Widget _pages(Size full, bool small) => LayoutBuilder(
        builder: (context, box) {
          final size = small ? box.biggest : full;
          return OverflowBox(
            minWidth: size.width,
            maxWidth: size.width,
            minHeight: size.height,
            maxHeight: size.height,
            child: ExcludeFocus(
              excluding: small,
              child: HeroControllerScope.none(
                child: ScaffoldMessenger(
                  child: Navigator(
                    key: _call.navigator,
                    onGenerateRoute: (_) => PageRouteBuilder<void>(
                        pageBuilder: (_, __, ___) => _call.screen!),
                  ),
                ),
              ),
            ),
          );
        },
      );
}

/// What a call shows while it is small.
class SmallCall extends StatelessWidget {
  const SmallCall({
    super.key,
    required this.name,
    required this.status,
    required this.avatar,
    required this.onEnd,
    this.picture,
    this.isMuted = false,
  });

  final String name;
  final String status;
  final Widget avatar;

  /// Fills the window if there is one.
  final Widget? picture;
  final bool isMuted;

  /// Null once the call is over.
  final VoidCallback? onEnd;

  static const _shade = [Shadow(color: Color(0xCC000000), blurRadius: 6)];

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2, // The window can't grow.
        child: Semantics(
          button: true,
          label: 'Return to the call with $name',
          onTap: OngoingCall.instance.expand,
          child: Material(
            type: MaterialType.transparency,
            child: picture == null ? _bar() : _tile(),
          ),
        ),
      );

  Widget _tile() => Stack(
        fit: StackFit.expand,
        children: [
          picture!,
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.5, 1],
                colors: [Color(0x00000000), Color(0xB3000000)],
              ),
            ),
          ),
          Positioned(left: 9, top: 9, child: _status(shadows: _shade)),
          Positioned(
              bottom: 7, left: 0, right: 0, child: Center(child: _end())),
        ],
      );

  Widget _bar() => Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
        child: Row(
          children: [
            avatar,
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EmojiText(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 1),
                  _status(),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _end(),
          ],
        ),
      );

  Widget _status({List<Shadow>? shadows}) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isMuted) ...[
            Icon(CupertinoIcons.mic_slash_fill,
                size: 13,
                color: Colors.white,
                shadows: shadows,
                semanticLabel: 'You are muted'),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    shadows: shadows,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ],
      );

  Widget _end() => onEnd == null
      ? const SizedBox(width: 44, height: 44)
      : Pressable(
          label: 'End call',
          onTap: onEnd,
          child: Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
                shape: BoxShape.circle, color: AppColors.danger),
            child: const Icon(CupertinoIcons.phone_down_fill,
                size: 20, color: Colors.white),
          ),
        );
}

/// The button that puts a call aside, in the corner of a call.
class ShrinkButton extends StatelessWidget {
  const ShrinkButton({super.key});

  @override
  Widget build(BuildContext context) => Pressable(
        label: 'Keep the call in a small window',
        onTap: OngoingCall.instance.shrink,
        child: Container(
          width: 44,
          height: 44,
          decoration: const BoxDecoration(
              shape: BoxShape.circle, color: Color(0x59000000)),
          child: const Icon(CupertinoIcons.chevron_down,
              size: 21, color: Colors.white),
        ),
      );
}
