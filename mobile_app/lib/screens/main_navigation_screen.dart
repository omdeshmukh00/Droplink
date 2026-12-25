import 'dart:async';
import 'dart:io';
import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../core/config/api_config.dart';
import '../core/network/api_service.dart';
import '../core/network/socket_service.dart';
import '../core/theme/theme_controller.dart';
import '../models/file_item_model.dart';
import '../services/device_files_service.dart';
import '../widgets/ai_chatbot_sheet.dart';
import '../widgets/droplink_app_bar.dart';
import 'home/home_screen.dart';
import 'send/send_screen.dart';
import 'receive/receive_screen.dart';
import 'bulk/bulk_screen.dart';
import 'saved/saved_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  final ThemeController? themeController;
  final ApiService? apiService;
  final ValueNotifier<List<FileItemModel>>? incomingSharedFilesNotifier;

  const MainNavigationScreen({
    super.key,
    this.themeController,
    this.apiService,
    this.incomingSharedFilesNotifier,
  });

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _currentIndex = 0;

  late final ValueNotifier<List<FileItemModel>> _incomingSharedFilesNotifier;
  final ValueNotifier<String?> _incomingReceiveCodeNotifier =
      ValueNotifier<String?>(null);
  final ValueNotifier<String?> _incomingBulkCodeNotifier =
      ValueNotifier<String?>(null);
  final ValueNotifier<int> _endSendSessionSignal = ValueNotifier<int>(0);
  final ValueNotifier<int> _endReceiveSessionSignal = ValueNotifier<int>(0);
  final List<AiChatEntry> _aiChatHistory = [];
  late final ApiService _apiService = widget.apiService ?? ApiService();
  SystemStatusResult _systemStatus = const SystemStatusResult();
  bool _socketStatusListenerAttached = false;

  StreamSubscription<Uri>? _linkSub;

  @override
  void initState() {
    super.initState();
    _incomingSharedFilesNotifier =
        widget.incomingSharedFilesNotifier ?? ValueNotifier<List<FileItemModel>>([]);
    _initDeepLinks();
    _initShareIntents();
    SocketService.instance.isConnectedNotifier.addListener(_onSocketConnectionChanged);
    _attachSystemStatusSocketListener();
    unawaited(_refreshSystemStatus());
  }

  void _onSocketConnectionChanged() {
    if (SocketService.instance.isConnectedNotifier.value) {
      _attachSystemStatusSocketListener();
    }
  }

  void _attachSystemStatusSocketListener() {
    if (_socketStatusListenerAttached) return;
    final sock = SocketService.instance.activeSocket;
    if (sock == null) return;
    _socketStatusListenerAttached = true;
    sock.on('system-config-updated', _handleSystemConfigSocketUpdate);
  }

  void _handleSystemConfigSocketUpdate(dynamic payload) {
    if (!mounted || payload is! Map) return;
    final normalized = Map<String, dynamic>.from(payload);
    setState(() {
      _systemStatus = SystemStatusResult.fromJson(normalized);
    });
  }

  Future<void> _refreshSystemStatus() async {
    try {
      final fetched = await _apiService.fetchSystemStatus();
      if (!mounted) return;
      setState(() {
        _systemStatus = fetched;
      });
    } catch (_) {
      // Keep default/last known config if backend is unreachable.
    }
  }

  @override
  void dispose() {
    _linkSub?.cancel();
    SocketService.instance.isConnectedNotifier.removeListener(_onSocketConnectionChanged);
    SocketService.instance.activeSocket?.off('system-config-updated', _handleSystemConfigSocketUpdate);
    if (widget.incomingSharedFilesNotifier == null) {
      _incomingSharedFilesNotifier.dispose();
    }
    _incomingReceiveCodeNotifier.dispose();
    _incomingBulkCodeNotifier.dispose();
    _endSendSessionSignal.dispose();
    _endReceiveSessionSignal.dispose();
    super.dispose();
  }

  Future<void> _initDeepLinks() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      final appLinks = AppLinks();
      final initialUri = await appLinks.getInitialLink();
      if (initialUri != null) {
        _handleIncomingUri(initialUri);
      }

      _linkSub = appLinks.uriLinkStream.listen(
        _handleIncomingUri,
        onError: (_) {},
      );
    } catch (_) {
      // Ignore if running in test environment without platform plugin.
    }
  }

  void _handleIncomingUri(Uri uri) {
    final normalized = ApiConfig.normalizeShareId(uri.toString());
    if (normalized.isEmpty) return;
    if (!mounted) return;

    final isBulkLink = uri.path.contains('/bulk') ||
        (uri.scheme == 'droplink' && uri.host == 'bulk');

    if (isBulkLink) {
      setState(() {
        _currentIndex = 3; // Bulk tab
      });
      _incomingBulkCodeNotifier.value = normalized;
    } else {
      setState(() {
        _currentIndex = 2; // Receive tab
      });
      _incomingReceiveCodeNotifier.value = normalized;
    }
  }

  Future<void> _initShareIntents() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      DeviceFilesService.setOnSharedFilesListener((files) {
        _handleIncomingSharedFiles(files);
      });

      final initialFiles = await DeviceFilesService.getInitialSharedFiles();
      if (initialFiles.isNotEmpty) {
        _handleIncomingSharedFiles(initialFiles);
      }
    } catch (_) {
      // Ignore outside Android runtime.
    }
  }

  void _handleIncomingSharedFiles(List<FileItemModel> files) {
    if (!mounted || files.isEmpty) return;
    setState(() {
      _currentIndex = 1; // Send tab
    });
    _incomingSharedFilesNotifier.value = files;
  }

  void _onTabSelected(int index) {
    setState(() {
      _currentIndex = index;
    });
    unawaited(_refreshSystemStatus());
  }

  static const List<String> _tabNames = ['Home', 'Send', 'Receive', 'Bulk', 'Saved'];

  void _openAiChatbot() {
    final screenName =
        (_currentIndex >= 0 && _currentIndex < _tabNames.length)
            ? _tabNames[_currentIndex]
            : 'Home';
    AiChatbotSheet.show(
      context,
      messages: _aiChatHistory,
      apiService: widget.apiService,
      currentScreen: screenName,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screens = [
      HomeScreen(onNavigateToTab: _onTabSelected),
      SendScreen(
        incomingSharedFilesNotifier: _incomingSharedFilesNotifier,
        endSessionSignal: _endSendSessionSignal,
        onSessionStarting: () => _endReceiveSessionSignal.value++,
        onNavigateHome: () => _onTabSelected(0),
        apiService: widget.apiService,
        isMaintenanceBlocked:
            _systemStatus.maintenanceAll || _systemStatus.maintenanceSend,
        maintenanceMessage: _systemStatus.maintenanceMessage,
      ),
      ReceiveScreen(
        incomingCodeNotifier: _incomingReceiveCodeNotifier,
        endSessionSignal: _endReceiveSessionSignal,
        onConnectStarting: () => _endSendSessionSignal.value++,
        onNavigateHome: () => _onTabSelected(0),
        apiService: widget.apiService,
        isMaintenanceBlocked:
            _systemStatus.maintenanceAll || _systemStatus.maintenanceReceive,
        maintenanceMessage: _systemStatus.maintenanceMessage,
      ),
      BulkScreen(
        incomingBulkCodeNotifier: _incomingBulkCodeNotifier,
        onNavigateHome: () => _onTabSelected(0),
        apiService: widget.apiService,
        isMaintenanceBlocked:
            _systemStatus.maintenanceAll || _systemStatus.maintenanceBulk,
        maintenanceMessage: _systemStatus.maintenanceMessage,
      ),
      const SavedScreen(),
    ];

    return Scaffold(
      extendBody: true,
      appBar: DropLinkAppBar(
        themeController: widget.themeController,
        onOpenAiChat: _systemStatus.aiEnabled ? _openAiChatbot : null,
      ),
      body: IndexedStack(
        index: _currentIndex,
        children: screens,
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          MediaQuery.paddingOf(context).bottom + 12,
        ),
        child: Container(
          height: 62,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.1),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              removeBottom: true,
              child: NavigationBar(
                height: 62,
                selectedIndex: _currentIndex,
                onDestinationSelected: _onTabSelected,
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home_rounded),
                    label: 'Home',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.upload_outlined),
                    selectedIcon: Icon(Icons.upload_rounded),
                    label: 'Send',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.download_outlined),
                    selectedIcon: Icon(Icons.download_rounded),
                    label: 'Receive',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.groups_outlined),
                    selectedIcon: Icon(Icons.groups_rounded),
                    label: 'Bulk',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.folder_outlined),
                    selectedIcon: Icon(Icons.folder_rounded),
                    label: 'Saved',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
