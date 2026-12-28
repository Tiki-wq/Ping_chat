import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/main.dart';
import 'package:ping_chat/ongoing_call.dart';
import 'package:ping_chat/services/demo_chat_service.dart';
import 'package:ping_chat/widgets/call_window.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stands in for a call page, which needs a real camera and microphone.
class _FakeCall extends StatefulWidget {
  const _FakeCall({this.canShrink = true});

  final bool canShrink;

  @override
  State<_FakeCall> createState() => _FakeCallState();
}

class _FakeCallState extends State<_FakeCall> {
  @override
  void initState() {
    super.initState();
    OngoingCall.instance.attach(hangUp: OngoingCall.instance.close);
    OngoingCall.instance.update(canShrink: widget.canShrink, hasPicture: false);
    OngoingCall.instance.addListener(_redraw);
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    OngoingCall.instance.removeListener(_redraw);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OngoingCall.instance.isSmall
      ? SmallCall(
          name: 'Amina Bello',
          status: '1:05',
          avatar: const SizedBox(width: 44),
          onEnd: OngoingCall.instance.end)
      : const PopScope(
          canPop: false,
          child: Scaffold(
              body: Center(child: Column(children: [Text('Big call')]))),
        );
}

void main() {
  final call = OngoingCall.instance;

  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    if (call.isActive) call.close();
  });

  Future<DemoChatService> open(WidgetTester tester,
      {bool canShrink = true}) async {
    tester.view.physicalSize = const Size(375, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = DemoChatService();
    await tester.pumpWidget(PingApp(service: service));
    await tester.pumpAndSettle();
    call.show(_FakeCall(canShrink: canShrink));
    await tester.pumpAndSettle();
    expect(find.text('Big call'), findsOneWidget);
    return service;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('back shrinks the call, and chats work under it', (tester) async {
    await open(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(call.isSmall, isTrue);
    expect(find.text('Big call'), findsNothing);

    await tester.tap(find.text('Amina Bello').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Typing in a call');
    await tester.pumpAndSettle();
    expect(find.text('Typing in a call'), findsOneWidget);
    expect(find.byType(SmallCall), findsOneWidget);

    // Now back closes the chat, not the call.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Project team'), findsOneWidget);
    expect(call.isSmall, isTrue);

    await tester.tap(find.byType(SmallCall));
    await tester.pumpAndSettle();
    expect(find.text('Big call'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('the small window can be dragged and goes to a side',
      (tester) async {
    await open(tester);
    call.shrink();
    await tester.pumpAndSettle();
    final box = find.byType(SmallCall);
    final before = tester.getRect(box);
    expect(before.right, 365);
    await tester.drag(box, const Offset(-160, 300));
    await tester.pumpAndSettle();
    final after = tester.getRect(box);
    expect(after.left, 10);
    expect(after.top, greaterThan(before.top + 200));

    // Never off the screen.
    await tester.drag(box, const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(tester.getRect(box).bottom, lessThanOrEqualTo(750));
    await close(tester);
  });

  testWidgets('hangs up from the small window', (tester) async {
    await open(tester);
    call.shrink();
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('End call'));
    await tester.pumpAndSettle();
    expect(call.isActive, isFalse);
    expect(find.byType(SmallCall), findsNothing);
    await close(tester);
  });

  testWidgets('a call that rings for you stays in front', (tester) async {
    await open(tester, canShrink: false);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Big call'), findsOneWidget);
    expect(call.isSmall, isFalse);
    await close(tester);
  });

  testWidgets('signing out ends the call', (tester) async {
    final service = await open(tester);
    call.shrink();
    await service.signOut();
    await tester.pumpAndSettle();
    expect(call.isActive, isFalse);
    await close(tester);
  });
}
