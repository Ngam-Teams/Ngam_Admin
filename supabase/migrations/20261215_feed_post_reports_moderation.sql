-- ==============================================================================
-- CHAT & DISPUTE: FEED POST REPORTS & MODERATION
-- Tarikh : 2026-12-15
-- Fail   : 20261215_feed_post_reports_moderation.sql
-- ==============================================================================

CREATE TABLE IF NOT EXISTS public.feed_post_reports (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  post_id TEXT NOT NULL,
  business_id UUID NULL,
  reporter_id UUID NULL REFERENCES auth.users(id) ON DELETE SET NULL,
  report_type TEXT NOT NULL DEFAULT 'report' CHECK (report_type IN ('report', 'dislike')),
  reason TEXT NOT NULL DEFAULT '',
  post_caption TEXT NULL,
  post_media_url TEXT NULL,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'dismissed', 'removed', 'resolved')),
  admin_note TEXT NULL,
  resolved_by UUID NULL REFERENCES auth.users(id) ON DELETE SET NULL,
  resolved_at TIMESTAMPTZ NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Add columns safely if table already existed with minimal schema
ALTER TABLE public.feed_post_reports ADD COLUMN IF NOT EXISTS business_id UUID NULL;
ALTER TABLE public.feed_post_reports ADD COLUMN IF NOT EXISTS report_type TEXT NOT NULL DEFAULT 'report';
ALTER TABLE public.feed_post_reports ADD COLUMN IF NOT EXISTS post_caption TEXT NULL;
ALTER TABLE public.feed_post_reports ADD COLUMN IF NOT EXISTS post_media_url TEXT NULL;
ALTER TABLE public.feed_post_reports ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'pending';
ALTER TABLE public.feed_post_reports ADD COLUMN IF NOT EXISTS admin_note TEXT NULL;
ALTER TABLE public.feed_post_reports ADD COLUMN IF NOT EXISTS resolved_by UUID NULL;
ALTER TABLE public.feed_post_reports ADD COLUMN IF NOT EXISTS resolved_at TIMESTAMPTZ NULL;

CREATE INDEX IF NOT EXISTS idx_feed_post_reports_status_created
  ON public.feed_post_reports (status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_feed_post_reports_post_id
  ON public.feed_post_reports (post_id);

ALTER TABLE public.feed_post_reports ENABLE ROW LEVEL SECURITY;

-- Any signed-in user can submit a feed report or dislike
DROP POLICY IF EXISTS "Users can submit feed post reports" ON public.feed_post_reports;
CREATE POLICY "Users can submit feed post reports"
  ON public.feed_post_reports
  FOR INSERT
  TO authenticated
  WITH CHECK (reporter_id IS NULL OR reporter_id = auth.uid());

-- Admins / staff can view and moderate all feed reports
DROP POLICY IF EXISTS "Admins can view all feed post reports" ON public.feed_post_reports;
CREATE POLICY "Admins can view all feed post reports"
  ON public.feed_post_reports
  FOR SELECT
  TO authenticated
  USING (
    reporter_id = auth.uid()
    OR EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = auth.uid()
        AND LOWER(COALESCE(p.role, '')) IN ('admin', 'super_admin', 'superadmin', 'moderator', 'staff')
    )
  );

DROP POLICY IF EXISTS "Admins can update feed post reports" ON public.feed_post_reports;
CREATE POLICY "Admins can update feed post reports"
  ON public.feed_post_reports
  FOR UPDATE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = auth.uid()
        AND LOWER(COALESCE(p.role, '')) IN ('admin', 'super_admin', 'superadmin', 'moderator', 'staff')
    )
  );
