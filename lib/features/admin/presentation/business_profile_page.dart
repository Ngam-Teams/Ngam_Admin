// =============================================================================
// BusinessProfilePage
// Full-screen view of a business's complete live registration profile,
// compliance, settings, KYC status, real revenue/bookings/ratings, and
// Super Admin controls (Zero fake placeholders, WebGL-safe images).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../widgets/glass_toast.dart';
import '../../../widgets/liquid_glass_compat.dart';
import '../../../widgets/ngam_network_image.dart';
import '../data/api_service.dart';
import '../models/business_summary_model.dart';

class BusinessProfilePage extends StatefulWidget {
  final BusinessSummaryModel business;

  const BusinessProfilePage({super.key, required this.business});

  @override
  State<BusinessProfilePage> createState() => _BusinessProfilePageState();
}

class _BusinessProfilePageState extends State<BusinessProfilePage> {
  final ApiService _api = ApiService();
  final NumberFormat _currFmt =
      NumberFormat.currency(locale: 'en_MY', symbol: 'RM ');
  late final ScrollController _scrollController;

  late BusinessSummaryModel _business;
  bool _loading = true;
  Map<String, dynamic>? _fullProfile;

  @override
  void initState() {
    super.initState();
    _business = widget.business;
    _scrollController = ScrollController();
    _loadProfile();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    setState(() => _loading = true);
    try {
      final data = await _api.fetchBusinessFullProfile(_business.id);
      if (!mounted) return;
      setState(() {
        _fullProfile = data;
        if (data['business'] is BusinessSummaryModel) {
          _business = data['business'] as BusinessSummaryModel;
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showGlassToast(context, 'Gagal memuatkan profil penuh: $e', isError: true);
    }
  }

  Future<void> _launchPhone(String? phone) async {
    final clean = (phone ?? '').trim();
    if (clean.isEmpty) {
      showGlassToast(context, 'Nombor telefon tidak didaftarkan.',
          type: GlassToastType.warning);
      return;
    }
    final uri = Uri(scheme: 'tel', path: clean);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else if (mounted) {
      await Clipboard.setData(ClipboardData(text: clean));
      if (mounted) {
        showGlassToast(context, 'Nombor telefon disalin: $clean');
      }
    }
  }

  static LiquidGlassSettings _glass({double blur = 4.0}) => LiquidGlassSettings(
        thickness: 0.1,
        blur: blur,
        refractiveIndex: 1.0,
        glassColor: Colors.transparent,
        lightAngle: 45.0,
        lightIntensity: 0.1,
        ambientStrength: 1.0,
        saturation: 1.0,
        chromaticAberration: 0.0,
      );

  static Widget _glassCard({
    required Widget child,
    double radius = 16.0,
    EdgeInsetsGeometry? padding,
    Color? overrideColor,
    Color? overrideBorder,
  }) {
    return GlassContainer(
      useOwnLayer: true,
      quality: GlassQuality.standard,
      shape: LiquidRoundedSuperellipse(borderRadius: radius),
      settings: _glass(),
      child: Container(
        padding: padding,
        width: double.infinity,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          color: overrideColor ?? Colors.white.withValues(alpha: 0.05),
          border: Border.all(
            color: overrideBorder ?? Colors.white.withValues(alpha: 0.12),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: child,
      ),
    );
  }

  static Widget _sectionHeader(String title, dynamic icon, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, top: 4),
      child: Row(
        children: [
          HugeIcon(icon: icon, color: color, size: 18, strokeWidth: 2.0),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
        ],
      ),
    );
  }

  static Widget _field(
    String label,
    String? value, {
    bool isMonospace = false,
    bool copyable = false,
    BuildContext? context,
  }) {
    final trimmed = value?.trim() ?? '';
    final isMissing = trimmed.isEmpty;
    final display = isMissing ? '—' : trimmed;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 148,
            child: Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.45),
                fontSize: 12,
              ),
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    display,
                    style: TextStyle(
                      color: isMissing
                          ? Colors.white.withValues(alpha: 0.25)
                          : Colors.white,
                      fontFamily: isMonospace ? 'monospace' : null,
                      fontSize: 12.5,
                      fontWeight:
                          isMissing ? FontWeight.w400 : FontWeight.w600,
                      fontStyle:
                          isMissing ? FontStyle.italic : FontStyle.normal,
                    ),
                  ),
                ),
                if (copyable && !isMissing && context != null) ...[
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: trimmed));
                      showGlassToast(
                        context,
                        '$label disalin!',
                        duration: const Duration(seconds: 2),
                      );
                    },
                    child: const HugeIcon(
                      icon: HugeIcons.strokeRoundedCopy01,
                      color: Colors.cyanAccent,
                      size: 14,
                      strokeWidth: 2.1,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget _divider() =>
      Divider(color: Colors.white.withValues(alpha: 0.06), height: 1);

  static Widget _buildMiniStat(String label, String value, dynamic icon) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        HugeIcon(icon: icon, color: const Color(0xFF42A5F5), size: 18),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.5),
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  static Widget _chip(String label, Color color, [dynamic icon]) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              HugeIcon(icon: icon, color: color, size: 12),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      );

  String _formatDate(DateTime dt) =>
      DateFormat('yyyy-MM-dd').format(dt.toLocal());

  String _formatOperatingHours(dynamic raw) {
    if (raw is! Map || raw.isEmpty) return 'Belum dikonfigurasi';
    final entries = <String>[];
    raw.forEach((k, v) {
      if (v is Map) {
        final closed = v['closed'] == true || v['is_closed'] == true;
        final open = v['open'] ?? v['start'] ?? '';
        final close = v['close'] ?? v['end'] ?? '';
        entries.add(closed ? '$k: Tutup' : '$k: $open–$close');
      } else if (v != null && v.toString().trim().isNotEmpty) {
        entries.add('$k: $v');
      }
    });
    return entries.isEmpty ? 'Belum dikonfigurasi' : entries.join('\n');
  }

  Widget _buildLogoAvatar(String? url, double size) {
    final initial = _business.businessName.isNotEmpty
        ? _business.businessName[0].toUpperCase()
        : 'N';
    final fallback = Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [Color(0xFF6C63FF), Color(0xFF42A5F5)],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.42,
          fontWeight: FontWeight.w900,
        ),
      ),
    );

    if (url == null || url.trim().isEmpty) return fallback;
    return ClipOval(
      child: NgamNetworkImage(
        imageUrl: url,
        width: size,
        height: size,
        cacheWidth: 200,
        fit: BoxFit.cover,
        errorBuilder: (_) => fallback,
        placeholderBuilder: (_) => fallback,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final business = _business;
    const categoryColor = Color(0xFF42A5F5);

    final statusColor = switch (business.status.toLowerCase()) {
      'active' => const Color(0xFF10B981),
      'suspended' => Colors.redAccent,
      _ => Colors.amberAccent,
    };

    final kycColor = switch (business.kycStatus.toLowerCase()) {
      'verified' => const Color(0xFF10B981),
      'pending' => Colors.amberAccent,
      'rejected' => Colors.redAccent,
      _ => Colors.white54,
    };

    final comp = _fullProfile?['compliance'] as Map<String, dynamic>?;
    final settings = _fullProfile?['settings'] as Map<String, dynamic>?;
    final balance = _fullProfile?['balance'] as Map<String, dynamic>?;
    final invoices =
        (_fullProfile?['invoices'] as List<Map<String, dynamic>>?) ?? const [];
    final latestInvoice = invoices.isNotEmpty ? invoices.first : null;

    final totalRev = (_fullProfile?['totalRevenue'] as double?) ?? 0.0;
    final avgRating = (_fullProfile?['avgRating'] as double?) ?? 0.0;
    final reviewCount = (_fullProfile?['reviewCount'] as int?) ?? 0;
    final ordersCount = (_fullProfile?['ordersCount'] as int?) ?? 0;
    final bookingsCount = (_fullProfile?['bookingsCount'] as int?) ?? 0;
    final customersCount = (_fullProfile?['customersCount'] as int?) ?? 0;
    final availBal =
        ((balance?['available_balance_cents'] as num?)?.toDouble() ?? 0.0) /
            100.0;
    final pendingBal =
        ((balance?['pending_payout_cents'] as num?)?.toDouble() ?? 0.0) / 100.0;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A14),
      body: CustomScrollView(
        controller: _scrollController,
        slivers: [
          SliverAppBar(
            expandedHeight: 250.0,
            pinned: true,
            backgroundColor: const Color(0xFF0A0A14),
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              icon: const HugeIcon(
                icon: HugeIcons.strokeRoundedArrowLeft01,
                color: Colors.white,
                size: 20,
              ),
              onPressed: () => Navigator.of(context).pop(),
            ),
            actions: [
              IconButton(
                tooltip: 'Hubungi Premis',
                onPressed: () => _launchPhone(business.phone),
                icon: const HugeIcon(
                  icon: HugeIcons.strokeRoundedCall02,
                  color: Color(0xFF10B981),
                  size: 19,
                ),
              ),
              IconButton(
                tooltip: 'Segar Semula',
                onPressed: _loadProfile,
                icon: const HugeIcon(
                  icon: HugeIcons.strokeRoundedRefresh,
                  color: Colors.white70,
                  size: 18,
                ),
              ),
              IconButton(
                tooltip: 'Tindakan Super Admin',
                onPressed: () => _showAdminActionsMenu(context),
                icon: const HugeIcon(
                  icon: HugeIcons.strokeRoundedSettings01,
                  color: Colors.white,
                  size: 19,
                ),
              ),
              const SizedBox(width: 6),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (business.coverUrl != null &&
                      business.coverUrl!.isNotEmpty)
                    NgamNetworkImage(
                      imageUrl: business.coverUrl!,
                      cacheWidth: 960,
                      fit: BoxFit.cover,
                      errorBuilder: (_) => _defaultCoverBg(categoryColor),
                      placeholderBuilder: (_) => _defaultCoverBg(categoryColor),
                    )
                  else
                    _defaultCoverBg(categoryColor),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          const Color(0xFF0A0A14).withValues(alpha: 0.35),
                          const Color(0xFF0A0A14).withValues(alpha: 0.72),
                          const Color(0xFF0A0A14),
                        ],
                        stops: const [0.0, 0.6, 1.0],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 16,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.25),
                              width: 2,
                            ),
                          ),
                          child: _buildLogoAvatar(business.logoUrl, 60),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                business.businessName,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  _chip(
                                    business.tierDisplayName.toUpperCase(),
                                    const Color(0xFF42A5F5),
                                    HugeIcons.strokeRoundedCrown,
                                  ),
                                  _chip(
                                    business.status.toUpperCase(),
                                    statusColor,
                                  ),
                                  _chip(
                                    'KYC: ${business.kycStatus.toUpperCase()}',
                                    kycColor,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // Real Performance Summary
                _glassCard(
                  radius: 20,
                  padding: const EdgeInsets.all(18),
                  child: _loading
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: Color(0xFF42A5F5),
                            ),
                          ),
                        )
                      : Column(
                          children: [
                            const Text(
                              'JUMLAH HASIL TERKUMPUL (DATA SEBENAR)',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.1,
                              ),
                            ),
                            const SizedBox(height: 6),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _currFmt.format(totalRev),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Container(
                              height: 1,
                              color: Colors.white.withValues(alpha: 0.1),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                _buildMiniStat(
                                  'Penilaian',
                                  reviewCount > 0
                                      ? '${avgRating.toStringAsFixed(1)} ($reviewCount)'
                                      : 'Tiada',
                                  HugeIcons.strokeRoundedStar,
                                ),
                                Container(
                                  width: 1,
                                  height: 32,
                                  color: Colors.white.withValues(alpha: 0.1),
                                ),
                                _buildMiniStat(
                                  'Tempahan / Pesanan',
                                  '${bookingsCount + ordersCount}',
                                  HugeIcons.strokeRoundedCalendar01,
                                ),
                                Container(
                                  width: 1,
                                  height: 32,
                                  color: Colors.white.withValues(alpha: 0.1),
                                ),
                                _buildMiniStat(
                                  'Pelanggan Unik',
                                  '$customersCount',
                                  HugeIcons.strokeRoundedUserGroup,
                                ),
                              ],
                            ),
                          ],
                        ),
                ),
                const SizedBox(height: 22),

                // Section 1: Core Identity
                _sectionHeader(
                  'IDENTITI TERAS',
                  HugeIcons.strokeRoundedBuilding01,
                  const Color(0xFF42A5F5),
                ),
                _glassCard(
                  radius: 18,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _field('Business ID', business.id,
                          isMonospace: true, copyable: true, context: context),
                      _divider(),
                      _field('Nama Premis', business.businessName),
                      _divider(),
                      _field('Handle', business.businessHandle),
                      _divider(),
                      _field('Sektor / Industri', business.displaySector),
                      _divider(),
                      _field('No. SSM', business.registrationNumber,
                          copyable: true, context: context),
                      _divider(),
                      _field('No. SST', business.sstNumber),
                      _divider(),
                      _field('Status KYC', business.kycStatus.toUpperCase()),
                      _divider(),
                      _field('Tarikh Daftar', _formatDate(business.createdAt)),
                      _divider(),
                      _field('Owner UID', business.ownerUserId,
                          isMonospace: true, copyable: true, context: context),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Section 2: Location
                _sectionHeader(
                  'LOKASI',
                  HugeIcons.strokeRoundedLocation01,
                  const Color(0xFF42A5F5),
                ),
                _glassCard(
                  radius: 18,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _field('Alamat', business.addressLine),
                      _divider(),
                      _field('Bandar', business.city),
                      _divider(),
                      _field('Negeri', business.state),
                      _divider(),
                      _field('Poskod', business.postcode),
                      _divider(),
                      _field('Negara', business.country),
                      _divider(),
                      _field('Latitud', business.latitude?.toStringAsFixed(6)),
                      _divider(),
                      _field('Longitud', business.longitude?.toStringAsFixed(6)),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Section 3: Contact
                _sectionHeader(
                  'HUBUNGI',
                  HugeIcons.strokeRoundedCall,
                  const Color(0xFF42A5F5),
                ),
                _glassCard(
                  radius: 18,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _field('Telefon', business.phone,
                          copyable: true, context: context),
                      if (business.ownerEmail != null) ...[
                        _divider(),
                        _field('E-mel Log Masuk (Pemilik)', business.ownerEmail,
                            copyable: true, context: context),
                      ],
                      if (business.email != null &&
                          (business.ownerEmail == null ||
                              business.hasDistinctBusinessEmail)) ...[
                        _divider(),
                        _field('E-mel Kedai', business.email,
                            copyable: true, context: context),
                      ] else if (business.ownerEmail == null) ...[
                        _divider(),
                        _field('E-mel Kedai', business.email,
                            copyable: true, context: context),
                      ],
                      _divider(),
                      _field('Laman Web', business.website,
                          copyable: true, context: context),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Section 4: Compliance & Banking
                _sectionHeader(
                  'PEMATUHAN & PERBANKAN',
                  HugeIcons.strokeRoundedMoney02,
                  const Color(0xFFF59E0B),
                ),
                _glassCard(
                  radius: 18,
                  padding: const EdgeInsets.all(16),
                  overrideColor: Colors.amber.withValues(alpha: 0.04),
                  overrideBorder: Colors.amber.withValues(alpha: 0.14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          'Sulit — dipaparkan kepada Super Admin sahaja (dari business_compliance & merchant_balances)',
                          style: TextStyle(
                            color: Colors.amber.withValues(alpha: 0.7),
                            fontSize: 11,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                      _field('Nama Bank', comp?['bank_name']?.toString()),
                      _divider(),
                      _field('Pemegang Akaun',
                          comp?['account_holder']?.toString()),
                      _divider(),
                      _field('No. Akaun', comp?['account_number']?.toString(),
                          isMonospace: true, copyable: true, context: context),
                      _divider(),
                      _field('No. KWSP (EPF)', comp?['epf_number']?.toString(),
                          isMonospace: true),
                      _divider(),
                      _field('No. PERKESO', comp?['socso_number']?.toString(),
                          isMonospace: true),
                      _divider(),
                      _field('No. SIP (EIS)', comp?['eis_number']?.toString(),
                          isMonospace: true),
                      _divider(),
                      _field('Baki Tersedia', _currFmt.format(availBal)),
                      _divider(),
                      _field('Payout Tertangguh', _currFmt.format(pendingBal)),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Section 5: Business Settings
                _sectionHeader(
                  'TETAPAN OPERASI',
                  HugeIcons.strokeRoundedSettings01,
                  const Color(0xFF42A5F5),
                ),
                _glassCard(
                  radius: 18,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _field(
                        'Status Halal',
                        settings == null
                            ? null
                            : (settings['is_halal'] == true ? 'Ya (Halal)' : 'Tidak'),
                      ),
                      _divider(),
                      _field('Bilangan Kerusi / Stesen',
                          settings?['total_chairs']?.toString()),
                      _divider(),
                      _field(
                        'Tempoh Slot',
                        settings?['slot_duration'] != null
                            ? '${settings!['slot_duration']} minit'
                            : null,
                      ),
                      _divider(),
                      _field(
                        'Waktu Operasi',
                        _formatOperatingHours(settings?['operating_hours']),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Section 6: Subscription & Billing
                _sectionHeader(
                  'LANGGANAN & BIL',
                  HugeIcons.strokeRoundedCrown,
                  const Color(0xFF42A5F5),
                ),
                _glassCard(
                  radius: 18,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _field('Pelan Aktif', business.tierDisplayName),
                      _divider(),
                      _field('Harga Pelan', business.monthlyPriceLabel),
                      _divider(),
                      _field('Kadar Komisen Platform',
                          '${business.platformFeePercent.toStringAsFixed(2)}%'),
                      _divider(),
                      _field('Status Akaun', business.status.toUpperCase()),
                      _divider(),
                      _field(
                        'Invois Terakhir',
                        latestInvoice != null
                            ? '${_currFmt.format((latestInvoice['amount_due'] as num?)?.toDouble() ?? 0.0)} (${(latestInvoice['status'] ?? '-').toString().toUpperCase()} · ${latestInvoice['billing_month'] ?? ''})'
                            : 'Tiada rekod invois',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),

                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: _glassCard(
                    radius: 18,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: const Center(
                      child: Text(
                        'Tutup',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _defaultCoverBg(Color accent) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.25),
            const Color(0xFF1A1A2E),
            const Color(0xFF0A0A14),
          ],
        ),
      ),
    );
  }

  void _showAdminActionsMenu(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return GlassContainer(
          useOwnLayer: true,
          quality: GlassQuality.standard,
          shape: const LiquidRoundedSuperellipse(borderRadius: 24.0),
          settings: const LiquidGlassSettings(
            thickness: 0.1,
            blur: 15.0,
            refractiveIndex: 1.0,
            glassColor: Colors.transparent,
          ),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: const Color(0xFF141422).withValues(alpha: 0.94),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
              ),
            ),
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Tindakan Super Admin',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ListTile(
                    leading: const HugeIcon(
                      icon: HugeIcons.strokeRoundedGift,
                      color: Colors.white70,
                      size: 22,
                    ),
                    title: const Text('Tetapkan ke Ngam Starter (RM 0)',
                        style: TextStyle(color: Colors.white)),
                    onTap: () async {
                      Navigator.pop(sheetCtx);
                      await _performAction(
                          () => _api.upgradeBusiness(_business.id, 'starter'));
                    },
                  ),
                  ListTile(
                    leading: const HugeIcon(
                      icon: HugeIcons.strokeRoundedCrown,
                      color: Color(0xFF42A5F5),
                      size: 22,
                    ),
                    title: const Text('Naik Taraf ke Ngam Pro (RM 49)',
                        style: TextStyle(color: Colors.white)),
                    onTap: () async {
                      Navigator.pop(sheetCtx);
                      await _performAction(
                          () => _api.upgradeBusiness(_business.id, 'pro'));
                    },
                  ),
                  ListTile(
                    leading: const HugeIcon(
                      icon: HugeIcons.strokeRoundedDiamond,
                      color: Color(0xFFA855F7),
                      size: 22,
                    ),
                    title: const Text('Naik Taraf ke Ngam Enterprise (RM 129)',
                        style: TextStyle(color: Colors.white)),
                    onTap: () async {
                      Navigator.pop(sheetCtx);
                      await _performAction(() =>
                          _api.upgradeBusiness(_business.id, 'enterprise'));
                    },
                  ),
                  const Divider(color: Colors.white12),
                  if (_business.isSuspended)
                    ListTile(
                      leading: const HugeIcon(
                        icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                        color: Color(0xFF10B981),
                        size: 22,
                      ),
                      title: const Text('Aktifkan Semula Premis',
                          style: TextStyle(color: Color(0xFF10B981))),
                      onTap: () async {
                        Navigator.pop(sheetCtx);
                        await _performAction(
                            () => _api.reactivateBusiness(_business.id));
                      },
                    )
                  else
                    ListTile(
                      leading: const HugeIcon(
                        icon: HugeIcons.strokeRoundedLock,
                        color: Colors.redAccent,
                        size: 22,
                      ),
                      title: const Text('Gantung Akaun Premis',
                          style: TextStyle(color: Colors.redAccent)),
                      onTap: () async {
                        Navigator.pop(sheetCtx);
                        await _performAction(
                            () => _api.suspendBusiness(_business.id));
                      },
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _performAction(Future<void> Function() action) async {
    try {
      await action();
      if (!mounted) return;
      showGlassToast(context, 'Tindakan berjaya disimpan.');
      await _loadProfile();
    } catch (e) {
      if (mounted) {
        showGlassToast(context, 'Ralat: $e', isError: true);
      }
    }
  }
}
