import 'dart:async';

import 'package:flutter/services.dart';

import 'import.dart';
import 'model.dart';
import 'panels.dart';
import 'store.dart';
import 'text.dart';
import 'theme.dart';
import 'ui.dart';
import 'update.dart';

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  final _pages = PageController();
  final _input = TextEditingController();
  final _focus = FocusNode();
  int _page = 0;

  /// Net aangetikt. Die blijven heel even op hun plek staan, zodat je ziet wat je deed.
  /// Met de tijd van voor de tik, want die bepaalt de plek.
  final _settling = <String, (Timer, int)>{};

  /// Vlak na het openen komt de lijst altijd eerst uit het geheugen. Dat is nog geen storing.
  bool _justStarted = true;
  late final Timer _started;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _input.addListener(() => setState(() {}));
    updater.checkQuietly();
    _started = Timer(const Duration(seconds: 5), () => setState(() => _justStarted = false));
    // Gedeeld vanuit een andere app, zoals een recept uit Chrome.
    Store.channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') _takeShared();
    });
    _takeShared();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Store.channel.setMethodCallHandler(null);
    _started.cancel();
    for (final (timer, _) in _settling.values) {
      timer.cancel();
    }
    _pages.dispose();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) updater.checkQuietly();
  }

  Future<void> _takeShared() async {
    final text = await Store.channel.invokeMethod<String>('takeShared');
    if (text != null && text.trim().isNotEmpty && mounted) _import(text);
  }

  Shop? _shop(Store store) =>
      store.shops.isEmpty ? null : store.shops[_page.clamp(0, store.shops.length - 1)];

  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 3)));

  void _toggle(Store store, Item item) {
    HapticFeedback.selectionClick();
    if (_settling.remove(item.id) case (final timer, _)?) {
      // Meteen teruggetikt: dan staat hij al waar hij hoort.
      timer.cancel();
    } else {
      _settling[item.id] = (
        Timer(const Duration(milliseconds: 700), () {
          if (mounted) setState(() => _settling.remove(item.id));
        }),
        item.at,
      );
    }
    store.toggle(item);
  }

  void _add(Store store, Entry entry) {
    final shop = _shop(store);
    if (shop == null) return;
    final result = store.add(shop.id, entry);
    _input.clear();
    if (result == Added.already) {
      _say(entry.qty.isEmpty
          ? '${entry.name} staat er al op'
          : '${entry.name} staat er al op, nu met ${entry.qty}');
    }
  }

  void _submit(Store store) {
    final typed = _input.text;
    if (findLink(typed) != null) {
      _import(typed);
      return;
    }
    final entry = parseEntry(typed);
    if (entry != null) _add(store, entry);
  }

  Future<void> _import([String? text]) async {
    _input.clear();
    _focus.unfocus();
    final done = await Navigator.push(
      context,
      MaterialPageRoute<String>(
          builder: (_) => ImportPage(text: text, shop: _shop(StoreScope.read(context))?.id)),
    );
    if (done != null && mounted) _say(done);
  }

  void _goTo(int i) {
    _pages.animateToPage(i, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final shop = _shop(store);
    final color = shopColor(shop?.color ?? 0);
    final typing = _input.text.trim().isNotEmpty;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: !typing,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _input.clear();
        },
        child: Scaffold(
          body: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: color),
            duration: const Duration(milliseconds: 260),
            builder: (context, c, child) => Column(children: [
              _header(store, shop, c ?? color),
              Expanded(child: child!),
            ]),
            child: Column(children: [
              const UpdateBanner(),
              Expanded(
                child: store.problem != null
                    ? _Message(
                        title: 'Geen verbinding',
                        body: store.problem!,
                        button: 'Opnieuw proberen',
                        onTap: store.retry,
                      )
                    : !store.loaded
                        ? const _Message(title: 'Lijstjes ophalen…', body: '')
                        : shop == null
                            ? _Message(
                                title: 'Nog geen winkels',
                                body: 'Elke winkel krijgt zijn eigen lijstje.',
                                button: 'Winkel toevoegen',
                                onTap: () => editShop(context),
                              )
                            : Stack(children: [
                                // Blijft onder de suggesties bestaan, anders vergeet hij de winkel.
                                Offstage(
                                  offstage: typing,
                                  child: PageView.builder(
                                    controller: _pages,
                                    itemCount: store.shops.length,
                                    onPageChanged: (i) => setState(() => _page = i),
                                    itemBuilder: (_, i) => _list(store, store.shops[i]),
                                  ),
                                ),
                                if (typing) _suggestions(store, shop),
                              ]),
              ),
              if (shop != null && store.problem == null) _inputBar(store, shop),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _header(Store store, Shop? shop, Color color) {
    final scheme = Theme.of(context).colorScheme;
    return Column(children: [
      // Effen achter de klok en de batterij, want op een ruit zijn die niet te lezen.
      Container(height: MediaQuery.paddingOf(context).top, color: color),
      CustomPaint(
        painter: Gingham(color, scheme.surface),
        child: Padding(
          padding: const EdgeInsets.only(top: 22, left: 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (final (i, s) in store.shops.indexed)
                    _Tab(
                      shop: s,
                      count: store.open(s.id).length,
                      selected: s.id == shop?.id,
                      onTap: () => _goTo(i),
                      onLongPress: () => editShop(context, s),
                    ),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 10, 10),
              child: Material(
                color: scheme.surface,
                shape: const CircleBorder(),
                child: _menu(store, shop),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _menu(Store store, Shop? shop) => PopupMenuButton<VoidCallback>(
        tooltip: 'Meer',
        onSelected: (run) => run(),
        itemBuilder: (_) => [
          PopupMenuItem(value: () => showInvite(context), child: const Text('Samen delen')),
          PopupMenuItem(value: _import, child: const Text('Recept of lijst toevoegen')),
          if (shop != null)
            PopupMenuItem(
                value: () => editShop(context, shop), child: Text('${shop.name} wijzigen')),
          PopupMenuItem(value: () => editShop(context), child: const Text('Winkel toevoegen')),
          PopupMenuItem(value: () => showUpdate(context), child: const Text('Bijwerken')),
        ],
      );

  Widget _list(Store store, Shop shop) {
    final text = Theme.of(context).textTheme;
    bool settling(Item i) => _settling.containsKey(i.id);
    int at(Item i) => _settling[i.id]?.$2 ?? i.at;
    final all = [...store.open(shop.id), ...store.bought(shop.id)]
      ..sort((a, b) => at(b).compareTo(at(a)));
    final open = [for (final i in all) if (i.done == settling(i)) i];
    final bought = [for (final i in all) if (i.done != settling(i)) i];
    Widget row(Item i) => _Row(
          key: ValueKey(i.id),
          item: i,
          emoji: store.draw(i.emoji),
          color: shopColor(shop.color),
          onTap: () => _toggle(store, i),
          onEdit: () => editItem(context, i),
        );
    return CustomScrollView(key: PageStorageKey(shop.id), slivers: [
      if (store.offline && !_justStarted)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Text(
              store.waiting
                  ? 'Geen internet. Je wijzigingen worden later gedeeld.'
                  : 'Geen internet. Dit is de lijst zoals je hem het laatst zag.',
              style: text.bodySmall,
            ),
          ),
        ),
      if (open.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(bought.isEmpty ? 'Wat hebben jullie nodig?' : 'Alles in huis',
                  style: text.headlineSmall),
              const SizedBox(height: 6),
              Text(
                bought.isEmpty
                    ? 'Typ hieronder een product, of plak de link van een recept.'
                    : 'Typ hieronder een product, of haal het vinkje weg bij iets dat je eerder haalde.',
                style: text.bodyMedium,
              ),
            ]),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.only(top: 6),
        sliver: SliverReorderableList(
          itemCount: open.length,
          onReorderStart: (_) => HapticFeedback.mediumImpact(),
          onReorderItem: (from, to) => store.move(open, from, to),
          proxyDecorator: (child, _, _) => Material(
            color: Theme.of(context).colorScheme.surfaceContainer,
            elevation: 6,
            borderRadius: BorderRadius.circular(14),
            child: child,
          ),
          itemBuilder: (_, i) => ReorderableDelayedDragStartListener(
            key: ValueKey(open[i].id),
            index: i,
            child: Material(type: MaterialType.transparency, child: row(open[i])),
          ),
        ),
      ),
      if (bought.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 4),
            child: Text('Al gehaald', style: text.titleLarge),
          ),
        ),
      SliverList.builder(itemCount: bought.length, itemBuilder: (_, i) => row(bought[i])),
      const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
    ]);
  }

  Widget _suggestions(Store store, Shop shop) {
    final typed = _input.text;
    if (findLink(typed) case final link?) {
      return ListView(padding: const EdgeInsets.only(top: 6), children: [
        _SuggestionRow(
          emoji: '📖',
          name: 'Ingrediënten ophalen',
          note: link.host.replaceFirst('www.', ''),
          onTap: () => _submit(store),
        ),
      ]);
    }
    final entry = parseEntry(typed);
    if (entry == null) return const SizedBox.shrink();
    final hits = store.suggest(shop.id, entry.name, limit: 7);
    final same = hits.any((h) => stem(h.name) == stem(entry.name));
    return ListView(
      padding: const EdgeInsets.only(top: 6),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
      children: [
        for (final h in hits)
          _SuggestionRow(
            emoji: store.draw(h.emoji),
            name: h.name,
            qty: entry.qty,
            note: h.item != null
                ? h.item!.done
                    ? 'Eerder gehaald'
                    : 'Staat er al op'
                : h.from != null
                    ? 'Van ${h.from!.name}'
                    : '',
            muted: h.item != null && !h.item!.done,
            onTap: () =>
                _add(store, Entry(h.name, qty: entry.qty, emoji: h.item == null ? h.emoji : null)),
          ),
        if (!same)
          _SuggestionRow(
            emoji: store.draw(entry.emoji ?? store.emojiFor(entry.name)),
            name: entry.name,
            qty: entry.qty,
            note: 'Toevoegen',
            onTap: () => _add(store, entry),
          ),
      ],
    );
  }

  Widget _inputBar(Store store, Shop shop) {
    final scheme = Theme.of(context).colorScheme;
    final filled = _input.text.trim().isNotEmpty;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 10, 8),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _input,
                focusNode: _focus,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                style: Theme.of(context).textTheme.bodyLarge,
                decoration: InputDecoration(
                  hintText: 'Toevoegen bij ${shop.name}',
                  border: InputBorder.none,
                ),
                // Het toetsenbord blijft open, zodat je door kunt typen.
                onEditingComplete: () => _submit(store),
              ),
            ),
            const SizedBox(width: 8),
            if (filled)
              IconButton.filled(
                tooltip: 'Toevoegen',
                style: IconButton.styleFrom(
                    backgroundColor: shopColor(shop.color), foregroundColor: Colors.white),
                onPressed: () => _submit(store),
                icon: const Icon(Icons.add_rounded),
              )
            else
              IconButton(
                tooltip: 'Recept toevoegen',
                onPressed: _import,
                icon: const Icon(Icons.menu_book_rounded),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Hangt als een label aan de ruit. Het gekozen label loopt over in de lijst.
class _Tab extends StatelessWidget {
  const _Tab({
    required this.shop,
    required this.count,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });
  final Shop shop;
  final int count;
  final bool selected;
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final color = selected ? scheme.onSurface : Colors.white;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Semantics(
        button: true,
        selected: selected,
        label: '${shop.name}, $count te halen',
        excludeSemantics: true,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Material(
          color: selected ? scheme.surface : shopColor(shop.color),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, selected ? 14 : 11, 16, selected ? 10 : 11),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(shop.name,
                    style: (selected ? text.headlineSmall : text.titleLarge)
                        ?.copyWith(color: color, fontSize: selected ? 24 : 18)),
                if (count > 0) ...[
                  const SizedBox(width: 8),
                  Text('$count',
                      style: text.titleMedium?.copyWith(color: color.withValues(alpha: .75))),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.item,
    required this.emoji,
    required this.color,
    required this.onTap,
    required this.onEdit,
  });
  final Item item;
  final String emoji;
  final Color color;
  final VoidCallback onTap, onEdit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final done = item.done;
    final ink = done ? scheme.onSurfaceVariant : scheme.onSurface;
    // Alleen het vinkje vinkt af, zodat je tijdens het scrollen of slepen niets per ongeluk aantikt.
    return Padding(
      padding: const EdgeInsets.only(left: 12, right: 10, top: 2, bottom: 2),
      child: Row(children: [
          Expanded(
            // Het vinkje leest de naam al voor.
            child: ExcludeSemantics(
              child: Row(children: [
                SizedBox(
                  width: 52,
                  height: 52,
                  child: Center(
                    child: Opacity(
                      opacity: done ? .5 : 1,
                      child: Text(emoji,
                          textScaler: TextScaler.noScaling,
                          style: const TextStyle(fontSize: 27, height: 1.2)),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(
                        text: item.name,
                        style: text.titleMedium?.copyWith(
                          color: ink,
                          fontWeight: done ? FontWeight.w400 : FontWeight.w600,
                          decoration: done ? TextDecoration.lineThrough : null,
                          decorationColor: ink,
                        ),
                      ),
                      if (item.qty.isNotEmpty)
                        TextSpan(
                            text: '   ${item.qty}',
                            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
          Semantics(
            button: true,
            label: 'Wijzigen: ${item.name}',
            excludeSemantics: true,
            onTap: onEdit,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onEdit,
              child: SizedBox.square(
                dimension: 48,
                child: Icon(Icons.edit_outlined,
                    size: 20, color: scheme.onSurfaceVariant.withValues(alpha: .8)),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: '${done ? 'Weer nodig' : 'Afvinken'}: ${item.name}'
                '${item.qty.isEmpty ? '' : ', ${item.qty}'}',
            excludeSemantics: true,
            onTap: onTap,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox.square(
                dimension: 48,
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: done ? color.withValues(alpha: .55) : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                          width: 2, color: done ? Colors.transparent : scheme.onSurfaceVariant),
                    ),
                    child: done
                        ? const Icon(Icons.check_rounded, size: 20, color: Colors.white)
                        : null,
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({
    required this.emoji,
    required this.name,
    required this.note,
    required this.onTap,
    this.qty = '',
    this.muted = false,
  });
  final String emoji, name, note, qty;
  final bool muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Row(children: [
          SizedBox(
            width: 52,
            height: 52,
            child: Center(
              child: Text(emoji,
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(fontSize: 27, height: 1.2)),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(qty.isEmpty ? name : '$name   $qty',
                style: text.titleMedium
                    ?.copyWith(color: muted ? scheme.onSurfaceVariant : scheme.onSurface)),
          ),
          const SizedBox(width: 10),
          Text(note, style: text.bodySmall),
          const SizedBox(width: 8),
        ]),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.title, required this.body, this.button, this.onTap});
  final String title, body;
  final String? button;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
      child: SizedBox(
        width: double.infinity,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: text.headlineSmall),
          const SizedBox(height: 6),
          Text(body, style: text.bodyMedium),
          if (button != null) ...[
            const SizedBox(height: 18),
            FilledButton(onPressed: onTap, child: Text(button!)),
          ],
        ]),
      ),
    );
  }
}
