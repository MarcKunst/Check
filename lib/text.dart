/// Lezen van wat je typt, plakt of uit een recept haalt: "500 g kipfilet", "2x melk", "[x] brood".
library;

const _accents = 'áàäâãåéèëêíìïîóòöôõúùüûçñ';
const _letters = 'aaaaaaeeeeiiiiooooouuuucn';

/// Kleine letters zonder accenten, voor zoeken en vergelijken.
String plain(String s) {
  final out = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = _accents.indexOf(c);
    out.write(i < 0 ? c : _letters[i]);
  }
  return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Zo zijn tomaat en tomaten, en appel en appels, hetzelfde product.
String stem(String s) => plain(s).split(' ').map((w) {
      w = w.replaceAll("'", '');
      while (w.length > 4 && w.endsWith('en')) {
        w = w.substring(0, w.length - 2);
      }
      if (w == 'uien') w = 'ui';
      if (w == 'eier') w = 'ei';
      if (w.length > 3 && w.endsWith('s')) w = w.substring(0, w.length - 1);
      return w.replaceAllMapped(RegExp(r'([a-z])\1'), (m) => m[1]!);
    }).join(' ');

String capital(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Eén regel, uit elkaar gehaald.
class Entry {
  Entry(this.name, {this.qty = '', this.emoji, this.done});
  final String name;
  final String qty;
  final String? emoji;

  /// Bij een geplakte lijst met vakjes: of het vakje was afgevinkt.
  final bool? done;
}

/// Eenheden die zonder getal ook een hoeveelheid zijn: "pak melk", "snufje zout".
const _containers = 'pak(?:ken|jes|je)?|blik(?:ken|jes|je)?|pot(?:ten|jes|je)?|'
    'fles(?:sen|jes|je)?|zak(?:ken|jes|je)?|bos(?:sen|jes|je)?|doosjes|doosje|doos|dozen|'
    'bakjes|bakje|rol(?:len)?|krop(?:pen)?|tros(?:sen)?|netje|reep|repen|tube|'
    'snuf(?:jes|je)?|scheut(?:jes|je)?|handvol|handjes|handje|mespunt(?:jes|je)?|'
    'takjes|takje|teentjes|teentje|sneetjes|sneetje|plakjes|plakje|krat(?:ten)?';
const _measures = 'gram|gr|g|kilogram|kilo|kg|milliliter|ml|cl|dl|liter|l|'
    'eetlepels|eetlepel|eetl|el|theelepels|theelepel|theel|tl|'
    'stuks|stuk|st|tenen|teen|plakken|plak|schijven|schijf|schijfjes|schijfje|'
    'blaadjes|blaadje|blokjes|blokje|stengels|stengel|stronk(?:en)?|struik(?:en)?|'
    'kopjes|kopje|kop|cups|cup|sachets|sachet|bollen|bol|cm|personen';
const _fraction = '½¼¾⅓⅔⅛';
const _number = '(?:\\d+\\s*[$_fraction]|\\d+\\s+\\d/\\d|\\d/\\d|\\d+(?:[.,]\\d+)?|[$_fraction])';

final _front = RegExp(
    '^((?:ca\\.?|circa|ongeveer|±)\\s+)?($_number(?:\\s*(?:-|–|à|of|tot)\\s*$_number)?)'
    '(?:\\s*(x)(?=\\s)|\\s*($_measures|$_containers)\\.?(?=\\s|\$))?\\s+(.+)\$',
    caseSensitive: false);
final _frontUnit =
    RegExp('^((?:een|halve|half)\\s+)?($_containers)\\s+(.+)\$', caseSensitive: false);
final _back = RegExp(
    '^(.*\\D)\\s+(?:x\\s?(\\d+)|(\\d+)\\s?x|($_number)\\s*($_measures|$_containers))\$',
    caseSensitive: false);

/// Woorden uit recepten die niets zeggen over wat je moet kopen.
final _noise = RegExp(
    r'\b(?:grote|groot|kleine|middelgrote|flinke|rijpe|biologische|traditionele|'
    r'fijngesneden|grofgesneden|gesnipperde?|fijngehakte|grofgehakte|'
    r'gewassen|naar smaak|naar wens|eventueel|optioneel)\b',
    caseSensitive: false);
final _noiseEnd = RegExp(
    r'\s+(?:om (?:in )?te|voor (?:de|het|erbij|in)|uit (?:een |de )?(?:pak|blik|pot|diepvries|zak)|in (?:blokjes|plakjes|stukjes|ringen|reepjes|dunne)|ter garnering)\b.*$',
    caseSensitive: false);

/// Leest één regel. Met [recipe] vallen ook bijzaken weg, zoals ", fijngesneden".
Entry? parseEntry(String line, {bool recipe = false}) {
  var s = line.replaceAll(RegExp(r'[\u00a0\s]+'), ' ').trim();
  bool? done;
  final box = RegExp(r'^(?:[-*•]\s*)?(?:\[( |x|X)?\]|([☐▢□])|([☑✓✔✅☒]))\s*').firstMatch(s);
  if (box != null) {
    done = (box[1]?.toLowerCase() == 'x') || box[3] != null;
    s = s.substring(box.end);
  }
  s = s.replaceFirst(RegExp(r'^[-*•–]\s+'), '').trim();
  if (s.isEmpty) return null;

  String? emoji;
  if (isEmoji(s)) {
    final end = _emojiEnd(s);
    emoji = s.substring(0, end);
    s = s.substring(end).trim();
  } else {
    // Ook achteraan, zoals in "Melk 🥛".
    final i = s.lastIndexOf(' ');
    if (i > 0 && isEmoji(s.substring(i + 1))) {
      emoji = s.substring(i + 1);
      s = s.substring(0, i).trim();
    }
  }

  if (recipe) {
    // Anders telt "klein blikje" niet als hoeveelheid.
    s = s.replaceFirst(
        RegExp(r'^kleine?\s+(?=blik|pot|bos|hand|scheut)', caseSensitive: false), '');
  }
  var qty = '';
  // 0.0 bier is geen hoeveelheid.
  final front = RegExp(r'^0[.,]0').hasMatch(s) ? null : _front.firstMatch(s);
  final unit = front == null ? _frontUnit.firstMatch(s) : null;
  final back = front == null && unit == null ? _back.firstMatch(s) : null;
  if (front != null) {
    final n = front[2]!.trim();
    qty = front[4] == null ? n : '$n ${shortUnit(front[4]!)}';
    s = front[5]!;
  } else if (unit != null) {
    qty = '${unit[1] ?? ''}${unit[2]}'.toLowerCase();
    s = unit[3]!;
  } else if (back != null) {
    qty = back[2] ?? back[3] ?? '${back[4]} ${shortUnit(back[5]!)}';
    s = back[1]!;
  }
  if (recipe) {
    s = s.replaceFirst(RegExp(r'^een\s+', caseSensitive: false), '');
    final whole = s;
    // Haakjes kunnen in elkaar zitten: "( (verse) a 250 gr )".
    for (var before = ''; before != s;) {
      before = s;
      s = s.replaceAll(RegExp(r'\([^()]*\)'), ' ');
    }
    s = s.replaceAll(RegExp(r'[()]'), ' ');
    s = s.split(RegExp(r',(?!\d)|;| \+ ')).first;
    s = s.replaceFirst(_noiseEnd, '').replaceAll(_noise, ' ');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s.isEmpty) s = whole;
  }
  s = s.replaceAll(RegExp(r'^[\s.:,-]+|[\s:,.-]+$'), '');
  if (s.isEmpty) return emoji == null ? null : Entry(emoji, qty: qty, emoji: emoji, done: done);
  if (s.length > 120) s = s.substring(0, 120);
  return Entry(capital(s), qty: qty, emoji: emoji, done: done);
}

List<Entry> parseLines(String text, {bool recipe = false}) => [
      for (final line in text.split(RegExp(r'[\r\n]+')))
        ?parseEntry(line, recipe: recipe)
    ];

bool isEmoji(String s) {
  if (s.isEmpty) return false;
  final r = s.runes.first;
  return r >= 0x1F000 || (r >= 0x2600 && r < 0x2800) || (r >= 0x2B00 && r < 0x2C00);
}

/// Einde van de emoji vooraan, met huidskleur, varianten en samengestelde emoji.
int _emojiEnd(String s) {
  var end = 0;
  var joined = false;
  for (final r in s.runes) {
    final part = r == 0x200D || r == 0xFE0F || (r >= 0x1F3FB && r <= 0x1F3FF);
    if (end > 0 && !part && !joined) break;
    joined = r == 0x200D;
    end += r > 0xFFFF ? 2 : 1;
  }
  return end;
}

const _short = {
  'gram': 'g', 'gr': 'g', 'kilogram': 'kg', 'kilo': 'kg', 'milliliter': 'ml', //
  'liter': 'l', 'eetlepels': 'el', 'eetlepel': 'el', 'eetl': 'el',
  'theelepels': 'tl', 'theelepel': 'tl', 'theel': 'tl', 'st': 'stuks',
};

String shortUnit(String unit) {
  final u = unit.toLowerCase();
  return _short[u] ?? u;
}

final _amount = RegExp('^($_number)\\s*(.*)\$');

double? _value(String s) {
  const f = {'½': .5, '¼': .25, '¾': .75, '⅓': 1 / 3, '⅔': 2 / 3, '⅛': .125};
  var total = 0.0;
  for (final part in s.replaceAllMapped(RegExp('[$_fraction]'), (m) => ' ${m[0]}').trim().split(RegExp(r'\s+'))) {
    if (f[part] case final v?) {
      total += v;
    } else if (part.contains('/')) {
      final p = part.split('/');
      final b = double.parse(p[1]);
      if (b == 0) return null;
      total += double.parse(p[0]) / b;
    } else {
      final v = double.tryParse(part.replaceAll(',', '.'));
      if (v == null) return null;
      total += v;
    }
  }
  return total;
}

String _show(double v) {
  final whole = v.floor();
  for (final (sign, f) in const [('½', .5), ('¼', .25), ('¾', .75), ('⅓', 1 / 3), ('⅔', 2 / 3)]) {
    if ((v - whole - f).abs() < .01) return whole == 0 ? sign : '$whole$sign';
  }
  if ((v - v.round()).abs() < .005) return '${v.round()}';
  return v.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '').replaceAll('.', ',');
}

/// Telt hoeveelheden op als dat kan: 200 g en 300 g wordt 500 g, en anders "1 blik + 200 g".
String addQty(String a, String b) {
  if (a.isEmpty) return b;
  if (b.isEmpty) return a;
  final x = _amount.firstMatch(a), y = _amount.firstMatch(b);
  if (x != null && y != null && x[2] == y[2]) {
    final v = _value(x[1]!), w = _value(y[1]!);
    if (v != null && w != null) {
      final sum = v + w;
      final big = const {'g': 'kg', 'ml': 'l'}[x[2]];
      return big != null && sum >= 1000
          ? '${_show(sum / 1000)} $big'
          : '${_show(sum)} ${x[2]}'.trim();
    }
  }
  final both = '$a + $b';
  return both.length > 60 ? both.substring(0, 60) : both;
}

/// De eerste link in een tekst.
Uri? findLink(String text) {
  final m = RegExp(r'(?:https?://|www\.)\S+', caseSensitive: false).firstMatch(text);
  if (m == null) return null;
  final raw = m[0]!.replaceFirst(RegExp(r'[)\].,>"]+$'), '');
  final uri = Uri.tryParse(raw.toLowerCase().startsWith('www.') ? 'https://$raw' : raw);
  return uri == null || uri.host.isEmpty ? null : uri;
}
