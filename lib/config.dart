import 'package:firebase_core/firebase_core.dart';

/// Adres van de Firebase-emulator, alleen gezet in de emulatortest.
const emulator = String.fromEnvironment('EMULATOR');

/// Deze waarden zijn niet geheim: ze zitten in elke app die Firebase gebruikt. De lijstjes worden
/// beschermd door rules/firestore.rules.
const firebaseOptions = emulator != ''
    ? FirebaseOptions(
        apiKey: 'demo',
        appId: '1:1:android:1',
        messagingSenderId: '1',
        projectId: 'demo-check',
      )
    : FirebaseOptions(
        apiKey: 'NOG_INVULLEN',
        appId: 'NOG_INVULLEN',
        messagingSenderId: 'NOG_INVULLEN',
        projectId: 'NOG_INVULLEN',
      );
