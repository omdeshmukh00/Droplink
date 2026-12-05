import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';

enum ActionCardType {
  send,
  receive,
  bulk,
}

class ActionCard extends StatelessWidget {
  final ActionCardType type;
  final VoidCallback onTap;

  const ActionCard({
    super.key,
    required this.type,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    IconData icon;
    String title;
    String description;
    String ctaText;
    Color accentColor;
    Color containerColor;
    Color buttonColor;
    Color buttonTextColor;
    bool isOutlinedButton = false;

    switch (type) {
      case ActionCardType.send:
        icon = Icons.upload_rounded;
        title = 'Send Files';
        description = 'Upload one or multiple files and instantly generate a Share ID & QR code.';
        ctaText = 'Start Sending';
        accentColor = AppColors.primary;
        containerColor = isDark ? const Color(0xFF131D33) : AppColors.lightSurface;
        buttonColor = AppColors.primary;
        buttonTextColor = Colors.white;
        break;
      case ActionCardType.receive:
        icon = Icons.download_rounded;
        title = 'Receive Files';
        description = 'Receive files using Share ID or QR Code directly into your device storage.';
        ctaText = 'Receive Files';
        accentColor = AppColors.success;
        containerColor = isDark ? const Color(0xFF0D251D) : AppColors.successLight;
        buttonColor = AppColors.success;
        buttonTextColor = AppColors.success;
        isOutlinedButton = true;
        break;
      case ActionCardType.bulk:
        icon = Icons.groups_rounded;
        title = 'Bulk Transfer';
        description = 'Ideal for classrooms, presentations & teams. Share files directly to one host without pendrives.';
        ctaText = 'Start Bulk Session';
        accentColor = AppColors.bulk;
        containerColor = isDark ? const Color(0xFF1E1636) : AppColors.bulkLight;
        buttonColor = AppColors.bulk;
        buttonTextColor = Colors.white;
        break;
    }

    return Container(
      decoration: BoxDecoration(
        color: containerColor,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark ? accentColor.withValues(alpha: 0.3) : accentColor.withValues(alpha: 0.2),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: accentColor.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Icon Container
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: accentColor.withValues(alpha: 0.25),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(
              icon,
              color: accentColor,
              size: 28,
            ),
          ),
          const SizedBox(height: 14),
          // Title
          Text(
            title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
            ),
          ),
          const SizedBox(height: 8),
          // Description
          Text(
            description,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
            ),
          ),
          const SizedBox(height: 18),
          // CTA Button
          SizedBox(
            width: double.infinity,
            height: 48,
            child: isOutlinedButton
                ? OutlinedButton(
                    onPressed: onTap,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: accentColor,
                      side: BorderSide(color: accentColor, width: 1.8),
                      backgroundColor: isDark ? Colors.transparent : Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          ctaText,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: accentColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(Icons.arrow_forward_rounded, size: 16, color: accentColor),
                      ],
                    ),
                  )
                : ElevatedButton(
                    onPressed: onTap,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: buttonColor,
                      foregroundColor: buttonTextColor,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          ctaText,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: buttonTextColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(Icons.arrow_forward_rounded, size: 16, color: buttonTextColor),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
