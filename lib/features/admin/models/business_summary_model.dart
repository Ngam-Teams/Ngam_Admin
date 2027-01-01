// =============================================================================
// BusinessSummaryModel
// Maps columns from the `public.businesses` Supabase table cleanly & safely.
// =============================================================================

class BusinessSummaryModel {
  final String id;
  final String businessName;
  final String? businessHandle;
  final String? email;
  final String? ownerEmail;
  final String? ownerName;
  final String subscriptionTier;
  final String status; // 'active' | 'suspended' | 'trial'
  final DateTime createdAt;
  final String? ownerUserId;

  // Profile & Taxonomy fields
  final String? industry;
  final String? categoryGroup;
  final String? businessType;
  final String? description;
  final String? phone;
  final String? website;
  final String? addressLine;
  final String? postcode;
  final String? city;
  final String? state;
  final String? country;
  final double? latitude;
  final double? longitude;
  final String? registrationNumber;
  final String? sstNumber;
  final String? logoUrl;
  final String? coverUrl;
  final double platformFeePercent;
  final String kycStatus; // 'unverified' | 'pending' | 'verified' | 'rejected'
  final bool isOpen;

  const BusinessSummaryModel({
    required this.id,
    required this.businessName,
    this.businessHandle,
    this.email,
    this.ownerEmail,
    this.ownerName,
    required this.subscriptionTier,
    required this.status,
    required this.createdAt,
    this.ownerUserId,
    this.industry,
    this.categoryGroup,
    this.businessType,
    this.description,
    this.phone,
    this.website,
    this.addressLine,
    this.postcode,
    this.city,
    this.state,
    this.country,
    this.latitude,
    this.longitude,
    this.registrationNumber,
    this.sstNumber,
    this.logoUrl,
    this.coverUrl,
    this.platformFeePercent = 2.0,
    this.kycStatus = 'unverified',
    this.isOpen = true,
  });

  String? get primaryAdminEmail => ownerEmail ?? email;

  bool get hasDistinctBusinessEmail =>
      email != null &&
      ownerEmail != null &&
      email!.toLowerCase() != ownerEmail!.toLowerCase();

  factory BusinessSummaryModel.fromJson(Map<String, dynamic> json) {
    final rawTier = (json['business_subscription_tier'] ?? 'starter')
        .toString()
        .trim();
    final rawStatus = (json['status'] ?? 'active').toString().trim();
    final created = DateTime.tryParse((json['created_at'] ?? '').toString()) ??
        DateTime.now();

    return BusinessSummaryModel(
      id: (json['id'] ?? '').toString(),
      businessName: ((json['business_name'] ?? json['trading_name'] ?? 'Unnamed')
              .toString()
              .trim())
          .isEmpty
          ? 'Unnamed'
          : (json['business_name'] ?? json['trading_name']).toString().trim(),
      businessHandle: _nonEmpty(json['business_handle']),
      email: _nonEmpty(json['business_email']),
      ownerEmail: _nonEmpty(json['owner_email']),
      ownerName: _nonEmpty(json['owner_name']),
      subscriptionTier: rawTier.isEmpty ? 'starter' : rawTier.toLowerCase(),
      status: rawStatus.isEmpty ? 'active' : rawStatus.toLowerCase(),
      createdAt: created,
      ownerUserId: _nonEmpty(json['owner_user_id']),
      industry: _nonEmpty(json['business_industry']),
      categoryGroup: _nonEmpty(json['category_group']),
      businessType: _nonEmpty(json['business_type']),
      description: _nonEmpty(json['description'] ?? json['about']),
      phone: _nonEmpty(json['business_phone']),
      website: _nonEmpty(json['business_website']),
      addressLine: _nonEmpty(json['address_line'] ?? json['address']),
      postcode: _nonEmpty(json['postcode']),
      city: _nonEmpty(json['business_city']),
      state: _nonEmpty(json['state']),
      country: _nonEmpty(json['business_country']),
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      registrationNumber: _nonEmpty(json['business_registration_number']),
      sstNumber: _nonEmpty(json['sst_number']),
      logoUrl: _nonEmpty(json['business_logo_url']),
      coverUrl: _nonEmpty(json['business_cover_url']),
      platformFeePercent:
          (json['platform_fee_percent'] as num?)?.toDouble() ?? 2.0,
      kycStatus: (json['kyc_status'] ?? 'unverified').toString().toLowerCase(),
      isOpen: json['is_open'] != false,
    );
  }

  static String? _nonEmpty(dynamic v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'business_name': businessName,
        'business_handle': businessHandle,
        'business_email': email,
        'owner_email': ownerEmail,
        'owner_name': ownerName,
        'business_subscription_tier': subscriptionTier,
        'status': status,
        'created_at': createdAt.toIso8601String(),
        'owner_user_id': ownerUserId,
        'business_industry': industry,
        'category_group': categoryGroup,
        'business_type': businessType,
        'description': description,
        'business_phone': phone,
        'business_website': website,
        'address_line': addressLine,
        'postcode': postcode,
        'business_city': city,
        'state': state,
        'business_country': country,
        'latitude': latitude,
        'longitude': longitude,
        'business_registration_number': registrationNumber,
        'sst_number': sstNumber,
        'business_logo_url': logoUrl,
        'business_cover_url': coverUrl,
        'platform_fee_percent': platformFeePercent,
        'kyc_status': kycStatus,
        'is_open': isOpen,
      };

  bool get isActive => status == 'active';
  bool get isSuspended => status == 'suspended';
  bool get isTrial => status == 'trial';
  bool get isKycVerified => kycStatus == 'verified';

  /// Normalized subscription tier matching Ngam Business (`starter` | `pro` | `enterprise`).
  String get normalizedTier {
    final t = subscriptionTier.toLowerCase();
    if (t == 'enterprise' || t == 'business') return 'enterprise';
    if (t == 'pro' || t == 'growth') return 'pro';
    return 'starter';
  }

  String get tierDisplayName => switch (normalizedTier) {
        'enterprise' => 'Ngam Enterprise',
        'pro' => 'Ngam Pro',
        _ => 'Ngam Starter',
      };

  /// Authoritative monthly SaaS price in MYR matching Ngam Business.
  double get monthlyPlanPrice => switch (normalizedTier) {
        'enterprise' => 129.0,
        'pro' => 49.0,
        _ => 0.0,
      };

  String get monthlyPriceLabel => switch (normalizedTier) {
        'enterprise' => 'RM 129/bln',
        'pro' => 'RM 49/bln',
        _ => 'RM 0 (Percuma)',
      };

  String get fullAddress {
    final parts = [addressLine, postcode, city, state, country]
        .where((p) => p != null && p.trim().isNotEmpty)
        .cast<String>()
        .toList();
    return parts.join(', ');
  }

  String get displaySector =>
      categoryGroup ?? businessType ?? industry ?? 'Lain-lain';
}
