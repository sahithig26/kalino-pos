import 'package:flutter/material.dart';

import 'cloud/cloud_sync.dart';
import 'data/store.dart';
import 'ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = AppStore();
  Object? startError;
  try {
    await store.init();
  } catch (e) {
    startError = e;
  }
  if (startError == null) {
    cloudSync = CloudSync(store);
    await cloudSync!.init();
  }
  runApp(StoreScope(store: store, child: PosApp(startError: startError)));
}

const brand = Color(0xFF4B33D1); // EZO-style purple

class PosApp extends StatelessWidget {
  final Object? startError;
  const PosApp({super.key, this.startError});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: brand, primary: brand);
    return MaterialApp(
      title: 'Kalino POS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          backgroundColor: brand,
          foregroundColor: Colors.white,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          isDense: true,
        ),
      ),
      home: startError == null
          ? const Shell()
          : Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Could not open the database:\n$startError'),
                ),
              ),
            ),
    );
  }
}
