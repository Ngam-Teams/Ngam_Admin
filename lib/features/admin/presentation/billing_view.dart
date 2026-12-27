import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'widgets/stat_card.dart';
import '../../../core/services/admin_env_service.dart';
import '../../../widgets/glass_toast.dart';

class BillingView extends StatelessWidget {
  const BillingView({super.key});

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
          } else if (status == 'unpaid') {
            unpaidCount++;
          }
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 160),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Live stat cards row computed directly from billing_invoices
              LayoutBuilder(
                builder: (context, constraints) {
                  final isDesktop = constraints.maxWidth > 800;
                  final cards = [
                    StatCard(
                      label: 'Collected Platform Fees',
                      value: 'RM ${totalPaid.toStringAsFixed(2)}',
                      subtitle: '$unpaidCount unpaid invoice(s)',
                      icon: HugeIcons.strokeRoundedChartIncrease,
                      accentColor: const Color(0xFF44CF6C),
                    ),
                    StatCard(
                      label: 'Billed Merchants',
                      value: '${uniqueBusinesses.length}',
                      subtitle: '${invoices.length} total billing record(s)',
                      icon: HugeIcons.strokeRoundedStore01,
                      accentColor: const Color(0xFF6C63FF),
                    ),
                    StatCard(
                      label: 'Waived Fees (Grace Period)',
                      value: 'RM ${totalWaived.toStringAsFixed(2)}',
                      subtitle: 'Merchant launch incentive',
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
                                  padding: EdgeInsets.only(left: e.key == 0 ? 20 : 0),
                                  child: e.value,
                                ),
                              ))
                          .toList(),
                    );
                  } else {
                    return Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      children: cards
                          .map((c) => SizedBox(width: double.infinity, child: c))
                          .toList(),
                    );
                  }
                },
              ),

              const SizedBox(height: 32),

              // Platform Fee & CHIP Asia Status Cards
              LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth > 800) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildSettingsCard()),
                        const SizedBox(width: 24),
                        Expanded(child: _buildChipAsiaStatusCard(context)),
                      ],
                    );
                  } else {
                    return Column(
                      children: [
                        _buildSettingsCard(),
                        const SizedBox(height: 24),
                        _buildChipAsiaStatusCard(context),
                      ],
                    );
                  }
                },
              ),

              const SizedBox(height: 32),

              // Recent Invoices Table
              const Text(
                'Billing Invoices',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 16),
              _buildTransactionsTable(context, snapshot),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSettingsCard() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 15,
            offset: const Offset(0, 8),
          )
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(28.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.orangeAccent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const HugeIcon(
                    icon: HugeIcons.strokeRoundedSettings01,
                    color: Colors.orangeAccent,
                    size: 28,
                    strokeWidth: 2,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF2A2A2E), Color(0xFF202024)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '2.0%',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(width: 8),
                      Text(
                        'FEE',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            const Text(
              'Global Platform Fee',
              style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.bold,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Baseline commission applied to verified CHIP Asia settlements. Adjust per-merchant overrides in Business Directory.',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.65),
                fontSize: 15,
                height: 1.4,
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
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xFF1A2226), Color(0xFF1D353C), Color(0xFF24474F)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 20,
            offset: const Offset(0, 10),
          )
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -20,
            top: -20,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(28.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const HugeIcon(
                      icon: HugeIcons.strokeRoundedInvoice01,
                      color: Colors.white,
                      size: 32,
                      strokeWidth: 2,
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.circle, color: Colors.amberAccent, size: 8),
                          SizedBox(width: 6),
                          Text(
                            'CHIP Collect (Webhook Active)',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const Text(
                  'CHIP Asia Gateway',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Exclusive gateway for Ngam Stay & Store payments (FPX, DuitNow QR & Cards) with RSA-SHA256 webhook verification. Legacy Billplz has been decommissioned.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.8),
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 20),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () async {
                    final uri = Uri.tryParse('https://portal.chip-in.asia');
                    final isSafeScheme =
                        uri != null && (uri.scheme == 'https' || uri.scheme == 'http');
                    if (isSafeScheme && await canLaunchUrl(uri)) {
                      await launchUrl(uri, mode: LaunchMode.externalApplication);
                    } else if (context.mounted) {
                      showGlassToast(context, 'Unable to open CHIP Asia Portal', isError: true);
                    }
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Open CHIP Portal',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                        ),
                        SizedBox(width: 8),
                        Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 18),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _updateInvoiceStatus(
    BuildContext context,
    Map<String, dynamic> invoice, {
    required String newStatus,
    bool waive = false,
  }) async {
    try {
      await AdminEnvService.instance.client
          .from('billing_invoices')
          .update({
            'status': newStatus,
            'is_waived': waive,
          })
          .eq('id', invoice['id']);

      if (context.mounted) {
        showGlassToast(
          context,
          waive ? 'Invoice marked as waived.' : 'Invoice marked as paid.',
        );
      }
    } catch (e) {
      if (context.mounted) {
        showGlassToast(
          context,
          'Error updating invoice: $e',
          isError: true,
          customColor: Colors.orange,
        );
      }
    }
  }

  Widget _buildTransactionsTable(
    BuildContext context,
    AsyncSnapshot<List<Map<String, dynamic>>> snapshot,
  ) {
    if (snapshot.hasError) {
      return Center(
        child: Text(
          'Error loading invoices: ${snapshot.error}',
          style: const TextStyle(color: Colors.redAccent),
        ),
      );
    }

    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Center(child: CircularProgressIndicator());
    }

    final invoices = snapshot.data ?? const <Map<String, dynamic>>[];

    if (invoices.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32.0),
          child: Text(
            'No billing invoices recorded yet.',
            style: TextStyle(color: Colors.white54, fontSize: 16),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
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
            columnSpacing: 48,
            horizontalMargin: 24,
            headingRowHeight: 56,
            dataRowMinHeight: 64,
            dataRowMaxHeight: 64,
            headingRowColor: WidgetStateProperty.all(
              Colors.black.withValues(alpha: 0.2),
            ),
            dataRowColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.hovered)) {
                return Colors.white.withValues(alpha: 0.04);
              }
              return Colors.transparent;
            }),
            columns: const [
              DataColumn(label: Text('Date', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600))),
              DataColumn(label: Text('Business ID', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600))),
              DataColumn(label: Text('Volume', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600))),
              DataColumn(label: Text('Amount', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600))),
              DataColumn(label: Text('Status', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600))),
              DataColumn(label: Text('Action', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600))),
            ],
            rows: invoices.map((inv) {
              final isWaived = inv['is_waived'] == true;
              final status = (inv['status'] ?? '').toString().toLowerCase();
              final bizStr = (inv['business_id'] ?? '').toString();
              final shortBiz = bizStr.length >= 8 ? '${bizStr.substring(0, 8)}...' : bizStr;

              Widget amountWidget;
              if (isWaived) {
                amountWidget = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'RM ${inv['amount_due']}',
                      style: const TextStyle(
                        color: Colors.white54,
                        fontWeight: FontWeight.w500,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                    const Text(
                      'Free (Waived)',
                      style: TextStyle(
                        color: Colors.greenAccent,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ],
                );
              } else {
                amountWidget = Text(
                  'RM ${inv['amount_due']}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                );
              }

              Widget actionWidget;
              if (status == 'unpaid' && !isWaived) {
                actionWidget = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ElevatedButton(
                      onPressed: () => _updateInvoiceStatus(context, inv, newStatus: 'paid'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        minimumSize: const Size(0, 34),
                      ),
                      child: const Text('Mark Paid', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => _updateInvoiceStatus(context, inv, newStatus: 'waived', waive: true),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.greenAccent,
                        minimumSize: const Size(0, 34),
                      ),
                      child: const Text('Waive'),
                    ),
                  ],
                );
              } else {
                actionWidget = const Text(
                  'Settled',
                  style: TextStyle(color: Colors.white38, fontSize: 12),
                );
              }

              return DataRow(cells: [
                DataCell(Text(
                  inv['billing_month'].toString().split(' ')[0],
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.6)),
                )),
                DataCell(Text(
                  shortBiz,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
                )),
                DataCell(Text(
                  '${inv['transaction_volume'] ?? 0} Tx',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.8)),
                )),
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
    Color color;
    switch (status.toLowerCase()) {
      case 'paid':
      case 'waived':
        color = Colors.greenAccent;
        break;
      case 'unpaid':
        color = Colors.amber;
        break;
      default:
        color = Colors.white54;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        status,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
