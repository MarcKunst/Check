import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'config.dart';

class Recipe {
  Recipe(this.title, this.lines);
  final String title;
  final List<String> lines;
}

class RecipeError implements Exception {
  const RecipeError(this.message, {this.refused = false});
  final String message;

  /// De site geeft de pagina niet aan apps. In een gewone browser lukt het dan meestal wel.
  final bool refused;
}

/// Haalt de pagina rechtstreeks op vanaf je telefoon. Er zit geen server tussen.
Future<Recipe> fetchRecipe(Uri link) async {
  final String html;
  try {
    html = await _download(link).timeout(const Duration(seconds: 25));
  } on RecipeError {
    rethrow;
  } on Exception {
    throw const RecipeError('De pagina laadt niet. Klopt de link en heb je internet?');
  }
  final recipe = parseRecipe(html);
  if (recipe == null) {
    throw const RecipeError('Op deze pagina staan geen ingrediënten die Check kan lezen.');
  }
  return recipe;
}

/// Altijd versleuteld, behalve in de emulatortest.
Uri secure(Uri link) => emulator == '' ? link.replace(scheme: 'https') : link;

Future<String> _download(Uri link) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12)
    ..userAgent = 'Mozilla/5.0 (Linux; Android 15) Check/1.0 (boodschappenlijst)';
  try {
    final request = await client.getUrl(secure(link));
    request.headers
      ..set('accept', 'text/html,application/xhtml+xml')
      ..set('accept-language', 'nl,en;q=0.7');
    final response = await request.close();
    if (response.statusCode != 200) {
      throw RecipeError('Deze site laat Check de pagina niet ophalen (${response.statusCode}).',
          refused: true);
    }
    final bytes = <int>[];
    await for (final chunk in response) {
      bytes.addAll(chunk);
      if (bytes.length > 8 * 1024 * 1024) throw const RecipeError('Deze pagina is te groot.');
    }
    final charset = response.headers.contentType?.charset?.toLowerCase() ?? 'utf-8';
    return charset.contains('8859') || charset.contains('1252')
        ? latin1.decode(bytes)
        : utf8.decode(bytes, allowMalformed: true);
  } finally {
    client.close(force: true);
  }
}

/// Vrijwel elke receptensite zet het recept ook in een vast formaat (schema.org) in de pagina,
/// voor zoekmachines. Dat lezen we.
Recipe? parseRecipe(String html) {
  final scripts = RegExp(r'''<script[^>]*application/ld\+json[^>]*>(.*?)</script>''',
      caseSensitive: false, dotAll: true);
  for (final m in scripts.allMatches(html)) {
    final Object? json;
    try {
      // Sommige sites laten echte regeleindes in de tekst staan, en dat mag niet in JSON.
      json = jsonDecode(m[1]!.replaceAll(RegExp(r'[\x00-\x1f]'), ' ').trim());
    } on FormatException {
      continue;
    }
    final found = _findRecipe(json);
    if (found == null) continue;
    final lines = _lines(found['recipeIngredient'] ?? found['ingredients']);
    if (lines.isNotEmpty) return Recipe(_title(found['name'], html), lines);
  }
  final marked = RegExp(
      r'''<(\w+)[^>]*itemprop=["']?(?:recipeIngredient|ingredients)["']?[^>]*>(.*?)</\1>''',
      caseSensitive: false, dotAll: true);
  final lines = _lines([for (final m in marked.allMatches(html)) m[2]!]);
  return lines.isEmpty ? null : Recipe(_title(null, html), lines);
}

Map<String, dynamic>? _findRecipe(Object? json) {
  if (json is List) {
    for (final part in json) {
      if (_findRecipe(part) case final r?) return r;
    }
  } else if (json is Map<String, dynamic>) {
    final type = json['@type'];
    final isRecipe = type is List ? type.contains('Recipe') : type == 'Recipe';
    if (isRecipe && (json['recipeIngredient'] ?? json['ingredients']) != null) return json;
    for (final part in json.values) {
      if (part is Map || part is List) {
        if (_findRecipe(part) case final r?) return r;
      }
    }
  }
  return null;
}

List<String> _lines(Object? value) => [
      for (final v in value is List ? value : [value])
        if (v is String)
          for (final line in cleanHtml(v).split('\n'))
            if (line.trim().isNotEmpty) line.trim()
    ];

String _title(Object? name, String html) {
  if (name is String && name.trim().isNotEmpty) return cleanHtml(name).trim();
  final m = RegExp(r'<title[^>]*>(.*?)</title>', caseSensitive: false, dotAll: true).firstMatch(html);
  final title = m == null ? '' : cleanHtml(m[1]!).split(RegExp(r' [|–-] ')).first.trim();
  return title.isEmpty ? 'Recept' : title;
}

const _entities = {
  'amp': '&', 'quot': '"', 'apos': "'", 'lt': '<', 'gt': '>', 'nbsp': ' ', //
  'eacute': 'é', 'egrave': 'è', 'euml': 'ë', 'ecirc': 'ê', 'iuml': 'ï', 'ouml': 'ö', 'uuml': 'ü',
  'agrave': 'à', 'aacute': 'á', 'ccedil': 'ç', 'ntilde': 'ñ',
  'frac12': '½', 'frac14': '¼', 'frac34': '¾', 'deg': '°', 'ndash': '–', 'mdash': '–',
  'rsquo': '’', 'lsquo': '‘', 'rdquo': '”', 'ldquo': '“', 'hellip': '…',
};

String cleanHtml(String s) {
  String entities(String t) => t.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]{1,6}|#\d{1,7}|\w{2,8});'), (m) {
        final e = m[1]!;
        if (!e.startsWith('#')) return _entities[e] ?? m[0]!;
        final code = e.startsWith('#x') ? int.parse(e.substring(2), radix: 16) : int.parse(e.substring(1));
        return code > 0 && code <= 0x10FFFF && (code < 0xD800 || code > 0xDFFF)
            ? String.fromCharCode(code)
            : '';
      });
  // Soms staat de opmaak zelf weer in codes, dus eerst die codes lezen.
  return entities(entities(s))
      .replaceAll(RegExp(r'<br\s*/?>|</(?:li|p|div)>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</?[a-zA-Z][^>]*>'), '')
      .replaceAll(RegExp(r'[ \t\u00a0]+'), ' ');
}
