import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.6";

const ALLOWED_ORIGINS = new Set([
  "https://admin.ngam.dev",
  "https://staging-admin.ngam.dev",
]);

function isAllowedAdminOrigin(origin: string): boolean {
  if (!origin) return false;
  if (ALLOWED_ORIGINS.has(origin)) return true;
  return /^https:\/\/([a-z0-9-]+\.)?ngam-admin\.pages\.dev$/i.test(origin);
}

function buildCorsHeaders(req: Request): Record<string, string> {
  const origin = req.headers.get("origin") ?? "";
  const allowOrigin = isAllowedAdminOrigin(origin) ? origin : "https://admin.ngam.dev";
  return {
    "Access-Control-Allow-Origin": allowOrigin,
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const ALLOWED_TIERS = new Set(["free", "starter", "basic", "growth", "pro", "business", "enterprise"]);
const ALLOWED_STATUSES = new Set(["active", "trial", "suspended"]);

serve(async (req: Request) => {
  const corsHeaders = buildCorsHeaders(req);
  const json = (body: Record<string, unknown>, status = 200): Response =>
    new Response(JSON.stringify(body), {
      status,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });

  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return json({ error: "Method not allowed" }, 405);
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  if (!/^Bearer\s+/i.test(authHeader)) {
    return json({ error: "Missing or invalid Authorization header" }, 401);
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

    if (!supabaseUrl || !supabaseAnonKey || !supabaseServiceKey) {
      return json({ error: "Service unavailable" }, 500);
    }

    const supabase = createClient(supabaseUrl, supabaseAnonKey, {
      global: { headers: { Authorization: authHeader } },
    });

    const { data: { user }, error: authError } = await supabase.auth.getUser();
    if (authError || !user) {
      return json({ error: "Invalid authentication token" }, 401);
    }

    const supabaseAdmin = createClient(supabaseUrl, supabaseServiceKey, {
      auth: { autoRefreshToken: false, persistSession: false },
    });

    // Strict super_admin check using .eq('role', 'super_admin').maybeSingle()
    const { data: roleData, error: roleError } = await supabaseAdmin
      .from("user_roles")
      .select("role")
      .eq("user_id", user.id)
      .eq("role", "super_admin")
      .maybeSingle();

    if (roleError || roleData?.role !== "super_admin") {
      return json({ error: "Forbidden: Requires super_admin role" }, 403);
    }

    const body = (await req.json()) as Record<string, unknown>;
    const action = String(body?.action ?? "").trim();
    const businessId = String(body?.businessId ?? "").trim();
    const tier = String(body?.tier ?? "").trim().toLowerCase();
    const status = String(body?.status ?? "").trim().toLowerCase();

    if (!businessId || !UUID_REGEX.test(businessId)) {
      return json({ error: "Valid businessId is required" }, 400);
    }

    const clientIp =
      req.headers.get("cf-connecting-ip") ||
      req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ||
      null;

    const recordAudit = async (
      auditAction: string,
      description: string,
      metadata: Record<string, unknown>,
      severity = "warning",
    ) => {
      try {
        await supabaseAdmin.from("audit_logs").insert({
          business_id: businessId,
          actor_user_id: user.id,
          actor_email: user.email ?? null,
          actor_role: "super_admin",
          action: auditAction,
          severity,
          target_type: "business",
          target_id: businessId,
          description,
          metadata,
          ip_address: clientIp,
        });
      } catch (auditErr) {
        console.warn("[admin-business-manager] Audit log insert warning:", auditErr);
      }
    };

    switch (action) {
      case "suspend_business": {
        const { error: suspendError } = await supabaseAdmin
          .from("businesses")
          .update({ status: "suspended" })
          .eq("id", businessId);

        if (suspendError) throw suspendError;
        await recordAudit(
          "admin_suspend_business",
          `Super Admin suspended business ${businessId}`,
          { action, businessId },
          "critical",
        );
        return json({ success: true, message: "Business suspended successfully" }, 200);
      }

      case "reactivate_business": {
        const { error: reactivateError } = await supabaseAdmin
          .from("businesses")
          .update({ status: "active" })
          .eq("id", businessId);

        if (reactivateError) throw reactivateError;
        await recordAudit(
          "admin_reactivate_business",
          `Super Admin reactivated business ${businessId}`,
          { action, businessId },
          "info",
        );
        return json({ success: true, message: "Business reactivated successfully" }, 200);
      }

      case "update_business_status": {
        if (!status || !ALLOWED_STATUSES.has(status)) {
          return json({ error: "Invalid business status" }, 400);
        }
        const { error: statusError } = await supabaseAdmin
          .from("businesses")
          .update({ status })
          .eq("id", businessId);

        if (statusError) throw statusError;
        await recordAudit(
          "admin_update_business_status",
          `Super Admin updated business ${businessId} status to ${status}`,
          { action, businessId, status },
          status === "suspended" ? "critical" : "info",
        );
        return json({ success: true, message: `Business status updated to ${status}` }, 200);
      }

      case "upgrade_business": {
        if (!tier || !ALLOWED_TIERS.has(tier)) {
          return json({ error: "Invalid subscription tier" }, 400);
        }
        const updatePayload: Record<string, unknown> = {
          business_subscription_tier: tier,
        };
        if (status && ALLOWED_STATUSES.has(status)) {
          updatePayload.status = status;
        }
        const { error: upgradeError } = await supabaseAdmin
          .from("businesses")
          .update(updatePayload)
          .eq("id", businessId);

        if (upgradeError) throw upgradeError;
        await recordAudit(
          "admin_upgrade_business",
          `Super Admin updated business ${businessId} tier to ${tier}`,
          { action, businessId, tier, ...(status ? { status } : {}) },
          "info",
        );
        return json({ success: true, message: `Business upgraded to ${tier}` }, 200);
      }

      case "update_platform_fee": {
        const fee = Number(body?.platformFeePercent);
        if (!Number.isFinite(fee) || fee < 0 || fee > 30) {
          return json({ error: "Invalid platformFeePercent (must be 0..30)" }, 400);
        }
        const { error: feeError } = await supabaseAdmin
          .from("businesses")
          .update({ platform_fee_percent: Number(fee.toFixed(2)) })
          .eq("id", businessId);

        if (feeError) throw feeError;
        await recordAudit(
          "admin_update_platform_fee",
          `Super Admin updated business ${businessId} platform fee to ${fee.toFixed(2)}%`,
          { action, businessId, platform_fee_percent: Number(fee.toFixed(2)) },
          "warning",
        );
        return json({ success: true, message: `Platform fee updated to ${fee.toFixed(2)}%` }, 200);
      }

      case "get_business_session": {
        const { data: business, error: sessionError } = await supabaseAdmin
          .from("businesses")
          .select("*")
          .eq("id", businessId)
          .maybeSingle();

        if (sessionError) throw sessionError;
        if (!business) {
          return json({ error: "Business not found" }, 404);
        }
        await recordAudit(
          "admin_get_business_session",
          `Super Admin inspected business session ${businessId}`,
          { action, businessId },
          "info",
        );
        return json({ success: true, business }, 200);
      }

      default:
        return json({ error: "Invalid action" }, 400);
    }
  } catch (err) {
    console.error("[admin-business-manager] Internal error:", err);
    return json({ error: "Internal server error" }, 500);
  }
});
