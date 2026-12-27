// =============================================================================
// main.dart
// Entry point for Ngam Admin – Super Admin Portal.
// Bootstraps Supabase, wires GoRouter, and applies the dark theme.
//
// ⚠️  Replace placeholder values with your actual Supabase project credentials:
//     SUPABASE_URL  →  https://<your-project-ref>.supabase.co
//     SUPABASE_ANON_KEY  →  your anon/public API key
// =============================================================================

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'core/router/app_router.dart';
import 'core/services/admin_env_service.dart';
import 'core/services/app_update_service.dart';
import 'widgets/responsive_landscape_scale.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const NgamAdminApp());
}

class NgamAdminApp extends StatefulWidget {
  const NgamAdminApp({super.key});

  @override
  State<NgamAdminApp> createState() => _NgamAdminAppState();
}

class _NgamAdminAppState extends State<NgamAdminApp> {
  late final Future<void> _bootstrapFuture;

  @override
  void initState() {
    super.initState();
    _bootstrapFuture = _bootstrap();
  }

  Future<void> _bootstrap() async {
    AppUpdateService.getAppVersion()
        .catchError((_) => AppUpdateService.fallbackVersion);
    try {
      await AdminEnvService.instance.initialize();
    } catch (e) {
      debugPrint('Supabase init error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _bootstrapFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return MaterialApp(
            title: 'Ngam Admin',
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              brightness: Brightness.dark,
              scaffoldBackgroundColor: const Color(0xFF0A0A14),
            ),
            home: const Scaffold(
              backgroundColor: Color(0xFF0A0A14),
              body: Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Color(0xFF6C63FF),
                  ),
                ),
              ),
            ),
          );
        }

        return ValueListenableBuilder<int>(
          valueListenable: AdminEnvService.instance.clientVersion,
          builder: (context, version, _) {
            final isStaging = AdminEnvService.instance.isStaging;
            return KeyedSubtree(
              key: ValueKey<int>(version),
              child: MaterialApp.router(
                title: isStaging ? '[STAGING] Ngam Admin' : 'Ngam Admin',
                debugShowCheckedModeBanner: false,
                routerConfig: appRouter,
                theme: ThemeData(
                  useMaterial3: true,
                  brightness: Brightness.dark,
                  scaffoldBackgroundColor: const Color(0xFF0A0A14),
                  colorScheme: ColorScheme.fromSeed(
                    seedColor: const Color(0xFF6C63FF),
                    brightness: Brightness.dark,
                    surface: const Color(0xFF0A0A14),
                  ),
                  textTheme: GoogleFonts.interTextTheme(
                    ThemeData.dark().textTheme,
                  ).copyWith(
                    bodyLarge: GoogleFonts.inter(color: Colors.white),
                    bodyMedium: GoogleFonts.inter(color: Colors.white70),
                  ),
                  iconTheme: const IconThemeData(color: Colors.white70),
                  elevatedButtonTheme: ElevatedButtonThemeData(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF6C63FF),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                builder: (context, child) => child != null
                    ? ResponsiveLandscapeScale(child: child)
                    : const SizedBox.shrink(),
              ),
            );
          },
        );
      },
    );
  }
}
