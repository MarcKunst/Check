import 'package:flutter/services.dart';

import 'remote.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

class Welcome extends StatefulWidget {
  const Welcome({super.key});

  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  final _code = TextEditingController();
  bool _joining = false, _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(Store store) work) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work(StoreScope.read(context));
    } on NotAMember {
      _error = 'Deze code bestaat niet. Kijk hem nog eens na.';
    } catch (_) {
      _error = 'Dat lukt nu niet. Controleer je internet en probeer het opnieuw.';
    }
    if (mounted) setState(() => _busy = false);
  }

  void _join() {
    final code = readCode(_code.text);
    if (code == null) {
      setState(() => _error = 'Een code heeft 12 tekens, zoals ABCD-EFGH-JKLM.');
      return;
    }
    _run((store) => store.join(code));
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    final code = readCode(text);
    if (!mounted) return;
    setState(() {
      _error = code == null ? 'Er staat geen code op je klembord.' : null;
      if (code != null) _code.text = prettyCode(code);
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: Column(children: [
          Container(height: MediaQuery.paddingOf(context).top, color: shopColors[1]),
          Expanded(
            child: CustomPaint(
              painter: Gingham(shopColors[1], scheme.surface, size: 28),
              child: const SizedBox.expand(),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_joining ? 'Vul de code in' : 'Check', style: text.headlineLarge),
                  const SizedBox(height: 8),
                  Text(
                    _joining
                        ? 'De code staat op de andere telefoon, in het menu onder Samen delen.'
                        : 'Jullie boodschappenlijstjes, op allebei je telefoons hetzelfde.',
                    style: text.bodyLarge,
                  ),
                  const SizedBox(height: 20),
                  if (_joining) ...[
                    TextField(
                      controller: _code,
                      autofocus: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      textCapitalization: TextCapitalization.characters,
                      style: text.titleLarge,
                      decoration: InputDecoration(
                        hintText: 'ABCD-EFGH-JKLM',
                        suffixIcon: TextButton(onPressed: _paste, child: const Text('Plakken')),
                      ),
                      onSubmitted: (_) => _join(),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(_error!, style: text.bodyMedium?.copyWith(color: scheme.error)),
                    ),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : _joining
                            ? _join
                            : () => _run((store) => store.create()),
                    child: Text(_busy
                        ? 'Even geduld…'
                        : _joining
                            ? 'Meedoen'
                            : 'Nieuwe lijstjes beginnen'),
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                              _joining = !_joining;
                              _error = null;
                            }),
                    child: Text(_joining ? 'Terug' : 'Ik heb een code gekregen'),
                  ),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
