import 'text.dart';

class Shop {
  Shop({required this.id, required this.name, required this.color, required this.order});
  final String id, name;
  final int color, order;

  factory Shop.from(String id, Map<String, dynamic> m) => Shop(
        id: id,
        name: m['name'] as String? ?? '',
        color: (m['color'] as num? ?? 0).toInt(),
        order: (m['order'] as num? ?? 0).toInt(),
      );

  Map<String, Object?> toMap() => {'name': name, 'color': color, 'order': order};
}

class Item {
  Item({
    required this.id,
    required this.shop,
    required this.name,
    required this.emoji,
    this.qty = '',
    this.done = false,
    required this.at,
    this.uses = 1,
  });
  final String id, shop, name, emoji, qty;
  final bool done;

  /// Wanneer het op de lijst kwam, of wanneer het is afgevinkt. Hoger staat verder naar boven.
  /// Wie een product versleept, geeft het een tijd die past bij zijn nieuwe plek.
  final int at;

  /// Hoe vaak het op de lijst is gezet. Wat je vaak koopt, staat bovenaan de suggesties.
  final int uses;

  /// Hetzelfde product in dezelfde winkel heeft altijd hetzelfde id. Voegen jullie het tegelijk
  /// toe, ook zonder bereik, dan komt het dus maar één keer op de lijst.
  static String idFor(String shop, String name) =>
      '$shop-${Uri.encodeComponent(plain(name))}';

  factory Item.from(String id, Map<String, dynamic> m) => Item(
        id: id,
        shop: m['shop'] as String? ?? '',
        name: m['name'] as String? ?? '',
        emoji: m['emoji'] as String? ?? '🛒',
        qty: m['qty'] as String? ?? '',
        done: m['done'] as bool? ?? false,
        at: (m['at'] as num? ?? 0).toInt(),
        uses: (m['uses'] as num? ?? 1).toInt(),
      );

  Item movedTo(int at) => Item(
        id: id,
        shop: shop,
        name: name,
        emoji: emoji,
        qty: qty,
        done: done,
        at: at,
        uses: uses,
      );

  Map<String, Object?> toMap() => {
        'shop': shop,
        'name': name,
        'emoji': emoji,
        'qty': qty,
        'done': done,
        'at': at,
        'uses': uses,
      };
}
