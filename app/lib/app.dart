import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/di/injection.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_design_tokens.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_mode_cubit.dart';
import 'core/theme/theme_preferences_storage.dart';

/// Root widget wiring Material 3 monochrome themes, persistent [ThemeModeCubit],
/// adaptive system UI overlays, and [GoRouter].
class BusCommuterApp extends StatefulWidget {
  const BusCommuterApp({
    super.key,
    this.router,
    this.themeModeCubit,
  });

  final GoRouter? router;
  final ThemeModeCubit? themeModeCubit;

  @override
  State<BusCommuterApp> createState() => _BusCommuterAppState();
}

class _BusCommuterAppState extends State<BusCommuterApp> {
  late final GoRouter _router;
  late final bool _ownsRouter;
  late final ThemeModeCubit _themeModeCubit;
  late final bool _ownsThemeModeCubit;

  @override
  void initState() {
    super.initState();
    final providedRouter = widget.router;
    if (providedRouter != null) {
      _router = providedRouter;
      _ownsRouter = false;
    } else {
      _router = createAppRouter();
      _ownsRouter = true;
    }

    final providedThemeCubit = widget.themeModeCubit;
    if (providedThemeCubit != null) {
      _themeModeCubit = providedThemeCubit;
      _ownsThemeModeCubit = false;
    } else if (sl.isRegistered<ThemeModeCubit>()) {
      _themeModeCubit = sl<ThemeModeCubit>();
      _ownsThemeModeCubit = false;
    } else {
      _themeModeCubit = ThemeModeCubit(storage: InMemoryThemeStorage());
      _ownsThemeModeCubit = true;
    }
  }

  @override
  void dispose() {
    if (_ownsRouter) {
      _router.dispose();
    }
    if (_ownsThemeModeCubit) {
      _themeModeCubit.close();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider<ThemeModeCubit>.value(
      value: _themeModeCubit,
      child: BlocBuilder<ThemeModeCubit, ThemeMode>(
        builder: (context, themeMode) {
          return MaterialApp.router(
            title: 'Bus App',
            debugShowCheckedModeBanner: false,
            themeMode: themeMode,
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeAnimationDuration: AppMotion.normal,
            themeAnimationCurve: AppMotion.curve,
            routerConfig: _router,
            builder: (context, child) {
              final brightness = Theme.of(context).brightness;
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: AppTheme.systemUiOverlayStyle(brightness),
                child: child ?? const SizedBox.shrink(),
              );
            },
          );
        },
      ),
    );
  }
}
