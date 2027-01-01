import 'text.dart';

class Product {
  Product(this.name, this.emoji) : key = plain(name);
  final String name, emoji, key;
}

/// Bekende producten met hun emoji, uit assets/producten.txt.
class Products {
  Products(String source) {
    for (final line in source.split('\n')) {
      final p = line.trimRight().split('\t');
      if (line.startsWith('#') || p.length < 2) continue;
      if (!emoji.contains(p[0])) emoji.add(p[0]);
      for (final name in p[1].split(',')) {
        if (name.isEmpty) continue;
        all.add(Product(name, p[0]));
        _words.putIfAbsent(plain(name), () => p[0]);
      }
      if (p.length < 3) continue;
      for (final word in p[2].split(',')) {
        if (word.isNotEmpty) _words.putIfAbsent(plain(word), () => p[0]);
      }
    }
    for (final e in _words.entries) {
      _stems.putIfAbsent(stem(e.key), () => e.value);
    }
  }

  static const unknown = '🛒';

  final all = <Product>[];

  /// Alle gebruikte emoji, voor het rijtje Boodschappen in de kiezer.
  final emoji = <String>[];
  final _words = <String, String>{};
  final _stems = <String, String>{};

  /// De emoji die het beste past. Een Nederlands woord draait om het einde: appelsap is sap,
  /// en in "blik kokosmelk" gaat het om het laatste woord.
  String emojiFor(String name) {
    final key = plain(name);
    final exact = _words[key] ?? _stems[stem(name)];
    if (exact != null) return exact;
    final words = key.split(RegExp(r'[^a-z0-9.\-]+')).where((w) => w.isNotEmpty).toList();
    // Langere stukken eerst, en van achteren naar voren.
    for (var n = words.length - 1; n > 0; n--) {
      for (var i = words.length - n; i >= 0; i--) {
        final part = words.sublist(i, i + n).join(' ');
        final hit = _words[part] ?? _stems[stem(part)];
        if (hit != null) return hit;
      }
    }
    for (final end in [true, false]) {
      for (final w in words.reversed) {
        final hit = _inside(w, end: end) ?? _inside(stem(w), end: end, stems: true);
        if (hit != null) return hit;
      }
    }
    return unknown;
  }

  String? _inside(String word, {required bool end, bool stems = false}) {
    for (var n = word.length - 1; n >= (end ? 3 : 4); n--) {
      final part = end ? word.substring(word.length - n) : word.substring(0, n);
      final hit = (stems ? _stems : _words)[part];
      if (hit != null) return hit;
    }
    return null;
  }
}

/// Hoe goed past [name] bij wat je typt? Lager is beter, null past niet.
int? matchRank(String name, String query) {
  final key = plain(name);
  if (key == query) return 0;
  if (key.startsWith(query)) return 1;
  if (key.contains(' $query') || key.contains('-$query')) return 2;
  if (query.length > 2 && key.contains(query)) return 3;
  return null;
}

const _pantry = {
  'zout', 'zeezout', 'peper', 'en', 'of', 'zwarte', 'witte', 'versgemalen', 'vers', 'gemalen', //
  'snufje', 'water', 'warm', 'koud', 'kokend', 'lauw', 'lauwwarm', 'heet', 'olie', 'olijfolie', 'zonnebloemolie',
  'bakolie', 'milde', 'extra', 'vierge', 'grof', 'ovenschaal', 'x', 'cm',
};

/// Dingen die je bijna altijd al in huis hebt. Die staan bij een recept eerst uit.
bool inPantry(String name) => plain(name)
    .split(RegExp(r'[^a-z]+'))
    .where((w) => w.isNotEmpty)
    .every(_pantry.contains);
