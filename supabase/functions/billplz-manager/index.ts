import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.6";

/**
 * HARDENED BILLPLZ MANAGER (`billplz-manager`)
 * ---------------------------------------------------------------------------
 * Default state: DECOMMISSIONED (`410 Gone` unless `BILLPLZ_ENABLED === "true"`),
 * as Ngam Ecosystem uses CHIP Asia (`payment-webhook`).
 *
 * If explicitly re-enabled (`BILLPLZ_ENABLED=true`):
 *  - `/webhook`: Fail-closed HMAC-SHA256 `X-Signature` verification (requires
 *    `BILLPLZ_X_SIGNATURE_KEY`) using constant-time comparison before touching DB.
 *  - `action: "generate"`: Strictly authenticates Bearer JWT (`super_admin` or
 *    business owner of the invoice) & reads authoritative `amount_due` directly
 *    from `public.billing_invoices` (never trusts client-supplied amounts).
 *  - API URL driven by `BILLPLZ_ENV` (`live` vs `sandbox`).
 *  - Strict CORS (`https://admin.ngam.dev` / official Ngam origins) & no 500 leaks.
 */

const PROD_ORIGINS = new Set([
  "https://admin.ngam.dev",
  "https://business.ngam.dev",
]);

const STAGING_ORIGINS = new Set([
  "https://staging-admin.ngam.dev",
  "https://staging-business.ngam.dev",
]);

const STAGING_PAGES_REGEX =
  /^https:\/\/[a-z0-9-]+\.(ngam-admin|ngam-business)\.pages\.dev$/i;

const IS_STAGING_PROJECT = (Deno.env.get("SUPABASE_URL") || "").includes(
  "wnqlojritbuvpyntwfhb",
);

const DEFAULT_ADMIN_ORIGIN = IS_STAGING_PROJECT
  ? "https://staging-admin.ngam.dev"
  : "https://admin.ngam.dev";

function isProdOrigin(origin: string): boolean {
  return PROD_ORIGINS.has(origin);
}

function isStagingOrigin(origin: string): boolean {
  return STAGING_ORIGINS.has(origin) || STAGING_PAGES_REGEX.test(origin);
}

function isAllowedOrigin(origin: string): boolean {
  if (!origin) return false;
  return isProdOrigin(origin) || isStagingOrigin(origin);
}

/** Strict same-environment redirect check (blocks cross-env Staging <-> Production redirects). */
function resolveBillingRedirectUrl(req: Request): string {
  const origin = (req.headers.get("origin") ?? "").trim();
  const allowed = IS_STAGING_PROJECT
    ? isStagingOrigin(origin)
    : isProdOrigin(origin);
  return `${allowed ? origin : DEFAULT_ADMIN_ORIGIN}/billing`;
}

function buildCorsHeaders(req: Request): Record<string, string> {
  const origin = req.headers.get("origin") ?? "";
  const allowOrigin = isAllowedOrigin(origin) ? origin : DEFAULT_ADMIN_ORIGIN;
  return {
    "Access-Control-Allow-Origin": allowOrigin,
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}

const enc = new TextEncoder();

function toHex(buf: ArrayBuffer): string {
  return Array.from(new Uint8Array(buf))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function timingSafeEqual(a: string, b: string): boolean {
  const ab = enc.encode(a);
  const bb = enc.encode(b);
  if (ab.length !== bb.length) return false;
  let diff = 0;
  for (let i = 0; i < ab.length; i++) {
    diff |= ab[i] ^ bb[i];
  }
  return diff === 0;
}

async function computeBillplzXSignature(
  formData: FormData,
  xSignatureKey: string,
): Promise<string> {
  // Billplz X-Signature V3 spec: sort all keys except x_signature alphabetically,
  // format as `key + value`, join with `|`, HMAC-SHA256 hex digest.
  const entries: Array<[string, string]> = [];
  for (const [k, v] of formData.entries()) {
    if (k === "x_signature") continue;
    entries.push([k, typeof v === "string" ? v : ""]);
  }
  entries.sort((a, b) => a[0].localeCompare(b[0]));
  const sourceString = entries.map(([k, v]) => `${k}${v}`).join("|");
  const key = await crypto.subtle.importKey(
    "raw",
    enc.encode(xSignatureKey),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign("HMAC", key, enc.encode(sourceString));
  return toHex(sig);
}

const BILLPLZ_ENABLED =
  (Deno.env.get("BILLPLZ_ENABLED") || "false").trim().toLowerCase() === "true";
const BILLPLZ_ENV =
  (Deno.env.get("BILLPLZ_ENV") || "sandbox").trim().toLowerCase() === "live"
    ? "live"
    : "sandbox";
const BILLPLZ_API_URL =
  BILLPLZ_ENV === "live"
    ? "https://www.billplz.com/api/v3"
    : "https://www.billplz-sandbox.com/api/v3";
const BILLPLZ_API_KEY = (Deno.env.get("BILLPLZ_API_KEY") || "").trim();
const BILLPLZ_COLLECTION_ID = (Deno.env.get("BILLPLZ_COLLECTION_ID") || "").trim();
const BILLPLZ_X_SIGNATURE_KEY = (Deno.env.get("BILLPLZ_X_SIGNATURE_KEY") || "").trim();
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";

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

  // Decommissioned by default (Ngam uses CHIP Asia)
  if (!BILLPLZ_ENABLED) {
    return json(
      {
        error: "Billplz integration has been decommissioned. Ngam uses CHIP Asia.",
        code: "BILLPLZ_DECOMMISSIONED",
      },
      410,
    );
  }

  if (req.method !== "POST") {
    return json({ error: "Method not allowed" }, 405);
  }

  try {
    if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
      return json({ error: "Service unavailable" }, 500);
    }

    const supabaseAdmin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
      auth: { autoRefreshToken: false, persistSession: false },
    });
    const urlPattern = new URL(req.url);

    // -------------------------------------------------------------------------
    // 1. WEBHOOK: Fail-Closed HMAC-SHA256 X-Signature Verification
    // -------------------------------------------------------------------------
    if (urlPattern.pathname.endsWith("/webhook")) {
      if (!BILLPLZ_X_SIGNATURE_KEY) {
        console.error("[billplz-manager] BILLPLZ_X_SIGNATURE_KEY missing — failing closed.");
        return json({ error: "Webhook signature key not configured" }, 500);
      }

      const formData = await req.formData();
      const providedSig = String(
        formData.get("x_signature") || req.headers.get("x-signature") || "",
      )
        .trim()
        .toLowerCase();

      if (!providedSig) {
        return json({ error: "Missing X-Signature" }, 401);
      }

      const expectedSig = await computeBillplzXSignature(formData, BILLPLZ_X_SIGNATURE_KEY);
      if (!timingSafeEqual(providedSig, expectedSig)) {
        console.error("[billplz-manager] Invalid Billplz X-Signature rejected.");
        return json({ error: "Invalid X-Signature" }, 401);
      }

      const billId = String(formData.get("id") || "").trim();
      const state = String(formData.get("state") || "").trim().toLowerCase();
      const paid = String(formData.get("paid") || "").trim().toLowerCase() === "true";

      if (paid && state === "paid" && billId) {
        const { error } = await supabaseAdmin
          .from("billing_invoices")
          .update({ status: "paid", updated_at: new Date().toISOString() })
          .eq("gateway_id", billId);
        if (error) {
          console.error("[billplz-manager] Failed updating invoice:", error);
          return json({ error: "Failed to update invoice" }, 500);
        }
        return json({ message: "Invoice marked as paid" }, 200);
      }

      return json({ message: "Ignored" }, 200);
    }

    // -------------------------------------------------------------------------
    // 2. GENERATE PAYMENT LINK: JWT Auth (super_admin or invoice business owner)
    //    + Authoritative DB `amount_due` lookup
    // -------------------------------------------------------------------------
    const authHeader = req.headers.get("Authorization") || "";
    if (!/^Bearer\s+/i.test(authHeader)) {
      return json({ error: "Unauthorized" }, 401);
    }
    const jwt = authHeader.replace(/^Bearer\s+/i, "").trim();
    const { data: userData, error: authErr } = await supabaseAdmin.auth.getUser(jwt);
    if (authErr || !userData?.user) {
      return json({ error: "Invalid authentication token" }, 401);
    }
    const callerId = userData.user.id;

    const body = (await req.json()) as Record<string, unknown>;
    if (body.action !== "generate") {
      return json({ error: "Invalid action" }, 400);
    }

    const invoiceId = String(body.invoice_id || "").trim();
    if (!invoiceId) {
      return json({ error: "invoice_id is required" }, 400);
    }

    const { data: invoice, error: invErr } = await supabaseAdmin
      .from("billing_invoices")
      .select("id, business_id, amount_due, status, is_waived")
      .eq("id", invoiceId)
      .maybeSingle();

    if (invErr || !invoice) {
      return json({ error: "Invoice not found" }, 404);
    }

    // Verify caller is super_admin or owner of invoice.business_id
    const { data: roleRow } = await supabaseAdmin
      .from("user_roles")
      .select("role")
      .eq("user_id", callerId)
      .eq("role", "super_admin")
      .maybeSingle();
    const isSuperAdmin = roleRow?.role === "super_admin";

    let isOwner = false;
    let businessEmail = "billing@ngam.dev";
    let businessName = "Ngam Merchant";

    if (invoice.business_id) {
      const { data: biz } = await supabaseAdmin
        .from("businesses")
        .select("owner_user_id, business_email, business_name")
        .eq("id", invoice.business_id)
        .maybeSingle();
      if (biz) {
        isOwner = String(biz.owner_user_id) === callerId;
        if (biz.business_email) businessEmail = String(biz.business_email);
        if (biz.business_name) businessName = String(biz.business_name);
      }
    }

    if (!isSuperAdmin && !isOwner) {
      return json({ error: "Forbidden" }, 403);
    }

    if (invoice.status === "paid" || invoice.is_waived === true) {
      return json({ error: "Invoice is already settled" }, 409);
    }

    const amountDue = Number(invoice.amount_due || 0);
    if (!Number.isFinite(amountDue) || amountDue <= 0) {
      return json({ error: "Invalid authoritative invoice amount" }, 422);
    }

    if (!BILLPLZ_API_KEY || !BILLPLZ_COLLECTION_ID) {
      return json({ error: "Billplz credentials not configured" }, 500);
    }

    const response = await fetch(`${BILLPLZ_API_URL}/bills`, {
      method: "POST",
      headers: {
        Authorization: `Basic ${btoa(BILLPLZ_API_KEY + ":")}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        collection_id: BILLPLZ_COLLECTION_ID,
        description: `Ngam Platform Fee - Invoice ${invoice.id}`,
        email: businessEmail,
        name: businessName,
        amount: Math.round(amountDue * 100),
        callback_url: `${SUPABASE_URL}/functions/v1/billplz-manager/webhook`,
        redirect_url: resolveBillingRedirectUrl(req),
      }),
    });

    if (!response.ok) {
      console.error("[billplz-manager] Billplz API error:", response.status);
      return json({ error: "Failed to generate payment link" }, 502);
    }

    const billplzData = await response.json();
    if (billplzData?.id) {
      await supabaseAdmin
        .from("billing_invoices")
        .update({ gateway_id: String(billplzData.id) })
        .eq("id", invoice.id);
    }

    return json({ id: billplzData?.id, url: billplzData?.url }, 200);
  } catch (err) {
    console.error("[billplz-manager] Internal error:", err);
    return json({ error: "Internal server error" }, 500);
  }
});
