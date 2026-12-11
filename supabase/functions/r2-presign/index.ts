// =============================================================================
// Edge Function: r2-presign
// Purpose:  Jana presigned PUT URL (AWS SigV4, sah 5 minit) untuk muat naik ke
//           Cloudflare R2. Kunci R2 hanya wujud di sini (Supabase secrets) dan
//           TIDAK lagi dibundel dalam aplikasi klien.
// Secrets:  R2_ACCOUNT_ID, R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY,
//           R2_BUCKET_NAME, R2_PUBLIC_URL
// Deploy:   supabase functions deploy r2-presign
// Body:     { folder: 'feed', fileName: 'a.jpg', mimeType: 'image/jpeg' }
// Return:   { uploadUrl, publicUrl, objectKey, contentType }
// =============================================================================

import { serve } from 'https://deno.land/std@0.168.0/http/server.ts'
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}

const enc = new TextEncoder()
const hex = (b: ArrayBuffer) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, '0')).join('')
const sha256Hex = async (s: string) => hex(await crypto.subtle.digest('SHA-256', enc.encode(s)))
async function hmac(key: ArrayBuffer | Uint8Array, data: string): Promise<ArrayBuffer> {
  const k = await crypto.subtle.importKey('raw', key, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'])
  return crypto.subtle.sign('HMAC', k, enc.encode(data))
}
const uriEnc = (s: string) => encodeURIComponent(s).replace(/[!'()*]/g, (c) => '%' + c.charCodeAt(0).toString(16).toUpperCase())

const ALLOWED_MIME = /^(image\/(jpeg|png|webp|gif|heic)|video\/(mp4|quicktime|webm)|audio\/(mpeg|mp4|wav)|application\/pdf)$/
const FOLDER_RE = /^[a-z0-9_-]+(\/[a-z0-9_-]+){0,3}$/

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })

serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })

  try {
    // 1. Pengguna mesti log masuk
    const authHeader = req.headers.get('Authorization') ?? ''
    const supabase = createClient(Deno.env.get('SUPABASE_URL') ?? '', Deno.env.get('SUPABASE_ANON_KEY') ?? '', {
      global: { headers: { Authorization: authHeader } },
    })
    const { data: { user }, error: authErr } = await supabase.auth.getUser()
    if (authErr || !user) return json({ error: 'Unauthorized' }, 401)

    // 2. Validasi input
    const { folder = 'feed', fileName = '', mimeType = '' } = await req.json()
    if (!FOLDER_RE.test(folder)) return json({ error: 'Invalid folder' }, 400)
    if (!ALLOWED_MIME.test(mimeType)) return json({ error: 'Unsupported file type' }, 400)
    const extRaw = String(fileName).includes('.') ? String(fileName).split('.').pop()!.toLowerCase() : ''
    const ext = /^[a-z0-9]{2,5}$/.test(extRaw) ? extRaw : (mimeType.split('/')[1] ?? 'bin')

    const account = Deno.env.get('R2_ACCOUNT_ID')!
    const accessKey = Deno.env.get('R2_ACCESS_KEY_ID')!
    const secret = Deno.env.get('R2_SECRET_ACCESS_KEY')!
    const bucket = Deno.env.get('R2_BUCKET_NAME') ?? 'ngam-media'
    const publicUrl = (Deno.env.get('R2_PUBLIC_URL') ?? '').replace(/\/$/, '')
    if (!account || !accessKey || !secret) return json({ error: 'R2 not configured' }, 500)

    const objectKey = `${folder}/${Date.now()}_${crypto.randomUUID().slice(0, 8)}.${ext}`

    // 3. SigV4 presigned PUT
    const host = `${account}.r2.cloudflarestorage.com`
    const canonicalUri = `/${bucket}/${objectKey.split('/').map(uriEnc).join('/')}`
    const now = new Date()
    const amzDate = now.toISOString().replace(/[:-]|\.\d{3}/g, '')
    const dateStamp = amzDate.slice(0, 8)
    const scope = `${dateStamp}/auto/s3/aws4_request`
    const signedHeaders = 'content-type;host'

    const q: Record<string, string> = {
      'X-Amz-Algorithm': 'AWS4-HMAC-SHA256',
      'X-Amz-Credential': `${accessKey}/${scope}`,
      'X-Amz-Date': amzDate,
      'X-Amz-Expires': '300',
      'X-Amz-SignedHeaders': signedHeaders,
    }
    const canonicalQuery = Object.keys(q).sort().map((k) => `${uriEnc(k)}=${uriEnc(q[k])}`).join('&')
    const canonicalRequest = [
      'PUT', canonicalUri, canonicalQuery,
      `content-type:${mimeType}\nhost:${host}\n`, signedHeaders, 'UNSIGNED-PAYLOAD',
    ].join('\n')
    const stringToSign = ['AWS4-HMAC-SHA256', amzDate, scope, await sha256Hex(canonicalRequest)].join('\n')

    const kDate = await hmac(enc.encode('AWS4' + secret), dateStamp)
    const kRegion = await hmac(kDate, 'auto')
    const kService = await hmac(kRegion, 's3')
    const kSigning = await hmac(kService, 'aws4_request')
    const signature = hex(await hmac(kSigning, stringToSign))

    return json({
      uploadUrl: `https://${host}${canonicalUri}?${canonicalQuery}&X-Amz-Signature=${signature}`,
      publicUrl: publicUrl ? `${publicUrl}/${objectKey}` : null,
      objectKey,
      contentType: mimeType,
    })
  } catch (e) {
    return json({ error: String(e) }, 500)
  }
})
