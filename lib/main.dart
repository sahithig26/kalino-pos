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
      // Text size (Settings → Text size): Small / Medium / Large, set per phone.
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final f = StoreScope.of(context).flag('textScale');
        final k = f is num ? f.toDouble() : 0.88;
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(mq.textScaler.scale(1) * k)),
          child: child!,
        );
      },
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
        visualDensity: VisualDensity.compact,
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
