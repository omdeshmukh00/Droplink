import 'package:flutter/material.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'screens/splash/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final themeController = ThemeController();
  await themeController.loadTheme();

  runApp(DropLinkApp(themeController: themeController));
}

class DropLinkApp extends StatelessWidget {
  final ThemeController? themeController;

  const DropLinkApp({
    super.key,
    this.themeController,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DropLink',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      themeMode: ThemeMode.light,
      home: SplashScreen(themeController: themeController),
    );
  }
}
