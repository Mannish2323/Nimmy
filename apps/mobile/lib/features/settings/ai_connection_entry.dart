import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/state/nimmy_controller.dart';
import '../../services/ai/personal_ai_connection.dart';
import 'personal_ai_dialog.dart';

/// Opens the existing real provider setup, with no fake online indicator.
class AiConnectionEntry extends StatefulWidget {
  const AiConnectionEntry({super.key});
  @override
  State<AiConnectionEntry> createState() => _AiConnectionEntryState();
}
class _AiConnectionEntryState extends State<AiConnectionEntry> {
  bool _opening = false;
  PersonalAiConnection? _connection;
  Future<PersonalAiSettings?>? _settings;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = Provider.of<NimmyController>(context).personalAi;
    if (!identical(_connection, active)) {
      _connection = active;
      _settings = active?.readSettings();
    }
  }

  Future<void> _open() async {
    if (_opening) return;
    final controller = context.read<NimmyController>();
    final connection = controller.personalAi;
    if (connection == null) {
      await context.push('/settings');
      return;
    }
    final owner = controller.sessionGeneration;
    final interaction = controller.interactionGeneration;
    bool current() => mounted && controller.sessionActive &&
        controller.sessionGeneration == owner &&
        controller.interactionGeneration == interaction &&
        identical(controller.personalAi, connection);
    setState(() => _opening = true);
    try {
      PersonalAiSettings? initial;
      try {
        initial = await connection.readSettings();
      } catch (_) {
        // A damaged profile can be explicitly replaced or removed.
      }
      if (!mounted || !current()) return;
      await showDialog<bool>(
        context: context,
        builder: (_) => PersonalAiDialog(connection: connection,
          initial: initial, sessionCurrent: current),
      );
    } finally {
      if (mounted) {
        setState(() {
          _opening = false;
          _settings = _connection?.readSettings();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    return Material(
      color: const Color(0xFF24213D),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: const Key('home_ai_connection'),
        borderRadius: BorderRadius.circular(14),
        onTap: _opening || controller.isBusy ? null : _open,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            const Icon(Icons.hub_outlined, color: Color(0xFF87E9DF)),
            const SizedBox(width: 12),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('AI connection', style: TextStyle(
                  color: Color(0xFFE9F8F6), fontWeight: FontWeight.w600, fontSize: 15)),
                const SizedBox(height: 4),
                FutureBuilder<PersonalAiSettings?>(
                  future: _settings,
                  builder: (context, snapshot) {
                    final profile = snapshot.data;
                    final detail = snapshot.hasError ? 'Check saved AI settings'
                        : profile != null
                            ? '${profile.provider.label} · Key ${profile.slot} saved'
                              '${profile.naturalVoice ? " · Aoede" : ""}'
                        : controller.aiBrainReachable ? 'Gateway answered a request'
                        : controller.aiGatewayConfigured ? 'Gateway configured · verify live response'
                        : 'Add Gemini or manage saved keys';
                    return Text(detail, style: const TextStyle(
                      color: Color(0xFFA7BEC5), fontSize: 12));
                  },
                ),
              ],
            )),
            const Icon(Icons.chevron_right_rounded, color: Color(0xFFA7BEC5)),
          ]),
        ),
      ),
    );
  }
}
