import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'config.dart';

/// Wat er nu in een verzameling staat.
class Rows {
  const Rows(this.docs, {required this.live, this.pending = false});
  final Map<String, Map<String, dynamic>> docs;

  /// Komt van de server, en niet alleen uit het geheugen van de telefoon.
  final bool live;

  /// Er staan wijzigingen klaar die nog verstuurd moeten worden.
  final bool pending;
}

/// Je hoort niet (meer) bij dit huishouden, of de code bestaat niet.
class NotAMember implements Exception {}

/// Een wijziging. Zonder [data] wordt het document verwijderd.
class Change {
  const Change(this.collection, this.id, [this.data]);
  final String collection, id;
  final Map<String, Object?>? data;
}

abstract interface class Remote {
  /// Maakt een huishouden en geeft de code terug.
  Future<String> create();

  /// Gooit [NotAMember] als de code niet bestaat.
  Future<void> join(String code);
  Stream<Rows> watch(String home, String collection);

  /// Is meteen zichtbaar op deze telefoon, ook zonder internet.
  void write(String home, List<Change> changes);
}

/// Zonder letters en cijfers die op elkaar lijken.
const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

String newCode() {
  final random = Random.secure();
  return List.generate(12, (_) => _alphabet[random.nextInt(_alphabet.length)]).join();
}

/// ABCD-EFGH-JKLM
String prettyCode(String code) => [
      for (var i = 0; i < code.length; i += 4) code.substring(i, min(i + 4, code.length))
    ].join('-');

/// Haalt de code uit wat je typt of plakt, ook uit een heel bericht. Null als er geen in staat.
String? readCode(String text) {
  final up = text.toUpperCase();
  final m = RegExp('(?<![A-Z0-9])([$_alphabet]{4})[- ]?([$_alphabet]{4})[- ]?([$_alphabet]{4})(?![A-Z0-9])');
  // Met streepjes gaat voor: in een bericht kan een gewoon woord ook twaalf letters hebben.
  final dashed = RegExp('(?<![A-Z0-9])[$_alphabet]{4}-[$_alphabet]{4}-[$_alphabet]{4}(?![A-Z0-9])');
  final hit = dashed.firstMatch(up)?[0] ?? m.firstMatch(up)?[0];
  return hit?.replaceAll(RegExp('[- ]'), '');
}

class FirebaseRemote implements Remote {
  FirebaseFirestore get _db => FirebaseFirestore.instance;

  static Future<void> start() async {
    await Firebase.initializeApp(options: firebaseOptions);
    if (emulator != '') {
      FirebaseFirestore.instance.useFirestoreEmulator(emulator, 8080);
      await FirebaseAuth.instance.useAuthEmulator(emulator, 9099);
    }
  }

  Future<String> _me() async {
    final auth = FirebaseAuth.instance;
    final user = auth.currentUser ?? (await auth.signInAnonymously()).user!;
    return user.uid;
  }

  DocumentReference<Map<String, dynamic>> _home(String code) =>
      _db.collection('homes').doc(code);

  @override
  Future<String> create() async {
    final me = await _me();
    final code = newCode();
    await _home(code).set({
      'members': [me]
    });
    return code;
  }

  @override
  Future<void> join(String code) async {
    final me = await _me();
    try {
      await _home(code).update({
        'members': FieldValue.arrayUnion([me])
      });
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied' || e.code == 'not-found') throw NotAMember();
      rethrow;
    }
  }

  @override
  Stream<Rows> watch(String home, String collection) async* {
    // Na een nieuwe installatie ken je de code nog, maar ben je voor Firebase iemand anders.
    await _me();
    yield* _home(home)
        .collection(collection)
        .snapshots(includeMetadataChanges: true)
        .map((s) => Rows(
              {for (final d in s.docs) d.id: d.data()},
              live: !s.metadata.isFromCache,
              pending: s.metadata.hasPendingWrites,
            ))
        .handleError(
          (Object _) => throw NotAMember(),
          test: (e) => e is FirebaseException && e.code == 'permission-denied',
        );
  }

  @override
  void write(String home, List<Change> changes) {
    // Firestore staat hooguit 500 wijzigingen per keer toe.
    for (var i = 0; i < changes.length; i += 400) {
      final batch = _db.batch();
      for (final c in changes.skip(i).take(400)) {
        final ref = _home(home).collection(c.collection).doc(c.id);
        final data = c.data;
        data == null ? batch.delete(ref) : batch.set(ref, data);
      }
      // Niet op wachten: zonder bereik is dit pas klaar als er weer internet is.
      unawaited(batch.commit().catchError((Object _) {}));
    }
  }
}
