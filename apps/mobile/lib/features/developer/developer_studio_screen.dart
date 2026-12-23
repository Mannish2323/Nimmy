import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/config/app_config.dart';
import '../../core/state/companion_settings_controller.dart';
import '../../core/state/nimmy_controller.dart';
import '../../models/companion_config.dart';
import '../settings/ai_connection_entry.dart';

/// A real control directory, not an unrestricted code editor or secret viewer.
/// Editable controls delegate to the existing validated settings surfaces.
class DeveloperStudioScreen extends StatelessWidget {
  const DeveloperStudioScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    final config = context.read<AppConfig>();
    final assistant = context.watch<CompanionSettingsController?>()?.config ??
        const NimmyCompanionConfig();
    if (!controller.sessionActive) {
      return Scaffold(
        appBar: AppBar(title: const Text('Developer Studio')),
        body: const Center(child: Text('Open your owner workspace to edit settings.')),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Developer Studio')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('Frontend', style: Theme.of(context).textTheme.titleLarge),
          ListTile(
            key: const Key('developer-frontend-settings'),
            leading: const Icon(Icons.tune),
            title: const Text('Name, language & behavior'),
            subtitle: Text('Assistant: ${assistant.assistantName} • Edit in Settings'),
            onTap: () => context.push('/settings'),
          ),
          ListTile(
            leading: const Icon(Icons.auto_awesome),
            title: const Text('Mascot, style & motion'),
            subtitle: const Text('Edit mascot theme and animation in Bubble Studio'),
            onTap: () => context.push('/bubble-studio'),
          ),
          ListTile(
            leading: const Icon(Icons.view_in_ar_outlined),
            title: const Text('3D preview'),
            onTap: () => context.push('/companion'),
          ),
          const Divider(height: 32),
          Text('Backend', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          const AiConnectionEntry(),
          ListTile(
            leading: const Icon(Icons.verified_user_outlined),
            title: const Text('Privacy & permissions'),
            subtitle: const Text('Manage allowed device capabilities; no admin secrets are exposed.'),
            onTap: () => context.push('/permissions'),
          ),
          ListTile(
            leading: const Icon(Icons.insights_outlined),
            title: const Text('Gateway configuration'),
            subtitle: Text(config.hasSecureAiEndpoint
                ? 'HTTPS endpoint configured • ${config.aiGatewayMode}'
                : 'No HTTPS endpoint in this build'),
            trailing: const Icon(Icons.lock_outline),
          ),
          if (config.hasSecureAiEndpoint)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SelectableText(config.aiBaseUrl),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text('Server endpoint and internal agent IDs are build-managed. Configured does not mean live audio verified.'),
          ),
          const Divider(height: 32),
          Text('Source & builds', style: Theme.of(context).textTheme.titleLarge),
          const Text('Source changes go through a reviewed GitHub branch, tests and APK build. This screen does not execute arbitrary source or server commands.'),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('developer-copy-repository'),
            icon: const Icon(Icons.copy),
            label: const Text('Copy GitHub repository link'),
            onPressed: () async {
              await Clipboard.setData(const ClipboardData(text: 'https://github.com/Mannish2323/Nimmy'));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Repository link copied.')),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}
