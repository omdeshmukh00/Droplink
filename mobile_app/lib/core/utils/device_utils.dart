import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';

class DeviceUtils {
  static const String _deviceNameKey = 'droplink_device_name';

  static Future<String> getDeviceName() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_deviceNameKey);
      if (saved != null && saved.trim().isNotEmpty) {
        return saved.trim();
      }
      final defaultName = 'Android_${Random().nextInt(9000) + 1000}';
      await prefs.setString(_deviceNameKey, defaultName);
      return defaultName;
    } catch (_) {
      return 'Android Device';
    }
  }

  static Future<void> setDeviceName(String name) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_deviceNameKey, name.trim());
    } catch (_) {
      // Ignore failure
    }
  }
}
