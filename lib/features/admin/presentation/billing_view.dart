import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/admin_env_service.dart';
import '../../../widgets/glass_toast.dart';
import 'widgets/stat_card.dart';

class BillingView extends StatefulWidget {
  const BillingView({super.key});

  @override
  State<BillingView> createState() => _BillingViewState();
}

class _BillingViewState extends State<BillingView> {
  final NumberFormat _currFmt =
      NumberFormat.currency(locale: 'en_MY', symbol: 'RM ');

  Map<String, String> _businessNames = {};
  double? _defaultPlatformFee;

  @override
  void initState() {
    super.initState();
    _loadMetadata();
  }

  Future<void> _loadMetadata() async {
    final client = AdminEnvService.instance.client;
    try {
      final results = await Future.wait<dynamic>([
        client.from('businesses').select('id, business_name, platform_fee_percent'),
        client
            .from('platform_settings')
            .select('default_platform_fee_percent')
            .eq('id', 'global')
            .maybeSingle()
            .catchError((_) => null),
      ]);

      final bizList = (results[0] as List).whereType<Map>().toList();
      final names = <String, String>{};
      double feeSum = 0.0;
      for (final b in bizList) {
        final id = (b['id'] ?? '').toString();
        final nm = (b['business_name'] ?? '').toString().trim();
        if (id.isNotEmpty && nm.isNotEmpty) names[id] = nm;
        feeSum += (b['platform_fee_percent'] as num?)?.toDouble() ?? 2.0;
      }

      final settingsRow = results[1] as Map?;
      final globalFee =
          (settingsRow?['default_platform_fee_percent'] as num?)?.toDouble() ??
              (bizList.isNotEmpty ? (feeSum / bizList.length) : 3.5);

      if (mounted) {
        setState(() {
          _businessNames = names;
          _defaultPlatformFee = globalFee;
        });
      }
    } catch (_) {}
  }

  Future<void> _updateInvoiceStatus(
    BuildContext context,
    Map<String, dynamic> invoice, {
    required String newStatus,
    bool waive = false,
  }) async {
    try {
      final client = AdminEnvService.instance.client;
      await client.from('billing_invoices').update({
        'status': newStatus,
        'is_waived': waive,
        if (newStatus == 'paid') 'paid_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', invoice['id']);

      try {
        final user = client.auth.currentUser;
        await client.from('audit_logs').insert({
          'business_id': invoice['business_id'],
          'actor_user_id': user?.id,
          'actor_email': user?.email,
          'actor_role': 'super_admin',
          'action': waive ? 'admin_waive_invoice' : 'admin_mark_invoice_paid',
          'severity': 'info',
          'target_type': 'billing_invoice',
          'target_id': invoice['id']?.toString(),
          'description': waive
              ? 'Super Admin mengecualikan invois ${invoice['id']}'
              : 'Super Admin menandakan invois ${invoice['id']} sebagai dibayar',
        });
      } catch (_) {}

      if (context.mounted) {
        showGlassToast(
          context,
          waive
              ? 'Invois ditandakan sebagai dikecualikan (Waived).'
              : 'Invois ditandakan sebagai dibayar (Paid).',
        );
      }
    } catch (e) {
      if (context.mounted) {
        showGlassToast(
          context,
          'Ralat mengemas kini invois: $e',
          isError: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: AdminEnvService.instance.client
          .from('billing_invoices')
          .stream(primaryKey: ['id'])
          .order('billing_month', ascending: false),
      builder: (context, snapshot) {
        final invoices = snapshot.data ?? const <Map<String, dynamic>>[];

        double totalPaid = 0;
        double totalWaived = 0;
        int unpaidCount = 0;
        final uniqueBusinesses = <String>{};

        for (final inv in invoices) {
          final amt = (inv['amount_due'] as num?)?.toDouble() ?? 0.0;
          final isWaived = inv['is_waived'] == true;
          final status = (inv['status'] ?? '').toString().toLowerCase();
          final bizId = (inv['business_id'] ?? '').toString();
          if (bizId.isNotEmpty) uniqueBusinesses.add(bizId);

          if (isWaived || status == 'waived') {
            totalWaived += amt;
          } else if (status == 'paid') {
            totalPaid += amt;
          } else if (status == 'unpaid' || status == 'overdue') {
            unpaidCount++;
          }
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 160),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final isDesktop = constraints.maxWidth > 800;
                  final cards = [
                    StatCard(
                      label: 'Kutipan Yuran Platform',
                      value: _currFmt.format(totalPaid),
                      subtitle: '$unpaidCount belum dibayar',
                      icon: HugeIcons.strokeRoundedChartIncrease,
                      accentColor: const Color(0xFF10B981),
                      badgeColor: unpaidCount > 0
                          ? const Color(0xFFF59E0B)
                          : const Color(0xFF10B981),
                    ),
                    StatCard(
                      label: 'Premis Dibilkan',
                      value: '${uniqueBusinesses.length}',
                      subtitle: '${invoices.length} rekod invois',
                      icon: HugeIcons.strokeRoundedStore01,
                      accentColor: const Color(0xFF6C63FF),
                    ),
                    StatCard(
                      label: 'Yuran Dikecualikan (Waived)',
                      value: _currFmt.format(totalWaived),
                      subtitle: 'Insentif / Tempoh Rahmat',
                      icon: HugeIcons.strokeRoundedGift,
                      accentColor: const Color(0xFF4ECDC4),
                    ),
                  ];

                  if (isDesktop) {
                    return Row(
                      children: cards
                          .asMap()
                          .entries
                          .map((e) => Expanded(
                                child: Padding(
                                  padding:
                                      EdgeInsets.only(left: e.key == 0 ? 0 : 16),
                                  child: e.value,
                                ),
                              ))
                          .toList(),
                    );
                  } else {
                    return Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      children: cards
                          .map((c) => SizedBox(width: double.infinity, child: c))
                          .toList(),
                    );
                  }
                },
              ),
              const SizedBox(height: 28),
              LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth > 800) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildSettingsCard()),
                        const SizedBox(width: 20),
                        Expanded(child: _buildChipAsiaStatusCard(context)),
                      ],
                    );
                  } else {
                    return Column(
                      children: [
                        _buildSettingsCard(),
                        const SizedBox(height: 18),
                        _buildChipAsiaStatusCard(context),
                      ],
                    );
                  }
                },
              ),
              const SizedBox(height: 28),
              const Text(
                'Invois Bil Bulanan',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 14),
              _buildTransactionsTable(context, snapshot),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSettingsCard() {
    final feeText = _defaultPlatformFee != null
        ? '${_defaultPlatformFee!.toStringAsFixed(2)}%'
        : '—';

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: Colors.orangeAccent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const HugeIcon(
                    icon: HugeIcons.strokeRoundedSettings01,
                    color: Colors.orangeAccent,
                    size: 24,
                    strokeWidth: 2,
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.12)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        feeText,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'ASAS',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            const Text(
              'Kadar Komisen Platform Global',
              style: TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Kadar asas diambil terus daripada tetapan pangkalan data. Anda boleh mengubah kadar asas pada Kawalan Platform atau override setiap premis di Pengurusan Pelan.',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.65),
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChipAsiaStatusCard(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          colors: [Color(0xFF1A2226), Color(0xFF1D353C), Color(0xFF24474F)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const HugeIcon(
                  icon: HugeIcons.strokeRoundedInvoice01,
                  color: Colors.white,
                  size: 28,
                  strokeWidth: 2,
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HugeIcon(
                        icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                        color: Color(0xFF10B981),
                        size: 13,
                      ),
                      SizedBox(width: 5),
                      Text(
                        'CHIP Collect (RSA-SHA256)',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            const Text(
              'Gerbang Pembayaran CHIP Asia',
              style: TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Gerbang pembayaran rasmi untuk Ngam Stay & Store (FPX, DuitNow QR & Kad) dengan pengesahan tandatangan webhook RSA-SHA256. Billplz legasi telah ditamatkan.',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.8),
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 16),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () async {
                final uri = Uri.tryParse('https://portal.chip-in.asia');
                if (uri != null && await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                } else if (context.mounted) {
                  showGlassToast(
                    context,
                    'Tidak dapat membuka Portal CHIP Asia',
                    isError: true,
                  );
                }
              },
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Buka Portal CHIP Asia',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    SizedBox(width: 8),
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedArrowRight01,
                      color: Colors.white,
                      size: 16,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTransactionsTable(
    BuildContext context,
    AsyncSnapshot<List<Map<String, dynamic>>> snapshot,
  ) {
    if (snapshot.hasError) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.redAccent.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
        ),
        child: Text(
          'Gagal memuatkan invois: ${snapshot.error}',
          style: const TextStyle(color: Colors.redAccent),
        ),
      );
    }

    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final invoices = snapshot.data ?? const <Map<String, dynamic>>[];

    if (invoices.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white10),
        ),
        child: const Center(
          child: Text(
            'Belum ada invois bil bulanan direkodkan.',
            style: TextStyle(color: Colors.white54, fontSize: 14.5),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Theme(
          data: Theme.of(context).copyWith(
            dividerColor: Colors.white.withValues(alpha: 0.05),
          ),
          child: DataTable(
            columnSpacing: 34,
            horizontalMargin: 22,
            headingRowHeight: 54,
            dataRowMinHeight: 62,
            dataRowMaxHeight: 62,
            headingRowColor: WidgetStateProperty.all(
              Colors.black.withValues(alpha: 0.2),
            ),
            columns: const [
              DataColumn(
                  label: Text('Bulan Bil',
                      style: TextStyle(
                          color: Colors.white70, fontWeight: FontWeight.w600))),
              DataColumn(
                  label: Text('Premis',
                      style: TextStyle(
                          color: Colors.white70, fontWeight: FontWeight.w600))),
              DataColumn(
                  label: Text('Transaksi',
                      style: TextStyle(
                          color: Colors.white70, fontWeight: FontWeight.w600))),
              DataColumn(
                  label: Text('Jumlah',
                      style: TextStyle(
                          color: Colors.white70, fontWeight: FontWeight.w600))),
              DataColumn(
                  label: Text('Status',
                      style: TextStyle(
                          color: Colors.white70, fontWeight: FontWeight.w600))),
              DataColumn(
                  label: Text('Tindakan',
                      style: TextStyle(
                          color: Colors.white70, fontWeight: FontWeight.w600))),
            ],
            rows: invoices.map((inv) {
              final isWaived = inv['is_waived'] == true;
              final status = (inv['status'] ?? 'draft').toString().toLowerCase();
              final bizId = (inv['business_id'] ?? '').toString();
              final bizLabel = _businessNames[bizId] ??
                  (bizId.length >= 8 ? '${bizId.substring(0, 8)}…' : bizId);
              final amt = (inv['amount_due'] as num?)?.toDouble() ?? 0.0;
              final txCount = (inv['transaction_count'] as num?)?.toInt() ??
                  (inv['transaction_volume'] as num?)?.toInt() ??
                  0;
              final monthRaw = (inv['billing_month'] ?? '').toString();
              final monthStr = monthRaw.isNotEmpty
                  ? monthRaw.split(' ').first.split('T').first
                  : '—';

              final Widget amountWidget = isWaived
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          _currFmt.format(amt),
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                        const Text(
                          'Percuma (Waived)',
                          style: TextStyle(
                            color: Color(0xFF10B981),
                            fontWeight: FontWeight.w700,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    )
                  : Text(
                      _currFmt.format(amt),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    );

              final Widget actionWidget =
                  (status == 'unpaid' || status == 'overdue') && !isWaived
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ElevatedButton(
                              onPressed: () => _updateInvoiceStatus(
                                context,
                                inv,
                                newStatus: 'paid',
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF10B981),
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 12),
                                minimumSize: const Size(0, 32),
                              ),
                              child: const Text('Tanda Dibayar',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700)),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () => _updateInvoiceStatus(
                                context,
                                inv,
                                newStatus: 'waived',
                                waive: true,
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFF4ECDC4),
                                minimumSize: const Size(0, 32),
                              ),
                              child: const Text('Kecualikan'),
                            ),
                          ],
                        )
                      : const Text(
                          'Selesai',
                          style: TextStyle(color: Colors.white38, fontSize: 12),
                        );

              return DataRow(cells: [
                DataCell(Text(monthStr,
                    style:
                        TextStyle(color: Colors.white.withValues(alpha: 0.65)))),
                DataCell(Text(bizLabel,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600))),
                DataCell(Text('$txCount Tx',
                    style:
                        TextStyle(color: Colors.white.withValues(alpha: 0.8)))),
                DataCell(amountWidget),
                DataCell(_buildStatusBadge(status)),
                DataCell(actionWidget),
              ]);
            }).toList(),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    final Color color = switch (status.toLowerCase()) {
      'paid' || 'waived' => const Color(0xFF10B981),
      'unpaid' => Colors.amber,
      'overdue' => Colors.redAccent,
      _ => Colors.white54,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        status.toUpperCase(),
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
