import 'dart:async';
import 'dart:io';

import 'package:check/import.dart';
import 'package:check/main.dart';
import 'package:check/products.dart';
import 'package:check/recipe.dart';
import 'package:check/remote.dart';
import 'package:check/store.dart';
import 'package:check/text.dart';
import 'package:check/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Een server in het geheugen, die twee telefoons kunnen delen.
class Memory implements Remote {
  final _data = <String, Map<String, Map<String, dynamic>>>{};
  final _changed = StreamController<void>.broadcast(sync: true);

  @override
  Future<String> create() async {
    final code = newCode();
    _data['$code/shops'] = {};
    _data['$code/items'] = {};
    return code;
  }

  @override
  Future<void> join(String code) async {
    if (!_data.containsKey('$code/shops')) throw NotAMember();
  }

  @override
  Stream<Rows> watch(String home, String collection) async* {
    Rows now() => Rows({..._data['$home/$collection']!}, live: true);
    yield now();
    yield* _changed.stream.map((_) => now());
  }

  @override
  void write(String home, List<Change> changes) {
    for (final c in changes) {
      final rows = _data['$home/${c.collection}']!;
      c.data == null ? rows.remove(c.id) : rows[c.id] = {...c.data!};
    }
    _changed.add(null);
  }
}

final products = Products(File('assets/producten.txt').readAsStringSync());

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 10));

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    for (final name in ['check', 'check/update']) {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        return call.method == 'missingEmoji' ? <String>[] : null;
      });
    }
  });

  group('Lijstjes', () {
    late Memory server;
    late Store marc, sharon;

    setUp(() async {
      server = Memory();
      marc = Store(server, products);
      sharon = Store(server, products);
      await marc.create();
      await sharon.join(marc.home!);
      await settle();
    });

    test('Begint met Lidl en Dekamarkt', () {
      expect([for (final s in marc.shops) s.name], ['Lidl', 'Dekamarkt']);
    });

    test('Wat de een toevoegt of afvinkt, ziet de ander', () async {
      marc.add('lidl', Entry('Melk'));
      await settle();
      expect(sharon.open('lidl').single.emoji, '🥛');
      expect(sharon.open('dekamarkt'), isEmpty);
      sharon.toggle(sharon.open('lidl').single);
      await settle();
      expect(marc.open('lidl'), isEmpty);
      expect(marc.bought('lidl').single.name, 'Melk');
    });

    test('Afgevinkt blijft staan en komt als eerste suggestie terug', () async {
      marc.add('lidl', Entry('Melk speciaal'));
      await settle();
      marc.toggle(marc.open('lidl').single);
      await settle();
      final first = sharon.suggest('lidl', 'mel').first;
      expect(first.name, 'Melk speciaal');
      expect(sharon.add('lidl', Entry(first.name)), Added.again);
      await settle();
      expect(marc.open('lidl').single.uses, 2);
      expect(marc.bought('lidl'), isEmpty);
    });

    test('Niets komt dubbel op de lijst', () async {
      marc.add('lidl', Entry('Tomaten'));
      await settle();
      expect(sharon.add('lidl', Entry('tomaat', qty: '3')), Added.already);
      await settle();
      expect(marc.open('lidl').single.qty, '3');
    });

    test('Recept telt op en houdt de volgorde', () async {
      marc.add('lidl', Entry('Ui', qty: '1'));
      await settle();
      marc.addAll([('lidl', Entry('Gehakt')), ('lidl', Entry('Uien', qty: '2')), ('dekamarkt', Entry('Pasta'))],
          sum: true);
      await settle();
      expect([for (final i in marc.open('lidl')) '${i.name} ${i.qty}'.trim()], ['Gehakt', 'Ui 3']);
      expect(marc.open('dekamarkt').single.emoji, '🍝');
      expect(marc.usualShop('pasta')!.name, 'Dekamarkt');
    });

    test('Eigen emoji blijft bewaard, ook in een andere winkel', () async {
      marc.add('lidl', Entry('Melk'));
      await settle();
      marc.edit(marc.open('lidl').single, name: 'Melk', qty: '', emoji: '🐄', shop: 'lidl');
      await settle();
      expect(marc.emojiFor('melk'), '🐄');
      marc.edit(marc.open('lidl').single, name: 'Melk', qty: '', emoji: '🐄', shop: 'dekamarkt');
      await settle();
      expect(marc.open('lidl'), isEmpty);
      expect(marc.open('dekamarkt').single.emoji, '🐄');
    });

    test('Winkel verwijderen neemt de lijst mee', () async {
      marc.add('lidl', Entry('Melk'));
      await settle();
      marc.removeShop(marc.shops.first);
      await settle();
      expect(sharon.shops.single.name, 'Dekamarkt');
      expect(sharon.open('lidl'), isEmpty);
    });
  });

  group('Schermen', () {
    Future<Store> open(WidgetTester tester, {double scale = 1}) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final store = Store(Memory(), products);
      await tester.pumpWidget(CheckApp(store: store));
      await store.start();
      await tester.pumpAndSettle();
      return store;
    }

    testWidgets('Beginnen, typen, suggestie, afvinken', (tester) async {
      final store = await open(tester);
      await tester.tap(find.text('Nieuwe lijstjes beginnen'));
      await tester.pumpAndSettle();
      expect(find.text('Wat hebben jullie nodig?'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'kipf');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kipfilet').first);
      await tester.pumpAndSettle();
      expect(store.open('lidl').single.emoji, '🍗');

      await tester.tap(find.bySemanticsLabel('Afvinken: Kipfilet'));
      await tester.pump();
      expect(find.text('Al gehaald'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Al gehaald'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('Na het typen sta je nog bij dezelfde winkel', (tester) async {
      final store = await open(tester);
      await tester.tap(find.text('Nieuwe lijstjes beginnen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dekamarkt'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'brood');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Toevoegen'));
      await tester.pumpAndSettle();
      expect(store.open('dekamarkt').single.name, 'Brood');
      expect(find.bySemanticsLabel('Afvinken: Brood'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('Ook met grote letters past alles', (tester) async {
      final store = await open(tester, scale: 2);
      await tester.tap(find.text('Nieuwe lijstjes beginnen'));
      await tester.pumpAndSettle();
      store.add('lidl', Entry('Vegetarische kipstukjes met een hele lange naam', qty: '2 pakken'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'ka');
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('Recept ophalen en toevoegen', (tester) async {
      final store = await open(tester);
      await tester.tap(find.text('Nieuwe lijstjes beginnen'));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(TextField));
      unawaited(Navigator.push(
          context,
          MaterialPageRoute<String>(
              builder: (_) => ImportPage(
                    text: 'https://voorbeeld.nl/lasagne',
                    shop: 'lidl',
                    fetch: (_) async => Recipe('Lasagne', ['500 g gehakt', '1 ui, gesnipperd', 'zout']),
                  ))));
      await tester.pumpAndSettle();
      expect(find.text('Lasagne'), findsOneWidget);
      await tester.tap(find.text('2 producten toevoegen'));
      await tester.pumpAndSettle();
      expect([for (final i in store.open('lidl')) i.name], ['Gehakt', 'Ui']);
      await tester.pump(const Duration(seconds: 6));
    });
  });
}
