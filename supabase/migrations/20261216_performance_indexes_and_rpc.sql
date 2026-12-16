-- ==============================================================================
-- PERFORMANCE: COMPOSITE INDEXES & READY BUSINESS RPC
-- Tarikh : 2026-12-16
-- Fail   : 20261216_performance_indexes_and_rpc.sql
-- ==============================================================================

-- Safely create indexes ONLY on real base tables & verified columns
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_tables WHERE schemaname = 'public' AND tablename = 'bookings') THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_bookings_biz_date_status ON public.bookings (business_id, booking_date, status)';
    IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'bookings' AND column_name = 'customer_id') THEN
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_bookings_customer_biz ON public.bookings (customer_id, business_id)';
    ELSIF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'bookings' AND column_name = 'user_id') THEN
      EXECUTE 'CREATE INDEX IF NOT EXISTS idx_bookings_user_biz ON public.bookings (user_id, business_id)';
    END IF;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_tables WHERE schemaname = 'public' AND tablename = 'orders')
     AND EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'orders' AND column_name = 'customer_id') THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_orders_customer_biz ON public.orders (customer_id, business_id)';
  END IF;

  IF EXISTS (SELECT 1 FROM pg_tables WHERE schemaname = 'public' AND tablename = 'reviews') THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_reviews_biz_created ON public.reviews (business_id, created_at DESC)';
  END IF;

  IF EXISTS (SELECT 1 FROM pg_tables WHERE schemaname = 'public' AND tablename = 'businesses') THEN
    EXECUTE 'CREATE INDEX IF NOT EXISTS idx_businesses_status ON public.businesses (status)';
  END IF;
END $$;

-- Ultra-fast schema-adaptive RPC returning distinct business_ids with >= 1 product or service
CREATE OR REPLACE FUNCTION public.get_ready_business_ids()
RETURNS TABLE(business_id UUID)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  prod_col TEXT;
  svc_col TEXT;
BEGIN
  SELECT column_name INTO prod_col
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'products'
    AND column_name IN ('business_id', 'shop_id', 'store_id')
  LIMIT 1;

  SELECT column_name INTO svc_col
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'services'
    AND column_name IN ('business_id', 'shop_id', 'store_id')
  LIMIT 1;

  IF prod_col IS NOT NULL AND svc_col IS NOT NULL THEN
    RETURN QUERY EXECUTE format(
      'SELECT DISTINCT %I::uuid AS business_id FROM public.products WHERE %I IS NOT NULL
       UNION
       SELECT DISTINCT %I::uuid AS business_id FROM public.services WHERE %I IS NOT NULL',
      prod_col, prod_col, svc_col, svc_col
    );
  ELSIF prod_col IS NOT NULL THEN
    RETURN QUERY EXECUTE format(
      'SELECT DISTINCT %I::uuid AS business_id FROM public.products WHERE %I IS NOT NULL',
      prod_col, prod_col
    );
  ELSIF svc_col IS NOT NULL THEN
    RETURN QUERY EXECUTE format(
      'SELECT DISTINCT %I::uuid AS business_id FROM public.services WHERE %I IS NOT NULL',
      svc_col, svc_col
    );
  END IF;
END;
$$;

GRANT EXECUTE ON FUNCTION public.get_ready_business_ids() TO anon, authenticated;
