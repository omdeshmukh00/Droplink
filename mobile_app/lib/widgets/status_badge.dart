import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../models/transfer_state.dart';

class StatusBadge extends StatelessWidget {
  final TransferConnectionState state;

  const StatusBadge({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Color badgeColor;
    Color textColor;
    IconData icon;

    switch (state) {
      case TransferConnectionState.idle:
        badgeColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
        textColor = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
        icon = Icons.radio_button_unchecked_rounded;
        break;
      case TransferConnectionState.waitingForPeer:
        badgeColor = isDark ? const Color(0xFF281E10) : const Color(0xFFFEF3C7);
        textColor = const Color(0xFFD97706);
        icon = Icons.access_time_rounded;
        break;
      case TransferConnectionState.pairingVerification:
        badgeColor = isDark ? const Color(0xFF1E1535) : const Color(0xFFEDE9FE);
        textColor = AppColors.bulk;
        icon = Icons.lock_outline_rounded;
        break;
      case TransferConnectionState.connecting:
        badgeColor = isDark ? const Color(0xFF132240) : const Color(0xFFDBEAFE);
        textColor = AppColors.primary;
        icon = Icons.sync_rounded;
        break;
      case TransferConnectionState.connected:
      case TransferConnectionState.completed:
        badgeColor = isDark ? const Color(0xFF0F2B20) : const Color(0xFFD1FAE5);
        textColor = AppColors.success;
        icon = Icons.check_circle_outline_rounded;
        break;
      case TransferConnectionState.transferring:
        badgeColor = isDark ? const Color(0xFF132240) : const Color(0xFFDBEAFE);
        textColor = AppColors.primary;
        icon = Icons.swap_horiz_rounded;
        break;
      case TransferConnectionState.failed:
        badgeColor = isDark ? const Color(0xFF2E1215) : const Color(0xFFFEE2E2);
        textColor = AppColors.danger;
        icon = Icons.error_outline_rounded;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: badgeColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: textColor),
          const SizedBox(width: 6),
          Text(
            state.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }
}
