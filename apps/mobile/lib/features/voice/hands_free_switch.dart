import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/wake_word.dart';
import '../../services/permissions/permission_service.dart';
import '../../services/voice/wake_word_service.dart';

class HandsFreeSwitch extends StatefulWidget {
  const HandsFreeSwitch({super.key});
  @override
  State<HandsFreeSwitch> createState() => _HandsFreeSwitchState();
}

class _HandsFreeSwitchState extends State<HandsFreeSwitch> {
  bool busy = false;
  String? problem;

  Future<void> change(WakeWordService wake, bool enable) async {
    if (busy) return;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      if (!enable) {
        final result = await wake.disable();
        if (!result.success || !result.audioReleased) {
          problem = 'Check the mic notification to confirm listening stopped.';
        }
        return;
      }
      final permissions = context.read<PermissionService>();
      final locale = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: const Color(0xff1c1b28),
        builder: (_) => const _Consent(),
      );
      if (!mounted || locale == null) return;
      await wake.requestHandsFree(permissions, locale);
    } catch (_) {
      problem =
          'Could not change listening. Check Android microphone settings.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wake = context.watch<WakeWordService?>();
    if (wake == null) return const SizedBox.shrink();
    final on = wake.handsFree;
    final ready = on && wake.status == WakeWordStatus.active;
    final accent = ready ? const Color(0xff78e5cb) : const Color(0xffc6b7fc);
    final lang = wake.speechLocale == 'hi-IN' ? 'हिंदी' : 'English';
    final status =
        problem ??
        wake.setupError ??
        (wake.status == WakeWordStatus.error ? wake.message : null) ??
        (busy || wake.settingUp
            ? 'Checking microphone…'
            : ready
            ? '$lang  ·  Listening even when locked'
            : wake.publicTurn
            ? 'Answering on this device'
            : on && wake.status == WakeWordStatus.starting
            ? 'Preparing offline speech…'
            : on
            ? 'Paused during voice activity'
            : wake.isEnabled && wake.optedIn
            ? 'App only  ·  Enable for lock screen'
            : 'Hands-free, even with the screen off');
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: accent.withValues(alpha: ready ? .36 : .14)),
        gradient: LinearGradient(
          colors: [accent.withValues(alpha: .10), const Color(0xff191822)],
        ),
      ),
      child: SwitchListTile(
        key: const Key('hands_free'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
        secondary: Icon(
          ready ? Icons.graphic_eq_rounded : Icons.hearing_rounded,
          color: accent,
        ),
        title: const Text(
          '“Hey Nimmy”',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            letterSpacing: -.35,
          ),
        ),
        subtitle: Semantics(
          liveRegion: true,
          child: Text(
            status,
            style: TextStyle(
              fontSize: 13,
              height: 1.35,
              color: ready ? accent : const Color(0xffbfbbd1),
            ),
          ),
        ),
        activeTrackColor: accent,
        activeThumbColor: const Color(0xff231937),
        value: on,
        onChanged: busy || wake.settingUp
            ? null
            : (value) => change(wake, value),
      ),
    );
  }
}

class _Consent extends StatefulWidget {
  const _Consent();
  @override
  State<_Consent> createState() => _ConsentState();
}

class _ConsentState extends State<_Consent> {
  String locale = 'hi-IN';
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.graphic_eq_rounded,
              size: 40,
              color: Color(0xff80e6cf),
            ),
            const SizedBox(height: 14),
            const Text(
              'Say “Hey Nimmy”',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w600,
                letterSpacing: -.8,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Nimmy keeps the mic on in the background and while locked. Wake detection runs on your phone and uses extra battery. Anyone nearby can trigger it.',
              style: TextStyle(height: 1.45),
            ),
            const SizedBox(height: 12),
            const Text(
              'With the screen off, wait for the beep, then ask a question. Replies play aloud using an installed offline voice. Personal data and actions stay locked.',
              style: TextStyle(height: 1.45),
            ),
            const SizedBox(height: 18),
            const Text(
              'Hands-free language',
              style: TextStyle(
                color: Color(0xffc9b7ff),
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'hi-IN', label: Text('हिंदी')),
                ButtonSegment(value: 'en-IN', label: Text('English (IN)')),
              ],
              selected: {locale},
              onSelectionChanged: (v) => setState(() => locale = v.single),
            ),
            const SizedBox(height: 18),
            const Text(
              'Turn off from the mic notification at any time. Start again here after a restart or if Android stops Nimmy.',
              style: TextStyle(
                height: 1.4,
                fontSize: 13,
                color: Color(0xffbebace),
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 54)),
                onPressed: () => Navigator.pop(context, locale),
                child: const Text('Enable hands-free'),
              ),
            ),
            Center(
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
