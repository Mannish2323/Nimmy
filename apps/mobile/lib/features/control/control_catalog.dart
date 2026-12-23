import 'package:flutter/material.dart';

enum ControlCapability { local, fullAiBackend, automations }

@immutable
class ControlEntry {
  const ControlEntry({
    required this.id,
    required this.label,
    required this.description,
    required this.route,
    required this.icon,
    this.aliases = const [],
    this.capability = ControlCapability.local,
  });

  final String id;
  final String label;
  final String description;
  final String route;
  final IconData icon;
  final List<String> aliases;
  final ControlCapability capability;

  bool matches(String query, String group) {
    final terms = query.toLowerCase().trim().split(RegExp(r'\s+'));
    final text = '$group $label $description ${aliases.join(' ')}'
        .toLowerCase();
    return terms.every(text.contains);
  }
}

@immutable
class ControlGroup {
  const ControlGroup({required this.label, required this.entries});

  final String label;
  final List<ControlEntry> entries;
}

/// Only implemented destinations belong here. Availability is evaluated by the
/// screen from the active owner's configured capabilities, never from a label.
const controlCatalog = <ControlGroup>[
  ControlGroup(
    label: 'AI & voice',
    entries: [
      ControlEntry(
        id: 'voice',
        label: 'Voice & chat',
        description: 'Type a message or use the microphone.',
        route: '/voice',
        icon: Icons.mic_none_rounded,
        aliases: ['ai', 'talk', 'speak', 'awaaz', 'awaz', 'baat', 'bolo'],
      ),
      ControlEntry(
        id: 'livekit',
        label: 'Live voice',
        description: 'LiveKit voice needs a full backend and server setup.',
        route: '/voice?transport=livekit',
        icon: Icons.graphic_eq_rounded,
        aliases: ['livekit', 'realtime', 'real time', 'audio'],
        capability: ControlCapability.fullAiBackend,
      ),
      ControlEntry(
        id: 'ai-connections',
        label: 'AI connections',
        description: 'Open Settings to manage personal AI connections.',
        route: '/settings',
        icon: Icons.psychology_outlined,
        aliases: [
          'provider',
          'model',
          'gemini',
          'claude',
          'openai',
          'connect',
          'api key',
        ],
      ),
      ControlEntry(
        id: 'recordings',
        label: 'Recordings',
        description: 'Record audio and manage saved recordings.',
        route: '/tools/recordings',
        icon: Icons.multitrack_audio_rounded,
        aliases: ['recorder', 'audio', 'record', 'awaaz'],
      ),
    ],
  ),
  ControlGroup(
    label: 'Planning',
    entries: [
      ControlEntry(
        id: 'tasks',
        label: 'Tasks',
        description: 'Add, organize and complete your work.',
        route: '/tasks?tab=tasks',
        icon: Icons.task_alt_rounded,
        aliases: ['todo', 'to do', 'kaam', 'kam', 'checklist'],
      ),
      ControlEntry(
        id: 'projects',
        label: 'Projects',
        description: 'Keep related work together.',
        route: '/tasks?tab=projects',
        icon: Icons.folder_outlined,
        aliases: ['project', 'pariyojana'],
      ),
      ControlEntry(
        id: 'goals',
        label: 'Goals',
        description: 'Set targets and track progress.',
        route: '/tasks?tab=goals',
        icon: Icons.flag_outlined,
        aliases: ['goal', 'target', 'lakshya', 'manzil'],
      ),
      ControlEntry(
        id: 'habits',
        label: 'Habits',
        description: 'Build routines with daily check-ins.',
        route: '/tasks?tab=habits',
        icon: Icons.repeat_rounded,
        aliases: ['habit', 'routine', 'aadat', 'adat', 'roz'],
      ),
      ControlEntry(
        id: 'missions',
        label: 'Missions',
        description: 'Turn an objective into a project and steps.',
        route: '/missions',
        icon: Icons.route_outlined,
        aliases: ['mission', 'plan', 'planning', 'steps'],
      ),
      ControlEntry(
        id: 'calendar',
        label: 'Calendar',
        description: 'See and manage scheduled events.',
        route: '/calendar',
        icon: Icons.calendar_month_outlined,
        aliases: ['schedule', 'event', 'meeting', 'tarikh', 'tareekh'],
      ),
      ControlEntry(
        id: 'reminders',
        label: 'Reminders',
        description: 'Set reminders and review upcoming alerts.',
        route: '/reminders',
        icon: Icons.notifications_none_rounded,
        aliases: ['reminder', 'alert', 'alarm', 'yaad dilao', 'yaad dilana'],
      ),
    ],
  ),
  ControlGroup(
    label: 'Knowledge',
    entries: [
      ControlEntry(
        id: 'memory',
        label: 'Memory',
        description: 'Save and find things you want Nimmy to remember.',
        route: '/memory',
        icon: Icons.auto_awesome_outlined,
        aliases: ['memories', 'remember', 'yaad', 'jankari', 'information'],
      ),
      ControlEntry(
        id: 'notes',
        label: 'Notes',
        description: 'Write and organize your notes.',
        route: '/notes',
        icon: Icons.note_alt_outlined,
        aliases: ['note', 'write', 'likho', 'likhna', 'notebook'],
      ),
    ],
  ),
  ControlGroup(
    label: 'Device & tools',
    entries: [
      ControlEntry(
        id: 'companion',
        label: 'Purple AI companion',
        description: 'View Nimmy in 3D and rotate or zoom the model.',
        route: '/companion',
        icon: Icons.view_in_ar_outlined,
        aliases: ['purple', '3d', 'model', 'mascot', 'avatar', 'companion'],
      ),
      ControlEntry(
        id: 'bubble-studio',
        label: 'Bubble Studio',
        description: 'Customize Nimmy’s look and movement.',
        route: '/bubble-studio',
        icon: Icons.bubble_chart_outlined,
        aliases: ['bubble', 'floating', 'appearance', 'companion', 'theme'],
      ),
      ControlEntry(
        id: 'permissions',
        label: 'Permissions',
        description: 'Review device access and Android settings.',
        route: '/permissions',
        icon: Icons.verified_user_outlined,
        aliases: ['permission', 'access', 'allow', 'ijazat', 'microphone'],
      ),
      ControlEntry(
        id: 'messages',
        label: 'Messages',
        description: 'Prepare an SMS draft; choose a recipient and send in your SMS app.',
        route: '/tools/messages',
        icon: Icons.chat_bubble_outline_rounded,
        aliases: ['message', 'sms', 'text', 'sandesh'],
      ),
      ControlEntry(
        id: 'launcher',
        label: 'App launcher',
        description: 'Open Calendar, Clock or Android Settings.',
        route: '/tools/launcher',
        icon: Icons.apps_rounded,
        aliases: ['apps', 'launch', 'open app', 'app kholo'],
      ),
    ],
  ),
  ControlGroup(
    label: 'Automation & activity',
    entries: [
      ControlEntry(
        id: 'automations',
        label: 'Automations',
        description: 'Manage automation rules through a full AI backend.',
        route: '/tools/automations',
        icon: Icons.bolt_outlined,
        aliases: ['automation', 'automatic', 'rule', 'workflow', 'apne aap'],
        capability: ControlCapability.automations,
      ),
      ControlEntry(
        id: 'analytics',
        label: 'Analytics',
        description: 'Review local activity and progress counts.',
        route: '/tools/analytics',
        icon: Icons.insights_rounded,
        aliases: ['stats', 'statistics', 'progress', 'report', 'hisab'],
      ),
      ControlEntry(
        id: 'audit',
        label: 'Activity log',
        description: 'Review recorded actions and their results.',
        route: '/audit',
        icon: Icons.history_rounded,
        aliases: ['audit', 'history', 'log', 'activity', 'kya hua'],
      ),
    ],
  ),
  ControlGroup(
    label: 'Account & settings',
    entries: [
      ControlEntry(
        id: 'account',
        label: 'Account',
        description: 'Open Settings for account and sign-in options.',
        route: '/settings',
        icon: Icons.person_outline_rounded,
        aliases: ['login', 'sign in', 'owner', 'profile', 'khata'],
      ),
      ControlEntry(
        id: 'developer-studio',
        label: 'Developer Studio',
        description: 'Customize frontend settings, configure AI providers and inspect backend status.',
        route: '/developer-studio',
        icon: Icons.code_rounded,
        aliases: ['developer', 'customize', 'personalization', 'name', 'frontend', 'backend', 'github'],
      ),
      ControlEntry(
        id: 'settings',
        label: 'Settings',
        description: 'Manage appearance, voice and app preferences.',
        route: '/settings',
        icon: Icons.settings_outlined,
        aliases: [
          'setting',
          'preferences',
          'language',
          'bhasha',
          'badlo',
          'wake',
          'wake word',
          'wake opt-in',
          'voice replies',
          'tts',
          'volume',
          'notifications',
          'battery',
          'lock',
          'overlay',
        ],
      ),
    ],
  ),
];

List<ControlGroup> searchControlCatalog(String query) => [
  for (final group in controlCatalog)
    if (group.entries.any((entry) => entry.matches(query, group.label)))
      ControlGroup(
        label: group.label,
        entries: [
          for (final entry in group.entries)
            if (entry.matches(query, group.label)) entry,
        ],
      ),
];
