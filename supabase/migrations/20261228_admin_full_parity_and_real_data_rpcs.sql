-- ==============================================================================
-- SECURITY PATCH: ADMIN FULL PARITY, PAYOUT RPC, PLATFORM SETTINGS & LIVE DB HEALTH
-- Tarikh : 2026-12-28
-- Fail   : 20261228_admin_full_parity_and_real_data_rpcs.sql
-- ==============================================================================
-- Tujuan:
--   Menutup semua lompong data, RLS & operasi Super Admin secara 100% seragam
--   pada kedua-dua pangkalan data (Production & Staging):
--   1. Mengukuhkan `public.is_super_admin()` & polisi `public.user_roles`.
--   2. Mewujudkan jadual `public.platform_settings` (suis kecemasan & yuran asas
--      platform yang kekal disimpan dalam DB — bukan state memori sementara).
--   3. Memastikan akses penuh/bacaan Super Admin merangkumi semua modul aktif:
--      `businesses`, `business_compliance`, `business_settings`, `business_kyc`,
--      `business_products`, `billing_invoices`, `business_platform_transactions`,
--      `transactions`, `orders`, `bookings`, `reviews`, `team_members`, `users`,
--      `support_tickets`, `disputes`, `dispute_messages`, `feed_posts`,
--      `feed_post_reports`, `feed_music_tracks`, `notifications`, `conversations`,
--      `messages`, `audit_logs`, `merchant_balances`, `merchant_ledger_entries`,
--      `payout_requests`, `processed_payment_webhooks`, `platform_settings`.
--   4. Mewujudkan RPC atomik `public.admin_process_payout_request(...)` untuk
--      meluluskan, menyelesaikan, atau menolak permohonan payout DuitNow
--      dengan kemas kini `merchant_balances`, `merchant_ledger_entries`,
--      `audit_logs` & notifikasi peniaga secara selamat.
--   5. Menyeragamkan RPC `public.get_db_health_metrics()` (JSONB) dengan metrik
--      PostgreSQL sebenar: `active_connections`, `total_connections`,
--      `max_connections`, `db_size_bytes`, `db_size_mb`, `cache_hit_rate`,
--      bilangan rekod sebenar & `active_queries` dari `pg_stat_activity`.
--   100% idempotent — selamat dijalankan berulang kali di Production & Staging.
-- ==============================================================================

BEGIN;

-- ==============================================================================
-- 1. TERAS PERANAN SUPER ADMIN
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.is_super_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_roles ur
    WHERE ur.user_id = auth.uid()
      AND ur.role = 'super_admin'
  );
$$;

REVOKE ALL ON FUNCTION public.is_super_admin() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_super_admin() TO authenticated, service_role;

ALTER TABLE IF EXISTS public.user_roles ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view own roles" ON public.user_roles;
CREATE POLICY "Users can view own roles"
ON public.user_roles
FOR SELECT
TO authenticated
USING (user_id = auth.uid() OR public.is_super_admin());

DROP POLICY IF EXISTS "Super admins manage all roles" ON public.user_roles;
CREATE POLICY "Super admins manage all roles"
ON public.user_roles
FOR ALL
TO authenticated
USING (public.is_super_admin())
WITH CHECK (public.is_super_admin());

GRANT SELECT ON public.user_roles TO authenticated;

-- ==============================================================================
-- 2. JADUAL TETAPAN PLATFORM KEKAL (`public.platform_settings`)
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.platform_settings (
  id                            TEXT PRIMARY KEY DEFAULT 'global' CHECK (id = 'global'),
  maintenance_mode              BOOLEAN NOT NULL DEFAULT FALSE,
  maintenance_message           TEXT NOT NULL DEFAULT 'Sistem Ngam sedang menjalani penyelenggaraan berjadual. Sila cuba sebentar lagi.',
  payment_gateway_frozen        BOOLEAN NOT NULL DEFAULT FALSE,
  pos_offline_forced            BOOLEAN NOT NULL DEFAULT FALSE,
  merchant_signup_locked        BOOLEAN NOT NULL DEFAULT FALSE,
  default_platform_fee_percent  NUMERIC(5,2) NOT NULL DEFAULT 3.50 CHECK (default_platform_fee_percent >= 0 AND default_platform_fee_percent <= 30),
  updated_by                    UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_at                    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.platform_settings (id)
VALUES ('global')
ON CONFLICT (id) DO NOTHING;

ALTER TABLE public.platform_settings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Anyone can read platform settings" ON public.platform_settings;
CREATE POLICY "Anyone can read platform settings"
ON public.platform_settings
FOR SELECT
TO anon, authenticated
USING (true);

DROP POLICY IF EXISTS "Super admins manage platform settings" ON public.platform_settings;
CREATE POLICY "Super admins manage platform settings"
ON public.platform_settings
FOR ALL
TO authenticated
USING (public.is_super_admin())
WITH CHECK (public.is_super_admin());

GRANT SELECT ON public.platform_settings TO anon, authenticated;
GRANT INSERT, UPDATE ON public.platform_settings TO authenticated;

-- ==============================================================================
-- 3. PARITI AKSES SUPER ADMIN MERENTAS SEMUA JADUAL OPERASI
-- ==============================================================================
DO $$
DECLARE
  tbl TEXT;
  pol TEXT;
  full_access_tables TEXT[] := ARRAY[
    'businesses',
    'business_compliance',
    'business_settings',
    'business_kyc',
    'business_products',
    'billing_invoices',
    'business_platform_transactions',
    'transactions',
    'support_tickets',
    'disputes',
    'dispute_messages',
    'feed_posts',
    'feed_post_reports',
    'feed_music_tracks',
    'users',
    'notifications',
    'conversations',
    'messages',
    'audit_logs',
    'bookings',
    'orders',
    'reviews',
    'team_members'
  ];
  readonly_financial_tables TEXT[] := ARRAY[
    'merchant_balances',
    'merchant_ledger_entries',
    'payout_requests',
    'processed_payment_webhooks'
  ];
BEGIN
  FOREACH tbl IN ARRAY full_access_tables LOOP
    IF to_regclass('public.' || tbl) IS NOT NULL THEN
      EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', tbl);
      pol := 'super_admin_full_access_' || tbl;
      EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', pol, tbl);
      EXECUTE format(
        'CREATE POLICY %I ON public.%I FOR ALL TO authenticated USING (public.is_super_admin()) WITH CHECK (public.is_super_admin())',
        pol, tbl
      );
      EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON public.%I TO authenticated', tbl);
    END IF;
  END LOOP;

  -- Jadual kewangan lejar kekal dilindungi: Super Admin baca secara langsung,
  -- mutasi dikuatkuasakan melalui RPC SECURITY DEFINER yang atomik.
  FOREACH tbl IN ARRAY readonly_financial_tables LOOP
    IF to_regclass('public.' || tbl) IS NOT NULL THEN
      EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', tbl);
      pol := 'super_admin_select_' || tbl;
      EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', pol, tbl);
      EXECUTE format(
        'CREATE POLICY %I ON public.%I FOR SELECT TO authenticated USING (public.is_super_admin())',
        pol, tbl
      );
      EXECUTE format('GRANT SELECT ON public.%I TO authenticated', tbl);
    END IF;
  END LOOP;

  -- Pastikan `audit_logs.business_id` membenarkan NULL bagi acara global Super Admin
  -- (contohnya tetapan platform atau moderasi pos feed yang tidak terikat pada satu premis).
  IF to_regclass('public.audit_logs') IS NOT NULL THEN
    BEGIN
      ALTER TABLE public.audit_logs ALTER COLUMN business_id DROP NOT NULL;
    EXCEPTION WHEN others THEN
      NULL;
    END;
  END IF;
END $$;

-- Pastikan bucket peribadi `kyc-documents` wujud & boleh diakses Super Admin
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'kyc-documents',
  'kyc-documents',
  false,
  8388608,
  ARRAY['image/jpeg', 'image/png', 'image/webp', 'application/pdf']
)
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "kyc docs super admin all" ON storage.objects;
CREATE POLICY "kyc docs super admin all"
ON storage.objects
FOR ALL
TO authenticated
USING (bucket_id = 'kyc-documents' AND public.is_super_admin())
WITH CHECK (bucket_id = 'kyc-documents' AND public.is_super_admin());

-- ==============================================================================
-- 4. RPC ATOMIK PEMPROSESAN PAYOUT PENIAGA (`admin_process_payout_request`)
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.admin_process_payout_request(
  p_payout_id    UUID,
  p_action       TEXT,          -- 'approve_processing' | 'complete' | 'reject'
  p_reference_no TEXT DEFAULT NULL,
  p_notes        TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_req            RECORD;
  v_bal            RECORD;
  v_new_avail      BIGINT;
  v_new_pending    BIGINT;
  v_owner_id       UUID;
  v_biz_name       TEXT;
  v_action_norm    TEXT;
  v_new_status     TEXT;
  v_ledger_type    TEXT;
  v_ledger_desc    TEXT;
  v_notif_title    TEXT;
  v_notif_msg      TEXT;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'Forbidden: super_admin role required' USING ERRCODE = '42501';
  END IF;

  v_action_norm := LOWER(TRIM(COALESCE(p_action, '')));
  IF v_action_norm NOT IN ('approve_processing', 'complete', 'reject') THEN
    RAISE EXCEPTION 'Tindakan tidak sah: %', p_action USING ERRCODE = '22023';
  END IF;

  SELECT *
  INTO v_req
  FROM public.payout_requests
  WHERE id = p_payout_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Permohonan payout tidak ditemui.' USING ERRCODE = 'P0002';
  END IF;

  IF v_req.status IN ('completed', 'rejected') THEN
    RAISE EXCEPTION 'Permohonan payout ini telah dimuktamadkan (%).', v_req.status USING ERRCODE = '22023';
  END IF;

  IF v_action_norm = 'approve_processing' AND v_req.status <> 'pending_approval' THEN
    RAISE EXCEPTION 'Hanya permohonan menunggu boleh dipindahkan ke status pemprosesan.' USING ERRCODE = '22023';
  END IF;

  SELECT owner_user_id, business_name
  INTO v_owner_id, v_biz_name
  FROM public.businesses
  WHERE id = v_req.business_id;

  SELECT *
  INTO v_bal
  FROM public.merchant_balances
  WHERE business_id = v_req.business_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rekod baki peniaga tidak ditemui bagi perniagaan ini.' USING ERRCODE = 'P0002';
  END IF;

  IF v_action_norm = 'approve_processing' THEN
    v_new_status := 'approved_processing';
    UPDATE public.payout_requests
    SET status             = v_new_status,
        admin_reviewer_id  = auth.uid(),
        admin_notes        = COALESCE(NULLIF(TRIM(p_notes), ''), admin_notes),
        reviewed_at        = NOW(),
        updated_at         = NOW()
    WHERE id = p_payout_id;

    v_notif_title := 'Payout Sedang Diproses';
    v_notif_msg   := format('Permohonan pengeluaran RM %s sedang diproses untuk pindahan DuitNow.', to_char(v_req.amount, 'FM999999990.00'));

  ELSIF v_action_norm = 'complete' THEN
    IF v_bal.pending_payout_cents < v_req.amount_cents THEN
      RAISE EXCEPTION 'Baki tertangguh tidak mencukupi untuk melengkapkan payout ini.' USING ERRCODE = '22023';
    END IF;

    v_new_status  := 'completed';
    v_new_avail   := v_bal.available_balance_cents;
    v_new_pending := v_bal.pending_payout_cents - v_req.amount_cents;

    UPDATE public.merchant_balances
    SET pending_payout_cents = v_new_pending,
        updated_at           = NOW()
    WHERE business_id = v_req.business_id;

    UPDATE public.payout_requests
    SET status             = v_new_status,
        admin_reviewer_id  = auth.uid(),
        admin_reference_no = COALESCE(NULLIF(TRIM(p_reference_no), ''), admin_reference_no),
        admin_notes        = COALESCE(NULLIF(TRIM(p_notes), ''), admin_notes),
        reviewed_at        = NOW(),
        updated_at         = NOW()
    WHERE id = p_payout_id;

    v_ledger_type := 'payout_completed';
    v_ledger_desc := format(
      'Payout DuitNow selesai ke %s (%s)%s',
      v_req.bank_name,
      v_req.bank_account_number,
      CASE WHEN NULLIF(TRIM(p_reference_no), '') IS NOT NULL THEN ' • Ruj: ' || TRIM(p_reference_no) ELSE '' END
    );

    INSERT INTO public.merchant_ledger_entries (
      business_id, entry_type, amount_cents, balance_after_cents,
      reference_type, reference_id, description, metadata
    ) VALUES (
      v_req.business_id, v_ledger_type, 0, v_new_avail,
      'payout_request', p_payout_id::TEXT, v_ledger_desc,
      jsonb_build_object(
        'payout_amount_cents', v_req.amount_cents,
        'reference_no', NULLIF(TRIM(p_reference_no), ''),
        'admin_id', auth.uid()
      )
    );

    v_notif_title := 'Payout DuitNow Selesai';
    v_notif_msg   := format(
      'Pengeluaran RM %s ke %s telah berjaya dilepaskan.%s',
      to_char(v_req.amount, 'FM999999990.00'),
      v_req.bank_name,
      CASE WHEN NULLIF(TRIM(p_reference_no), '') IS NOT NULL THEN ' No. Ruj: ' || TRIM(p_reference_no) ELSE '' END
    );

  ELSE -- 'reject'
    v_new_status  := 'rejected';
    v_new_avail   := v_bal.available_balance_cents + v_req.amount_cents;
    v_new_pending := GREATEST(0, v_bal.pending_payout_cents - v_req.amount_cents);

    UPDATE public.merchant_balances
    SET available_balance_cents = v_new_avail,
        pending_payout_cents    = v_new_pending,
        updated_at              = NOW()
    WHERE business_id = v_req.business_id;

    UPDATE public.payout_requests
    SET status            = v_new_status,
        admin_reviewer_id = auth.uid(),
        admin_notes       = COALESCE(NULLIF(TRIM(p_notes), ''), 'Ditolak oleh Super Admin'),
        reviewed_at       = NOW(),
        updated_at        = NOW()
    WHERE id = p_payout_id;

    v_ledger_type := 'payout_rejected_refund';
    v_ledger_desc := format(
      'Permohonan payout ditolak — dana RM %s dikembalikan ke baki tersedia.%s',
      to_char(v_req.amount, 'FM999999990.00'),
      CASE WHEN NULLIF(TRIM(p_notes), '') IS NOT NULL THEN ' Sebab: ' || TRIM(p_notes) ELSE '' END
    );

    INSERT INTO public.merchant_ledger_entries (
      business_id, entry_type, amount_cents, balance_after_cents,
      reference_type, reference_id, description, metadata
    ) VALUES (
      v_req.business_id, v_ledger_type, v_req.amount_cents, v_new_avail,
      'payout_request', p_payout_id::TEXT, v_ledger_desc,
      jsonb_build_object(
        'reason', NULLIF(TRIM(p_notes), ''),
        'admin_id', auth.uid()
      )
    );

    v_notif_title := 'Permohonan Payout Ditolak';
    v_notif_msg   := format(
      'Pengeluaran RM %s ditolak dan dana dikembalikan ke baki tersedia anda.%s',
      to_char(v_req.amount, 'FM999999990.00'),
      CASE WHEN NULLIF(TRIM(p_notes), '') IS NOT NULL THEN ' Sebab: ' || TRIM(p_notes) ELSE '' END
    );
  END IF;

  -- Jejak audit Super Admin
  IF to_regclass('public.audit_logs') IS NOT NULL THEN
    INSERT INTO public.audit_logs (
      business_id, actor_user_id, actor_role, action, severity,
      target_type, target_id, description, metadata
    ) VALUES (
      v_req.business_id,
      auth.uid(),
      'super_admin',
      'admin_payout_' || v_action_norm,
      CASE WHEN v_action_norm = 'reject' THEN 'warning' ELSE 'info' END,
      'payout_request',
      p_payout_id::TEXT,
      format('Super Admin %s payout RM %s bagi %s', v_action_norm, to_char(v_req.amount, 'FM999999990.00'), COALESCE(v_biz_name, v_req.business_id::TEXT)),
      jsonb_build_object(
        'payout_id', p_payout_id,
        'amount_cents', v_req.amount_cents,
        'new_status', v_new_status,
        'reference_no', NULLIF(TRIM(p_reference_no), ''),
        'notes', NULLIF(TRIM(p_notes), '')
      )
    );
  END IF;

  -- Notifikasi pemilik perniagaan
  IF v_owner_id IS NOT NULL AND to_regclass('public.notifications') IS NOT NULL THEN
    INSERT INTO public.notifications (
      user_id, business_id, title, message, type, reference_id
    ) VALUES (
      v_owner_id, v_req.business_id, v_notif_title, v_notif_msg, 'pembayaran', p_payout_id::TEXT
    );
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'payout_id', p_payout_id,
    'status', v_new_status
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_process_payout_request(UUID, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_process_payout_request(UUID, TEXT, TEXT, TEXT) TO authenticated, service_role;

-- ==============================================================================
-- 5. RPC KESIHATAN DB SEBENAR YANG SERAGAM (`public.get_db_health_metrics`)
-- ==============================================================================
DROP FUNCTION IF EXISTS public.get_db_health_metrics();

CREATE OR REPLACE FUNCTION public.get_db_health_metrics()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_db_size_bytes     BIGINT := 0;
  v_active_conns      INTEGER := 0;
  v_total_conns       INTEGER := 0;
  v_max_conns         INTEGER := 60;
  v_cache_hit         NUMERIC := 100.0;
  v_businesses_count  BIGINT := 0;
  v_users_count       BIGINT := 0;
  v_bookings_count    BIGINT := 0;
  v_orders_count      BIGINT := 0;
  v_active_queries    JSONB := '[]'::jsonb;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'Forbidden: super_admin role required' USING ERRCODE = '42501';
  END IF;

  SELECT pg_database_size(current_database()) INTO v_db_size_bytes;

  SELECT
    count(*) FILTER (WHERE state = 'active')::INTEGER,
    count(*)::INTEGER
  INTO v_active_conns, v_total_conns
  FROM pg_stat_activity
  WHERE datname = current_database();

  SELECT COALESCE(NULLIF(setting, '')::INTEGER, 60)
  INTO v_max_conns
  FROM pg_settings
  WHERE name = 'max_connections';

  SELECT CASE
    WHEN COALESCE(sum(blks_hit), 0) + COALESCE(sum(blks_read), 0) > 0
      THEN round((sum(blks_hit)::NUMERIC / (sum(blks_hit) + sum(blks_read))) * 100, 2)
    ELSE 100.0
  END
  INTO v_cache_hit
  FROM pg_stat_database
  WHERE datname = current_database();

  IF to_regclass('public.businesses') IS NOT NULL THEN
    SELECT count(*) FROM public.businesses INTO v_businesses_count;
  END IF;
  IF to_regclass('public.users') IS NOT NULL THEN
    SELECT count(*) FROM public.users INTO v_users_count;
  END IF;
  IF to_regclass('public.bookings') IS NOT NULL THEN
    SELECT count(*) FROM public.bookings INTO v_bookings_count;
  END IF;
  IF to_regclass('public.orders') IS NOT NULL THEN
    SELECT count(*) FROM public.orders INTO v_orders_count;
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'pid', q.pid,
        'state', q.state,
        'duration_ms', q.duration_ms,
        'query', q.query_preview
      )
    ),
    '[]'::jsonb
  )
  INTO v_active_queries
  FROM (
    SELECT
      pid,
      state,
      GREATEST(0, ROUND(EXTRACT(EPOCH FROM (now() - query_start)) * 1000))::BIGINT AS duration_ms,
      LEFT(REGEXP_REPLACE(COALESCE(query, ''), '\s+', ' ', 'g'), 160) AS query_preview
    FROM pg_stat_activity
    WHERE datname = current_database()
      AND pid <> pg_backend_pid()
      AND state IS NOT NULL
      AND state <> 'idle'
      AND query IS NOT NULL
      AND query NOT ILIKE '%pg_stat_activity%'
    ORDER BY query_start ASC NULLS LAST
    LIMIT 8
  ) q;

  RETURN jsonb_build_object(
    'db_size_bytes', v_db_size_bytes,
    'db_size_mb', round((v_db_size_bytes::NUMERIC / (1024 * 1024)), 2),
    'active_connections', v_active_conns,
    'total_connections', v_total_conns,
    'max_connections', v_max_conns,
    'cache_hit_rate', v_cache_hit,
    'total_businesses', v_businesses_count,
    'total_users', v_users_count,
    'total_bookings', v_bookings_count,
    'total_orders', v_orders_count,
    'active_queries', v_active_queries,
    'checked_at', now()
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_db_health_metrics() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_db_health_metrics() TO authenticated, service_role;

COMMIT;
