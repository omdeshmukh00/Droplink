import 'package:flutter/material.dart';
import '../core/theme/theme_controller.dart';
import '../widgets/droplink_app_bar.dart';
import 'home/home_screen.dart';
import 'send/send_screen.dart';
import 'receive/receive_screen.dart';
import 'bulk/bulk_screen.dart';
import 'saved/saved_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  final ThemeController? themeController;

  const MainNavigationScreen({
    super.key,
    this.themeController,
  });

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _currentIndex = 0;

  void _onTabSelected(int index) {
    setState(() {
      _currentIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(onNavigateToTab: _onTabSelected),
      const SendScreen(),
      const ReceiveScreen(),
      const BulkScreen(),
      const SavedScreen(),
    ];

    return Scaffold(
      appBar: DropLinkAppBar(themeController: widget.themeController),
      body: IndexedStack(
        index: _currentIndex,
        children: screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: _onTabSelected,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.near_me_outlined),
            selectedIcon: Icon(Icons.near_me_rounded),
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
    );
  }
}
