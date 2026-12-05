import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/theme/theme_controller.dart';
import 'package:mobile_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('DropLink App UI & Navigation smoke test', (WidgetTester tester) async {
    final themeController = ThemeController();
    await themeController.loadTheme();

    await tester.pumpWidget(DropLinkApp(themeController: themeController));
    await tester.pumpAndSettle();

    // Verify DropLink Brand and Subtitle in Top Bar
    expect(find.textContaining('DropLink', findRichText: true), findsWidgets);
    expect(find.textContaining('Fast  •  Private  •  Peer-to-Peer'), findsOneWidget);

    // Verify exactly 5 Bottom Navigation destinations
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Send'), findsWidgets); // Nav item + Action card
    expect(find.text('Receive'), findsWidgets); // Nav item + Action card
    expect(find.text('Bulk'), findsOneWidget);
    expect(find.text('Saved'), findsOneWidget);

    // Verify Action cards on Home Screen
    expect(find.text('Bulk Transfer'), findsOneWidget);
    expect(find.text('No Login'), findsOneWidget);
    expect(find.text('Lightning Fast'), findsOneWidget);
    expect(find.text('Privacy First'), findsOneWidget);
    expect(find.text('Cross Platform'), findsOneWidget);
    expect(find.text('“A simpler way to share files, anywhere.”'), findsOneWidget);

    // Test Navigation to Send Screen
    await tester.tap(find.byIcon(Icons.near_me_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Select Files to Send'), findsOneWidget);

    // Test Navigation to Receive Screen
    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Enter Share ID'), findsOneWidget);

    // Test Navigation to Bulk Screen
    await tester.tap(find.text('Bulk'));
    await tester.pumpAndSettle();
    expect(find.text('Host Session'), findsOneWidget);
    expect(find.text('Join as Participant'), findsOneWidget);

    // Test Navigation to Saved Screen (Two Tabs: Send / Receive & Bulk)
    await tester.tap(find.text('Saved'));
    await tester.pumpAndSettle();
    expect(find.text('Send / Receive'), findsOneWidget);
    expect(find.descendant(of: find.byType(TabBar), matching: find.text('Bulk')), findsOneWidget);

    // Verify GitHub and Theme Toggle buttons are removed
    expect(find.byIcon(Icons.code_rounded), findsNothing);
    expect(find.byKey(const Key('theme_toggle_button')), findsNothing);

    // Verify Light mode is active
    expect(Theme.of(tester.element(find.text('Home'))).brightness, Brightness.light);
  });
}
