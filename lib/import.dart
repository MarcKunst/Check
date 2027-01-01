import 'package:flutter/services.dart';

import 'model.dart';
import 'products.dart';
import 'recipe.dart';
import 'store.dart';
import 'text.dart';
import 'theme.dart';
import 'ui.dart';

class _Line {
  _Line(this.entry, this.emoji, this.shop, this.on);
  final Entry entry;
  final String emoji;
  Shop shop;
  bool on;
}

/// Van een recept of een geplakte lijst naar boodschappen.
class ImportPage extends StatefulWidget {
  const ImportPage({super.key, this.text, this.shop, this.fetch = fetchRecipe});

  /// Een link of ingrediënten, als je die al hebt geplakt of gedeeld.
  final String? text;

  /// Het lijstje waar je vandaan komt.
  final String? shop;
  final Future<Recipe> Function(Uri) fetch;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  late final _text = TextEditingController(text: widget.text ?? '');
  String _title = '';
  String? _error;
  bool _loading = false;

  /// De pagina die niet te lezen was.
  Uri? _link;
  List<_Line>? _lines;

  @override
  void initState() {
    super.initState();
    if (_text.text.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _read());
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    final source = _text.text;
    final link = findLink(source);
    if (link == null) {
      // Met vakjes is het een boodschappenlijst, zonder vakjes waarschijnlijk een recept.
      final plainList = parseLines(source);
      final boxes = plainList.any((e) => e.done != null);
      _show(boxes ? plainList : parseLines(source, recipe: true), '');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final recipe = await widget.fetch(link);
      if (!mounted) return;
      _showRecipe(recipe);
    } on RecipeError catch (e) {
      if (e.refused && await _open(link)) return;
      if (!mounted) return;
      _text.clear();
      _link = link;
      setState(() => _error =
          '${e.message} Kopieer de ingrediënten van de pagina en plak ze hieronder, dan lukt het ook.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Opent de pagina in Check zelf. Zodra het recept er staat, sluit die vanzelf.
  Future<bool> _open(Uri link) async {
    final html = await Store.channel.invokeMethod<String>('browse', '${secure(link)}');
    final recipe = html == null ? null : parseRecipe(html);
    if (recipe == null || !mounted) return false;
    _showRecipe(recipe);
    return true;
  }

  void _showRecipe(Recipe recipe) =>
      _show([for (final l in recipe.lines) ?parseEntry(l, recipe: true)], recipe.title);

  void _show(List<Entry> entries, String title) {
    final store = StoreScope.read(context);
    if (store.shops.isEmpty) {
      setState(() => _error = 'Maak eerst een winkel aan.');
      return;
    }
    final here = store.shops.firstWhere((s) => s.id == widget.shop, orElse: () => store.shops.first);
    final boxes = entries.any((e) => e.done != null);
    setState(() {
      _title = title;
      _error = entries.isEmpty ? 'Hier staat geen product in.' : null;
      _lines = entries.isEmpty
          ? null
          : [
              for (final e in entries)
                _Line(
                  e,
                  e.emoji ?? store.emojiFor(e.name),
                  boxes ? here : store.usualShop(e.name) ?? here,
                  boxes ? e.done != true : !inPantry(e.name),
                )
            ];
    });
  }

  void _save() {
    final store = StoreScope.read(context);
    final picked = [for (final l in _lines!) if (l.on) l];
    store.addAll([
      for (final l in picked)
        (l.shop.id, Entry(l.entry.name, qty: l.entry.qty, emoji: l.entry.emoji)),
      // Wat in een geplakte lijst al was afgevinkt, kennen we voortaan als suggestie.
      for (final l in _lines!)
        if (!l.on && l.entry.done == true)
          (l.shop.id, Entry(l.entry.name, emoji: l.entry.emoji, done: true)),
    ], sum: true);
    Navigator.pop(
        context,
        picked.length == 1
            ? '${picked.first.entry.name} toegevoegd'
            : '${picked.length} producten toegevoegd');
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted || (data?.text ?? '').trim().isEmpty) return;
    _text.text = data!.text!;
    _read();
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    return Scaffold(
      appBar: AppBar(title: const Text('Recept of lijst')),
      body: SafeArea(
        child: _loading
            ? Padding(
                padding: const EdgeInsets.all(20),
                child: Text('Ingrediënten ophalen…', style: Theme.of(context).textTheme.bodyLarge),
              )
            : lines == null
                ? _ask()
                : _choose(lines),
      ),
    );
  }

  Widget _ask() {
    final text = Theme.of(context).textTheme;
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 20), children: [
      Text(_error ?? 'Plak de link van een recept, of een lijst met op elke regel één product.',
          style: text.bodyLarge),
      const SizedBox(height: 16),
      TextField(
        controller: _text,
        minLines: 3,
        maxLines: 10,
        keyboardType: TextInputType.multiline,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: 'Link of ingrediënten',
          alignLabelWithHint: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        ),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _text.text.trim().isEmpty ? _paste : _read,
        child: Text(_text.text.trim().isEmpty ? 'Plakken' : 'Verder'),
      ),
      if (_link case final link?)
        TextButton(onPressed: () => _open(link), child: const Text('Pagina bekijken')),
    ]);
  }

  Widget _choose(List<_Line> lines) {
    final store = StoreScope.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final count = lines.where((l) => l.on).length;
    final keeps = lines.any((l) => !l.on && l.entry.done == true);
    return Column(children: [
      Expanded(
        child: ListView(children: [
          if (_title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
              child: Text(_title, style: text.headlineSmall),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              keeps
                  ? 'Wat je uit laat staan, bewaren we bij Al gehaald.'
                  : 'Zet uit wat je al in huis hebt.',
              style: text.bodyMedium,
            ),
          ),
          for (final l in lines)
            Row(children: [
              Expanded(
                child: Semantics(
                  label: '${l.on ? 'Niet toevoegen' : 'Wel toevoegen'}: ${l.entry.name}',
                  button: true,
                  excludeSemantics: true,
                  onTap: () => setState(() => l.on = !l.on),
                  child: InkWell(
                    onTap: () => setState(() => l.on = !l.on),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
                      child: Row(children: [
                        Checkbox(value: l.on, onChanged: (_) => setState(() => l.on = !l.on)),
                        Opacity(
                          opacity: l.on ? 1 : .5,
                          child: Text(store.draw(l.emoji),
                              textScaler: TextScaler.noScaling,
                              style: const TextStyle(fontSize: 25, height: 1.2)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text.rich(TextSpan(children: [
                            TextSpan(
                                text: l.entry.name,
                                style: text.titleMedium?.copyWith(
                                    color: l.on ? scheme.onSurface : scheme.onSurfaceVariant)),
                            if (l.entry.qty.isNotEmpty)
                              TextSpan(text: '   ${l.entry.qty}', style: text.bodySmall),
                          ])),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
              if (l.on && store.shops.length > 1)
                PopupMenuButton<Shop>(
                  tooltip: '',
                  onSelected: (s) => setState(() => l.shop = s),
                  itemBuilder: (_) => [
                    for (final s in store.shops) PopupMenuItem(value: s, child: Text(s.name)),
                  ],
                  child: Semantics(
                    label: 'Winkel voor ${l.entry.name}: ${l.shop.name}',
                    excludeSemantics: true,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 10, 16, 10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: shopColor(l.shop.color),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(l.shop.name,
                            style: text.bodySmall
                                ?.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
                ),
            ]),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: count == 0 && !keeps ? null : _save,
            child: Text(count == 1 ? '1 product toevoegen' : '$count producten toevoegen'),
          ),
        ),
      ),
    ]);
  }
}
