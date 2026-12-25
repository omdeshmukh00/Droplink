import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/network/api_service.dart';
import 'package:mobile_app/core/network/socket_service.dart';
import 'package:mobile_app/core/theme/theme_controller.dart';
import 'package:mobile_app/core/utils/file_utils.dart';
import 'package:mobile_app/main.dart';
import 'package:mobile_app/models/file_item_model.dart';
import 'package:mobile_app/models/history_record_model.dart';
import 'package:mobile_app/screens/bulk/bulk_screen.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/screens/main_navigation_screen.dart';
import 'package:mobile_app/screens/receive/receive_screen.dart';
import 'package:mobile_app/screens/saved/saved_screen.dart';
import 'package:mobile_app/screens/send/send_screen.dart';
import 'package:mobile_app/services/device_files_service.dart';
import 'package:mobile_app/services/local_storage_service.dart';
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
    expect(find.text('No Login'), findsNothing);
    expect(find.text('Lightning Fast'), findsNothing);
    expect(find.text('Privacy First'), findsNothing);
    expect(find.text('Cross Platform'), findsNothing);
    expect(find.text('“A simpler way to share files, anywhere.”'), findsOneWidget);

    // Verify floating bottom tray has 14px border radius (10-15px range) and exact 62px height
    final navBarClip = tester.widget<ClipRRect>(
      find.ancestor(of: find.byType(NavigationBar), matching: find.byType(ClipRRect)).first,
    );
    expect(navBarClip.borderRadius, BorderRadius.circular(14));
    expect(tester.getSize(find.byType(NavigationBar)).height, 62.0);

    // Test Navigation to Send Screen
    await tester.tap(find.byIcon(Icons.upload_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Sender Device'), findsOneWidget);
    expect(find.text('Create Transfer Session'), findsOneWidget);
    expect(find.text('Select Files to Send'), findsNothing);
    expect(find.text('FILES SELECTED (0)'), findsNothing);

    // Test Navigation to Receive Screen
    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pumpAndSettle();
    expect(find.text('SHARE ID OR TRANSFER LINK'), findsOneWidget);
    expect(find.text('Connect to Transfer'), findsOneWidget);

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

  testWidgets('Send and Receive cards are square with single-line subtitles', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeScreen(onNavigateToTab: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final sendSubtitle = find.text('Share files with a device nearby');
    final receiveSubtitle = find.text('Get files from another device');
    expect(sendSubtitle, findsOneWidget);
    expect(receiveSubtitle, findsOneWidget);

    final sendCardFinder = find.ancestor(of: sendSubtitle, matching: find.byType(AspectRatio)).first;
    final receiveCardFinder = find.ancestor(of: receiveSubtitle, matching: find.byType(AspectRatio)).first;

    final sendSize = tester.getSize(sendCardFinder);
    final receiveSize = tester.getSize(receiveCardFinder);

    expect(sendSize.width, closeTo(sendSize.height, 0.01));
    expect(receiveSize.width, closeTo(receiveSize.height, 0.01));
  });

  testWidgets('SendScreen shows floating controls and blurred selected-files card on counter tap', (WidgetTester tester) async {
    final sharedNotifier = ValueNotifier<List<FileItemModel>>([
      FileItemModel(
        id: 's1',
        name: 'vacation_photo.jpg',
        path: '/tmp/vacation_photo.jpg',
        size: 204800,
        extension: 'jpg',
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SendScreen(incomingSharedFilesNotifier: sharedNotifier),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('LIMIT MAX RECEIVERS'), findsOneWidget);
    expect(find.text('AUTO-VERIFY RECEIVER'), findsOneWidget);
    expect(find.text('Create Transfer Session'), findsOneWidget);
    expect(find.text('Select Files to Send'), findsNothing);
    expect(find.text('vacation_photo.jpg'), findsNothing);

    final counterBtn = find.byKey(const Key('selected_count_button'));
    expect(counterBtn, findsOneWidget);
    expect(find.descendant(of: counterBtn, matching: find.text('1')), findsOneWidget);

    await tester.tap(counterBtn);
    await tester.pumpAndSettle();

    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.text('Selected Files (1)'), findsOneWidget);
    expect(find.text('vacation_photo.jpg'), findsOneWidget);

    sharedNotifier.dispose();
  });

  testWidgets('ReceiveScreen validates empty Share ID and shows Image 7 UI', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ReceiveScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SHARE ID OR TRANSFER LINK'), findsOneWidget);
    expect(find.text('Connect to Transfer'), findsOneWidget);

    await tester.tap(find.text('Connect to Transfer'));
    await tester.pumpAndSettle();

    expect(
      find.text('Please check and enter a valid Share ID or Transfer Link.'),
      findsOneWidget,
    );
  });

  testWidgets('BulkScreen disables Join until code verified and supports deep-link code', (WidgetTester tester) async {
    final bulkNotifier = ValueNotifier<String?>(null);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BulkScreen(incomingBulkCodeNotifier: bulkNotifier),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Join as Participant'));
    await tester.pumpAndSettle();

    final joinBtn = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Join Session'),
    );
    expect(joinBtn.onPressed, isNull);

    bulkNotifier.value = '134495949';
    await tester.pump();
    expect(find.text('134 495 949'), findsOneWidget);

    bulkNotifier.dispose();
  });

  testWidgets('Clicking Join as Participant ends active Bulk Host session first', (WidgetTester tester) async {
    var endCalled = false;
    final mockClient = MockClient((request) async {
      if (request.method == 'POST' && request.url.path == '/api/v1/bulk/sessions') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'sessionId': 'sess_host_1',
              'bulkCode': '281502290',
            },
          }),
          201,
        );
      }
      if (request.method == 'DELETE' && request.url.path == '/api/v1/bulk/sessions/sess_host_1') {
        endCalled = true;
        return http.Response(jsonEncode({'success': true}), 200);
      }
      return http.Response(jsonEncode({'success': false}), 404);
    });

    final apiService = ApiService(client: mockClient, baseUrl: 'http://mock-backend');
    addTearDown(() => SocketService.instance.disconnect());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BulkScreen(apiService: apiService),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create Bulk Session'));
    // Wait for ensureConnected timeout / session creation
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();

    expect(find.text('Bulk Transfer Host Active'), findsOneWidget);
    expect(find.text('281 502 290'), findsOneWidget);

    await tester.tap(find.text('Join as Participant'));
    await tester.pumpAndSettle();

    expect(endCalled, isTrue);
    expect(find.text('Bulk Transfer Host Active'), findsNothing);
    expect(find.text('Join Bulk Session'), findsOneWidget);

    SocketService.instance.disconnect();
    await tester.pump(const Duration(seconds: 21));
  });

  testWidgets(
      'Active Send session stays alive on Receive tab & empty connect until non-empty Connect is clicked',
      (WidgetTester tester) async {
    var deleteSendCalled = false;
    final mockClient = MockClient((request) async {
      if (request.method == 'POST' && request.url.path == '/api/v1/transfers/initiate-p2p') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'shareId': 'QELUNPWUH',
              'token': 'tok_send_1',
            },
          }),
          201,
        );
      }
      if (request.method == 'DELETE' && request.url.path == '/api/v1/transfers/tok_send_1') {
        deleteSendCalled = true;
        return http.Response(jsonEncode({'success': true}), 200);
      }
      if (request.method == 'GET' && request.url.path == '/api/v1/transfers/verify/ABC123DEF') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'valid': true,
              'mode': 'p2p',
            },
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'success': false}), 404);
    });

    final apiService = ApiService(client: mockClient, baseUrl: 'http://mock-backend');
    final sharedNotifier = ValueNotifier<List<FileItemModel>>([
      FileItemModel(
        id: 'f1',
        name: 'report.pdf',
        path: '/tmp/report.pdf',
        size: 4096,
        extension: 'pdf',
      ),
    ]);
    addTearDown(() => SocketService.instance.disconnect());

    await tester.pumpWidget(
      MaterialApp(
        home: MainNavigationScreen(
          apiService: apiService,
          incomingSharedFilesNotifier: sharedNotifier,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to Send tab and start active Send session
    await tester.tap(find.byIcon(Icons.upload_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create Transfer Session'));
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();

    expect(find.text('Ready to Stream'), findsOneWidget);
    expect(find.text('Create Transfer Session'), findsNothing);

    // 1. Simply clicking Receive tab must NOT affect active Send session
    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pumpAndSettle();

    expect(deleteSendCalled, isFalse);
    expect(find.text('Connect to Transfer'), findsOneWidget);

    // 2. Clicking Connect with empty input must NOT affect active Send session
    await tester.tap(find.text('Connect to Transfer'));
    await tester.pumpAndSettle();

    expect(find.text('Please check and enter a valid Share ID or Transfer Link.'), findsOneWidget);
    expect(deleteSendCalled, isFalse);

    // Switching back to Send verifies session is still active
    await tester.tap(find.byIcon(Icons.upload_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Ready to Stream'), findsOneWidget);

    // 3. Typing a Share ID on Receive tab alone (including auto pre-verify) still keeps Send active
    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'ABC 123 DEF');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.text('Share ID verified — ready to connect'), findsOneWidget);
    expect(deleteSendCalled, isFalse);

    // 4. Only clicking Connect to Transfer with entered value ends active Send session
    await tester.tap(find.text('Connect to Transfer'));
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();

    expect(deleteSendCalled, isTrue);

    // Switching back to Send verifies active session was reset
    await tester.tap(find.byIcon(Icons.upload_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Ready to Stream'), findsNothing);
    expect(find.text('Create Transfer Session'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    sharedNotifier.dispose();
    SocketService.instance.disconnect();
    await tester.pump(const Duration(seconds: 21));
  });

  testWidgets('Creating Send session resets prior active Receive session cleanly',
      (WidgetTester tester) async {
    final mockClient = MockClient((request) async {
      if (request.method == 'GET' && request.url.path == '/api/v1/transfers/verify/RCV123456') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {'valid': true, 'mode': 'p2p'},
          }),
          200,
        );
      }
      if (request.method == 'POST' && request.url.path == '/api/v1/transfers/initiate-p2p') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {'shareId': 'SND987654', 'token': 'tok_send_2'},
          }),
          201,
        );
      }
      return http.Response(jsonEncode({'success': false}), 404);
    });

    final apiService = ApiService(client: mockClient, baseUrl: 'http://mock-backend');
    final sharedNotifier = ValueNotifier<List<FileItemModel>>([
      FileItemModel(
        id: 'f2',
        name: 'slides.pdf',
        path: '/tmp/slides.pdf',
        size: 8192,
        extension: 'pdf',
      ),
    ]);
    addTearDown(() => SocketService.instance.disconnect());

    await tester.pumpWidget(
      MaterialApp(
        home: MainNavigationScreen(
          apiService: apiService,
          incomingSharedFilesNotifier: sharedNotifier,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Start a Receive connection attempt first
    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'RCV123456');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Connect to Transfer'));
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();

    expect(find.text('Unable to connect to signaling server. Please retry.'), findsOneWidget);

    // Switching to Send tab alone leaves Receive state untouched
    await tester.tap(find.byIcon(Icons.upload_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Create Transfer Session'), findsOneWidget);

    // Creating a Send session resets Receive's prior state
    await tester.tap(find.text('Create Transfer Session'));
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.text('Ready to Stream'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Unable to connect to signaling server. Please retry.'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    sharedNotifier.dispose();
    SocketService.instance.disconnect();
    await tester.pump(const Duration(seconds: 21));
  });

  testWidgets('Ask AI button opens DropLink AI Assistant sheet and shows reply',
      (WidgetTester tester) async {
    final mockClient = MockClient((request) async {
      if (request.method == 'POST' && request.url.path == '/api/v1/ai/chat') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'reply': 'DropLink transfers files directly via WebRTC P2P without login.',
              'model': 'gemini-3.5-flash-lite',
            },
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'success': false}), 404);
    });

    final apiService = ApiService(client: mockClient, baseUrl: 'http://mock-backend');

    await tester.pumpWidget(
      MaterialApp(
        home: MainNavigationScreen(apiService: apiService),
      ),
    );
    await tester.pumpAndSettle();

    final askAiButton = find.byKey(const Key('ask_ai_button'));
    expect(askAiButton, findsOneWidget);

    await tester.tap(askAiButton);
    await tester.pumpAndSettle();

    expect(find.text('DropLink AI Assistant'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('ai_chat_input')), 'How does DropLink work?');
    await tester.tap(find.byKey(const Key('ai_chat_send_button')));
    await tester.pumpAndSettle();

    expect(find.text('How does DropLink work?'), findsOneWidget);
    expect(
      find.text('DropLink transfers files directly via WebRTC P2P without login.'),
      findsOneWidget,
    );
  });

  testWidgets('SendScreen Apps tab separates Installed Apps and Packages without Android bot icons',
      (WidgetTester tester) async {
    DeviceFilesService.setCachedCategoryFilesForTest(FileCategory.apps, [
      FileItemModel(
        id: 'app1',
        name: 'WhatsApp.apk',
        path: '/data/app/com.whatsapp/base.apk',
        size: 42000000,
        extension: 'apk',
        isInstalledApp: true,
        packageName: 'com.whatsapp',
      ),
      FileItemModel(
        id: 'pkg1',
        name: 'droplink_setup.msi',
        path: '/storage/emulated/0/Download/droplink_setup.msi',
        size: 12500000,
        extension: 'msi',
        isInstalledApp: false,
      ),
      FileItemModel(
        id: 'pkg2',
        name: 'tool_installer.exe',
        path: '/storage/emulated/0/Download/tool_installer.exe',
        size: 8400000,
        extension: 'exe',
        isInstalledApp: false,
      ),
    ]);
    addTearDown(DeviceFilesService.clearCache);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SendScreen(overrideHasFilesPermission: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Switch to Apps category chip
    await tester.tap(find.text('Apps'));
    await tester.pumpAndSettle();

    expect(find.text('Installed Apps (1)'), findsOneWidget);
    expect(find.text('Packages (2)'), findsOneWidget);
    expect(find.text('WhatsApp.apk'), findsOneWidget);
    expect(find.text('droplink_setup.msi'), findsNothing);

    // Ensure no generic Android bot icon is shown anywhere in Apps section
    expect(find.byIcon(Icons.android_rounded), findsNothing);

    // Switch to Packages subsection
    await tester.tap(find.text('Packages (2)'));
    await tester.pumpAndSettle();

    expect(find.text('droplink_setup.msi'), findsOneWidget);
    expect(find.text('tool_installer.exe'), findsOneWidget);
    expect(find.text('MSI'), findsOneWidget);
    expect(find.text('EXE'), findsOneWidget);
  });

  testWidgets('SavedScreen updates live via historyVersion and opens tapped file',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SavedScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No Direct Transfers Yet'), findsOneWidget);

    await LocalStorageService.addHistoryRecord(
      HistoryRecordModel(
        id: 'rec_test_pdf',
        fileName: 'lecture_notes.pdf',
        filePath: '/storage/emulated/0/Download/DropLink/Sender-Receiver/lecture_notes.pdf',
        fileSize: 102400,
        timestamp: DateTime(2026, 12, 25, 22, 30),
        isSent: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('lecture_notes.pdf'), findsOneWidget);
    await tester.tap(find.text('lecture_notes.pdf'));
    await tester.pumpAndSettle();

    // Non-Android test runner shows friendly message when native opener isn't available
    expect(find.text('Opening files is only supported on Android'), findsOneWidget);
  });

  testWidgets('MainNavigationScreen enforces admin AI disable and maintenance switches',
      (WidgetTester tester) async {
    final mockClient = MockClient((request) async {
      if (request.url.path == '/api/v1/system/status') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'aiEnabled': false,
              'maintenance': {
                'all': false,
                'send': true,
                'receive': false,
                'bulk': false,
                'message': 'Send server upgrade underway.',
              },
            },
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'success': false}), 404);
    });

    final apiService = ApiService(client: mockClient, baseUrl: 'http://mock-backend');
    await tester.pumpWidget(
      MaterialApp(
        home: MainNavigationScreen(apiService: apiService),
      ),
    );
    await tester.pumpAndSettle();

    // Ask AI button should be hidden when aiEnabled == false
    expect(find.byKey(const Key('ask_ai_button')), findsNothing);

    // Navigate to Send tab -> Maintenance Banner must appear with custom message
    await tester.tap(find.byIcon(Icons.upload_outlined));
    await tester.pumpAndSettle();
    expect(find.text('MAINTENANCE MODE ACTIVE'), findsOneWidget);
    expect(find.text('Send Files is Temporarily Disabled'), findsOneWidget);
    expect(find.text('Send server upgrade underway.'), findsOneWidget);

    // Navigate to Receive tab -> still functional (receive maintenance is false)
    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Connect to Transfer'), findsOneWidget);
  });
}
