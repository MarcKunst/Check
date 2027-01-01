// Haalt echte recepten op, om te zien of sites nog te lezen zijn: flutter test tool/sites_test.dart
import 'dart:io';

import 'package:check/recipe.dart';
import 'package:check/text.dart';
import 'package:flutter_test/flutter_test.dart';

const sites = [
  'https://www.ah.nl/allerhande/recept/R-R1201658/lasagne-al-ragu-bolognese',
  'https://www.leukerecepten.nl/recepten/lasagne-bolognese/',
  'https://www.leukerecepten.nl/recepten/regenboog-lasagne/',
];

void main() {
  setUpAll(() => HttpOverrides.global = null);
  for (final site in sites) {
    test(site, () async {
      try {
        final r = await fetchRecipe(Uri.parse(site));
        final names = [for (final l in r.lines) parseEntry(l, recipe: true)?.name];
        stdout.writeln('::notice title=recept::${r.title}: ${names.join(' | ')}');
        expect(names.length, greaterThan(3));
      } on RecipeError catch (e) {
        stdout.writeln('::notice title=recept::$site: ${e.message}');
        // Zulke sites leest de app via de pagina zelf, zie BrowserActivity.kt.
        if (!e.refused) rethrow;
      }
    }, timeout: const Timeout(Duration(seconds: 60)));
  }
}
