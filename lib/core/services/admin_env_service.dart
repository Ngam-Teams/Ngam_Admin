// =============================================================================
// AdminEnvService
// Dual-database environment switcher (Production <-> Staging) for Ngam Admin.
//
// Features:
//  - Connects cleanly to either Production or Staging Supabase project.
//  - Isolated persisted auth sessions per Supabase project ref (switching
//    back and forth keeps both sessions intact without forced re-login).
//  - Supports credentials injected via `.env` (CI/CD secrets) as well as
//    runtime Staging credential overrides stored locally via SharedPreferences.
//  - Exposes `envNotifier` and `clientVersion` so the widget tree and GoRouter
//    remount cleanly with zero stale SupabaseClient references.
// =============================================================================

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum AdminEnv {
  production,
  staging,
}

extension AdminEnvX on AdminEnv {
  String get id => this == AdminEnv.staging ? 'staging' : 'production';

  String get label => this == AdminEnv.staging ? 'Staging' : 'Production';

  String get shortTag => this == AdminEnv.staging ? 'STAGING' : 'PROD';

  bool get isStaging => this == AdminEnv.staging;
}

class AdminEnvConfig {
  final AdminEnv env;
  final String url;
  final String anonKey;
  final bool isFromOverride;

  const AdminEnvConfig({
    required this.env,
    required this.url,
    required this.anonKey,
    this.isFromOverride = false,
  });

  bool get isConfigured {
    final u = url.trim();
    final k = anonKey.trim();
    if (u.isEmpty || k.isEmpty) return false;
    final parsed = Uri.tryParse(u);
    return parsed != null &&
        (parsed.scheme == 'https' || parsed.scheme == 'http') &&
        parsed.host.isNotEmpty;
  }

  String get projectRef {
    final parsed = Uri.tryParse(url.trim());
    if (parsed == null || parsed.host.isEmpty) return '—';
    return parsed.host.split('.').first;
  }

  String get host => Uri.tryParse(url.trim())?.host ?? '—';

  String get persistSessionKey => 'sb-$projectRef-admin-auth-token';
}

class AdminEnvSwitchResult {
  final bool success;
  final bool needsStagingConfig;
  final bool isAuthenticated;
  final String? errorMessage;

  const AdminEnvSwitchResult({
    required this.success,
    this.needsStagingConfig = false,
    this.isAuthenticated = false,
    this.errorMessage,
  });
}

class AdminEnvService {
  AdminEnvService._();

  static final AdminEnvService instance = AdminEnvService._();

  static const String _prefActiveEnv = 'ngam_admin_active_env_v1';
  static const String _prefStagingUrl = 'ngam_admin_staging_url_v1';
  static const String _prefStagingKey = 'ngam_admin_staging_anon_key_v1';

  static const String _defaultProdUrl = 'https://rsueaoglsdxhzpupjljd.supabase.co';
  static const String _defaultProdKey =
      'sb_publishable_qP4whY5B6wxIasWOVGoPCw_vrhOXj_J';
  static const String _defaultStagingUrl =
      'https://wnqlojritbuvpyntwfhb.supabase.co';
  static const String _defaultStagingKey =
      'sb_publishable__MS6Ajb35eeonINojvAQaA_MB-9ATPb';

  final ValueNotifier<AdminEnv> envNotifier =
      ValueNotifier<AdminEnv>(AdminEnv.production);
  final ValueNotifier<int> clientVersion = ValueNotifier<int>(0);

  bool _initialized = false;
  bool _isSwitching = false;
  String _stagingOverrideUrl = '';
  String _stagingOverrideKey = '';

  AdminEnv get currentEnv => envNotifier.value;
  bool get isStaging => currentEnv == AdminEnv.staging;
  bool get isSwitching => _isSwitching;

  /// Always returns the currently active [SupabaseClient].
  SupabaseClient get client => Supabase.instance.client;

  AdminEnvConfig get productionConfig {
    final envUrl = (dotenv.env['PROD_SUPABASE_URL'] ??
            dotenv.env['SUPABASE_URL'] ??
            '')
        .trim();
    final envKey = (dotenv.env['PROD_SUPABASE_ANON_KEY'] ??
            dotenv.env['SUPABASE_ANON_KEY'] ??
            '')
        .trim();
    return AdminEnvConfig(
      env: AdminEnv.production,
      url: envUrl.isNotEmpty ? envUrl : _defaultProdUrl,
      anonKey: envKey.isNotEmpty ? envKey : _defaultProdKey,
    );
  }

  AdminEnvConfig get stagingConfig {
    if (_stagingOverrideUrl.trim().isNotEmpty &&
        _stagingOverrideKey.trim().isNotEmpty) {
      return AdminEnvConfig(
        env: AdminEnv.staging,
        url: _stagingOverrideUrl.trim(),
        anonKey: _stagingOverrideKey.trim(),
        isFromOverride: true,
      );
    }
    final envUrl = (dotenv.env['STAGING_SUPABASE_URL'] ?? '').trim();
    final envKey = (dotenv.env['STAGING_SUPABASE_ANON_KEY'] ?? '').trim();
    return AdminEnvConfig(
      env: AdminEnv.staging,
      url: envUrl.isNotEmpty ? envUrl : _defaultStagingUrl,
      anonKey: envKey.isNotEmpty ? envKey : _defaultStagingKey,
      isFromOverride: false,
    );
  }

  AdminEnvConfig get activeConfig =>
      currentEnv == AdminEnv.staging ? stagingConfig : productionConfig;

  bool get hasStagingConfigured => stagingConfig.isConfigured;

  AdminEnvConfig configFor(AdminEnv env) =>
      env == AdminEnv.staging ? stagingConfig : productionConfig;

  /// Checks whether a persisted auth token exists locally for [env].
  Future<bool> hasStoredSessionFor(AdminEnv env) async {
    if (env == currentEnv) {
      return _safeCurrentUser() != null;
    }
    try {
      final cfg = configFor(env);
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(cfg.persistSessionKey);
      return raw != null && raw.trim().isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Bootstraps `.env`, saved environment preference, and initializes Supabase.
  Future<void> initialize() async {
    if (_initialized) return;

    try {
      await dotenv.load(fileName: '.env');
    } catch (_) {}

    AdminEnv initialEnv = AdminEnv.production;
    try {
      final prefs = await SharedPreferences.getInstance();
      _stagingOverrideUrl = (prefs.getString(_prefStagingUrl) ?? '').trim();
      _stagingOverrideKey = (prefs.getString(_prefStagingKey) ?? '').trim();

      final savedEnv = prefs.getString(_prefActiveEnv);
      if (savedEnv == AdminEnv.staging.id && stagingConfig.isConfigured) {
        initialEnv = AdminEnv.staging;
      } else if (savedEnv == AdminEnv.production.id) {
        initialEnv = AdminEnv.production;
      } else if (kIsWeb &&
          _isOfficialStagingAdminHost(Uri.base.host) &&
          stagingConfig.isConfigured) {
        initialEnv = AdminEnv.staging;
      }
    } catch (e) {
      debugPrint('[AdminEnvService] SharedPreferences load error: $e');
    }

    final cfg = configFor(initialEnv);
    final effectiveCfg = cfg.isConfigured ? cfg : productionConfig;
    envNotifier.value = effectiveCfg.env;

    await _initSupabaseFor(effectiveCfg);
    _initialized = true;
    clientVersion.value = clientVersion.value + 1;
  }

  static bool _isOfficialStagingAdminHost(String host) {
    final normalized = host.trim().toLowerCase();
    if (normalized == 'staging-admin.ngam.dev') return true;
    return RegExp(
      r'^[a-z0-9-]+\.ngam-admin\.pages\.dev$',
      caseSensitive: false,
    ).hasMatch(normalized);
  }

  /// Saves custom Staging credentials locally (useful when CI `.env` does not
  /// bundle `STAGING_SUPABASE_URL` / `STAGING_SUPABASE_ANON_KEY`).
  Future<void> saveStagingCredentials({
    required String url,
    required String anonKey,
  }) async {
    final cleanUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    final cleanKey = anonKey.trim();
    final prefs = await SharedPreferences.getInstance();
    if (cleanUrl.isEmpty || cleanKey.isEmpty) {
      await prefs.remove(_prefStagingUrl);
      await prefs.remove(_prefStagingKey);
      _stagingOverrideUrl = '';
      _stagingOverrideKey = '';
    } else {
      await prefs.setString(_prefStagingUrl, cleanUrl);
      await prefs.setString(_prefStagingKey, cleanKey);
      _stagingOverrideUrl = cleanUrl;
      _stagingOverrideKey = cleanKey;
    }
  }

  /// Clears locally overridden Staging credentials (falls back to `.env` if any).
  Future<void> clearStagingOverride() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefStagingUrl);
    await prefs.remove(_prefStagingKey);
    _stagingOverrideUrl = '';
    _stagingOverrideKey = '';
  }

  /// Signs out from the active Supabase environment AND purges persisted
  /// tokens for both Production and Staging so no ghost session remains.
  Future<void> signOutAll() async {
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (e) {
      debugPrint('[AdminEnvService] Active signOut warning: $e');
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(productionConfig.persistSessionKey);
      await prefs.remove(stagingConfig.persistSessionKey);
    } catch (e) {
      debugPrint('[AdminEnvService] Clear persisted sessions warning: $e');
    }
  }

  /// Switches the live Supabase client cleanly between Production and Staging.
  /// Preserves separate auth sessions per Supabase project ref.
  Future<AdminEnvSwitchResult> switchEnvironment(
    AdminEnv target, {
    bool forceReinit = false,
  }) async {
    if (_isSwitching) {
      return const AdminEnvSwitchResult(
        success: false,
        errorMessage: 'Pertukaran pangkalan data sedang diproses.',
      );
    }

    final targetCfg = configFor(target);
    if (!targetCfg.isConfigured) {
      return AdminEnvSwitchResult(
        success: false,
        needsStagingConfig: target == AdminEnv.staging,
        errorMessage:
            'Kredensial Supabase ${target.label} belum dikonfigurasi.',
      );
    }

    if (!forceReinit && currentEnv == target) {
      return AdminEnvSwitchResult(
        success: true,
        isAuthenticated: _safeCurrentUser() != null,
      );
    }

    _isSwitching = true;
    try {
      try {
        await Supabase.instance.dispose();
      } catch (e) {
        debugPrint('[AdminEnvService] Supabase dispose warning: $e');
      }

      await _initSupabaseFor(targetCfg);

      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_prefActiveEnv, target.id);
      } catch (_) {}

      envNotifier.value = target;
      clientVersion.value = clientVersion.value + 1;

      return AdminEnvSwitchResult(
        success: true,
        isAuthenticated: _safeCurrentUser() != null,
      );
    } catch (e) {
      debugPrint('[AdminEnvService] switchEnvironment failed: $e');
      // Attempt safe recovery back to Production so the app never stays broken.
      try {
        await _initSupabaseFor(productionConfig);
        envNotifier.value = AdminEnv.production;
        clientVersion.value = clientVersion.value + 1;
      } catch (_) {}
      return AdminEnvSwitchResult(
        success: false,
        errorMessage: 'Gagal menukar pangkalan data: $e',
      );
    } finally {
      _isSwitching = false;
    }
  }

  Future<void> _initSupabaseFor(AdminEnvConfig cfg) async {
    await Supabase.initialize(
      url: cfg.url,
      publishableKey: cfg.anonKey,
      authOptions: FlutterAuthClientOptions(
        localStorage: SharedPreferencesLocalStorage(
          persistSessionKey: cfg.persistSessionKey,
        ),
      ),
    );
  }

  /// Silently signs in to the *other* environment (Staging if currently on Prod,
  /// or Prod if currently on Staging) using the same email/password and persists
  /// its session token so toggling environments works immediately with 1 login.
  /// Call ONLY after verifying super_admin access on the primary environment.
  Future<void> preAuthenticateOtherEnvWithPassword({
    required String email,
    required String password,
  }) async {
    final otherEnv = currentEnv == AdminEnv.staging
        ? AdminEnv.production
        : AdminEnv.staging;
    final otherCfg = configFor(otherEnv);
    if (!otherCfg.isConfigured) return;

    SupabaseClient? tempClient;
    try {
      tempClient = SupabaseClient(otherCfg.url, otherCfg.anonKey);
      final res = await tempClient.auth.signInWithPassword(
        email: email,
        password: password,
      );
      final session = res.session;
      final user = res.user;
      if (session != null && user != null) {
        // Verify super_admin role on the other env before persisting its token.
        final roleRow = await tempClient
            .from('user_roles')
            .select('role')
            .eq('user_id', user.id)
            .eq('role', 'super_admin')
            .maybeSingle();
        if (roleRow?['role'] == 'super_admin') {
          final storage = SharedPreferencesLocalStorage(
            persistSessionKey: otherCfg.persistSessionKey,
          );
          await storage.initialize();
          await storage.persistSession(jsonEncode(session.toJson()));
        } else {
          await tempClient.auth.signOut();
        }
      }
    } catch (e) {
      debugPrint(
        '[AdminEnvService] Background pre-auth for ${otherEnv.label} skipped: $e',
      );
    } finally {
      try {
        await tempClient?.dispose();
      } catch (_) {}
    }
  }

  User? _safeCurrentUser() {
    try {
      return Supabase.instance.client.auth.currentUser;
    } catch (_) {
      return null;
    }
  }
}
