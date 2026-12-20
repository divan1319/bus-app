import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';

/// Root widget wiring Material 3 theme and [GoRouter].
class BusCommuterApp extends StatefulWidget {
  const BusCommuterApp({
    super.key,
    this.router,
  });

  final GoRouter? router;

  @override
  State<BusCommuterApp> createState() => _BusCommuterAppState();
}

class _BusCommuterAppState extends State<BusCommuterApp> {
  late final GoRouter _router;
  late final bool _ownsRouter;

  @override
  void initState() {
    super.initState();
    final provided = widget.router;
    if (provided != null) {
      _router = provided;
      _ownsRouter = false;
    } else {
      _router = createAppRouter();
      _ownsRouter = true;
    }
  }

  @override
  void dispose() {
    if (_ownsRouter) {
      _router.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Bus App',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      routerConfig: _router,
    );
  }
}
