import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/dio_api.dart';
import '../providers/notes_provider.dart';
import '../providers/session_provider.dart';
import '../providers/theme_provider.dart';
import '../services/sync_service.dart';

/// App settings: server endpoint, account, sync controls and about.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _endpointController;
  bool _savingEndpoint = false;
  String _version = '';

  @override
  void initState() {
    super.initState();
    _endpointController = TextEditingController(
      text:
          context.read<SessionProvider>().apiEndpoint ??
          DioApi.instance.baseUrl,
    );
    PackageInfo.fromPlatform().then((info) {
      if (mounted) {
        setState(() => _version = '${info.version} (${info.buildNumber})');
      }
    });
  }

  @override
  void dispose() {
    _endpointController.dispose();
    super.dispose();
  }

  Future<void> _saveEndpoint() async {
    final endpoint = _endpointController.text.trim();
    if (endpoint.isEmpty) return;
    setState(() => _savingEndpoint = true);
    await context.read<SessionProvider>().saveApiEndpoint(endpoint);
    if (mounted) {
      setState(() => _savingEndpoint = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('API endpoint saved')));
    }
  }

  Future<void> _sync({required bool full}) async {
    final notes = context.read<NotesProvider>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      await notes.sync(
        full: full,
        confirmUpload: (books, count) => _confirmEmptyServer(books, count),
      );
      messenger.showSnackBar(
        SnackBar(content: Text(notes.lastSyncMessage ?? 'Synced')),
      );
    } on NotLoggedInException {
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Sign in to sync your notes')),
      );
      context.push('/login');
    } on SyncCancelledException {
      // User declined to upload local data to an empty server.
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Sync failed: ${e.toString()}')),
      );
    }
  }

  Future<bool> _confirmEmptyServer(int books, int notes) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Upload local notes?'),
        content: Text(
          'The server is empty but you have $books book(s) and $notes '
          'note(s) locally. Upload them to the server?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Upload'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _openSite() async {
    final uri = Uri.parse('http://localhost:3001/');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the website')),
        );
      }
    }
  }

  Future<void> _signOut() async {
    final session = context.read<SessionProvider>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'Your notes stay on this device. Signing out only disables '
          'syncing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await session.signOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionProvider>();
    final notes = context.watch<NotesProvider>();
    final theme = context.watch<ThemeProvider>();
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _SectionHeader('Server'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _endpointController,
                  decoration: const InputDecoration(
                    labelText: 'API endpoint',
                    helperText: 'Dnote server URL, e.g. http://127.0.0.1:3001',
                    helperMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: _savingEndpoint
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        )
                      : FilledButton.tonal(
                          onPressed: _saveEndpoint,
                          child: const Text('Save'),
                        ),
                ),
              ],
            ),
          ),
          const Divider(),

          _SectionHeader('Account'),
          ListTile(
            leading: Icon(
              session.isAuthenticated
                  ? Icons.check_circle
                  : Icons.person_outline,
              color: session.isAuthenticated ? Colors.green : null,
            ),
            title: Text(
              session.isAuthenticated
                  ? (session.email ?? 'Signed in')
                  : 'Not signed in',
            ),
            subtitle: Text(
              session.isAuthenticated
                  ? 'Syncing is enabled'
                  : 'Sync requires a Dnote account',
            ),
            trailing: session.isAuthenticated
                ? TextButton(onPressed: _signOut, child: const Text('Sign out'))
                : FilledButton.tonal(
                    onPressed: () => context.push('/login'),
                    child: const Text('Sign in'),
                  ),
          ),
          const Divider(),

          _SectionHeader('Sync'),
          ListTile(
            leading: Icon(
              notes.syncing ? Icons.sync : Icons.sync_outlined,
              color: notes.syncing ? scheme.primary : null,
            ),
            title: const Text('Sync now'),
            subtitle: Text(notes.lastSyncMessage ?? 'No sync has run yet'),
            trailing: notes.syncing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : FilledButton.tonal(
                    onPressed: () => _sync(full: false),
                    child: const Text('Sync'),
                  ),
          ),
          ListTile(
            leading: const Icon(Icons.autorenew),
            title: const Text('Full sync'),
            subtitle: const Text(
              'Download the entire server state and reconcile local data',
            ),
            trailing: notes.syncing
                ? null
                : FilledButton.tonal(
                    onPressed: () => _sync(full: true),
                    child: const Text('Full sync'),
                  ),
          ),
          const Divider(),

          _SectionHeader('Appearance'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: SegmentedButton<ThemeMode>(
              // Labels only: with leading icons the three segments overflow
              // on narrow phones.
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('System')),
                ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
              ],
              selected: {theme.mode},
              showSelectedIcon: false,
              onSelectionChanged: (selection) =>
                  context.read<ThemeProvider>().setMode(selection.first),
            ),
          ),
          const Divider(),

          _SectionHeader('About'),
          ListTile(
            leading: const Icon(Icons.menu_book_outlined),
            title: const Text('Dnote'),
            subtitle: Text(
              [
                if (_version.isNotEmpty) 'Version $_version',
                'Local-first notes app compatible with the Dnote client and server.',
              ].join('\n'),
            ),
            trailing: const Icon(Icons.open_in_new),
            onTap: _openSite,
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(
        title.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          letterSpacing: 1.2,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
