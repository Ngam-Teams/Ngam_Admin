import { serve } from "https://deno.land/std@0.168.0/http/server.ts";

/**
 * DECOMMISSIONED: billplz-manager
 * ---------------------------------------------------------------------------
 * Ngam Ecosystem has migrated exclusively to CHIP Asia (`payment-webhook`).
 * This endpoint is intentionally locked down (HTTP 410 Gone) so legacy
 * unauthenticated webhook/generation calls can never mutate billing_invoices.
 */
serve((_req: Request) => {
  return new Response(
    JSON.stringify({
      error: "Billplz integration has been decommissioned. Ngam uses CHIP Asia.",
      code: "BILLPLZ_DECOMMISSIONED",
    }),
    {
      status: 410,
      headers: { "Content-Type": "application/json" },
    },
  );
});
