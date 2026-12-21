import 'package:flutter/material.dart';
import '../../services/ai/personal_ai_connection.dart';

class PersonalAiDialog extends StatefulWidget {
  const PersonalAiDialog({super.key, required this.connection,
    required this.initial, required this.sessionCurrent});
  final PersonalAiConnection connection;
  final PersonalAiSettings? initial;
  final bool Function() sessionCurrent;

  @override
  State<PersonalAiDialog> createState() => _PersonalAiDialogState();
}

class _PersonalAiDialogState extends State<PersonalAiDialog> {
  final _model = TextEditingController();
  final _backup = TextEditingController();
  bool _useBackup = false;
  List<String> _models = [];
  List<ModelUsage> _usage = [];
  final _key = TextEditingController();
  final _preferences = TextEditingController();
  PersonalAiProvider? _provider;
  List<PersonalAiSettings> _profiles = [];
  int _slot = 0;
  bool _naturalVoice = false;
  bool _shareContext = false;
  bool _share = false, _consent = false, _busy = true, _verified = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool verified = false}) async {
    try {
      final rows = await widget.connection.profiles();
      if (!mounted) return;
      setState(() {
        _profiles = rows;
        _select(rows.isEmpty ? 0 : rows.first.slot);
        _busy = false;
        _verified = verified;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not open saved keys. Unlock the phone and try again.';
      });
    }
  }

  void _select(int slot) {
    _slot = slot;
    final profile = slot == 0 ? null : _profiles.firstWhere((s) => s.slot == slot);
    _usage = widget.connection.usageFor(slot);
    _models = [];
    _useBackup = profile?.backupModel != null;
    _backup.text = profile?.backupModel ?? '';
    _provider = profile?.provider;
    _model.text = profile?.model ?? '';
    _preferences.text = profile?.preferences ?? '';
    _naturalVoice = profile?.naturalVoice ?? false;
    _shareContext = profile?.shareContext ?? false;
    _share = profile?.sharePreferences ?? false;
    _key.clear();
    _reset();
  }

  void _reset() {
    _consent = false;
    _error = null;
    _verified = false;
  }

  @override
  void dispose() {
    _key.clear();
    _key.dispose();
    _backup.dispose();
    _preferences.dispose();
    _model.dispose();
    super.dispose();
  }

  bool _current() => mounted && widget.sessionCurrent();

  void _clearModels() {
    _models = [];
    _backup.clear();
    _useBackup = false;
    _naturalVoice = false;
    _shareContext = false;
    _reset();
  }

  Future<void> _discover() async {
    if (_busy || !_current()) return;
    setState(() { _busy = true; _error = null; });
    try {
      final names = await widget.connection.geminiModels(
        slot: _slot, key: _key.text, current: _current,
      );
      if (_current()) setState(() => _models = names);
    } on PersonalAiException catch (e) {
      if (_current()) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect({bool remove = false}) async {
    if (_busy || !_current()) return;
    if (remove) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Delete key #$_slot from this phone?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
          ],
        ),
      );
      if (approved != true || !_current()) return;
    }
    setState(() { _busy = true; _verified = false; _error = null; });
    try {
      if (remove) {
        await widget.connection.remove(slot: _slot, sessionCurrent: _current);
      } else {
        await widget.connection.save(
          backupModel: _useBackup ? _backup.text : null,
          naturalVoice: _naturalVoice,
          shareContext: _shareContext,
          slot: _slot, provider: _provider!, model: _model.text,
          key: _key.text, preferences: _preferences.text, sharePreferences: _share,
          sessionCurrent: _current, verify: true,
        );
      }
      if (mounted) await _load(verified: !remove);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is PersonalAiException ? e.message : 'Unable to update protected settings.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('AI connections & learning'),
    content: SizedBox(width: 420, child: SingleChildScrollView(
      child: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (_profiles.isNotEmpty)
          DropdownButtonFormField<int>(
            key: ValueKey('profile-$_slot'),
            initialValue: _slot, isExpanded: true,
            decoration: const InputDecoration(labelText: 'Saved keys'),
            items: [
              for (final s in _profiles)
                DropdownMenuItem(value: s.slot, child: Text(
                  '#${s.slot} · ${s.provider.label} · ${s.model}${s == _profiles.first ? " (active)" : ""}',
                  overflow: TextOverflow.ellipsis)),
              const DropdownMenuItem(value: 0, child: Text('+ Add another key')),
            ],
            onChanged: _busy ? null : (id) => setState(() => _select(id!)),
          ),
        if (_profiles.isNotEmpty)
          Text('Active · #${_profiles.first.slot} ${_profiles.first.provider.label}'),
        if (_profiles.isNotEmpty && _slot != 0)
          TextButton.icon(onPressed: _busy ? null : () => setState(() => _select(0)),
            icon: const Icon(Icons.add), label: const Text('Add another key')),
        if (_usage.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Chat usage this session'),
            children: [
              for (final row in _usage)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(row.model),
                  subtitle: Text('${row.responses} responses · ${row.limits} rate or billing limits · ${row.backups} backup responses\n'
                      '${row.metered == 0 ? "Token count unavailable" : "${row.tokens} tokens reported across ${row.metered} responses"}'),
                ),
              const Text('Excludes tests and audio. Check your provider for charges and remaining quota.'),
            ],
          ),
        if (_verified) Text(_naturalVoice
            ? 'Chat and voice audio verified. Try Talk to Nimmy.'
            : 'Connection test passed. Active for chat.'),
        const SizedBox(height: 12),
        TextField(controller: _key, enabled: !_busy, obscureText: true,
          enableSuggestions: false, autocorrect: false, enableIMEPersonalizedLearning: false,
          decoration: InputDecoration(labelText: 'Personal API key',
            helperText: _slot == 0 ? 'Paste a key to detect the provider' : 'Leave blank to use the saved key'),
          onChanged: (value) => setState(() {
            _clearModels();
            final detected = PersonalAiConnection.detect(value);
            if (detected != _provider) {
              _provider = detected;
              _model.text = detected == null ? '' : PersonalAiConnection.suggestion(detected);
            }
          })),
        DropdownButtonFormField<PersonalAiProvider>(
          key: ValueKey(_provider), initialValue: _provider, isExpanded: true,
          decoration: const InputDecoration(labelText: 'AI provider'),
          hint: const Text('Select if not detected'),
          items: [for (final p in PersonalAiProvider.values)
            DropdownMenuItem(value: p, child: Text(p.label))],
          onChanged: _busy ? null : (p) => setState(() {
            _clearModels();
            _provider = p;
            _model.text = PersonalAiConnection.suggestion(p!);
          }),
        ),
        if (_provider == PersonalAiProvider.gemini) ...[
          TextButton.icon(
            onPressed: _busy ? null : _discover,
            icon: const Icon(Icons.refresh),
            label: const Text('List models using this Google key'),
          ),
          if (_models.isNotEmpty)
            DropdownButtonFormField<String>(
              key: ValueKey(_models),
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Generation models'),
              items: [for (final name in _models)
                DropdownMenuItem(value: name, child: Text(name, overflow: TextOverflow.ellipsis))],
              onChanged: _busy ? null : (value) => setState(() {
                _model.text = value!;
                _reset();
              }),
            ),
        ],
        TextField(controller: _model, enabled: !_busy, maxLength: 120,
          autocorrect: false, onChanged: (_) => setState(_reset),
          decoration: const InputDecoration(labelText: 'Model ID', helperText: 'Editable model suggestion')),
        if (_provider == PersonalAiProvider.gemini) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Allow one backup attempt'),
            subtitle: const Text('On a rate limit or temporary server error, resend this chat request to another Gemini model using the same key. Extra charges may apply. Only the primary model is tested.'),
            value: _useBackup,
            onChanged: _busy ? null : (value) => setState(() {
              _useBackup = value;
              _reset();
            }),
          ),
          if (_useBackup)
            TextField(controller: _backup, enabled: !_busy, maxLength: 120,
              autocorrect: false, onChanged: (_) => setState(_reset),
              decoration: const InputDecoration(labelText: 'Backup Gemini model ID')),
        ],
        if (_slot != 0 && _key.text.trim().isNotEmpty)
          Text('A successful test will replace key #$_slot. Choose Add another key to keep both.'),
        if (_provider == PersonalAiProvider.gemini && _model.text != 'gemini-3.1-flash-lite')
          TextButton(onPressed: _busy ? null : () => setState(() {
            _model.text = 'gemini-3.1-flash-lite';
            _reset();
          }), child: const Text('Use Gemini 3.1 Flash Lite')),
        if (_provider != null) Text('Direct API · ${Uri.parse(_provider!.endpoint).host}'),
        const Text('Use restricted personal keys only. Saved encrypted on this phone. '
          'A test sends a short greeting request. Failed tests keep the active key unchanged.'),
        if (_provider == PersonalAiProvider.gemini)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Nimmy natural voice'),
            subtitle: const Text('Send Gemini replies to Google for expressive spoken audio. Test & activate also generates a short audio sample. Additional charges may apply.'),
            value: _naturalVoice,
            onChanged: _busy ? null : (value) => setState(() {
              _naturalVoice = value;
              _reset();
            }),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Remember follow-up questions'),
          subtitle: const Text('Resend up to 4 recent chat exchanges to this provider. '
              'Cleared on interruption, profile change or leaving the app. Uses extra tokens.'),
          value: _shareContext,
          onChanged: _busy ? null : (value) => setState(() {
            _shareContext = value;
            _reset();
          }),
        ),
        ExpansionTile(title: const Text('Response preferences'), tilePadding: EdgeInsets.zero,
          children: [
            TextField(controller: _preferences, enabled: !_busy, maxLength: 1200, maxLines: 3,
              onChanged: (_) => setState(_reset),
              decoration: const InputDecoration(hintText: 'Example: reply in Hinglish')),
            CheckboxListTile(title: const Text('Share preferences with this provider during chat'),
              value: _share, onChanged: _busy ? null : (v) => setState(() { _share = v!; _reset(); })),
          ]),
        CheckboxListTile(contentPadding: EdgeInsets.zero,
          title: const Text('Allow this provider to receive the test and chat requests. Usage may cost money.'),
          value: _consent, onChanged: _busy || _provider == null ? null :
            (v) => setState(() => _consent = v!)),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (_busy) const LinearProgressIndicator(),
        if (_slot != 0) TextButton(onPressed: _busy ? null : () => _connect(remove: true),
          child: const Text('Remove saved connection')),
      ]),
    )),
    actions: [
      TextButton(onPressed: _busy ? null : () => Navigator.pop(context, _verified),
        child: const Text('Close')),
      FilledButton(onPressed: _busy || !_consent || _provider == null ? null : () => _connect(),
        child: const Text('Test & activate')),
    ],
  );
}
