import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:notiflow/notiflow.dart';
import 'package:notiflow_example/src/demo_services.dart';

/// One screen, one section per scenario.
class DemoPage extends StatefulWidget {
  const DemoPage({super.key});

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  final Notiflow _kit = Notiflow.instance;
  final _topic = TextEditingController(text: 'news');
  final _subscriptions = <StreamSubscription<Object?>>[];
  NotificationPermission _permission = NotificationPermission.notDetermined;
  bool _routingReady = false;
  bool _discreet = true;
  List<Reminder> _reminders = const [];

  @override
  void initState() {
    super.initState();
    _permission = _kit.permission;
    _subscriptions.addAll([
      _kit.permissionChanges.listen((p) => setState(() => _permission = p)),
      _kit.foregroundMessages.listen(_onForeground),
      _kit.backgroundActions.listen(
        (tap) => addLog(
          'background button "${tap.actionId}" on ${tap.payload.type}',
        ),
      ),
    ]);
    unawaited(_loadReminders());
    // A pretend splash: the gate opens once the first screen can be
    // replaced. A tap that launched the app waits until then.
    unawaited(
      Future<void>.delayed(
        const Duration(seconds: 2),
        () => _setRoutingReady(ready: true),
      ),
    );
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _topic.dispose();
    super.dispose();
  }

  void _onForeground(ForegroundMessage message) {
    final payload = message.payload;
    if (message.mode == ForegroundMode.inApp) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('In-app: ${payload.title ?? payload.type}')),
      );
    } else {
      addLog('silent ${payload.type}: refresh data here');
    }
  }

  Future<void> _setRoutingReady({required bool ready}) async {
    await _kit.setRoutingReady(ready: ready);
    if (mounted) setState(() => _routingReady = ready);
  }

  Future<void> _loadReminders() async {
    final list = await _kit.reminders.scheduled();
    if (mounted) setState(() => _reminders = list);
  }

  Future<void> _schedule(Reminder reminder) async {
    final result = await _kit.reminders.schedule(reminder);
    addLog('reminder ${reminder.id}: ${result.name}');
    await _loadReminders();
  }

  @override
  Widget build(BuildContext context) {
    final id = _kit.installationId;
    return Scaffold(
      appBar: AppBar(title: const Text('notiflow')),
      body: ListView(
        children: [
          const _Header('Permission'),
          ListTile(
            title: Text('Status: ${_permission.name}'),
            subtitle: const Text(
              'Ask at a moment that explains why, never at launch.',
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: () => unawaited(_kit.requestPermission()),
                child: const Text('Ask'),
              ),
              if (_permission == NotificationPermission.permanentlyDenied)
                OutlinedButton(
                  onPressed: () => unawaited(_kit.openSystemSettings()),
                  child: const Text('Open settings'),
                ),
            ],
          ),
          const _Header('This device'),
          ListTile(
            title: const Text('Firebase Installation ID'),
            subtitle: Text(id ?? 'not registered yet (needs permission)'),
            trailing: id == null
                ? null
                : IconButton(
                    icon: const Icon(Icons.copy),
                    tooltip: 'Copy',
                    onPressed: () =>
                        unawaited(Clipboard.setData(ClipboardData(text: id))),
                  ),
          ),
          const ListTile(
            title: Text('Foreground modes'),
            subtitle: Text(
              'Send a push to the id above with data type = demo.show '
              '(system notification), demo.inapp (snack bar) or '
              'demo.silent (log only). See the README for the JSON.',
            ),
          ),
          const _Header('Chat'),
          ListTile(
            title: const Text('Conversations and replies'),
            subtitle: const Text(
              'Send data-only pushes with type = demo.chat, sender, '
              'conversation = demo and privacy = public: they stack in one '
              'notification with a Reply button. The reply is handled in '
              'the background (see the log).',
            ),
            trailing: TextButton(
              onPressed: () => unawaited(_kit.clearConversation('demo')),
              child: const Text('Mark read'),
            ),
          ),
          const _Header('Routing gate'),
          SwitchListTile(
            title: const Text('Routing ready'),
            subtitle: const Text(
              'Off = App Lock is covering the app: taps wait (latest wins).',
            ),
            value: _routingReady,
            onChanged: (value) => unawaited(_setRoutingReady(ready: value)),
          ),
          const _Header('Privacy'),
          SwitchListTile(
            title: const Text('Discreet mode'),
            subtitle: const Text(
              'Private messages show generic text; reminders are rescheduled.',
            ),
            value: _discreet,
            onChanged: (value) async {
              setState(() => _discreet = value);
              await _kit.updateDevice(discreet: value);
            },
          ),
          const _Header('Topics'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _topic,
              decoration: const InputDecoration(labelText: 'Topic'),
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: () => unawaited(_kit.subscribe(_topic.text)),
                child: const Text('Subscribe'),
              ),
              OutlinedButton(
                onPressed: () => unawaited(_kit.unsubscribe(_topic.text)),
                child: const Text('Unsubscribe'),
              ),
            ],
          ),
          const _Header('Reminders (inexact by default)'),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: () => unawaited(
                  _schedule(
                    Reminder.once(
                      id: 'in-a-minute',
                      title: 'One minute later',
                      body: 'Tap to open the details screen',
                      at: DateTime.now().add(const Duration(minutes: 1)),
                      type: 'demo.actions',
                      route: '/details',
                    ),
                  ),
                ),
                child: const Text('Once, in 1 min'),
              ),
              OutlinedButton(
                onPressed: () => unawaited(
                  _schedule(
                    Reminder.daily(
                      id: 'daily',
                      title: 'Daily check-in',
                      body: 'How was your day?',
                      hour: 21,
                      minute: 0,
                    ),
                  ),
                ),
                child: const Text('Daily 21:00'),
              ),
              OutlinedButton(
                onPressed: () => unawaited(
                  _schedule(
                    Reminder.weekly(
                      id: 'weekly',
                      title: 'Weekly review',
                      body: 'Plan the week',
                      weekday: DateTime.monday,
                      hour: 9,
                      minute: 0,
                      privacy: PrivacyLevel.public,
                    ),
                  ),
                ),
                child: const Text('Monday 9:00'),
              ),
            ],
          ),
          for (final reminder in _reminders)
            ListTile(
              title: Text(reminder.title),
              subtitle: Text(
                '${reminder.repeat.name} '
                '${reminder.hour.toString().padLeft(2, '0')}:'
                '${reminder.minute.toString().padLeft(2, '0')}',
              ),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Cancel',
                onPressed: () async {
                  await _kit.reminders.cancel(reminder.id);
                  await _loadReminders();
                },
              ),
            ),
          const _Header('Log'),
          ValueListenableBuilder<List<String>>(
            valueListenable: demoLog,
            builder: (context, lines, _) => Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText(lines.join('\n')),
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}
