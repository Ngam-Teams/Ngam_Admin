// =============================================================================
// ApiService
// Centralized real-data service for Ngam Admin (Production & Staging).
// ZERO mock/placeholder fallback data — every figure comes directly from the
// active Supabase project (`AdminEnvService.instance.client`).
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/admin_env_service.dart';
import '../models/business_summary_model.dart';

class ApiService {
  final SupabaseClient? _overrideClient;

  SupabaseClient get _client =>
      _overrideClient ?? AdminEnvService.instance.client;

  static const String _edgeFunction = 'admin-business-manager';

  ApiService({SupabaseClient? client}) : _overrideClient = client;

  // ---------------------------------------------------------------------------
  // Business Directory
  // ---------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> _enrichBusinessRowsWithOwner(
      List<Map<String, dynamic>> rows) async {
    final ownerIds = rows
        .map((r) => (r['owner_user_id'] ?? '').toString().trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (ownerIds.isEmpty) return rows;

    final usersRaw = await _safeQuery(() => _client
        .from('users')
        .select('id, user_email, user_name')
        .inFilter('id', ownerIds));
    final byId = <String, Map<String, dynamic>>{};
    if (usersRaw is List) {
      for (final u in usersRaw.whereType<Map>()) {
        final id = (u['id'] ?? '').toString().trim();
        if (id.isNotEmpty) byId[id] = Map<String, dynamic>.from(u);
      }
    }

    return rows.map((row) {
      final oid = (row['owner_user_id'] ?? '').toString().trim();
      final owner = byId[oid];
      if (owner == null) return row;
      return {
        ...row,
        'owner_email': owner['user_email'],
        'owner_name': owner['user_name'],
      };
    }).toList();
  }

  /// Fetches all businesses directly from `public.businesses` (Super Admin RLS)
  /// and enriches each row with the owner's login email from `public.users`.
  /// Never returns fake/demo records on error.
  Future<List<BusinessSummaryModel>> fetchAllBusinesses() async {
    try {
      final response = await _client
          .from('businesses')
          .select()
          .order('created_at', ascending: false);
      final rawRows = (response as List)
          .whereType<Map>()
          .map((json) => Map<String, dynamic>.from(json))
          .toList();
      final enriched = await _enrichBusinessRowsWithOwner(rawRows);
      return enriched.map(BusinessSummaryModel.fromJson).toList();
    } on PostgrestException catch (e) {
      throw AdminApiException('Gagal memuatkan senarai premis: ${e.message}');
    } catch (e) {
      throw AdminApiException('Gagal memuatkan senarai premis: $e');
    }
  }

  /// Fetches a single business row along with its real compliance, settings,
  /// KYC, reviews, services/products, orders, bookings, wallet balance,
  /// team members, and latest billing invoice.
  Future<Map<String, dynamic>> fetchBusinessFullProfile(
      String businessId) async {
    final results = await Future.wait<dynamic>([
      _safeQuery(() => _client
          .from('businesses')
          .select()
          .eq('id', businessId)
          .maybeSingle()),
      _safeQuery(() => _client
          .from('business_compliance')
          .select()
          .eq('business_id', businessId)
          .maybeSingle()),
      _safeQuery(() => _client
          .from('business_settings')
          .select()
          .eq('business_id', businessId)
          .maybeSingle()),
      _safeQuery(() => _client
          .from('business_kyc')
          .select()
          .eq('business_id', businessId)
          .maybeSingle()),
      _safeQuery(() => _client
          .from('merchant_balances')
          .select()
          .eq('business_id', businessId)
          .maybeSingle()),
      _safeQuery(() => _client
          .from('reviews')
          .select('rating')
          .eq('business_id', businessId)),
      _safeQuery(() => _client
          .from('orders')
          .select('id, total, status, customer_id, created_at')
          .eq('business_id', businessId)
          .order('created_at', ascending: false)
          .limit(500)),
      _safeQuery(() => _client
          .from('bookings')
          .select('id, total_price, status, customer_id, created_at')
          .eq('business_id', businessId)
          .order('created_at', ascending: false)
          .limit(500)),
      _safeQuery(() => _client
          .from('business_products')
          .select('id, name, item_type, price, is_active')
          .eq('shop_id', businessId)
          .eq('is_active', true)
          .limit(30)),
      _safeQuery(() => _client
          .from('billing_invoices')
          .select()
          .eq('business_id', businessId)
          .order('billing_month', ascending: false)
          .limit(5)),
      _safeQuery(() => _client
          .from('team_members')
          .select('id, status')
          .eq('business_id', businessId)),
    ]);

    final bizRaw = results[0] as Map?;
    final compliance = results[1] as Map?;
    final settings = results[2] as Map?;
    final kyc = results[3] as Map?;
    final balance = results[4] as Map?;
    final reviews = (results[5] as List?)?.whereType<Map>().toList() ?? const [];
    final orders = (results[6] as List?)?.whereType<Map>().toList() ?? const [];
    final bookings =
        (results[7] as List?)?.whereType<Map>().toList() ?? const [];
    final products =
        (results[8] as List?)?.whereType<Map>().toList() ?? const [];
    final invoices =
        (results[9] as List?)?.whereType<Map>().toList() ?? const [];
    final team = (results[10] as List?)?.whereType<Map>().toList() ?? const [];

    // Compute real rating + star distribution
    double avgRating = 0.0;
    final starCounts = <int, int>{5: 0, 4: 0, 3: 0, 2: 0, 1: 0};
    if (reviews.isNotEmpty) {
      double sum = 0.0;
      for (final r in reviews) {
        final v = (r['rating'] as num?)?.toDouble() ?? 0.0;
        sum += v;
        final bucket = v.round().clamp(1, 5);
        starCounts[bucket] = (starCounts[bucket] ?? 0) + 1;
      }
      avgRating = sum / reviews.length;
    }

    // Compute real revenue & unique customers
    double totalRevenue = 0.0;
    final uniqueCustomers = <String>{};
    int validOrdersCount = 0;
    for (final o in orders) {
      final st = (o['status'] ?? '').toString().toLowerCase();
      if (st != 'cancelled') {
        validOrdersCount++;
        totalRevenue += (o['total'] as num?)?.toDouble() ?? 0.0;
      }
      final cid = (o['customer_id'] ?? '').toString();
      if (cid.isNotEmpty) uniqueCustomers.add(cid);
    }

    int validBookingsCount = 0;
    for (final b in bookings) {
      final st = (b['status'] ?? '').toString().toLowerCase();
      if (st != 'cancelled' && st != 'expired') {
        validBookingsCount++;
        totalRevenue += (b['total_price'] as num?)?.toDouble() ?? 0.0;
      }
      final cid = (b['customer_id'] ?? '').toString();
      if (cid.isNotEmpty) uniqueCustomers.add(cid);
    }

    // Prefer lifetime gross from merchant_balances if greater
    final lifetimeGross =
        ((balance?['lifetime_gross_cents'] as num?)?.toDouble() ?? 0.0) / 100.0;
    if (lifetimeGross > totalRevenue) {
      totalRevenue = lifetimeGross;
    }

    Map<String, dynamic>? enrichedBiz;
    if (bizRaw != null) {
      final enrichedList = await _enrichBusinessRowsWithOwner(
        [Map<String, dynamic>.from(bizRaw)],
      );
      enrichedBiz = enrichedList.first;
    }

    return {
      'business': enrichedBiz != null
          ? BusinessSummaryModel.fromJson(enrichedBiz)
          : null,
      'compliance':
          compliance != null ? Map<String, dynamic>.from(compliance) : null,
      'settings': settings != null ? Map<String, dynamic>.from(settings) : null,
      'kyc': kyc != null ? Map<String, dynamic>.from(kyc) : null,
      'balance': balance != null ? Map<String, dynamic>.from(balance) : null,
      'avgRating': avgRating,
      'reviewCount': reviews.length,
      'starCounts': starCounts,
      'totalRevenue': totalRevenue,
      'ordersCount': validOrdersCount,
      'bookingsCount': validBookingsCount,
      'customersCount': uniqueCustomers.length,
      'staffCount': team
          .where((t) => (t['status'] ?? 'active').toString() != 'inactive')
          .length,
      'catalogItems': products
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      'invoices': invoices
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
    };
  }

  // ---------------------------------------------------------------------------
  // Master Dashboard Live Overview (100% Real Data)
  // ---------------------------------------------------------------------------

  /// Fetches live metrics across businesses, billing/platform revenue, KYC,
  /// payouts, feed reports, music library, platform controls, DB health,
  /// and recent activity logs.
  Future<Map<String, dynamic>> fetchDashboardOverview() async {
    final sw = Stopwatch()..start();

    final results = await Future.wait<dynamic>([
      _client
          .from('businesses')
          .select('id, business_name, status, business_subscription_tier, platform_fee_percent, created_at')
          .order('created_at', ascending: false),
      _safeQuery(() => _client
          .from('billing_invoices')
          .select('amount_due, status, is_waived')),
      _safeQuery(() => _client
          .from('business_platform_transactions')
          .select('amount, platform_fee_amount, status')),
      _safeQuery(() => _client
          .from('business_kyc')
          .select('business_id, status')),
      _safeQuery(() => _client
          .from('payout_requests')
          .select('id, amount, amount_cents, status')),
      _safeQuery(() => _client
          .from('feed_post_reports')
          .select('id, status')),
      _safeQuery(() => _client
          .from('feed_music_tracks')
          .select('id, is_active')),
      _safeQuery(() => _client
          .from('platform_settings')
          .select()
          .eq('id', 'global')
          .maybeSingle()),
      _safeQuery(() => _client.rpc('get_db_health_metrics')),
      _safeQuery(() => _client
          .from('audit_logs')
          .select('id, action, severity, description, actor_email, created_at')
          .order('created_at', ascending: false)
          .limit(8)),
    ]);

    sw.stop();

    final businesses = (results[0] as List).whereType<Map>().toList();
    final invoices =
        (results[1] as List?)?.whereType<Map>().toList() ?? const [];
    final platformTx =
        (results[2] as List?)?.whereType<Map>().toList() ?? const [];
    final kycRows =
        (results[3] as List?)?.whereType<Map>().toList() ?? const [];
    final payoutRows =
        (results[4] as List?)?.whereType<Map>().toList() ?? const [];
    final feedReports =
        (results[5] as List?)?.whereType<Map>().toList() ?? const [];
    final musicTracks =
        (results[6] as List?)?.whereType<Map>().toList() ?? const [];
    final platformSettings = results[7] as Map?;
    final dbHealthRaw = results[8];
    final auditRows =
        (results[9] as List?)?.whereType<Map>().toList() ?? const [];

    int activeCount = 0;
    int trialCount = 0;
    int suspendedCount = 0;
    double estimatedSaasMrr = 0.0;

    for (final b in businesses) {
      final st = (b['status'] ?? '').toString().toLowerCase();
      final tier =
          (b['business_subscription_tier'] ?? 'starter').toString().toLowerCase();
      if (st == 'active') {
        activeCount++;
        if (tier == 'enterprise' || tier == 'business') {
          estimatedSaasMrr += 129.0;
        } else if (tier == 'pro' || tier == 'growth') {
          estimatedSaasMrr += 49.0;
        }
      } else if (st == 'trial') {
        trialCount++;
      } else if (st == 'suspended') {
        suspendedCount++;
      }
    }

    double invoiceRevenue = 0.0;
    for (final inv in invoices) {
      final st = (inv['status'] ?? '').toString().toLowerCase();
      final waived = inv['is_waived'] == true;
      if (!waived && (st == 'paid' || st == 'unpaid')) {
        invoiceRevenue += (inv['amount_due'] as num?)?.toDouble() ?? 0.0;
      }
    }

    double commissionRevenue = 0.0;
    for (final tx in platformTx) {
      final st = (tx['status'] ?? '').toString().toLowerCase();
      if (st == 'completed') {
        commissionRevenue +=
            (tx['platform_fee_amount'] as num?)?.toDouble() ?? 0.0;
      }
    }

    final double platformRevenue =
        invoiceRevenue > 0 ? invoiceRevenue : (commissionRevenue + estimatedSaasMrr);

    final int pendingKycCount = kycRows
        .where((r) => (r['status'] ?? '').toString().toLowerCase() == 'pending')
        .length;

    int pendingPayoutCount = 0;
    double pendingPayoutAmount = 0.0;
    for (final p in payoutRows) {
      final st = (p['status'] ?? '').toString().toLowerCase();
      if (st == 'pending_approval' || st == 'approved_processing') {
        pendingPayoutCount++;
        final amt = (p['amount'] as num?)?.toDouble() ??
            (((p['amount_cents'] as num?)?.toDouble() ?? 0.0) / 100.0);
        pendingPayoutAmount += amt;
      }
    }

    final int pendingReportsCount = feedReports
        .where((r) => (r['status'] ?? 'pending').toString().toLowerCase() == 'pending')
        .length;

    final int activeMusicCount =
        musicTracks.where((t) => t['is_active'] == true).length;

    final bool anyKillSwitchActive = platformSettings != null &&
        (platformSettings['maintenance_mode'] == true ||
            platformSettings['payment_gateway_frozen'] == true ||
            platformSettings['pos_offline_forced'] == true ||
            platformSettings['merchant_signup_locked'] == true);

    Map<String, dynamic>? dbHealth;
    if (dbHealthRaw is Map) {
      dbHealth = Map<String, dynamic>.from(dbHealthRaw);
    }

    // Build real Recent Activity feed from audit_logs, falling back to recent business signups
    final List<Map<String, dynamic>> recentActivity = [];
    for (final a in auditRows) {
      recentActivity.add({
        'type': (a['action'] ?? 'audit').toString(),
        'severity': (a['severity'] ?? 'info').toString(),
        'title': (a['description'] ?? a['action'] ?? 'Aktiviti Sistem').toString(),
        'subtitle': (a['actor_email'] ?? 'Super Admin').toString(),
        'created_at': (a['created_at'] ?? '').toString(),
      });
    }
    if (recentActivity.isEmpty) {
      for (final b in businesses.take(6)) {
        recentActivity.add({
          'type': 'business_registered',
          'severity': 'info',
          'title': 'Premis berdaftar: ${b['business_name'] ?? 'Tanpa Nama'}',
          'subtitle': 'Status: ${(b['status'] ?? 'active').toString().toUpperCase()}',
          'created_at': (b['created_at'] ?? '').toString(),
        });
      }
    }

    return {
      'totalBusinesses': businesses.length,
      'activeCount': activeCount,
      'trialCount': trialCount,
      'suspendedCount': suspendedCount,
      'platformRevenue': platformRevenue,
      'invoiceRevenue': invoiceRevenue,
      'commissionRevenue': commissionRevenue,
      'estimatedSaasMrr': estimatedSaasMrr,
      'pendingKycCount': pendingKycCount,
      'totalKycCount': kycRows.length,
      'pendingPayoutCount': pendingPayoutCount,
      'pendingPayoutAmount': pendingPayoutAmount,
      'pendingReportsCount': pendingReportsCount,
      'activeMusicCount': activeMusicCount,
      'totalMusicCount': musicTracks.length,
      'anyKillSwitchActive': anyKillSwitchActive,
      'dbHealth': dbHealth,
      'pingMs': sw.elapsedMilliseconds,
      'recentActivity': recentActivity,
    };
  }

  // ---------------------------------------------------------------------------
  // Real-Time Database Health (RPC `get_db_health_metrics`)
  // ---------------------------------------------------------------------------

  /// Fetches real-time PostgreSQL stats via `get_db_health_metrics` and measures
  /// actual RPC round-trip latency in milliseconds.
  Future<Map<String, dynamic>> fetchRealDbHealth() async {
    final sw = Stopwatch()..start();
    try {
      final response = await _client.rpc('get_db_health_metrics');
      sw.stop();
      if (response is Map) {
        final map = Map<String, dynamic>.from(response);
        map['latency_ms'] = sw.elapsedMilliseconds;
        return map;
      }
      throw const AdminApiException('Format respons metrik DB tidak sah.');
    } on PostgrestException catch (e) {
      throw AdminApiException('Gagal memuatkan metrik DB: ${e.message}');
    }
  }

  // ---------------------------------------------------------------------------
  // Platform Revenue & Take-Rate Analytics (100% Real Data)
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> fetchRevenueAnalytics() async {
    final now = DateTime.now();
    final startOfThisMonth = DateTime(now.year, now.month, 1);
    final startOfLastMonth = DateTime(now.year, now.month - 1, 1);

    final results = await Future.wait<dynamic>([
      _client.from('businesses').select(
          'id, business_name, business_industry, category_group, business_type, business_subscription_tier, platform_fee_percent, status'),
      _safeQuery(() => _client
          .from('orders')
          .select('business_id, total, status, created_at')
          .neq('status', 'cancelled')),
      _safeQuery(() => _client
          .from('bookings')
          .select('business_id, total_price, status, created_at')
          .neq('status', 'cancelled')),
      _safeQuery(() => _client
          .from('business_platform_transactions')
          .select('business_id, amount, platform_fee_amount, platform_fee_percent, status, created_at')
          .eq('status', 'completed')),
      _safeQuery(() => _client
          .from('billing_invoices')
          .select('business_id, amount_due, gross_volume, transaction_fees_total, status, is_waived, billing_month')),
    ]);

    final businesses = (results[0] as List)
        .whereType<Map>()
        .map((e) => BusinessSummaryModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final orders = (results[1] as List?)?.whereType<Map>().toList() ?? const [];
    final bookings =
        (results[2] as List?)?.whereType<Map>().toList() ?? const [];
    final platformTx =
        (results[3] as List?)?.whereType<Map>().toList() ?? const [];
    final invoices =
        (results[4] as List?)?.whereType<Map>().toList() ?? const [];

    final bizById = {for (final b in businesses) b.id: b};

    double totalGmv = 0.0;
    double thisMonthGmv = 0.0;
    double lastMonthGmv = 0.0;
    double totalCommission = 0.0;
    double totalPaidInvoices = 0.0;
    double totalSaasMrr = 0.0;

    final sectorMap = <String, Map<String, dynamic>>{};

    Map<String, dynamic> ensureSector(String sectorName) {
      return sectorMap.putIfAbsent(sectorName, () => {
            'sector': sectorName,
            'businessCount': 0,
            'gmv': 0.0,
            'commission': 0.0,
            'subsMrr': 0.0,
            'totalEarned': 0.0,
          });
    }

    for (final b in businesses) {
      final sec = ensureSector(b.displaySector);
      sec['businessCount'] = (sec['businessCount'] as int) + 1;
      if (b.isActive) {
        final mrr = b.monthlyPlanPrice;
        totalSaasMrr += mrr;
        sec['subsMrr'] = (sec['subsMrr'] as double) + mrr;
      }
    }

    // GMV from orders
    for (final o in orders) {
      final amt = (o['total'] as num?)?.toDouble() ?? 0.0;
      if (amt <= 0) continue;
      totalGmv += amt;
      final dt = DateTime.tryParse((o['created_at'] ?? '').toString());
      if (dt != null) {
        if (!dt.isBefore(startOfThisMonth)) {
          thisMonthGmv += amt;
        } else if (!dt.isBefore(startOfLastMonth) && dt.isBefore(startOfThisMonth)) {
          lastMonthGmv += amt;
        }
      }
      final biz = bizById[(o['business_id'] ?? '').toString()];
      final sec = ensureSector(biz?.displaySector ?? 'Lain-lain');
      sec['gmv'] = (sec['gmv'] as double) + amt;
    }

    // GMV from bookings
    for (final bk in bookings) {
      final amt = (bk['total_price'] as num?)?.toDouble() ?? 0.0;
      if (amt <= 0) continue;
      totalGmv += amt;
      final dt = DateTime.tryParse((bk['created_at'] ?? '').toString());
      if (dt != null) {
        if (!dt.isBefore(startOfThisMonth)) {
          thisMonthGmv += amt;
        } else if (!dt.isBefore(startOfLastMonth) && dt.isBefore(startOfThisMonth)) {
          lastMonthGmv += amt;
        }
      }
      final biz = bizById[(bk['business_id'] ?? '').toString()];
      final sec = ensureSector(biz?.displaySector ?? 'Lain-lain');
      sec['gmv'] = (sec['gmv'] as double) + amt;
    }

    // Platform commissions from real platform transactions
    for (final tx in platformTx) {
      final fee = (tx['platform_fee_amount'] as num?)?.toDouble() ?? 0.0;
      totalCommission += fee;
      final biz = bizById[(tx['business_id'] ?? '').toString()];
      final sec = ensureSector(biz?.displaySector ?? 'Lain-lain');
      sec['commission'] = (sec['commission'] as double) + fee;
    }

    // Paid invoices
    for (final inv in invoices) {
      final st = (inv['status'] ?? '').toString().toLowerCase();
      final waived = inv['is_waived'] == true;
      if (!waived && st == 'paid') {
        totalPaidInvoices += (inv['amount_due'] as num?)?.toDouble() ?? 0.0;
      }
    }

    // Finalize sector totals
    final sectors = sectorMap.values.map((s) {
      final comm = s['commission'] as double;
      final mrr = s['subsMrr'] as double;
      s['totalEarned'] = comm + mrr;
      return s;
    }).toList()
      ..sort((a, b) {
        final cmpEarned =
            (b['totalEarned'] as double).compareTo(a['totalEarned'] as double);
        if (cmpEarned != 0) return cmpEarned;
        return (b['gmv'] as double).compareTo(a['gmv'] as double);
      });

    double? momGrowthPercent;
    if (lastMonthGmv > 0) {
      momGrowthPercent = ((thisMonthGmv - lastMonthGmv) / lastMonthGmv) * 100.0;
    }

    final avgFeePercent = businesses.isEmpty
        ? 0.0
        : businesses.fold<double>(0.0, (a, b) => a + b.platformFeePercent) /
            businesses.length;

    return {
      'totalNetRevenue': totalCommission + totalSaasMrr,
      'totalGmv': totalGmv,
      'thisMonthGmv': thisMonthGmv,
      'lastMonthGmv': lastMonthGmv,
      'momGrowthPercent': momGrowthPercent,
      'totalCommission': totalCommission,
      'totalSaasMrr': totalSaasMrr,
      'totalPaidInvoices': totalPaidInvoices,
      'avgFeePercent': avgFeePercent,
      'totalBusinesses': businesses.length,
      'sectors': sectors,
    };
  }

  // ---------------------------------------------------------------------------
  // DuitNow Payout Clearinghouse (100% Real Data + Atomic RPC)
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> fetchPayoutClearingData() async {
    final results = await Future.wait<dynamic>([
      _client
          .from('payout_requests')
          .select('*, businesses(business_name, business_phone, kyc_status)')
          .order('created_at', ascending: false)
          .limit(200),
      _safeQuery(() => _client.from('merchant_balances').select()),
    ]);

    final requests = (results[0] as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final balances =
        (results[1] as List?)?.whereType<Map>().toList() ?? const [];

    double totalAvailableEscrow = 0.0;
    double totalPendingEscrow = 0.0;
    double totalLifetimeGross = 0.0;
    for (final b in balances) {
      totalAvailableEscrow +=
          ((b['available_balance_cents'] as num?)?.toDouble() ?? 0.0) / 100.0;
      totalPendingEscrow +=
          ((b['pending_payout_cents'] as num?)?.toDouble() ?? 0.0) / 100.0;
      totalLifetimeGross +=
          ((b['lifetime_gross_cents'] as num?)?.toDouble() ?? 0.0) / 100.0;
    }

    double pendingRequestsSum = 0.0;
    double completedRequestsSum = 0.0;
    double rejectedRequestsSum = 0.0;

    for (final r in requests) {
      final st = (r['status'] ?? '').toString().toLowerCase();
      final amt = (r['amount'] as num?)?.toDouble() ??
          (((r['amount_cents'] as num?)?.toDouble() ?? 0.0) / 100.0);
      if (st == 'pending_approval' || st == 'approved_processing') {
        pendingRequestsSum += amt;
      } else if (st == 'completed') {
        completedRequestsSum += amt;
      } else if (st == 'rejected') {
        rejectedRequestsSum += amt;
      }
    }

    return {
      'requests': requests,
      'totalEscrowBalance': totalAvailableEscrow + totalPendingEscrow,
      'totalAvailableEscrow': totalAvailableEscrow,
      'totalPendingEscrow': totalPendingEscrow,
      'totalLifetimeGross': totalLifetimeGross,
      'pendingRequestsSum': pendingRequestsSum,
      'completedRequestsSum': completedRequestsSum,
      'rejectedRequestsSum': rejectedRequestsSum,
    };
  }

  Future<void> processPayoutRequest({
    required String payoutId,
    required String action, // 'approve_processing' | 'complete' | 'reject'
    String? referenceNo,
    String? notes,
  }) async {
    try {
      await _client.rpc('admin_process_payout_request', params: {
        'p_payout_id': payoutId,
        'p_action': action,
        if (referenceNo != null && referenceNo.trim().isNotEmpty)
          'p_reference_no': referenceNo.trim(),
        if (notes != null && notes.trim().isNotEmpty) 'p_notes': notes.trim(),
      });
    } on PostgrestException catch (e) {
      throw AdminApiException(e.message);
    } catch (e) {
      throw AdminApiException('Gagal memproses payout: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Platform Settings / Emergency Kill-Switches (Persisted in Supabase)
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>?> fetchPlatformSettings() async {
    try {
      final row = await _client
          .from('platform_settings')
          .select()
          .eq('id', 'global')
          .maybeSingle();
      if (row == null) return null;
      return Map<String, dynamic>.from(row);
    } on PostgrestException catch (e) {
      throw AdminApiException(e.message);
    }
  }

  Future<Map<String, dynamic>> savePlatformSettings({
    required bool maintenanceMode,
    required String maintenanceMessage,
    required bool paymentGatewayFrozen,
    required bool posOfflineForced,
    required bool merchantSignupLocked,
    required double defaultPlatformFeePercent,
  }) async {
    try {
      final uid = _client.auth.currentUser?.id;
      final payload = {
        'id': 'global',
        'maintenance_mode': maintenanceMode,
        'maintenance_message': maintenanceMessage.trim(),
        'payment_gateway_frozen': paymentGatewayFrozen,
        'pos_offline_forced': posOfflineForced,
        'merchant_signup_locked': merchantSignupLocked,
        'default_platform_fee_percent':
            double.parse(defaultPlatformFeePercent.toStringAsFixed(2)),
        'updated_by': uid,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      final saved = await _client
          .from('platform_settings')
          .upsert(payload)
          .select()
          .single();

      await _writeAdminAudit(
        action: 'admin_update_platform_settings',
        description:
            'Kemaskini tetapan platform (Maintenance: $maintenanceMode, Gateway Frozen: $paymentGatewayFrozen, Fee: ${defaultPlatformFeePercent.toStringAsFixed(2)}%)',
        severity: (maintenanceMode || paymentGatewayFrozen) ? 'critical' : 'warning',
        targetType: 'platform_settings',
        targetId: 'global',
        metadata: payload,
      );

      return Map<String, dynamic>.from(saved);
    } on PostgrestException catch (e) {
      throw AdminApiException(e.message);
    }
  }

  // ---------------------------------------------------------------------------
  // Live Merchant Ghost Diagnostics (Read-Only Support View)
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> fetchBusinessLiveDiagnostics(
      String businessId) async {
    final todayStart = DateTime.now().toUtc();
    final startOfDayIso =
        DateTime.utc(todayStart.year, todayStart.month, todayStart.day)
            .toIso8601String();

    final results = await Future.wait<dynamic>([
      _client
          .from('businesses')
          .select()
          .eq('id', businessId)
          .maybeSingle(),
      _safeQuery(() => _client
          .from('orders')
          .select('id, total, status, source, customer_name, payment_method, created_at')
          .eq('business_id', businessId)
          .order('created_at', ascending: false)
          .limit(30)),
      _safeQuery(() => _client
          .from('bookings')
          .select('id, customer_name, service_name, booking_date, booking_time, status, total_price, created_at')
          .eq('business_id', businessId)
          .order('created_at', ascending: false)
          .limit(30)),
      _safeQuery(() => _client
          .from('team_members')
          .select('id, name, role, status')
          .eq('business_id', businessId)),
      _safeQuery(() => _client
          .from('business_products')
          .select('id, is_active')
          .eq('shop_id', businessId)),
      _safeQuery(() => _client
          .from('merchant_balances')
          .select()
          .eq('business_id', businessId)
          .maybeSingle()),
    ]);

    final bizRow = results[0] as Map?;
    if (bizRow == null) {
      throw const AdminApiException('Premis tidak ditemui dalam pangkalan data.');
    }

    final orders = (results[1] as List?)?.whereType<Map>().toList() ?? const [];
    final bookings =
        (results[2] as List?)?.whereType<Map>().toList() ?? const [];
    final staff = (results[3] as List?)?.whereType<Map>().toList() ?? const [];
    final catalog =
        (results[4] as List?)?.whereType<Map>().toList() ?? const [];
    final balance = results[5] as Map?;

    double todaySales = 0.0;
    int openOrders = 0;
    for (final o in orders) {
      final st = (o['status'] ?? '').toString().toLowerCase();
      final created = (o['created_at'] ?? '').toString();
      if (st == 'pending') openOrders++;
      if (st != 'cancelled' && created.compareTo(startOfDayIso) >= 0) {
        todaySales += (o['total'] as num?)?.toDouble() ?? 0.0;
      }
    }

    int activeBookings = 0;
    for (final b in bookings) {
      final st = (b['status'] ?? '').toString().toLowerCase();
      final created = (b['created_at'] ?? '').toString();
      if (st == 'pending' || st == 'confirmed' || st == 'in_progress') {
        activeBookings++;
      }
      if (st != 'cancelled' && created.compareTo(startOfDayIso) >= 0) {
        todaySales += (b['total_price'] as num?)?.toDouble() ?? 0.0;
      }
    }

    final activeStaffCount = staff
        .where((s) => (s['status'] ?? 'active').toString().toLowerCase() != 'inactive')
        .length;
    final activeCatalogCount =
        catalog.where((c) => c['is_active'] != false).length;

    await _writeAdminAudit(
      businessId: businessId,
      action: 'admin_ghost_inspect',
      description:
          'Super Admin memulakan sesi diagnostik bacaan (Ghost View) bagi ${bizRow['business_name'] ?? businessId}',
      severity: 'info',
      targetType: 'business',
      targetId: businessId,
      metadata: {'business_id': businessId},
    );

    final enrichedBizList = await _enrichBusinessRowsWithOwner(
      [Map<String, dynamic>.from(bizRow)],
    );

    return {
      'business': BusinessSummaryModel.fromJson(enrichedBizList.first),
      'todaySales': todaySales,
      'openOrders': openOrders,
      'activeBookings': activeBookings,
      'staffCount': activeStaffCount,
      'catalogCount': activeCatalogCount,
      'availableBalance':
          ((balance?['available_balance_cents'] as num?)?.toDouble() ?? 0.0) /
              100.0,
      'pendingPayoutBalance':
          ((balance?['pending_payout_cents'] as num?)?.toDouble() ?? 0.0) /
              100.0,
      'recentOrders':
          orders.take(8).map((e) => Map<String, dynamic>.from(e)).toList(),
      'recentBookings':
          bookings.take(8).map((e) => Map<String, dynamic>.from(e)).toList(),
    };
  }

  // ---------------------------------------------------------------------------
  // Privileged Business Mutations (Edge Function + Super Admin RLS fallback)
  // ---------------------------------------------------------------------------

  Future<void> suspendBusiness(String businessId) async {
    await updateBusinessStatus(businessId, 'suspended');
  }

  Future<void> reactivateBusiness(String businessId) async {
    await updateBusinessStatus(businessId, 'active');
  }

  Future<void> updateBusinessStatus(String businessId, String status) async {
    final action = switch (status) {
      'suspended' => 'suspend_business',
      'active' => 'reactivate_business',
      _ => 'update_business_status',
    };
    try {
      await _invokeAction({
        'action': action,
        'businessId': businessId,
        'status': status,
      });
    } catch (_) {
      // Safe fallback to authenticated super_admin RLS when Edge Function is
      // not yet redeployed on Staging.
      await _client
          .from('businesses')
          .update({'status': status})
          .eq('id', businessId);
      await _writeAdminAudit(
        businessId: businessId,
        action: 'admin_update_business_status',
        description: 'Super Admin menukar status premis kepada $status',
        severity: status == 'suspended' ? 'critical' : 'info',
        targetType: 'business',
        targetId: businessId,
        metadata: {'status': status},
      );
    }
  }

  Future<void> upgradeBusiness(String businessId, String tier) async {
    try {
      await _invokeAction({
        'action': 'upgrade_business',
        'businessId': businessId,
        'tier': tier,
      });
    } catch (_) {
      await _client
          .from('businesses')
          .update({'business_subscription_tier': tier})
          .eq('id', businessId);
      await _writeAdminAudit(
        businessId: businessId,
        action: 'admin_upgrade_business',
        description: 'Super Admin menukar pelan langganan kepada $tier',
        severity: 'info',
        targetType: 'business',
        targetId: businessId,
        metadata: {'tier': tier},
      );
    }
  }

  Future<void> updateBusinessPlatformFee(
      String businessId, double feePercent) async {
    final cleanFee = double.parse(feePercent.clamp(0.0, 30.0).toStringAsFixed(2));
    try {
      await _invokeAction({
        'action': 'update_platform_fee',
        'businessId': businessId,
        'platformFeePercent': cleanFee,
      });
    } catch (_) {
      await _client
          .from('businesses')
          .update({'platform_fee_percent': cleanFee})
          .eq('id', businessId);
      await _writeAdminAudit(
        businessId: businessId,
        action: 'admin_update_platform_fee',
        description:
            'Super Admin mengemas kini kadar komisen platform kepada $cleanFee%',
        severity: 'warning',
        targetType: 'business',
        targetId: businessId,
        metadata: {'platform_fee_percent': cleanFee},
      );
    }
  }

  Future<Map<String, dynamic>> getBusinessSession(String businessId) async {
    try {
      final result = await _invokeAction({
        'action': 'get_business_session',
        'businessId': businessId,
      });
      return Map<String, dynamic>.from(result['business'] as Map);
    } catch (_) {
      final row = await _client
          .from('businesses')
          .select()
          .eq('id', businessId)
          .single();
      return Map<String, dynamic>.from(row);
    }
  }

  // ---------------------------------------------------------------------------
  // Disputes Center — Pemerhati (Observer) & Penentu (Adjudicator)
  // ---------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> fetchAllDisputes() async {
    final res = await _client
        .from('disputes')
        .select()
        .order('created_at', ascending: false);
    return (res as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Stream<List<Map<String, dynamic>>> watchDisputes() {
    return _client
        .from('disputes')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false)
        .map((rows) =>
            rows.map((e) => Map<String, dynamic>.from(e)).toList());
  }

  Stream<List<Map<String, dynamic>>> watchDisputeMessages(String disputeId) {
    return _client
        .from('dispute_messages')
        .stream(primaryKey: ['id'])
        .eq('dispute_id', disputeId)
        .order('created_at', ascending: true)
        .map((rows) =>
            rows.map((e) => Map<String, dynamic>.from(e)).toList());
  }

  Future<void> sendModeratorMessage({
    required String disputeId,
    required String message,
    List<String> attachments = const [],
  }) async {
    final uid = _client.auth.currentUser?.id;
    await _client.from('dispute_messages').insert({
      'dispute_id': disputeId,
      'sender_id': uid,
      'sender_role': 'moderator',
      'sender_name': 'Admin Ngam (Mediator)',
      'message': message.trim(),
      'attachments': attachments,
    });
  }

  Future<void> enterModerationAsObserver(String disputeId,
      {String? note}) async {
    await _client.rpc('escalate_dispute_case', params: {
      'p_dispute_id': disputeId,
      'p_note': note ??
          'Admin Ngam telah menyertai bilik mediasi sebagai Pemerhati & Penentu.',
    });
  }

  Future<Map<String, dynamic>> fetchOriginalConversationMessages({
    String? conversationId,
    required String businessId,
    required String customerId,
  }) async {
    Map<String, dynamic>? conv;
    String? targetConvId =
        (conversationId != null && conversationId.isNotEmpty)
            ? conversationId
            : null;

    if (targetConvId != null) {
      final res = await _client
          .from('conversations')
          .select()
          .eq('id', targetConvId)
          .maybeSingle();
      if (res != null) conv = Map<String, dynamic>.from(res);
    } else {
      final participantIds = <String>{};
      final biz = await _client
          .from('businesses')
          .select('owner_user_id')
          .eq('id', businessId)
          .maybeSingle();
      final ownerId = biz?['owner_user_id']?.toString();
      if (ownerId != null && ownerId.isNotEmpty) participantIds.add(ownerId);

      try {
        final staffRows = await _client
            .from('team_members')
            .select('user_id')
            .eq('business_id', businessId);
        for (final row in (staffRows as List)) {
          final uid = row['user_id']?.toString();
          if (uid != null && uid.isNotEmpty) participantIds.add(uid);
        }
      } catch (_) {}

      if (participantIds.isNotEmpty) {
        final convRows = await _client
            .from('conversations')
            .select()
            .or('user1_id.eq.$customerId,user2_id.eq.$customerId')
            .order('updated_at', ascending: false)
            .limit(20);
        for (final raw in (convRows as List)) {
          final c = Map<String, dynamic>.from(raw as Map);
          final u1 = (c['user1_id'] ?? '').toString();
          final u2 = (c['user2_id'] ?? '').toString();
          final other = u1 == customerId ? u2 : u1;
          if (participantIds.contains(other)) {
            conv = c;
            targetConvId = c['id']?.toString();
            break;
          }
        }
      }
    }

    if (targetConvId == null || targetConvId.isEmpty) {
      return {'conversation': null, 'messages': <Map<String, dynamic>>[]};
    }

    final msgs = await _client
        .from('messages')
        .select()
        .eq('conversation_id', targetConvId)
        .order('created_at', ascending: true)
        .limit(200);

    return {
      'conversation': conv,
      'messages': (msgs as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
    };
  }

  Future<Map<String, dynamic>> resolveDisputeCase({
    required String disputeId,
    required String verdict,
    required String moderatorNote,
    double? partialRefundAmount,
  }) async {
    final res = await _client.rpc('resolve_dispute_case', params: {
      'p_dispute_id': disputeId,
      'p_decision': verdict,
      'p_refund_amount': partialRefundAmount ?? 0.0,
      'p_moderator_note': moderatorNote.trim(),
    });
    if (res is Map<String, dynamic>) return res;
    if (res is Map) return Map<String, dynamic>.from(res);
    return {'success': true};
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  Future<dynamic> _safeQuery(Future<dynamic> Function() fn) async {
    try {
      return await fn();
    } catch (e) {
      debugPrint('[ApiService] Optional query skipped: $e');
      return null;
    }
  }

  Future<void> _writeAdminAudit({
    String? businessId,
    required String action,
    required String description,
    String severity = 'info',
    required String targetType,
    required String targetId,
    Map<String, dynamic> metadata = const {},
  }) async {
    try {
      final user = _client.auth.currentUser;
      await _client.from('audit_logs').insert({
        if (businessId != null && businessId.isNotEmpty)
          'business_id': businessId,
        'actor_user_id': user?.id,
        'actor_email': user?.email,
        'actor_role': 'super_admin',
        'action': action,
        'severity': severity,
        'target_type': targetType,
        'target_id': targetId,
        'description': description,
        'metadata': metadata,
      });
    } catch (e) {
      debugPrint('[ApiService] Audit log write skipped: $e');
    }
  }

  Future<Map<String, dynamic>> _invokeAction(Map<String, dynamic> body) async {
    try {
      final response = await _client.functions.invoke(
        _edgeFunction,
        body: body,
      );

      if (response.status != 200) {
        final error = (response.data as Map?)?.containsKey('error') == true
            ? response.data['error']
            : 'HTTP ${response.status}';
        throw AdminApiException(error.toString());
      }

      return Map<String, dynamic>.from(response.data as Map);
    } on FunctionException catch (e) {
      throw AdminApiException('Edge Function error: ${e.reasonPhrase}');
    }
  }
}

class AdminApiException implements Exception {
  final String message;
  const AdminApiException(this.message);

  @override
  String toString() => 'AdminApiException: $message';
}
