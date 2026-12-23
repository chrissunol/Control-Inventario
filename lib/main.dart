import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:cafeteria_flutter/providers/inventory_provider.dart';
import 'package:cafeteria_flutter/ui/pages/splash_screen.dart';
import 'package:cafeteria_flutter/ui/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es', null);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: AppColors.background,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  File? preference;
  bool dark = false;
  try {
    preference = File(path.join(await getDatabasesPath(), 'flowstock.theme'));
    if (await preference.exists()) {
      dark = (await preference.readAsString()) == 'dark';
    }
  } catch (error) {
    debugPrint('No se pudo leer el tema: $error');
  }
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => InventoryProvider()),
      ],
      child: FlowStockApp(initialDark: dark, preference: preference),
    ),
  );
}

class FlowStockApp extends StatefulWidget {
  final bool initialDark;
  final File? preference;
  const FlowStockApp({super.key, this.initialDark = false, this.preference});

  @override
  State<FlowStockApp> createState() => _FlowStockAppState();
}

class _FlowStockAppState extends State<FlowStockApp> {
  late bool dark = widget.initialDark;
  Future<void> _pending = Future.value();

  void _toggleTheme() {
    setState(() => dark = !dark);
    final file = widget.preference;
    if (file == null) return;
    final mode = dark ? 'dark' : 'light';
    _pending = _pending.then((_) async {
      try {
        await file.parent.create(recursive: true);
        await file.writeAsString(mode, flush: true);
      } on FileSystemException catch (error) {
        debugPrint('No se pudo guardar el tema: $error');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FlowStock',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) => Provider<VoidCallback>.value(
        value: _toggleTheme,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(
                  statusBarColor: Colors.transparent,
                  systemNavigationBarColor:
                      Theme.of(context).scaffoldBackgroundColor),
          child: child!,
        ),
      ),
      locale: const Locale('es'),
      supportedLocales: const [Locale('es')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const SplashScreen(),
    );
  }
}
