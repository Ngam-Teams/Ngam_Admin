-- ==============================================================================
-- PERFORMANCE: COMPOSITE INDEXES & READY BUSINESS RPC
-- Tarikh : 2026-12-16
-- Fail   : 20261216_performance_indexes_and_rpc.sql
-- ==============================================================================

-- 1. Composite indexes for hot customer discovery, booking & review queries
CREATE INDEX IF NOT EXISTS idx_products_biz_active
  ON public.products (business_id, is_active)
  WHERE is_active = true;

CREATE INDEX IF NOT EXISTS idx_services_biz_active
  ON public.services (business_id, is_active)
  WHERE is_active = true;

CREATE INDEX IF NOT EXISTS idx_bookings_biz_date_status
  ON public.bookings (business_id, booking_date, status);

CREATE INDEX IF NOT EXISTS idx_bookings_user_biz
  ON public.bookings (user_id, business_id);

CREATE INDEX IF NOT EXISTS idx_orders_customer_biz
  ON public.orders (customer_id, business_id);

CREATE INDEX IF NOT EXISTS idx_reviews_biz_created
  ON public.reviews (business_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_businesses_status
  ON public.businesses (status);

-- 2. Ultra-fast RPC returning distinct business_ids with >= 1 active product or service
--    Replaces pulling 500+500 rows on every Home screen open.
CREATE OR REPLACE FUNCTION public.get_ready_business_ids()
RETURNS TABLE(business_id UUID)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT DISTINCT p.business_id
  FROM public.products p
  WHERE p.is_active = true AND p.business_id IS NOT NULL
  UNION
  SELECT DISTINCT s.business_id
  FROM public.services s
  WHERE s.is_active = true AND s.business_id IS NOT NULL;
$$;

GRANT EXECUTE ON FUNCTION public.get_ready_business_ids() TO anon, authenticated;
