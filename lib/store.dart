import 'dart:async';

import 'package:flutter/services.dart';

import 'model.dart';
import 'products.dart';
import 'remote.dart';
import 'text.dart';
import 'ui.dart';

enum Added { fresh, again, already }

class Suggestion {
  Suggestion(this.name, this.emoji, {this.item, this.from});
  final String name, emoji;

  /// Staat al in deze lijst, afgevinkt of niet.
  final Item? item;

  /// Ken je van een andere winkel.
  final Shop? from;
}

class Store extends ChangeNotifier {
  Store(this.remote, this.products);

  static const channel = MethodChannel('check');

  final Remote remote;
  final Products products;

  /// Code van jullie huishouden. Null zolang je nog niets hebt gekozen.
  String? home;
  bool started = false;

  List<Shop> shops = [];
  Map<String, Item> _items = {};
  Rows? _shopRows, _itemRows;
  String? problem;
  final _subs = <StreamSubscription<Rows>>[];
  bool _rejoined = false;
  int _lastTime = 0;

  bool get loaded =>
      _shopRows != null && _itemRows != null && (shops.isNotEmpty || _shopRows!.live);
  bool get offline => loaded && !(_shopRows!.live && _itemRows!.live);
  bool get waiting => _itemRows?.pending ?? false;

  /// Emoji die deze telefoon nog niet kent, want oudere Androids missen de nieuwste.
  Set<String> _missing = {};
  static const _older = {'🫛': '🌱', '🫚': '🌿', '🫘': '🌱', '🫙': '🥫', '🍋‍🟩': '🍋'};

  /// De emoji zoals deze telefoon hem kan tekenen.
  String draw(String emoji) =>
      _missing.contains(emoji) ? _older[emoji] ?? Products.unknown : emoji;

  Future<void> start() async {
    _missing = {...await missingEmoji(products.emoji)};
    final saved = await channel.invokeMethod<String>('home');
    if (saved != null) _open(saved);
    started = true;
    notifyListeners();
  }

  void _open(String code) {
    home = code;
    for (final s in _subs) {
      s.cancel();
    }
    _subs
      ..clear()
      ..add(remote.watch(code, 'shops').listen((rows) {
        _shopRows = rows;
        shops = [for (final e in rows.docs.entries) Shop.from(e.key, e.value)]
          ..sort((a, b) => a.order != b.order ? a.order - b.order : a.id.compareTo(b.id));
        problem = null;
        notifyListeners();
      }, onError: _lost))
      ..add(remote.watch(code, 'items').listen((rows) {
        _itemRows = rows;
        _items = {for (final e in rows.docs.entries) e.key: Item.from(e.key, e.value)};
        notifyListeners();
      }, onError: _lost));
    notifyListeners();
  }

  Future<void> _lost(Object error) async {
    final code = home;
    if (code == null) return;
    if (error is NotAMember && !_rejoined) {
      _rejoined = true;
      try {
        await remote.join(code);
        if (home == code) _open(code);
        return;
      } on Exception {
        // Hieronder melden.
      }
    }
    problem = 'Je lijst is niet te openen. Controleer je internet en probeer het opnieuw.';
    notifyListeners();
  }

  void retry() {
    _rejoined = false;
    problem = null;
    _open(home!);
  }

  Future<void> create() async {
    final code = await remote.create().timeout(const Duration(seconds: 20));
    await _remember(code);
    remote.write(code, [
      for (final (i, name) in const ['Lidl', 'Dekamarkt'].indexed)
        Change('shops', name.toLowerCase(), Shop(id: '', name: name, color: i, order: i).toMap()),
    ]);
  }

  Future<void> join(String code) async {
    await remote.join(code).timeout(const Duration(seconds: 20));
    await _remember(code);
  }

  Future<void> _remember(String code) async {
    await channel.invokeMethod<void>('setHome', code);
    _open(code);
  }

  /// Altijd hoger dan de vorige, zodat de volgorde van een heel recept klopt.
  int _now() {
    final t = DateTime.now().millisecondsSinceEpoch;
    return _lastTime = t > _lastTime ? t : _lastTime + 1;
  }

  void _write(List<Change> changes) => remote.write(home!, changes);
  Change _put(Item item) => Change('items', item.id, item.toMap());

  // Producten

  Iterable<Item> _inShop(String shop) => _items.values.where((i) => i.shop == shop);

  /// Nieuwste bovenaan, tenzij jullie hebben gesleept.
  List<Item> open(String shop) =>
      _inShop(shop).where((i) => !i.done).toList()..sort((a, b) => b.at.compareTo(a.at));

  /// Laatst gehaald bovenaan.
  List<Item> bought(String shop) =>
      _inShop(shop).where((i) => i.done).toList()..sort((a, b) => b.at.compareTo(a.at));

  Item? find(String shop, String name) {
    final exact = _items[Item.idFor(shop, name)];
    if (exact != null) return exact;
    final key = stem(name);
    for (final i in _inShop(shop)) {
      if (stem(i.name) == key) return i;
    }
    return null;
  }

  /// De winkel waar je dit eerder haalde, als dat er maar één is.
  Shop? usualShop(String name) {
    final known = [for (final s in shops) if (find(s.id, name) != null) s];
    return known.length == 1 ? known.first : null;
  }

  String emojiFor(String name) {
    for (final s in shops) {
      if (find(s.id, name) case final i?) return i.emoji;
    }
    return products.emojiFor(name);
  }

  Added add(String shop, Entry entry) => addAll([(shop, entry)]).first;

  /// Zet producten op de lijst. Met [sum] worden hoeveelheden opgeteld bij wat er al staat.
  List<Added> addAll(List<(String, Entry)> entries, {bool sum = false}) {
    final next = <String, Item>{};
    final results = <Added>[];
    // Van achteren naar voren, want het nieuwste product komt bovenaan.
    for (final (shop, entry) in entries.reversed) {
      final known = find(shop, entry.name);
      final old = known == null
          ? next[Item.idFor(shop, entry.name)]
          : next[known.id] ?? known;
      final done = entry.done ?? false;
      if (old == null) {
        final id = Item.idFor(shop, entry.name);
        next[id] = Item(
          id: id,
          shop: shop,
          name: entry.name,
          emoji: entry.emoji ?? emojiFor(entry.name),
          qty: entry.qty,
          done: done,
          at: _now(),
        );
        results.add(Added.fresh);
        continue;
      }
      if (done) {
        results.add(Added.already);
        continue;
      }
      results.add(old.done ? Added.again : Added.already);
      final qty = old.done
          ? entry.qty
          : sum
              ? addQty(old.qty, entry.qty)
              : entry.qty.isEmpty
                  ? old.qty
                  : entry.qty;
      if (!old.done && qty == old.qty && entry.emoji == null) continue;
      next[old.id] = Item(
        id: old.id,
        shop: old.shop,
        name: old.name,
        emoji: entry.emoji ?? old.emoji,
        qty: qty,
        at: old.done ? _now() : old.at,
        uses: old.done ? old.uses + 1 : old.uses,
      );
    }
    if (next.isNotEmpty) _write([for (final i in next.values) _put(i)]);
    return results.reversed.toList();
  }

  void toggle(Item item) => _write([
        _put(Item(
          id: item.id,
          shop: item.shop,
          name: item.name,
          emoji: item.emoji,
          qty: item.qty,
          done: !item.done,
          at: _now(),
          uses: item.done ? item.uses + 1 : item.uses,
        ))
      ]);

  /// Een andere naam of winkel betekent een ander id, dus dan verhuist het product.
  void edit(Item old, {required String name, required String qty, required String emoji, required String shop}) {
    final id = Item.idFor(shop, name);
    _write([
      if (id != old.id) Change('items', old.id),
      _put(Item(
        id: id,
        shop: shop,
        name: name,
        emoji: emoji,
        qty: qty,
        done: old.done,
        at: old.at,
        uses: old.uses,
      )),
    ]);
  }

  /// Versleept een product binnen de lijst zoals die in beeld staat.
  void move(List<Item> shown, int from, int to) {
    final moved = shown[from];
    final order = [...shown]
      ..removeAt(from)
      ..insert(to, moved);
    // Net afgevinkt en nog even in beeld: die tellen niet mee.
    final open = [for (final i in order) if (_items[i.id] case final now? when !now.done) now];
    final i = open.indexWhere((o) => o.id == moved.id);
    if (i < 0 || from == to) return;
    final above = i > 0 ? open[i - 1].at : null;
    final below = i < open.length - 1 ? open[i + 1].at : null;
    final changed = <Item>[];
    if (above == null) {
      final now = _now();
      changed.add(open[i].movedTo(below != null && below >= now ? below + 1 : now));
    } else if (below == null) {
      changed.add(open[i].movedTo(above - 1000));
    } else if (above - below > 1) {
      changed.add(open[i].movedTo(below + (above - below) ~/ 2));
    } else {
      // Geen ruimte ertussen, zoals bij een recept: alles opnieuw verdelen.
      final top = _now();
      changed.addAll([for (final (n, o) in open.indexed) o.movedTo(top - n * 1000)]);
    }
    // Meteen tonen, anders springt het product heel even terug.
    _items = {..._items, for (final c in changed) c.id: c};
    notifyListeners();
    _write([for (final c in changed) _put(c)]);
  }

  void remove(Item item) => _write([Change('items', item.id)]);
  void restore(Item item) => _write([_put(item)]);

  /// Eerst wat jullie al kennen, daarna bekende producten.
  List<Suggestion> suggest(String shop, String typed, {int limit = 5}) {
    final query = plain(typed);
    if (query.isEmpty) return [];
    final hits = <(int, int, int, Suggestion)>[];
    final seen = <String>{};
    void consider(int group, Iterable<Item> items, {Shop? from}) {
      for (final i in items) {
        final rank = matchRank(i.name, query);
        if (rank == null || !seen.add(stem(i.name))) continue;
        hits.add((rank, group, -i.uses, Suggestion(i.name, i.emoji, item: from == null ? i : null, from: from)));
      }
    }

    consider(0, _inShop(shop));
    for (final s in shops) {
      if (s.id != shop) consider(1, _inShop(s.id), from: s);
    }
    // Bij één letter zijn de bekende producten alleen maar ruis.
    if (query.length > 1) {
      for (final p in products.all) {
        final rank = matchRank(p.name, query);
        // Midden in een woord zoeken doen we alleen in jullie eigen producten.
        if (rank == null || rank == 3 || !seen.add(stem(p.name))) continue;
        hits.add((rank, 2, 0, Suggestion(p.name, p.emoji)));
      }
    }
    final order = {for (final (i, h) in hits.indexed) h.$4: i};
    hits.sort((a, b) {
      // Eigen producten die met de letters beginnen gaan voor alles uit de bekende lijst.
      final own = (a.$2 == 2 ? 1 : 0) - (b.$2 == 2 ? 1 : 0);
      if (own != 0) return own;
      if (a.$1 != b.$1) return a.$1 - b.$1;
      if (a.$2 != b.$2) return a.$2 - b.$2;
      if (a.$3 != b.$3) return a.$3 - b.$3;
      return order[a.$4]! - order[b.$4]!;
    });
    return [for (final h in hits.take(limit)) h.$4];
  }

  // Winkels

  void putShop({Shop? old, required String name, required int color}) {
    final order = shops.isEmpty ? 0 : shops.last.order + 1;
    final id = old?.id ?? _now().toRadixString(36);
    _write([
      Change('shops', id, Shop(id: id, name: name, color: color, order: old?.order ?? order).toMap())
    ]);
  }

  void removeShop(Shop shop) => _write([
        for (final i in _inShop(shop.id)) Change('items', i.id),
        Change('shops', shop.id),
      ]);

  Future<List<String>> missingEmoji(List<String> all) async =>
      await channel.invokeListMethod<String>('missingEmoji', all) ?? [];
  Future<void> share(String text) => channel.invokeMethod<void>('share', text);

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

class StoreScope extends InheritedNotifier<Store> {
  const StoreScope({super.key, required Store store, required super.child})
      : super(notifier: store);

  static Store of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;

  /// Zonder mee te veranderen, voor in een tik of een paneel.
  static Store read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<StoreScope>()!.notifier!;
}
