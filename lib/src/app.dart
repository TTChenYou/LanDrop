import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'controller/lan_drop_controller.dart';
import 'desktop/desktop_shell.dart';
import 'desktop/native_window.dart';
import 'l10n/l10n.dart';
import 'screens/home_screen.dart';
import 'theme/app_theme.dart';
import 'utils/friendly_error.dart';
import 'widgets/common.dart';

class LanDropApp extends StatefulWidget {
  const LanDropApp({
    super.key,
    required this.controller,
    this.startHidden = false,
  });

  /// Owned by this widget from now on.
  final LanDropController controller;

  /// Windows only: start in the tray, for use with autostart.
  final bool startHidden;

  @override
  State<LanDropApp> createState() => _LanDropAppState();
}

class _LanDropAppState extends State<LanDropApp> {
  final NativeWindow? _nativeWindow = Platform.isWindows
      ? NativeWindow()
      : null;

  LanDropController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    unawaited(_controller.initialize());
  }

  @override
  void dispose() {
    _nativeWindow?.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nativeWindow = _nativeWindow;
    final home = ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => _controller.initialized
          ? HomeScreen(controller: _controller, nativeWindow: nativeWindow)
          : StartupScreen(controller: _controller),
    );
    return LocalizedApp(
      controller: _controller,
      home: nativeWindow == null
          ? home
          : DesktopShell(
              controller: _controller,
              nativeWindow: nativeWindow,
              startHidden: widget.startHidden,
              child: home,
            ),
    );
  }
}

/// The [MaterialApp] with the language and theme from the settings.
class LocalizedApp extends StatefulWidget {
  const LocalizedApp({super.key, required this.controller, required this.home});

  final LanDropController controller;
  final Widget home;

  @override
  State<LocalizedApp> createState() => _LocalizedAppState();
}

class _LocalizedAppState extends State<LocalizedApp>
    with WidgetsBindingObserver {
  late Locale _systemLocale = resolveSystemLocale(
    WidgetsBinding.instance.platformDispatcher.locales,
  );

  /// Kept, because the controller also notifies about every small change.
  Locale? _themeLocale;
  late ThemeData _day;
  late ThemeData _night;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) =>
      setState(() => _systemLocale = resolveSystemLocale(locales));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final settings = widget.controller.settings;
        final locale = settings.language.locale ?? _systemLocale;
        if (locale != _themeLocale) {
          _themeLocale = locale;
          _day = buildAppTheme(Brightness.light, locale: locale);
          _night = buildAppTheme(Brightness.dark, locale: locale);
        }
        return MaterialApp(
          onGenerateTitle: (context) => context.l10n.appName,
          debugShowCheckedModeBanner: false,
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          theme: _day,
          darkTheme: _night,
          themeMode: settings.themeMode,
          home: widget.home,
        );
      },
    );
  }
}

class StartupScreen extends StatelessWidget {
  const StartupScreen({super.key, required this.controller});

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final error = controller.startupError;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppLogo(size: 76),
                const SizedBox(height: 24),
                if (error == null) ...[
                  const SizedBox(width: 160, child: LinearProgressIndicator()),
                  const SizedBox(height: 16),
                  Text(l10n.startingUp, textAlign: TextAlign.center),
                ] else ...[
                  Text(l10n.startupFailed, style: theme.textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(
                    friendlyError(error, l10n),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: controller.initialize,
                    icon: const Icon(Icons.refresh),
                    label: Text(l10n.retry),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
