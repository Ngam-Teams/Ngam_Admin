import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/router/app_router.dart';
import '../../../core/services/admin_env_service.dart';
import '../../../core/services/web_image_recovery.dart';
import '../../../widgets/glass_toast.dart';
import '../data/api_service.dart';

class SystemControlView extends StatefulWidget {
  final VoidCallback? onBack;
  final bool standalone;

  const SystemControlView({
    super.key,
    this.onBack,
    this.standalone = false,
  });

  @override
  State<SystemControlView> createState() => _SystemControlViewState();
}

class _SystemControlViewState extends State<SystemControlView> {
  final ApiService _api = ApiService();

  bool _loading = true;
  bool _saving = false;
  bool _checkingHealth = false;
  bool _settingsTableMissing = false;
  String? _error;

  bool _maintenanceMode = false;
  bool _gatewayKillSwitch = false;
  bool _posOfflineForced = false;
  bool _signupLocked = false;
  DateTime? _lastUpdatedAt;

  final TextEditingController _maintenanceMessageController =
      TextEditingController();
  final TextEditingController _defaultFeeController =
      TextEditingController(text: '3.50');

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _maintenanceMessageController.dispose();
    _defaultFeeController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    setState(() {
      _loading = true;
      _error = null;
      _settingsTableMissing = false;
    });
    try {
      final row = await _api.fetchPlatformSettings();
      if (!mounted) return;
      if (row != null) {
        _maintenanceMode = row['maintenance_mode'] == true;
        _gatewayKillSwitch = row['payment_gateway_frozen'] == true;
        _posOfflineForced = row['pos_offline_forced'] == true;
        _signupLocked = row['merchant_signup_locked'] == true;
        _maintenanceMessageController.text = (row['maintenance_message'] ??
                'Sistem Ngam sedang menjalani penyelenggaraan berjadual. Sila cuba sebentar lagi.')
            .toString();
        final fee = (row['default_platform_fee_percent'] as num?)?.toDouble() ??
            3.5;
        _defaultFeeController.text = fee.toStringAsFixed(2);
        _lastUpdatedAt =
            DateTime.tryParse((row['updated_at'] ?? '').toString())?.toLocal();
      } else {
        _maintenanceMessageController.text =
            'Sistem Ngam sedang menjalani penyelenggaraan berjadual. Sila cuba sebentar lagi.';
      }
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString();
      setState(() {
        _loading = false;
        _settingsTableMissing = msg.contains('platform_settings') ||
            msg.contains('42P01') ||
            msg.contains('PGRST205');
        _error = msg;
      });
    }
  }

  Future<void> _saveSettings({String? customToast}) async {
    final fee = double.tryParse(_defaultFeeController.text.trim());
    if (fee == null || fee < 0 || fee > 30) {
      showGlassToast(
        context,
        'Kadar komisen asas mestilah antara 0 hingga 30%.',
        type: GlassToastType.warning,
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final saved = await _api.savePlatformSettings(
        maintenanceMode: _maintenanceMode,
        maintenanceMessage: _maintenanceMessageController.text,
        paymentGatewayFrozen: _gatewayKillSwitch,
        posOfflineForced: _posOfflineForced,
        merchantSignupLocked: _signupLocked,
        defaultPlatformFeePercent: fee,
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _lastUpdatedAt =
            DateTime.tryParse((saved['updated_at'] ?? '').toString())
                ?.toLocal();
      });
      showGlassToast(
        context,
        customToast ??
            'Tetapan platform berjaya disimpan ke ${AdminEnvService.instance.currentEnv.label}!',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showGlassToast(
        context,
        'Gagal menyimpan tetapan: $e',
        isError: true,
      );
    }
  }

  Future<void> _runLiveDbCheck() async {
    setState(() => _checkingHealth = true);
    try {
      final m = await _api.fetchRealDbHealth();
      if (!mounted) return;
      final mb = m['db_size_mb'] ??
          (((m['db_size_bytes'] as num?)?.toDouble() ?? 0) / (1024 * 1024))
              .toStringAsFixed(2);
      final conns = m['active_connections'] ?? 0;
      final latency = m['latency_ms'] ?? 0;
      showGlassToast(
        context,
        'DB ${AdminEnvService.instance.activeConfig.projectRef} sihat • Saiz $mb MB • $conns sambungan aktif • Ping ${latency}ms',
      );
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'Semakan DB gagal: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _checkingHealth = false);
    }
  }

  Future<void> _openSupabaseBackups() async {
    final ref = AdminEnvService.instance.activeConfig.projectRef;
    final uri = Uri.parse(
      'https://supabase.com/dashboard/project/$ref/database/backups/scheduled',
    );
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      showGlassToast(context, 'Tidak dapat membuka konsol Supabase.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final anyActive = _maintenanceMode ||
        _gatewayKillSwitch ||
        _posOfflineForced ||
        _signupLocked;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _loadSettings,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(context),
              const SizedBox(height: 18),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 64),
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFFEF4444)),
                  ),
                )
              else if (_settingsTableMissing)
                _buildMigrationRequiredBanner()
              else if (_error != null)
                _buildErrorBanner()
              else ...[
                if (anyActive)
                  _buildCriticalWarningBanner()
                else
                  _buildSystemNormalBanner(),
                const SizedBox(height: 22),

                const Text(
                  'Suis Kecemasan Platform (Disimpan Kekal dalam DB)',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),

                _buildSwitchTile(
                  title: 'Mod Penyelenggaraan Global',
                  subtitle:
                      'Paparkan notis penyelenggaraan & sekat transaksi baru pada ekosistem Ngam.',
                  icon: HugeIcons.strokeRoundedAlertCircle,
                  color: const Color(0xFFEF4444),
                  value: _maintenanceMode,
                  onChanged: (val) {
                    setState(() => _maintenanceMode = val);
                    _saveSettings(
                      customToast: val
                          ? 'MOD PENYELENGGARAAN DIAKTIFKAN di DB!'
                          : 'Mod Penyelenggaraan dinyahaktifkan.',
                    );
                  },
                ),
                if (_maintenanceMode) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                      border:
                          Border.all(color: Colors.red.withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Mesej Hebahan untuk Pengguna:',
                          style: TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _maintenanceMessageController,
                          maxLines: 2,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13),
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: Colors.black38,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerRight,
                          child: ElevatedButton(
                            onPressed: _saving ? null : () => _saveSettings(),
                            child: const Text('Simpan Mesej'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),

                _buildSwitchTile(
                  title: 'Bekukan Payment Gateway (CHIP Asia / DuitNow)',
                  subtitle:
                      'Hentikan pembayaran online sementara jika gerbang pembayaran mengalami gangguan.',
                  icon: HugeIcons.strokeRoundedCreditCardPos,
                  color: const Color(0xFFF59E0B),
                  value: _gatewayKillSwitch,
                  onChanged: (val) {
                    setState(() => _gatewayKillSwitch = val);
                    _saveSettings(
                      customToast: val
                          ? 'Payment Gateway dibekukan dalam pangkalan data!'
                          : 'Payment Gateway dibuka semula.',
                    );
                  },
                ),
                const SizedBox(height: 12),

                _buildSwitchTile(
                  title: 'Paksa Mod POS Offline',
                  subtitle:
                      'Arahkan terminal POS beroperasi dalam mod lokal sementara bagi kurangkan beban DB.',
                  icon: HugeIcons.strokeRoundedWifiDisconnected01,
                  color: const Color(0xFF3B82F6),
                  value: _posOfflineForced,
                  onChanged: (val) {
                    setState(() => _posOfflineForced = val);
                    _saveSettings();
                  },
                ),
                const SizedBox(height: 12),

                _buildSwitchTile(
                  title: 'Kunci Pendaftaran Peniaga Baru',
                  subtitle:
                      'Halang pendaftaran akaun perniagaan baru buat sementara waktu.',
                  icon: HugeIcons.strokeRoundedLock,
                  color: const Color(0xFF8B5CF6),
                  value: _signupLocked,
                  onChanged: (val) {
                    setState(() => _signupLocked = val);
                    _saveSettings();
                  },
                ),
                const SizedBox(height: 18),

                // Global Default Platform Fee Card
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(18),
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.10)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF4ECDC4).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const HugeIcon(
                          icon: HugeIcons.strokeRoundedPercent,
                          color: Color(0xFF4ECDC4),
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Kadar Komisen Asas Global (%)',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Rujukan yuran asas platform pada papan Bil & Hasil',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 84,
                        child: TextField(
                          controller: _defaultFeeController,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                          decoration: InputDecoration(
                            suffixText: '%',
                            suffixStyle:
                                const TextStyle(color: Color(0xFF4ECDC4)),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 10),
                            filled: true,
                            fillColor: Colors.black26,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: _saving ? null : () => _saveSettings(),
                        child: const Text('Simpan'),
                      ),
                    ],
                  ),
                ),

                if (_lastUpdatedAt != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Kemas kini terakhir: ${DateFormat('dd MMM yyyy, hh:mm a').format(_lastUpdatedAt!)}',
                    style: const TextStyle(color: Colors.white38, fontSize: 11.5),
                  ),
                ],

                const SizedBox(height: 26),
                const Text(
                  'Operasi Penyelenggaraan Sebenar (DevOps)',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),

                _buildActionButton(
                  title: 'Uji Kesihatan & Ping Pangkalan Data Semasa',
                  subtitle:
                      'Jalankan RPC get_db_health_metrics terus pada ${AdminEnvService.instance.activeConfig.projectRef}',
                  icon: HugeIcons.strokeRoundedDatabase01,
                  buttonText: _checkingHealth ? 'Menyemak...' : 'Semak DB',
                  buttonColor: const Color(0xFF10B981),
                  isLoading: _checkingHealth,
                  onTap: _runLiveDbCheck,
                ),
                const SizedBox(height: 12),

                _buildActionButton(
                  title: 'Sandaran & Pemulihan Supabase (Scheduled Backups)',
                  subtitle:
                      'Buka konsol rasmi sandaran PostgreSQL untuk projek ${AdminEnvService.instance.activeConfig.projectRef}',
                  icon: HugeIcons.strokeRoundedCloudDownload,
                  buttonText: 'Buka Supabase',
                  buttonColor: const Color(0xFF38BDF8),
                  isLoading: false,
                  onTap: _openSupabaseBackups,
                ),
                const SizedBox(height: 12),

                _buildActionButton(
                  title: 'Kosongkan Cache Imej WebGL & Sesi Lokal Konsol',
                  subtitle:
                      'Bersihkan cache memori imej pelayar & sahkan semula pengawal peranan super_admin',
                  icon: HugeIcons.strokeRoundedClean,
                  buttonText: 'Bersihkan Cache',
                  buttonColor: const Color(0xFF6C63FF),
                  isLoading: false,
                  onTap: () {
                    WebImageRecovery.clearLocalImageCache();
                    resetSuperAdminGuardCache();
                    showGlassToast(
                      context,
                      'Cache imej & cache pengesahan lokal telah dibersihkan.',
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Row(
      children: [
        if (widget.standalone &&
            (widget.onBack != null || Navigator.canPop(context))) ...[
          IconButton(
            icon: const HugeIcon(
              icon: HugeIcons.strokeRoundedArrowLeft01,
              color: Colors.white,
              size: 20,
            ),
            onPressed: widget.onBack ?? () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: 4),
        ],
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFEF4444).withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0xFFEF4444).withValues(alpha: 0.3),
            ),
          ),
          child: const HugeIcon(
            icon: HugeIcons.strokeRoundedShield01,
            color: Color(0xFFEF4444),
            size: 20,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.standalone)
                const Text(
                  'Platform Kill-Switch & Controls',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
              Text(
                'Kawalan kecemasan & penyelenggaraan terus pada DB ${AdminEnvService.instance.currentEnv.label} (${AdminEnvService.instance.activeConfig.projectRef})',
                style: const TextStyle(color: Colors.white60, fontSize: 12.5),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: _loadSettings,
          tooltip: 'Muat semula',
          icon: const HugeIcon(
            icon: HugeIcons.strokeRoundedRefresh,
            color: Colors.white70,
            size: 18,
          ),
        ),
      ],
    );
  }

  Widget _buildMigrationRequiredBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Jadual `platform_settings` Belum Dijalankan pada DB Ini',
            style: TextStyle(
              color: Color(0xFFFBBF24),
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Sila jalankan migrasi SQL `20261228_admin_full_parity_and_real_data_rpcs.sql` dalam Supabase SQL Editor untuk mengaktifkan suis kecemasan kekal pada pangkalan data ini.',
            style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.45),
          ),
          const SizedBox(height: 12),
          ElevatedButton(onPressed: _loadSettings, child: const Text('Semak Semula')),
        ],
      ),
    );
  }

  Widget _buildErrorBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.redAccent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.redAccent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
          const SizedBox(height: 10),
          ElevatedButton(onPressed: _loadSettings, child: const Text('Cuba Semula')),
        ],
      ),
    );
  }

  Widget _buildCriticalWarningBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFEF4444).withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEF4444), width: 1.4),
      ),
      child: const Row(
        children: [
          HugeIcon(
            icon: HugeIcons.strokeRoundedAlert02,
            color: Color(0xFFEF4444),
            size: 24,
          ),
          SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'PERHATIAN: SUIS KECEMASAN AKTIF',
                  style: TextStyle(
                    color: Color(0xFFEF4444),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 3),
                Text(
                  'Satu atau lebih suis kawalan platform sedang aktif dalam pangkalan data.',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSystemNormalBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF10B981).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF10B981).withValues(alpha: 0.3),
        ),
      ),
      child: const Row(
        children: [
          HugeIcon(
            icon: HugeIcons.strokeRoundedCheckmarkCircle02,
            color: Color(0xFF10B981),
            size: 22,
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Status Kawalan Platform: Normal',
                  style: TextStyle(
                    color: Color(0xFF10B981),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Tiada suis sekatan atau mod penyelenggaraan aktif dalam DB.',
                  style: TextStyle(color: Colors.white60, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSwitchTile({
    required String title,
    required String subtitle,
    required dynamic icon,
    required Color color,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: value
                  ? color.withValues(alpha: 0.45)
                  : Colors.white.withValues(alpha: 0.08),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: HugeIcon(icon: icon, color: color, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.55),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Switch(
                value: value,
                onChanged: _saving ? null : onChanged,
                activeThumbColor: color,
                activeTrackColor: color.withValues(alpha: 0.35),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionButton({
    required String title,
    required String subtitle,
    required dynamic icon,
    required String buttonText,
    required Color buttonColor,
    required bool isLoading,
    required VoidCallback onTap,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: buttonColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: HugeIcon(icon: icon, color: buttonColor, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.55),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton(
                onPressed: isLoading ? null : onTap,
                style: ElevatedButton.styleFrom(
                  backgroundColor: buttonColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: isLoading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        buttonText,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
