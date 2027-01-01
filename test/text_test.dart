import 'dart:io';

import 'package:check/products.dart';
import 'package:check/recipe.dart';
import 'package:check/remote.dart';
import 'package:check/text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Regels lezen', () {
    void reads(String line, String name, [String qty = '', bool recipe = false]) {
      test(line, () {
        final e = parseEntry(line, recipe: recipe)!;
        expect((e.name, e.qty), (name, qty));
      });
    }

    reads('melk', 'Melk');
    reads('2 pakken melk', 'Melk', '2 pakken');
    reads('2x melk', 'Melk', '2');
    reads('melk 2x', 'Melk', '2');
    reads('melk x3', 'Melk', '3');
    reads('500g kipfilet', 'Kipfilet', '500 g');
    reads('kipfilet 500 gram', 'Kipfilet', '500 g');
    reads('1,5 l cola', 'Cola', '1,5 l');
    reads('pak koffie', 'Koffie', 'pak');
    reads('7up', '7up');
    reads('omega 3', 'Omega 3');
    reads('0.0 bier', '0.0 bier');
    reads('- kaas', 'Kaas');
    reads('1 ui, gesnipperd', 'Ui', '1', true);
    reads('2 el olijfolie', 'Olijfolie', '2 el', true);
    reads('½ tl zout', 'Zout', '½ tl', true);
    reads('1 1/2 dl melk', 'Melk', '1 1/2 dl', true);
    reads('1 blik tomatenblokjes (400 g)', 'Tomatenblokjes', '1 blik', true);
    reads('400 g (1 blik) kikkererwten', 'Kikkererwten', '400 g', true);
    reads('2-3 tenen knoflook, fijngehakt', 'Knoflook', '2-3 tenen', true);
    reads('1 grote rode ui', 'Rode ui', '1', true);
    reads('snufje nootmuskaat', 'Nootmuskaat', 'snufje', true);
    reads('olijfolie om in te bakken', 'Olijfolie', '', true);
    reads('300 gram gehakt', 'Gehakt', '300 g', true);
    reads('1 pak lasagnevellen ( (verse) a 250 gr )', 'Lasagnevellen', '1 pak', true);
    reads('400 gr tomatenblokjes uit pak of blik', 'Tomatenblokjes', '400 g', true);
    reads('1/2 theel paprikapoeder', 'Paprikapoeder', '1/2 tl', true);
    reads('2 bollen mozzarella', 'Mozzarella', '2 bollen', true);
    reads('olie + om in te vetten', 'Olie', '', true);
    reads('100 gr parmezaanse kaas, geraspt', 'Parmezaanse kaas', '100 g', true);
    reads('klein blikje tomatenpuree', 'Tomatenpuree', 'blikje', true);
    reads('een handje basilicum', 'Basilicum', 'een handje', true);

    test('Emoji vooraan en achteraan', () {
      expect(parseEntry('🥛 melk')!.emoji, '🥛');
      expect(parseEntry('Melk 🥛')!.name, 'Melk');
      expect(parseEntry('👨‍👩‍👧 iets')!.name, 'Iets');
    });

    test('Lijst met vakjes, zoals uit Google Keep', () {
      final list = parseLines('[ ] Melk\n[x] Brood\n\n☐ Kaas\n☑ Eieren');
      expect([for (final e in list) (e.name, e.done)],
          [('Melk', false), ('Brood', true), ('Kaas', false), ('Eieren', true)]);
    });

    test('Link uit een gedeeld bericht', () {
      expect(findLink('Kijk: https://www.ah.nl/allerhande/recept/R-1/lasagne.')!.host, 'www.ah.nl');
      expect(findLink('www.a.nl/x')!.scheme, 'https');
      expect(findLink('gewoon melk'), null);
    });
  });

  test('Enkelvoud en meervoud zijn hetzelfde', () {
    for (final (a, b) in [
      ('Tomaat', 'tomaten'), ('Appel', 'appels'), ('ui', 'Uien'), ('citroen', 'citroenen'), //
      ('banaan', 'bananen'), ('ei', 'eieren'), ('Rode ui', 'rode uien'),
    ]) {
      expect(stem(a), stem(b), reason: '$a en $b');
    }
    expect(stem('kaas') == stem('kaars'), false);
  });

  test('Hoeveelheden optellen', () {
    expect(addQty('200 g', '300 g'), '500 g');
    expect(addQty('500 g', '500 g'), '1 kg');
    expect(addQty('850 g', '500 g'), '1,35 kg');
    expect(addQty('1', '2'), '3');
    expect(addQty('½ dl', '1 dl'), '1½ dl');
    expect(addQty('1 blik', '200 g'), '1 blik + 200 g');
    expect(addQty('', '200 g'), '200 g');
  });

  test('Koppelcode', () {
    final code = newCode();
    expect(code.length, 12);
    expect(readCode(prettyCode(code)), code);
    expect(readCode(prettyCode(code).toLowerCase()), code);
    expect(readCode('Doe mee met onze lijstjes: ${prettyCode(code)}'), code);
    expect(readCode('ABCD'), null);
  });

  group('Emoji', () {
    final products = Products(File('assets/producten.txt').readAsStringSync());
    const expected = {
      'Halfvolle melk': '🥛', 'Biologische halfvolle melk': '🥛', 'Kokosmelk': '🥥', //
      'Pindakaas': '🥜', 'Jong belegen kaas': '🧀', 'Kipfilet': '🍗', 'Appelsap': '🧃',
      'Tomatensoep': '🍲', 'Tomaat': '🍅', 'Rode ui': '🧅', 'Prei': '🥬', 'Slagroom': '🥛',
      'Wc-papier': '🧻', 'Toiletpapier': '🧻', 'Luiers maat 5': '👶', 'Radijs': '🥬',
      'Spaghetti volkoren': '🍝', 'Kipdijfilet': '🍗', 'Boterhamworst': '🥓', 'Aardappelen': '🥔',
      'Eieren': '🥚', 'Runderbouillonblokje': '🧂', 'Speltbrood': '🍞', 'Kattenvoer': '🐱',
      'Zoete aardappel': '🍠', 'Vanillevla': '🥣', 'Xyzzy': '🛒',
    };
    for (final e in expected.entries) {
      test(e.key, () => expect(products.emojiFor(e.key), e.value));
    }
    test('Voorraadkast', () {
      expect(inPantry('Zout en peper'), true);
      expect(inPantry('Olijfolie'), true);
      expect(inPantry('Ovenschaal 26 x 20 cm'), true);
      expect(inPantry('Paprika'), false);
    });
  });

  group('Recepten', () {
    test('In een lijst met meer gegevens, en met codes in de tekst', () {
      final r = parseRecipe('''
<script type="application/ld+json">{kapot}</script>
<script type="application/ld+json">{"@graph":[{"@type":"WebPage"},{"@type":["Recipe","NewsArticle"],
"name":"Lasagne &amp; sla","recipeIngredient":["500 g gehakt","1 cr&egrave;me fra&icirc;che","2
 uien"]}]}</script>''')!;
      expect(r.title, 'Lasagne & sla');
      expect(r.lines.first, '500 g gehakt');
      expect(r.lines.length, 3);
    });
    test('Oudere opmaak in de pagina zelf', () {
      final r = parseRecipe('<title>Soep | Site</title><ul>'
          '<li itemprop="recipeIngredient"><b>2</b> <span>wortels</span></li>'
          '<li itemprop="recipeIngredient">1 ui</li></ul>')!;
      expect(r.title, 'Soep');
      expect(r.lines, ['2 wortels', '1 ui']);
    });
    test('Geen recept', () => expect(parseRecipe('<html><p>Hoi</p></html>'), null));
  });
}
