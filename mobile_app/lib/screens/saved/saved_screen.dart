import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import 'direct_history_tab.dart';
import 'bulk_history_tab.dart';

class SavedScreen extends StatelessWidget {
  const SavedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return DefaultTabController(
      length: 2,
      child: SafeArea(
        child: Column(
          children: [
            // Tab Bar Header
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkCard : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(16),
              ),
              child: TabBar(
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: AppColors.primary,
                ),
                labelColor: Colors.white,
                unselectedLabelColor: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                unselectedLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                dividerColor: Colors.transparent,
                tabs: const [
                  Tab(
                    icon: Icon(Icons.swap_horiz_rounded, size: 18),
                    text: 'Send / Receive',
                  ),
                  Tab(
                    icon: Icon(Icons.groups_rounded, size: 18),
                    text: 'Bulk',
                  ),
                ],
              ),
            ),
            // Tab Views
            const Expanded(
              child: TabBarView(
                children: [
                  DirectHistoryTab(),
                  BulkHistoryTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
