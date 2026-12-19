import 'package:flutter/material.dart';
import '../../services/ai/personal_ai_connection.dart';

class PersonalAiDialog extends StatefulWidget {
  const PersonalAiDialog({
    super.key,
    required this.connection,
    required this.initial,
    required this.sessionCurrent,
  });
  final PersonalAiConnection connection;
  final PersonalAiSettings? initial;
  final bool Function() sessionCurrent;

  @override
  State<PersonalAiDialog> createState() => _PersonalAiDialogState();
}

class _PersonalAiDialogState extends State<PersonalAiDialog> {
  late PersonalAiProvider _provider =
      widget.initial?.provider ?? PersonalAiProvider.vercel;
  late final _model = TextEditingController(text: widget.initial?.model ?? '');
  final _key = TextEditingController();
  late final _preferences = TextEditingController(
    text: widget.initial?.preferences ?? '',
  );
  late bool _share = widget.initial?.sharePreferences ?? false;
  bool _consent = false;
  bool _busy = false;
  String? _error;
  bool _verified = false;

  @override
  void dispose() {
    _model.dispose();
    _key.dispose();
    _preferences.dispose();
    super.dispose();
  }

  Future<void> _save({bool remove = false, bool verify = false}) async {
    if (_busy || !widget.sessionCurrent()) return;
    setState(() {
      _busy = true;
      _error = null;
      _verified = false;
    });
    var saved = false;
    try {
      if (remove) {
        await widget.connection.remove();
      } else {
        await widget.connection.save(
          provider: _provider,
          model: _model.text,
          key: _key.text,
          preferences: _preferences.text,
          sharePreferences: _share,
          sessionCurrent: widget.sessionCurrent,
        );
        saved = true;
        if (verify) {
          final connected = await widget.connection.testConnection(
            requestCurrent: () => mounted && widget.sessionCurrent(),
          );
          if (!connected) {
            throw const PersonalAiException('No usable AI response received.');
          }
        }
      }
      if (!mounted || !widget.sessionCurrent()) return;
      if (verify) {
        setState(() {
          _busy = false;
          _error = null;
          // Retain the entered key until the dialog closes; clearing a new
          // provider's key would make an immediate re-test fail validation.
          _verified = true;
        });
      } else {
        Navigator.of(context).pop(true);
      }
    } on PersonalAiException catch (e) {
      if (mounted) {
        setState(() {
          _error = saved
              ? 'Connection saved, but test failed: ${e.message}'
              : e.message;
          _busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Unable to change protected settings.';
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('AI connections & learning'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Use your own restricted API key. One connection is active at a time. '
              'Requests go directly to the selected provider and may incur charges. '
              'Never enter a shared administrator or developer key. A compromised phone '
              'may expose locally stored credentials.',
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<PersonalAiProvider>(
              initialValue: _provider,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'AI provider'),
              items: PersonalAiProvider.values
                  .map((p) => DropdownMenuItem(value: p, child: Text(p.label)))
                  .toList(),
              onChanged: _busy
                  ? null
                  : (p) {
                      if (p != null && p != _provider) {
                        setState(() {
                          _provider = p;
                          _model.clear();
                          _key.clear();
                          _consent = false;
                          _verified = false;
                        });
                      }
                    },
            ),
            TextField(
              controller: _model,
              enabled: !_busy,
              maxLength: 120,
              onChanged: (_) {
                if (_verified) setState(() => _verified = false);
              },
              decoration: InputDecoration(
                labelText: 'Model ID',
                helperText: _provider == PersonalAiProvider.vercel
                    ? 'Use provider/model from Gateway model list'
                    : 'Use a model ID from your provider account',
              ),
              autocorrect: false,
            ),
            TextField(
              controller: _key,
              enabled: !_busy,
              obscureText: true,
              onChanged: (_) {
                if (_verified) setState(() => _verified = false);
              },
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Personal API key',
                helperText: widget.initial?.provider == _provider
                    ? 'Leave blank to keep existing key'
                    : 'Required for new provider',
              ),
            ),
            const SizedBox(height: 12),
            const Text('Teach Nimmy — your response preferences'),
            TextField(
              controller: _preferences,
              enabled: !_busy,
              maxLength: 1200,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: 'Example: reply in Hinglish and be concise.',
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Share these preferences with the selected AI'),
              subtitle: const Text(
                'Optional. No automatic sharing of saved memories. Personalization, not model retraining.',
              ),
              value: _share,
              onChanged: _busy
                  ? null
                  : (v) => setState(() => _share = v ?? false),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'I authorize this provider and understand API usage may cost money',
              ),
              value: _consent,
              onChanged: _busy
                  ? null
                  : (v) => setState(() => _consent = v ?? false),
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (_verified)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'A live provider reply was received. Connection test passed.',
                ),
              ),
            if (_busy) const LinearProgressIndicator(),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.of(context).pop(false),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: _busy ? null : () => _save(remove: true),
        child: const Text('Remove saved connection'),
      ),
      FilledButton.tonal(
        onPressed: _busy || !_consent ? null : () => _save(),
        child: const Text('Save'),
      ),
      FilledButton(
        onPressed: _busy || !_consent ? null : () => _save(verify: true),
        child: const Text('Save & test'),
      ),
    ],
  );
}
