// =============================================================================
// BusinessActionMenu
// Popup dropdown for Super Admin actions: Suspend / Reactivate / Tier / Fee.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../data/api_service.dart';
import '../../models/business_summary_model.dart';
import '../../../../widgets/glass_toast.dart';

class BusinessActionMenu extends StatelessWidget {
  final BusinessSummaryModel business;
  final ApiService apiService;
  final VoidCallback onActionComplete;

  const BusinessActionMenu({
    super.key,
    required this.business,
    required this.apiService,
    required this.onActionComplete,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_BusinessAction>(
      icon: const HugeIcon(
        icon: HugeIcons.strokeRoundedMoreVerticalCircle01,
        color: Colors.white70,
        size: 18,
        strokeWidth: 2.1,
      ),
      color: const Color(0xFF1A1C2C),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      onSelected: (action) => _handleAction(context, action),
      itemBuilder: (_) => [
        if (!business.isSuspended)
          _menuItem(
            _BusinessAction.suspend,
            'Gantung Akaun',
            HugeIcons.strokeRoundedCancel01,
            Colors.redAccent,
          ),
        if (business.isSuspended)
          _menuItem(
            _BusinessAction.reactivate,
            'Aktifkan Semula',
            HugeIcons.strokeRoundedCheckmarkCircle02,
            const Color(0xFF10B981),
          ),
        _menuItem(
          _BusinessAction.setStarter,
          'Pelan → Ngam Starter (RM 0)',
          HugeIcons.strokeRoundedGift,
          Colors.white70,
        ),
        _menuItem(
          _BusinessAction.upgradePro,
          'Pelan → Ngam Pro (RM 49)',
          HugeIcons.strokeRoundedCrown,
          const Color(0xFF42A5F5),
        ),
        _menuItem(
          _BusinessAction.upgradeEnterprise,
          'Pelan → Enterprise (RM 129)',
          HugeIcons.strokeRoundedDiamond,
          const Color(0xFFA855F7),
        ),
        _menuItem(
          _BusinessAction.inspect,
          'Semak Sesi Premis',
          HugeIcons.strokeRoundedUserAccount,
          const Color(0xFF4ECDC4),
        ),
      ],
    );
  }

  PopupMenuItem<_BusinessAction> _menuItem(
    _BusinessAction value,
    String label,
    dynamic icon,
    Color color,
  ) {
    return PopupMenuItem<_BusinessAction>(
      value: value,
      child: Row(
        children: [
          HugeIcon(icon: icon, color: color, size: 17, strokeWidth: 2.1),
          const SizedBox(width: 10),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 13.5)),
        ],
      ),
    );
  }

  Future<void> _handleAction(BuildContext context, _BusinessAction action) async {
    try {
      switch (action) {
        case _BusinessAction.suspend:
          final confirmed = await _confirmDialog(
            context,
            title: 'Gantung Premis?',
            message:
                'Adakah anda pasti mahu menggantung "${business.businessName}"? Status akaun akan ditukar kepada SUSPENDED.',
            confirmLabel: 'Gantung',
            confirmColor: Colors.redAccent,
          );
          if (confirmed != true) return;
          await apiService.suspendBusiness(business.id);
          if (!context.mounted) return;
          showGlassToast(
            context,
            '${business.businessName} telah digantung.',
            type: GlassToastType.warning,
          );

        case _BusinessAction.reactivate:
          await apiService.reactivateBusiness(business.id);
          if (!context.mounted) return;
          showGlassToast(
            context,
            '${business.businessName} telah diaktifkan semula.',
          );

        case _BusinessAction.setStarter:
          await apiService.upgradeBusiness(business.id, 'starter');
          if (!context.mounted) return;
          showGlassToast(
            context,
            'Pelan ${business.businessName} ditukar ke Ngam Starter.',
          );

        case _BusinessAction.upgradePro:
          await apiService.upgradeBusiness(business.id, 'pro');
          if (!context.mounted) return;
          showGlassToast(
            context,
            'Pelan ${business.businessName} dinaik taraf ke Ngam Pro.',
          );

        case _BusinessAction.upgradeEnterprise:
          await apiService.upgradeBusiness(business.id, 'enterprise');
          if (!context.mounted) return;
          showGlassToast(
            context,
            'Pelan ${business.businessName} dinaik taraf ke Ngam Enterprise.',
          );

        case _BusinessAction.inspect:
          final session = await apiService.getBusinessSession(business.id);
          if (!context.mounted) return;
          _showInspectionDialog(context, session);
          return;
      }

      onActionComplete();
    } catch (e) {
      if (!context.mounted) return;
      showGlassToast(
        context,
        'Ralat: $e',
        isError: true,
      );
    }
  }

  Future<bool?> _confirmDialog(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    required Color confirmColor,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161826),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(title,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
        content: Text(message, style: const TextStyle(color: Colors.white70, fontSize: 13.5)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: confirmColor,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel, style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  void _showInspectionDialog(
      BuildContext context, Map<String, dynamic> session) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161826),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Butiran Sesi Premis',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              (session['business_name'] ?? session['id']).toString(),
              style: const TextStyle(
                color: Color(0xFF4ECDC4),
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'ID: ${session['id']}',
              style: const TextStyle(
                  color: Colors.white60, fontSize: 12, fontFamily: 'monospace'),
            ),
            const SizedBox(height: 4),
            Text(
              'Status: ${(session['status'] ?? '-').toString().toUpperCase()} • Pelan: ${(session['business_subscription_tier'] ?? '-').toString().toUpperCase()}',
              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
            const SizedBox(height: 4),
            Text(
              'Komisen Platform: ${session['platform_fee_percent'] ?? 2.0}% • KYC: ${(session['kyc_status'] ?? 'unverified').toString().toUpperCase()}',
              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup', style: TextStyle(color: Color(0xFF4ECDC4))),
          ),
        ],
      ),
    );
  }
}

enum _BusinessAction {
  suspend,
  reactivate,
  setStarter,
  upgradePro,
  upgradeEnterprise,
  inspect,
}
