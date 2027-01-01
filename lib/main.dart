import 'package:flutter/services.dart';

import 'home.dart';
import 'products.dart';
import 'remote.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';
import 'welcome.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirebaseRemote.start();
  final products = Products(await rootBundle.loadString('assets/producten.txt'));
  runApp(CheckApp(store: Store(FirebaseRemote(), products)..start()));
}

class CheckApp extends StatelessWidget {
  const CheckApp({super.key, required this.store});
  final Store store;

  @override
  Widget build(BuildContext context) => StoreScope(
        store: store,
        child: MaterialApp(
          title: 'Check',
          debugShowCheckedModeBanner: false,
          theme: checkTheme(Brightness.light),
          darkTheme: checkTheme(Brightness.dark),
          locale: const Locale('nl'),
          supportedLocales: const [Locale('nl')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const _Start(),
        ),
      );
}

class _Start extends StatelessWidget {
  const _Start();

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    if (!store.started) return const Scaffold();
    return store.home == null ? const Welcome() : const Home();
  }
}
