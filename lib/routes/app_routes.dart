import 'package:get/get.dart';

import '../screens/splash_screen.dart';
import '../screens/home_screen.dart';
import '../screens/developer_screen.dart';
import '../screens/image_studio_screen.dart';
import '../screens/model_library_screen.dart';
import '../screens/performance_monitor_screen.dart';
import '../screens/settings_screen.dart';
import '../features/gallery/gallery_screen.dart';
import '../features/training/training_screen.dart';
import '../screens/api_endpoints_screen.dart';
import '../screens/logs_screen.dart';

class AppRoutes {
  static const splash = '/splash';
  static const home = '/home';
  static const developer = '/developer';
  static const imageStudio = '/image-studio';
  static const modelLibrary = '/models';
  static const monitor = '/monitor';
  static const settings = '/settings';
  static const apiEndpoints = '/api-endpoints';
  static const logs = '/logs';
  static const training = '/training';
  static const gallery = '/gallery';

  static const _fadeDuration = Duration(milliseconds: 180);

  static final pages = [
    GetPage(
      name: splash,
      page: () => const SplashScreen(),
      transition: Transition.fadeIn,
      transitionDuration: _fadeDuration,
    ),
    GetPage(
      name: home,
      page: () => const HomeScreen(),
      transition: Transition.fadeIn,
      transitionDuration: _fadeDuration,
    ),
    GetPage(
      name: developer,
      page: () => const DeveloperScreen(),
      transition: Transition.fadeIn,
      transitionDuration: _fadeDuration,
    ),
    GetPage(
      name: modelLibrary,
      page: () => const ModelLibraryScreen(),
      transition: Transition.fadeIn,
      transitionDuration: _fadeDuration,
    ),
    GetPage(
      name: imageStudio,
      page: () => const ImageStudioScreen(),
      transition: Transition.fadeIn,
      transitionDuration: _fadeDuration,
    ),
    GetPage(
      name: monitor,
      page: () => const PerformanceMonitorScreen(),
      transition: Transition.fadeIn,
      transitionDuration: _fadeDuration,
    ),
    GetPage(
      name: settings,
      page: () => const SettingsScreen(),
      transition: Transition.fadeIn,
      transitionDuration: _fadeDuration,
    ),
    GetPage(
      name: apiEndpoints,
      page: () => const ApiEndpointsScreen(),
      transition: Transition.fadeIn,
      transitionDuration: _fadeDuration,
    ),
    GetPage(
      name: logs,
      page: () => const LogsScreen(),
      transition: Transition.fadeIn,
      transitionDuration: _fadeDuration,
    ),
    GetPage(
      name: training,
      page: () => const TrainingScreen(),
      transition: Transition.fadeIn,
      transitionDuration: _fadeDuration,
    ),
    GetPage(
      name: gallery,
      page: () => const GalleryScreen(),
      transition: Transition.fadeIn,
      transitionDuration: _fadeDuration,
    ),
  ];
}
