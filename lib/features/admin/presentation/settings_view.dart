import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/router/app_router.dart';
import '../../../core/services/admin_env_service.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/services/web_image_recovery.dart';
import '../../../widgets/env_switcher_widget.dart';
import '../../../widgets/glass_toast.dart';
import '../../../widgets/liquid_glass_compat.dart';

class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  LiquidGlassSettings _getGlassSettings() {
    return const LiquidGlassSettings(
      thickness: 0.1,
      blur: 20,
      refractiveIndex: 1.0,
      glassColor: Colors.transparent,
      lightAngle: 45.0,
      lightIntensity: 0.1,
      ambientStrength: 1.0,
      saturation: 1.0,
      chromaticAberration: 0.0,
    );
  }

  String _formatIsoDate(String? iso) {
    if (iso == null || iso.trim().isEmpty) return 'Tiada rekod';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    return DateFormat('dd MMM yyyy, hh:mm a').format(dt);
  }

  Future<void> _showAccountDetailsDialog(
    BuildContext context,
    User user,
  ) async {
    final env = AdminEnvService.instance.currentEnv;
    final fullName = (user.userMetadata?['full_name'] ??
            user.email?.split('@').first ??
            'Super Admin')
        .toString()
        .trim();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141827),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Row(
          children: [
            HugeIcon(
              icon: HugeIcons.strokeRoundedUserEdit01,
              color: Color(0xFF6C63FF),
              size: 22,
            ),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Butiran Akaun Super Admin',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _infoRow('Nama', fullName),
              const Divider(color: Colors.white10, height: 18),
              _infoRow('E-mel', user.email ?? '-'),
              const Divider(color: Colors.white10, height: 18),
              _infoRow('Peranan', 'super_admin (Disahkan RLS)'),
              const Divider(color: Colors.white10, height: 18),
              _infoRow('Persekitaran', '${env.label} (${AdminEnvService.instance.activeConfig.projectRef})'),
              const Divider(color: Colors.white10, height: 18),
              _infoRow('Log Masuk Terakhir', _formatIsoDate(user.lastSignInAt)),
              const Divider(color: Colors.white10, height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(
                    width: 112,
                    child: Text(
                      'User ID',
                      style: TextStyle(color: Colors.white54, fontSize: 12.5),
                    ),
                  ),
                  Expanded(
                    child: SelectableText(
                      user.id,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Salin UID',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: user.id));
                      showGlassToast(context, 'UID berjaya disalin.');
                    },
                    icon: const HugeIcon(
                      icon: HugeIcons.strokeRoundedCopy01,
                      color: Color(0xFF9C96FF),
                      size: 16,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup', style: TextStyle(color: Colors.white70)),
          ),
        ],
      ),
    );
  }

  Future<void> _showSecurityDialog(BuildContext context, User? user) async {
    final envSvc = AdminEnvService.instance;
    final hasProd = await envSvc.hasStoredSessionFor(AdminEnv.production);
    final hasStaging = await envSvc.hasStoredSessionFor(AdminEnv.staging);
    if (!context.mounted) return;

    bool sendingReset = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          backgroundColor: const Color(0xFF141827),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: const Row(
            children: [
              HugeIcon(
                icon: HugeIcons.strokeRoundedShield01,
                color: Color(0xFF4ECDC4),
                size: 22,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Privasi dan Keselamatan',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sessionBadgeRow('Sesi Production', hasProd),
                const SizedBox(height: 8),
                _sessionBadgeRow('Sesi Staging', hasStaging),
                const SizedBox(height: 16),
                if (user?.email != null) ...[
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: sendingReset
                          ? null
                          : () async {
                              setModalState(() => sendingReset = true);
                              try {
                                await envSvc.client.auth
                                    .resetPasswordForEmail(user!.email!);
                                if (context.mounted) {
                                  showGlassToast(
                                    context,
                                    'Pautan tetapan semula kata laluan dihantar ke ${user.email}.',
                                    type: GlassToastType.success,
                                  );
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  showGlassToast(
                                    context,
                                    'Gagal menghantar e-mel reset: $e',
                                    isError: true,
                                  );
                                }
                              } finally {
                                if (ctx.mounted) {
                                  setModalState(() => sendingReset = false);
                                }
                              }
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.2)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const HugeIcon(
                        icon: HugeIcons.strokeRoundedLockKey,
                        color: Color(0xFF9C96FF),
                        size: 16,
                      ),
                      label: Text(
                        sendingReset
                            ? 'Menghantar...'
                            : 'Hantar E-mel Reset Kata Laluan',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      WebImageRecovery.clearLocalImageCache();
                      resetSuperAdminGuardCache();
                      Navigator.pop(ctx);
                      showGlassToast(
                        context,
                        'Cache imej tempatan dan pengawal sesi berjaya dibersihkan.',
                        type: GlassToastType.success,
                      );
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4ECDC4),
                      side: BorderSide(
                        color: const Color(0xFF4ECDC4).withValues(alpha: 0.4),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const HugeIcon(
                      icon: HugeIcons.strokeRoundedRefresh,
                      color: Color(0xFF4ECDC4),
                      size: 16,
                    ),
                    label: const Text(
                      'Kosongkan Cache Tempatan',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child:
                  const Text('Tutup', style: TextStyle(color: Colors.white70)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sessionBadgeRow(String label, bool active) {
    final color = active ? const Color(0xFF10B981) : Colors.white38;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 13)),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.4)),
          ),
          child: Text(
            active ? 'Sesi Aktif' : 'Tiada Sesi',
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _infoRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 112,
          child: Text(
            label,
            style: const TextStyle(color: Colors.white54, fontSize: 12.5),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141827),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Log Keluar',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        content: const Text(
          'Log keluar akan menamatkan sesi Ngam Admin pada kedua-dua persekitaran Production dan Staging. Teruskan?',
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log Keluar'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      resetSuperAdminGuardCache();
      await AdminEnvService.instance.signOutAll();
      if (context.mounted) {
        context.go('/login');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = AdminEnvService.instance.client;
    return StreamBuilder<AuthState>(
      stream: client.auth.onAuthStateChange,
      builder: (context, _) {
        final user = client.auth.currentUser;
        final isSignedIn = user != null;
        final displayName = isSignedIn
            ? (user.userMetadata?['full_name'] ??
                    user.email?.split('@').first ??
                    'Super Admin')
                .toString()
                .trim()
            : 'Mod Tetamu';

        return SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                children: [
                  const SizedBox(height: 16),

                  // ─── Header Profil ───────────────────────────
                  Center(
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: isSignedIn
                                  ? [
                                      const Color(0xFF6C63FF)
                                          .withValues(alpha: 0.7),
                                      const Color(0xFF4ECDC4)
                                          .withValues(alpha: 0.7),
                                    ]
                                  : [
                                      const Color(0xFFF59E0B)
                                          .withValues(alpha: 0.6),
                                      Colors.white24,
                                    ],
                            ),
                          ),
                          child: const CircleAvatar(
                            radius: 44,
                            backgroundColor: Color(0xFF141422),
                            child: HugeIcon(
                              icon: HugeIcons.strokeRoundedUser,
                              color: Colors.white,
                              size: 36,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          displayName,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.3,
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 4),
                          decoration: BoxDecoration(
                            color: (isSignedIn
                                    ? const Color(0xFF6C63FF)
                                    : const Color(0xFFF59E0B))
                                .withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: (isSignedIn
                                      ? const Color(0xFF6C63FF)
                                      : const Color(0xFFF59E0B))
                                  .withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            isSignedIn ? 'SUPER ADMIN' : 'BELUM LOG MASUK',
                            style: TextStyle(
                              color: isSignedIn
                                  ? const Color(0xFFA5A0FF)
                                  : const Color(0xFFFBBF24),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          user?.email ??
                              'Sila log masuk untuk akses data langsung',
                          style: TextStyle(
                            color: isSignedIn ? Colors.white70 : Colors.white54,
                            fontSize: 13.5,
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 26),
                      ],
                    ),
                  ),

                  // ─── Pangkalan Data dan Persekitaran ───────────────────
                  _buildSectionHeader('PANGKALAN DATA'),
                  ValueListenableBuilder<AdminEnv>(
                    valueListenable: AdminEnvService.instance.envNotifier,
                    builder: (context, env, _) {
                      final cfg = AdminEnvService.instance.activeConfig;
                      final accent = AdminEnvColors.accentFor(env);
                      return _buildGlassSection(
                        Column(
                          children: [
                            _buildSettingsTile(
                              HugeIcons.strokeRoundedDatabase01,
                              'Persekitaran Aktif',
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: accent.withValues(alpha: 0.45),
                                      ),
                                    ),
                                    child: Text(
                                      '${env.shortTag} · ${cfg.projectRef}',
                                      style: TextStyle(
                                        color: accent,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  HugeIcon(
                                    icon: HugeIcons.strokeRoundedArrowRight01,
                                    size: 16,
                                    color: Colors.white.withValues(alpha: 0.45),
                                  ),
                                ],
                              ),
                              onTap: () => showEnvSwitcherSheet(context),
                            ),
                            Divider(
                              color: Colors.white.withValues(alpha: 0.08),
                              height: 1,
                            ),
                            _buildSettingsTile(
                              HugeIcons.strokeRoundedSettings02,
                              'Konfigurasi Kredensial Staging',
                              onTap: () => showStagingConfigDialog(context),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 22),

                  // ─── Akaun dan Keselamatan ─────────────────────────────
                  _buildSectionHeader('AKAUN'),
                  _buildGlassSection(
                    Column(
                      children: [
                        _buildSettingsTile(
                          HugeIcons.strokeRoundedUserEdit01,
                          'Butiran Akaun',
                          onTap: isSignedIn
                              ? () => _showAccountDetailsDialog(context, user)
                              : () => context.go('/login'),
                        ),
                        Divider(
                          color: Colors.white.withValues(alpha: 0.08),
                          height: 1,
                        ),
                        _buildSettingsTile(
                          HugeIcons.strokeRoundedShield01,
                          'Privasi dan Keselamatan',
                          onTap: () => _showSecurityDialog(context, user),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),

                  // ─── Sistem dan Kemas Kini ─────────────────────────────
                  _buildSectionHeader('SISTEM'),
                  _buildGlassSection(
                    Column(
                      children: [
                        _buildSettingsTile(
                          HugeIcons.strokeRoundedCloudDownload,
                          'Versi Aplikasi',
                          trailing: ValueListenableBuilder<String>(
                            valueListenable: AppUpdateService.versionNotifier,
                            builder: (context, ver, _) {
                              return ValueListenableBuilder<AppReleaseInfo?>(
                                valueListenable:
                                    AppUpdateService.availableUpdateNotifier,
                                builder: (context, update, _) {
                                  final hasUpdate = update != null;
                                  final Color statusColor = hasUpdate
                                      ? Colors.amberAccent
                                      : const Color(0xFF10B981);
                                  return Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: statusColor.withValues(
                                            alpha: hasUpdate ? 0.16 : 0.12,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(20),
                                          border: Border.all(
                                            color: statusColor.withValues(
                                              alpha: hasUpdate ? 0.45 : 0.30,
                                            ),
                                          ),
                                        ),
                                        child: Text(
                                          hasUpdate
                                              ? 'Kemas Kini v${update.version}'
                                              : 'v$ver · TERKINI',
                                          style: TextStyle(
                                            color: statusColor,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      HugeIcon(
                                        icon:
                                            HugeIcons.strokeRoundedArrowRight01,
                                        size: 16,
                                        color: Colors.white
                                            .withValues(alpha: 0.45),
                                      ),
                                    ],
                                  );
                                },
                              );
                            },
                          ),
                          onTap: () {
                            final update =
                                AppUpdateService.availableUpdateNotifier.value;
                            if (update != null) {
                              AppUpdateService.showUpdateDialog(
                                  context, update);
                            } else {
                              AppUpdateService.checkManually(context);
                            }
                          },
                        ),
                        Divider(
                          color: Colors.white.withValues(alpha: 0.08),
                          height: 1,
                        ),
                        _buildSettingsTile(
                          HugeIcons.strokeRoundedRefresh,
                          'Kosongkan Cache Imej Tempatan',
                          onTap: () {
                            WebImageRecovery.clearLocalImageCache();
                            showGlassToast(
                              context,
                              'Cache imej tempatan berjaya dibersihkan.',
                              type: GlassToastType.success,
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // ─── Butang Log Masuk / Log Keluar ───────────────────
                  if (isSignedIn)
                    _buildGlassButton(
                      context,
                      'Log Keluar',
                      Colors.redAccent,
                      () => _confirmSignOut(context),
                    )
                  else
                    _buildGlassButton(
                      context,
                      'Log Masuk Akaun Super Admin',
                      const Color(0xFF6C63FF),
                      () => context.go('/login'),
                    ),
                  const SizedBox(height: 120),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSectionHeader(String title) => Padding(
        padding: const EdgeInsets.only(left: 8, bottom: 10),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            title,
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
        ),
      );

  Widget _buildGlassSection(Widget child) {
    return GlassContainer(
      useOwnLayer: true,
      quality: GlassQuality.standard,
      shape: const LiquidRoundedSuperellipse(borderRadius: 24.0),
      settings: _getGlassSettings(),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(24.0),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.14),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: child,
      ),
    );
  }

  Widget _buildSettingsTile(
    dynamic icon,
    String title, {
    Widget? trailing,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: HugeIcon(
                  icon: icon,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (trailing != null)
                trailing
              else
                HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowRight01,
                  size: 16,
                  color: Colors.white.withValues(alpha: 0.45),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGlassButton(
    BuildContext context,
    String label,
    Color color,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      onTap: onTap,
      child: GlassContainer(
        useOwnLayer: true,
        quality: GlassQuality.standard,
        shape: const LiquidRoundedSuperellipse(borderRadius: 24.0),
        settings: _getGlassSettings(),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: color.withValues(alpha: 0.35),
              width: 1.0,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 15.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
