import 'package:flutter/services.dart';

import 'theme.dart';
import 'ui.dart';

enum UpdateState { idle, checking, none, ready, downloading, installing, failed }

/// Zoekt en installeert nieuwe versies. Het echte werk zit in Updater.kt.
class Updater extends ChangeNotifier {
  Updater() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') {
        progress = (call.arguments as int) / 100;
        _set(progress < 1 ? UpdateState.downloading : UpdateState.installing);
      } else if (call.method == 'failed') {
        _fail(call.arguments as String);
      }
    });
  }

  static const _channel = MethodChannel('check/update');

  UpdateState state = UpdateState.idle;
  String version = '';

  /// Naam van de nieuwe versie, zodra die er is.
  String? next;
  double progress = 0;
  String error = '';
  DateTime? _checkedAt;

  bool get busy =>
      state == UpdateState.checking ||
      state == UpdateState.downloading ||
      state == UpdateState.installing;

  void _set(UpdateState s) {
    state = s;
    notifyListeners();
  }

  void _fail(String why) {
    error = why;
    _set(UpdateState.failed);
  }

  Future<void> check() async {
    if (busy) return;
    _set(UpdateState.checking);
    try {
      version = await _channel.invokeMethod<String>('version') ?? '';
      next = await _channel.invokeMethod<String>('check');
      _checkedAt = DateTime.now();
      _set(next == null ? UpdateState.none : UpdateState.ready);
    } on PlatformException catch (e) {
      _fail(e.message ?? '');
    }
  }

  /// Bij het openen, hooguit eens per uur. Zonder internet merk je er niets van.
  Future<void> checkQuietly() async {
    final last = _checkedAt;
    if (last != null && DateTime.now().difference(last).inMinutes.abs() < 60) {
      return;
    }
    if (busy) return;
    await check();
    if (state == UpdateState.failed) _set(UpdateState.idle);
  }

  Future<void> install() async {
    if (busy) return;
    try {
      if (await _channel.invokeMethod<bool>('allowed') != true) return;
      progress = 0;
      _set(UpdateState.downloading);
      await _channel.invokeMethod<void>('install');
    } on PlatformException catch (e) {
      _fail(e.message ?? '');
    }
  }
}

final updater = Updater();

Future<void> showUpdate(BuildContext context) {
  if (updater.state != UpdateState.ready) updater.check();
  return showPanel<void>(context, (_) => const _UpdateSheet());
}

class _UpdateSheet extends StatelessWidget {
  const _UpdateSheet();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: updater,
        builder: (context, _) {
          final text = Theme.of(context).textTheme;
          final u = updater;
          final retryInstall = u.state == UpdateState.failed && u.next != null;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Bijwerken', style: text.titleLarge),
              const SizedBox(height: 8),
              Text(
                switch (u.state) {
                  UpdateState.idle || UpdateState.checking => 'Even zoeken…',
                  UpdateState.none => 'Je hebt de nieuwste versie.',
                  UpdateState.ready =>
                    'Versie ${u.next} staat klaar. Check sluit even tijdens het bijwerken. Je lijstjes blijven staan.',
                  UpdateState.downloading =>
                    'Downloaden: ${(u.progress * 100).round()}%',
                  UpdateState.installing =>
                    'Installeren. Check sluit zo, open hem daarna opnieuw.',
                  UpdateState.failed => retryInstall
                      ? 'Bijwerken is niet gelukt. Je huidige versie blijft gewoon werken.'
                      : 'Zoeken lukt nu niet. Heb je internet?',
                },
                style: text.bodyMedium,
              ),
              if (u.state == UpdateState.failed && u.error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(u.error, style: text.bodySmall),
                ),
              if (u.state == UpdateState.downloading ||
                  u.state == UpdateState.installing)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: LinearProgressIndicator(
                    value: u.state == UpdateState.downloading
                        ? u.progress
                        : null,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(4),
                    color: Theme.of(context).colorScheme.primary,
                    backgroundColor:
                        Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: u.busy
                    ? null
                    : u.state == UpdateState.ready || retryInstall
                        ? u.install
                        : u.check,
                child: Text(u.state == UpdateState.ready || retryInstall
                    ? 'Nu bijwerken'
                    : 'Zoek naar update'),
              ),
              const SizedBox(height: 10),
              Text('Je hebt nu versie ${u.version}',
                  textAlign: TextAlign.center, style: text.bodySmall),
            ],
          );
        },
      );
}

/// Alleen zichtbaar als er een nieuwe versie is.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: updater,
        builder: (context, _) => updater.next == null
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: Row(children: [
                  Expanded(
                    child: Text('Er staat een nieuwe versie klaar',
                        style: Theme.of(context).textTheme.bodyMedium),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: () => showUpdate(context),
                    child: const Text('Bijwerken'),
                  ),
                ]),
              ),
      );
}
