import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'api/dio_api.dart';
import 'database/database_helper.dart';
import 'providers/notes_provider.dart';
import 'providers/session_provider.dart';
import 'router/app_router.dart';
import 'services/auth_service.dart';
import 'services/sync_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final db = DatabaseHelper.instance;
  await db.init();

  final authService = AuthService(db: db, api: DioApi.instance);
  final sessionProvider =
      SessionProvider(authService: authService, db: db);
  final syncService = SyncService(db: db, api: DioApi.instance);
  final notesProvider = NotesProvider(
    db: db,
    api: DioApi.instance,
    syncService: syncService,
    sessionProvider: sessionProvider,
  );

  runApp(DnoteApp(
    sessionProvider: sessionProvider,
    notesProvider: notesProvider,
  ));
}

class DnoteApp extends StatelessWidget {
  final SessionProvider sessionProvider;
  final NotesProvider notesProvider;

  const DnoteApp({
    super.key,
    required this.sessionProvider,
    required this.notesProvider,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: sessionProvider),
        ChangeNotifierProvider.value(value: notesProvider),
      ],
      child: MaterialApp.router(
        title: 'Dnote',
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.system,
        routerConfig: appRouter,
        debugShowCheckedModeBanner: false,
      ),
    );
  }
}