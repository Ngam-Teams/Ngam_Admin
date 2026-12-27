-- ==============================================================================
-- SECURITY PATCH: STAGING & PRODUCTION SUPER ADMIN FULL ACCESS PARITY
-- Tarikh : 2026-12-27
-- Fail   : 20261227_staging_admin_full_access_parity.sql
-- ==============================================================================
-- Tujuan:
--   Memastikan akaun `super_admin` dalam kedua-dua pangkalan data (Staging &
--   Production) mempunyai akses penuh dan seragam untuk semua modul Ngam Admin:
--   1. Fungsi `public.is_super_admin()` (SECURITY DEFINER, search_path terkunci)
--      + polisi `user_roles` bebas-rekursi supaya pengesahan peranan tidak gagal.
--   2. Akses eKYC penuh: `business_kyc`, `business_compliance`, bucket peribadi
--      `kyc-documents` (`storage.objects`) untuk buka signed URL IC / SSM.
--   3. Akses penuh Super Admin untuk: `businesses`, `business_settings`,
--      `billing_invoices`, `support_tickets`, `disputes`, `dispute_messages`,
--      `feed_post_reports`, `feed_music_tracks`, `posts`, `users`,
--      `notifications`, `conversations`, `messages`, `audit_logs`,
--      `admin_tenant_view`, serta RPC `get_db_health_metrics()`.
--   4. GRANT jadual/skema yang lengkap untuk `authenticated` & `service_role`.
--   Selamat dijalankan berulang kali (100% idempotent) pada Staging & Production.
-- ==============================================================================

BEGIN;

-- ==============================================================================
-- 1. TERAS PERANAN: `public.is_super_admin()` & POLISI `user_roles`
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.is_super_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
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
-- 2. AKSES eKYC PENUH (`business_kyc`, `business_compliance`, `kyc-documents`)
-- ==============================================================================
DO $$
BEGIN
  IF to_regclass('public.business_kyc') IS NOT NULL THEN
    ALTER TABLE public.business_kyc ADD COLUMN IF NOT EXISTS consent_at TIMESTAMPTZ;
    ALTER TABLE public.business_kyc ADD COLUMN IF NOT EXISTS licence_no TEXT;
    ALTER TABLE public.business_kyc ENABLE ROW LEVEL SECURITY;

    DROP POLICY IF EXISTS "kyc super admin all" ON public.business_kyc;
    CREATE POLICY "kyc super admin all"
    ON public.business_kyc
    FOR ALL
    TO authenticated
    USING (public.is_super_admin())
    WITH CHECK (public.is_super_admin());

    GRANT SELECT, INSERT, UPDATE, DELETE ON public.business_kyc TO authenticated;
  END IF;

  IF to_regclass('public.business_compliance') IS NOT NULL THEN
    ALTER TABLE public.business_compliance ENABLE ROW LEVEL SECURITY;

    DROP POLICY IF EXISTS "super admin read compliance" ON public.business_compliance;
    DROP POLICY IF EXISTS "super admin all compliance" ON public.business_compliance;
    CREATE POLICY "super admin all compliance"
    ON public.business_compliance
    FOR ALL
    TO authenticated
    USING (public.is_super_admin())
    WITH CHECK (public.is_super_admin());

    GRANT SELECT, INSERT, UPDATE ON public.business_compliance TO authenticated;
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
-- 3. POLISI SUPER ADMIN SERAGAM UNTUK SEMUA MODUL PORTAL ADMIN
-- ==============================================================================
DO $$
DECLARE
  tbl TEXT;
  pol TEXT;
  admin_tables TEXT[] := ARRAY[
    'businesses',
    'business_settings',
    'billing_invoices',
    'support_tickets',
    'disputes',
    'dispute_messages',
    'feed_post_reports',
    'feed_music_tracks',
    'posts',
    'users',
    'notifications',
    'conversations',
    'messages',
    'audit_logs',
    'bookings',
    'orders',
    'transactions',
    'team_members'
  ];
BEGIN
  FOREACH tbl IN ARRAY admin_tables LOOP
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
END $$;

-- Pastikan view `admin_tenant_view` wujud & boleh dibaca Super Admin
DO $$
BEGIN
  IF to_regclass('public.admin_tenant_view') IS NOT NULL THEN
    GRANT SELECT ON public.admin_tenant_view TO authenticated, service_role;
  END IF;
END $$;

-- ==============================================================================
-- 4. RPC KESIHATAN PANGKALAN DATA (`get_db_health_metrics`) UNTUK DEVOPS TAB
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.get_db_health_metrics()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_db_size_bytes BIGINT := 0;
  v_active_conns INTEGER := 0;
  v_businesses_count BIGINT := 0;
  v_users_count BIGINT := 0;
  v_bookings_count BIGINT := 0;
  v_orders_count BIGINT := 0;
BEGIN
  IF NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'Forbidden: super_admin role required';
  END IF;

  SELECT pg_database_size(current_database()) INTO v_db_size_bytes;
  SELECT count(*)::INTEGER FROM pg_stat_activity WHERE datname = current_database() INTO v_active_conns;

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

  RETURN jsonb_build_object(
    'db_size_bytes', v_db_size_bytes,
    'db_size_mb', round((v_db_size_bytes::NUMERIC / (1024 * 1024)), 2),
    'active_connections', v_active_conns,
    'total_businesses', v_businesses_count,
    'total_users', v_users_count,
    'total_bookings', v_bookings_count,
    'total_orders', v_orders_count,
    'checked_at', now()
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_db_health_metrics() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_db_health_metrics() TO authenticated, service_role;

COMMIT;
