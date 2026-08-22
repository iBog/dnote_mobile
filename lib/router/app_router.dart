import 'package:go_router/go_router.dart';

import '../screens/book_screen.dart';
import '../screens/home_screen.dart';
import '../screens/login_screen.dart';
import '../screens/note_edit_screen.dart';
import '../screens/search_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/splash_screen.dart';

/// Declarative app routes.
final appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(
      path: '/',
      name: 'splash',
      builder: (context, state) => const SplashScreen(),
    ),
    GoRoute(
      path: '/home',
      name: 'home',
      builder: (context, state) => const HomeScreen(),
    ),
    GoRoute(
      path: '/login',
      name: 'login',
      builder: (context, state) => const LoginScreen(),
    ),
    GoRoute(
      path: '/book/:uuid',
      name: 'book',
      builder: (context, state) => BookScreen(
        uuid: state.pathParameters['uuid']!,
      ),
    ),
    GoRoute(
      path: '/note/:rowId',
      name: 'note',
      builder: (context, state) => NoteEditScreen(
        rowId: int.parse(state.pathParameters['rowId']!),
      ),
    ),
    GoRoute(
      path: '/search',
      name: 'search',
      builder: (context, state) => SearchScreen(
        bookLabel: state.extra as String?,
      ),
    ),
    GoRoute(
      path: '/settings',
      name: 'settings',
      builder: (context, state) => const SettingsScreen(),
    ),
  ],
);