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
        apiKey: 'AIzaSyC_3iggd7jVwvs1dHk4WovAc4js6oSJf8o',
        appId: '1:55046299867:android:5201e9d5745450a36eecfe',
        messagingSenderId: '55046299867',
        projectId: 'check-82aa3',
      );
