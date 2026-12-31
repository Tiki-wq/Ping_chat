import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/main.dart';
import 'package:ping_chat/models.dart';
import 'package:ping_chat/screens/auth_screen.dart';
import 'package:ping_chat/screens/friends_screen.dart';
import 'package:ping_chat/screens/profile_screen.dart';
import 'package:ping_chat/screens/public_profile_screen.dart';
import 'package:ping_chat/services/demo_chat_service.dart';
import 'package:ping_chat/widgets/profile_pictures.dart';
import 'package:ping_chat/widgets/settings_list.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<DemoChatService> open(WidgetTester tester,
      {bool signedIn = true, String? link, Size? size}) async {
    tester.view.physicalSize = size ?? const Size(375, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = DemoChatService();
    if (!signedIn) await service.signOut();
    await tester.pumpWidget(
        PingApp(service: service, link: link == null ? null : Uri.parse(link)));
    await tester.pumpAndSettle();
    return service;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  test('links to profiles, new and old', () {
    String? read(String link) => usernameInLink(Uri.parse(link));
    expect(read(profileLink('amina')), 'amina');
    expect(read('https://ping.example/@Amina#/'), 'amina');
    expect(read('https://ping.example/?add=amina'), 'amina');
    expect(read(inviteLink('amina')), 'amina');
    expect(read('https://ping.example/'), isNull);
    expect(read('https://ping.example/@'), isNull);
    expect(read('https://ping.example/?chat=c1'), isNull);
  });

  test('a profile holds six pictures', () async {
    final service = DemoChatService();
    final bytes = (await service.pictures('amina')).first.bytes;
    for (var i = 0; i < ProfilePicture.max; i++) {
      await service.addPicture(bytes);
    }
    await expectLater(service.addPicture(bytes), throwsA(anything));
    await service.removePicture('3');
    await service.addPicture(bytes);
    expect((await service.pictures('me')).map((p) => p.id).toSet(),
        {'0', '1', '2', '3', '4', '5'});
  });

  testWidgets('a visitor sees a public profile, then makes an account',
      (tester) async {
    await open(tester,
        signedIn: false,
        link: 'https://ping.example/@amina',
        size: const Size(320, 640));
    expect(find.byType(PublicProfileScreen), findsOneWidget);
    expect(find.text('Amina Bello'), findsOneWidget);
    expect(find.bySemanticsLabel('Picture 1 of 4'), findsOneWidget);
    expect(find.textContaining('Who has a speaker?'), findsNothing,
        reason: 'notes are not public');
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Add Amina on Ping'));
    await tester.pumpAndSettle();
    expect(find.byType(AuthScreen), findsOneWidget);
    expect(find.text('Create your account'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a visitor sees nothing of a private profile', (tester) async {
    await open(tester, signedIn: false, link: 'https://ping.example/@tunde');
    expect(find.text('@tunde has no public page'), findsOneWidget);
    expect(find.textContaining('Tunde'), findsNothing);
    await tester.tap(find.text('I have an account'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to Ping'), findsOneWidget);
    await close(tester);
  });

  testWidgets('an invitation goes straight to making an account',
      (tester) async {
    await open(tester, signedIn: false, link: inviteLink('amina'));
    expect(find.byType(PublicProfileScreen), findsNothing);
    expect(find.byType(AuthScreen), findsOneWidget);
    await close(tester);
  });

  testWidgets('without a link you sign in as before', (tester) async {
    await open(tester, signedIn: false);
    expect(find.byType(AuthScreen), findsOneWidget);
    await close(tester);
  });

  testWidgets('typing a name finds the person and opens the page',
      (tester) async {
    await open(tester);
    await tester.tap(find.text('Friends').last);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(
            of: find.byType(FriendsScreen),
            matching: find.byType(EditableText)),
        'bello');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(FriendsScreen), matching: find.text('Amina Bello')));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);
    await tester.ensureVisible(find.bySemanticsLabel('Picture 1 of 4'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Picture 1 of 4'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 4'), findsOneWidget);
    expect(find.byTooltip('Remove picture'), findsNothing);
    await close(tester);
  });

  testWidgets('turning the public profile on and off', (tester) async {
    final service = await open(tester);
    await tester.tap(find.text('Me'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePictures), findsOneWidget);
    expect(await service.publicProfile('you'), isNull);
    final row = find.text('Public profile').last;
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(await service.publicProfile('you'), isNotNull);
    await tester.ensureVisible(find.text('See my public page'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('See my public page'));
    await tester.pumpAndSettle();
    expect(find.text('This is how others see your page.'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.widgetWithText(SettingsRow, 'Public profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SettingsRow, 'Public profile'));
    await tester.pumpAndSettle();
    expect(await service.publicProfile('you'), isNull);
    await close(tester);
  });
}
