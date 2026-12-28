// =============================================================================
// Environment Switcher Widgets (Production <-> Staging)
// Provides:
//  - EnvSwitcherBadge: compact pill for Dashboard top bar & sidebar
//  - StagingBannerStrip: unmistakable amber safety strip when on Staging DB
//  - showEnvSwitcherSheet / showStagingConfigDialog: interactive modals
// =============================================================================

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/router/app_router.dart';
import '../core/services/admin_env_service.dart';
import 'glass_toast.dart';

/// Color helpers for Production vs Staging badges.
class AdminEnvColors {
  static const Color prodAccent = Color(0xFF10B981);
  static const Color stagingAccent = Color(0xFFF59E0B);

  static Color accentFor(AdminEnv env) =>
      env == AdminEnv.staging ? stagingAccent : prodAccent;
}

/// Compact pill badge shown in Dashboard Top Bar & Sidebar.
class EnvSwitcherBadge extends StatelessWidget {
  final bool compact;

  const EnvSwitcherBadge({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AdminEnv>(
      valueListenable: AdminEnvService.instance.envNotifier,
      builder: (context, env, _) {
        final accent = AdminEnvColors.accentFor(env);
        final isStaging = env.isStaging;
        final cfg = AdminEnvService.instance.activeConfig;

        return Tooltip(
          message: 'Tukar Database (${env.label} • ${cfg.projectRef})',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => showEnvSwitcherSheet(context),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                height: 40,
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 10 : 12,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isStaging ? 0.18 : 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: accent.withValues(alpha: isStaging ? 0.55 : 0.35),
                    width: isStaging ? 1.2 : 1.0,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.65),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      env.shortTag,
                      style: TextStyle(
                        color: accent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                      ),
                    ),
                    if (!compact) ...[
                      const SizedBox(width: 4),
                      HugeIcon(
                        icon: HugeIcons.strokeRoundedArrowDown01,
                        color: accent.withValues(alpha: 0.85),
                        size: 14,
                        strokeWidth: 2.2,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Persistent amber warning strip displayed at top of Dashboard when connected
/// to the Staging database so Super Admins never confuse Staging with Production.
class StagingBannerStrip extends StatelessWidget {
  const StagingBannerStrip({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AdminEnv>(
      valueListenable: AdminEnvService.instance.envNotifier,
      builder: (context, env, _) {
        if (!env.isStaging) return const SizedBox.shrink();
        final cfg = AdminEnvService.instance.activeConfig;
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: AdminEnvColors.stagingAccent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AdminEnvColors.stagingAccent.withValues(alpha: 0.45),
            ),
          ),
          child: Row(
            children: [
              const HugeIcon(
                icon: HugeIcons.strokeRoundedDatabase01,
                color: AdminEnvColors.stagingAccent,
                size: 16,
                strokeWidth: 2.1,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'STAGING DATABASE (${cfg.projectRef}) — Data persekitaran ujian sahaja',
                  style: const TextStyle(
                    color: Color(0xFFFDE68A),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () => _performSwitch(context, AdminEnv.production),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AdminEnvColors.prodAccent.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AdminEnvColors.prodAccent.withValues(alpha: 0.5),
                    ),
                  ),
                  child: const Text(
                    'Ke Production',
                    style: TextStyle(
                      color: AdminEnvColors.prodAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Interactive bottom sheet for switching between Production and Staging
/// databases and inspecting / configuring Staging credentials.
Future<void> showEnvSwitcherSheet(BuildContext context) async {
  final prodHasSession =
      await AdminEnvService.instance.hasStoredSessionFor(AdminEnv.production);
  final stagingHasSession =
      await AdminEnvService.instance.hasStoredSessionFor(AdminEnv.staging);
  if (!context.mounted) return;

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF141422),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) {
      return ValueListenableBuilder<AdminEnv>(
        valueListenable: AdminEnvService.instance.envNotifier,
        builder: (ctx, activeEnv, _) {
          final prodCfg = AdminEnvService.instance.productionConfig;
          final stagingCfg = AdminEnvService.instance.stagingConfig;

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const HugeIcon(
                        icon: HugeIcons.strokeRoundedDatabase01,
                        color: Color(0xFF6C63FF),
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tukar Pangkalan Data',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Sesi Production & Staging diasingkan secara selamat',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Tooltip(
                        message: 'Tetapan Kredensial Staging',
                        child: IconButton(
                          onPressed: () async {
                            Navigator.of(sheetCtx).pop();
                            final saved = await showStagingConfigDialog(context);
                            if (saved == true && context.mounted) {
                              await _performSwitch(
                                context,
                                AdminEnv.staging,
                                forceReinit: true,
                              );
                            }
                          },
                          icon: const HugeIcon(
                            icon: HugeIcons.strokeRoundedDatabaseSetting,
                            color: Colors.white70,
                            size: 19,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _EnvOptionTile(
                    title: 'Production',
                    subtitle: 'Live DB • ${prodCfg.host}',
                    badge: 'PROD',
                    sessionText: prodHasSession ? 'Sesi Aktif' : 'Perlu Log Masuk',
                    accent: AdminEnvColors.prodAccent,
                    selected: activeEnv == AdminEnv.production,
                    configured: prodCfg.isConfigured,
                    onTap: () async {
                      Navigator.of(sheetCtx).pop();
                      await _performSwitch(context, AdminEnv.production);
                    },
                  ),
                  const SizedBox(height: 10),
                  _EnvOptionTile(
                    title: 'Staging',
                    subtitle:
                        'Ujian DB • ${stagingCfg.host}${stagingCfg.isFromOverride ? ' (Override)' : ''}',
                    badge: 'STAGING',
                    sessionText:
                        stagingHasSession ? 'Sesi Aktif' : 'Perlu Log Masuk',
                    accent: AdminEnvColors.stagingAccent,
                    selected: activeEnv == AdminEnv.staging,
                    configured: stagingCfg.isConfigured,
                    onTap: () async {
                      Navigator.of(sheetCtx).pop();
                      await _performSwitch(context, AdminEnv.staging);
                    },
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class _EnvOptionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final String badge;
  final String sessionText;
  final Color accent;
  final bool selected;
  final bool configured;
  final VoidCallback onTap;

  const _EnvOptionTile({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.sessionText,
    required this.accent,
    required this.selected,
    required this.configured,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.14)
                : Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.6)
                  : Colors.white.withValues(alpha: 0.10),
              width: selected ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Center(
                  child: HugeIcon(
                    icon: HugeIcons.strokeRoundedDatabase01,
                    color: accent,
                    size: 19,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge,
                            style: TextStyle(
                              color: accent,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            sessionText,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: configured
                            ? Colors.white60
                            : const Color(0xFFFBBF24),
                        fontSize: 11.5,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (selected)
                HugeIcon(
                  icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                  color: accent,
                  size: 20,
                )
              else
                const HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowRight01,
                  color: Colors.white38,
                  size: 18,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dialog allowing Super Admin to enter or update Staging Supabase URL &
/// Publishable/Anon Key locally (stored securely in SharedPreferences).
Future<bool?> showStagingConfigDialog(BuildContext context) async {
  final existing = AdminEnvService.instance.stagingConfig;
  final urlCtrl = TextEditingController(text: existing.url);
  final keyCtrl = TextEditingController(text: existing.anonKey);
  String? errorText;

  try {
    return await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          backgroundColor: const Color(0xFF161626),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              HugeIcon(
                icon: HugeIcons.strokeRoundedDatabaseSetting,
                color: AdminEnvColors.stagingAccent,
                size: 20,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Kredensial Supabase Staging',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Masukkan URL & Publishable/Anon Key projek Supabase Staging. Hanya kunci awam (anon/publishable) — JANGAN guna service_role key.',
                  style: TextStyle(
                      color: Colors.white60, fontSize: 12, height: 1.4),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: urlCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'STAGING_SUPABASE_URL',
                    labelStyle:
                        const TextStyle(color: Colors.white54, fontSize: 12),
                    hintText: 'https://xxxxxxxxxxxx.supabase.co',
                    hintStyle: const TextStyle(color: Colors.white30),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                          color: Colors.white.withValues(alpha: 0.12)),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: keyCtrl,
                  maxLines: 2,
                  style: const TextStyle(color: Colors.white, fontSize: 12.5),
                  decoration: InputDecoration(
                    labelText: 'STAGING_SUPABASE_ANON_KEY',
                    labelStyle:
                        const TextStyle(color: Colors.white54, fontSize: 12),
                    hintText: 'sb_publishable_... / eyJhbGci...',
                    hintStyle: const TextStyle(color: Colors.white30),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                          color: Colors.white.withValues(alpha: 0.12)),
                    ),
                  ),
                ),
                if (errorText != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    errorText!,
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            if (existing.isFromOverride)
              TextButton(
                onPressed: () async {
                  await AdminEnvService.instance.clearStagingOverride();
                  if (dialogCtx.mounted) Navigator.pop(dialogCtx, false);
                },
                child: const Text(
                  'Set Semula',
                  style: TextStyle(color: Colors.orangeAccent),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child:
                  const Text('Batal', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AdminEnvColors.stagingAccent,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () async {
                final url = urlCtrl.text.trim();
                final key = keyCtrl.text.trim();
                final parsed = Uri.tryParse(url);
                if (parsed == null ||
                    parsed.scheme != 'https' ||
                    !parsed.host.contains('.')) {
                  setModalState(
                    () =>
                        errorText = 'URL mesti bermula dengan https:// yang sah.',
                  );
                  return;
                }
                if (key.length < 16) {
                  setModalState(
                    () => errorText = 'Anon / Publishable Key tidak sah.',
                  );
                  return;
                }
                if (key.contains('service_role')) {
                  setModalState(
                    () => errorText =
                        'DILARANG: Jangan masukkan service_role key di sini.',
                  );
                  return;
                }
                await AdminEnvService.instance.saveStagingCredentials(
                  url: url,
                  anonKey: key,
                );
                if (dialogCtx.mounted) Navigator.pop(dialogCtx, true);
              },
              child: const Text(
                'Simpan',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  } finally {
    urlCtrl.dispose();
    keyCtrl.dispose();
  }
}

Future<bool> _performSwitch(
  BuildContext context,
  AdminEnv target, {
  bool navigateAfter = true,
  bool forceReinit = false,
}) async {
  resetSuperAdminGuardCache();
  final result = await AdminEnvService.instance.switchEnvironment(
    target,
    forceReinit: forceReinit,
  );
  if (!context.mounted) return result.success;

  if (result.needsStagingConfig) {
    final saved = await showStagingConfigDialog(context);
    if (saved == true && context.mounted) {
      return _performSwitch(
        context,
        AdminEnv.staging,
        navigateAfter: navigateAfter,
        forceReinit: true,
      );
    }
    return false;
  }

  if (!result.success) {
    showGlassToast(
      context,
      result.errorMessage ?? 'Gagal menukar pangkalan data.',
      isError: true,
    );
    return false;
  }

  showGlassToast(
    context,
    'Disambungkan ke ${target.label} (${AdminEnvService.instance.activeConfig.projectRef})',
  );

  if (navigateAfter && context.mounted) {
    if (result.isAuthenticated) {
      context.go('/admin');
    } else {
      context.go('/login');
    }
  }
  return true;
}
