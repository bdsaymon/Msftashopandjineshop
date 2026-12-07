# Deployment Guide (Vercel / Netlify / Cloudflare Pages)

এই app TanStack Start-এ build হয়, যেকোনো Node/edge host-এ চলে।

## 1. GitHub-এ push

নিজের GitHub repo → `main` branch push করো।

## 2. Vercel-এ import

- vercel.com → Add New Project → import repo।
- Framework preset: **Other** (`vercel.json` build কমান্ড সেট করা আছে)।
- Environment Variables (নিচের সব বসাও):

| Name                            | কোথা থেকে                                          |
| ------------------------------- | --------------------------------------------------- |
| `VITE_SUPABASE_URL`             | Supabase → Project Settings → API                    |
| `VITE_SUPABASE_PUBLISHABLE_KEY` | Supabase → Project Settings → API (anon key)         |
| `SUPABASE_URL`                  | Same as VITE_SUPABASE_URL                            |
| `SUPABASE_PUBLISHABLE_KEY`      | Same as VITE_SUPABASE_PUBLISHABLE_KEY                |
| `SUPABASE_SERVICE_ROLE_KEY`     | Supabase → Project Settings → API → service_role     |

> Note: SERVICE_ROLE_KEY কখনো client-এ যাবে না — শুধু server env-এ বসবে।
> `VITE_SUPABASE_PROJECT_ID` কোডে কোথাও পড়া হয় না — এটা বসানোর দরকার নেই।

## 2a. `VITE_LOCAL_MODE` — v9-এ আর নেই (আগের তথ্য ভুল ছিল)

- **লোকাল মোড v9-এ তুলে দেওয়া হয়েছে।** `VITE_LOCAL_MODE` কোডে আর কোথাও পড়া
  হয় না (`src/integrations/supabase/client.ts`-এ `isLocalModeEnabled = false as const`)।
  প্রোডাকশনে বা লোকাল ডেভে — কোথাও `VITE_LOCAL_MODE=true` বসালেও কোনো কাজ হবে
  না, ব্রাউজারের নকল ডাটাবেসে সাইট চলবে না।
- **আগের সংস্করণের সতর্কবার্তাটি এখন ভুল:** `true` থাকলে সাইট আর নকল ডাটাবেসে
  যায় না — সেটিংটি শুধু উপেক্ষিত হয়।
- `.env.local`-এ `VITE_LOCAL_MODE=true` লাইন থাকলে মুছে দিন, যাতে ভবিষ্যতে কেউ
  ভুল বুঝে লোকাল মোড আছে ভেবে না বসে। আসল Supabase ছাড়া লগইন, অর্ডার ও
  পেমেন্ট চলবে না — উপরের §2-এর আসল Supabase ভ্যালুগুলোই বসাতে হবে।

## 2b. Telegram বট (ম্যানুয়াল পেমেন্ট ভেরিফিকেশন)

পেমেন্ট সরাসরি API দিয়ে নেওয়া হয় না — মার্চেন্ট অ্যাকাউন্ট নেই। কাস্টমার টাকা পাঠিয়ে TrxID জমা দেয়, অ্যাডমিন Telegram বট বা অ্যাডমিন প্যানেল থেকে Approve/Reject করে।

| Name                    | কোথা থেকে                                                     |
| ----------------------- | ------------------------------------------------------------ |
| `TELEGRAM_BOT_TOKEN`    | Telegram → @BotFather → নতুন বট → দেওয়া টোকেন               |
| `TELEGRAM_ADMIN_CHAT_ID`| বটকে মেসেজ পাঠিয়ে নিজের chat id নিন (যেমন @userinfobot দিয়ে) |

Webhook: `https://<তোমার-ডোমেইন>/api/telegram-webhook` — BotFather-এ নয়, এই URL-এ বটের webhook সেট করতে হয় (Telegram Bot API `setWebhook`)। টোকেন না থাকলে বট বন্ধ থাকবে, তবু অ্যাডমিন প্যানেল থেকে ম্যানুয়াল ভেরিফিকেশন চলবে।

## 2c. প্রথম অ্যাডমিন + ডেমো কাস্টমার (seed)

প্রথমবার সেটআপের দুটো পথ আছে (বিস্তারিত `HANDOVER_BN.md`-এ):

1. **Seed স্ক্রিপ্ট** — Vercel-এ `SEED_ADMIN_PASSWORD` আর `SEED_CUSTOMER_PASSWORD` বসিয়ে seed চালান। অ্যাডমিন: `msftashop@gmail.com`, ডেমো কাস্টমার: `demo@msfta.shop`। ইউজার না থাকলে তবেই বানাবে, থাকলে কিছু করবে না।
2. **First-run setup পেজ** — কোনো অ্যাডমিন না থাকলে `/admin/setup` খুলে নিজে ইমেইল+পাসওয়ার্ড দিয়ে অ্যাডমিন বানান। অ্যাডমিন একজন হয়ে গেলে এই পেজ বন্ধ হয়ে যাবে।

> পাসওয়ার্ড কখনো কোডে, `.env` ফাইলে বা Git-এ রাখবেন না — শুধু Vercel env-এ আর `HANDOVER_BN.md`-এ। প্রথম লগইনের পর দুটো পাসওয়ার্ডই বদলে নিন।

## 3. Deploy

Deploy button চাপুন। Vercel auto build + HTTPS দিবে।

## 4. Custom Domain (100% free)

- Vercel → Project → Settings → Domains → Add।
- DNS-এ CNAME `cname.vercel-dns.com` add করুন (root domain হলে A `76.76.21.21`)।
- 5-30 min-এ SSL auto issue হবে।

## 5. AI চালু রাখা

নিজের Gemini/OpenAI key (recommended): Admin → AI Settings → Add key। AI chat, voice assistant আর site assistant এই key ই ব্যবহার করে।

## 6. Database scale (unlimited)

- Admin → Databases → **Turn ON auto shard routing**।
- নতুন Supabase project বানাও → **Bootstrap SQL** কপি করে SQL editor-এ paste + Run।
- Admin-এ "Add shard" → URL + service_role key দাও।
- "Apply schema" চাপ → সব tables/policies auto-create।
- Current shard 90% ভর্তি হলে next shard-এ new writes যাবে; পুরাতন data untouched থাকবে।

## Limits per free Supabase project

- 500 MB DB, 5 GB bandwidth, 50K MAU
- আপনার app-এ ≈ 150-200K orders, 30-50K profiles
- 10 shards free = ≈ 2M orders storage

## 7. Android App — Payment SMS Ingestion API

Android SMS Reader app পেমেন্ট SMS গুলো directly এই endpoint-এ পাঠায়:

```
POST /api/public/payments/verify-sms
Authorization: Bearer <payment_api_key>
Content-Type: application/json
```

**Request Body:**
```json
{
  "rawSms": "You have received Tk 500.00 from 01712345678. Fee Tk 0.00. Balance Tk 1,200.00. TrxID 9A7B6C5D at 12/08/2026",
  "trxId": "9A7B6C5D",
  "amount": 500,
  "sender": "01712345678",
  "method": "bkash",
  "receivedAt": "2026-08-20T07:00:00Z"
}
```

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `rawSms` | string | No | Full SMS text. If provided, parser auto-extracts trxId, amount, sender, method. |
| `trxId` | string | No | Transaction ID. Takes precedence over parsed value. |
| `amount` | number | No | Payment amount in BDT. |
| `sender` | string | No | Sender mobile number (01xxxxxxxxx). |
| `method` | string | No | `bkash`, `nagad`, `rocket`, or `unknown`. Default: `unknown`. |
| `receivedAt` | string | No | ISO 8601 timestamp. Defaults to server now. |

**Response:**
```json
{
  "ok": true,
  "matched": true,
  "status": "verified"
}
```

| Field | Description |
|-------|-------------|
| `ok` | Boolean indicating request processed successfully. |
| `matched` | Whether the SMS matched a pending customer TrxID submission. |
| `status` | `verified`, `pending`, `stored`, `duplicate`, `manual_review`. |

**Security:**
- API key is sent as `Bearer` token in Authorization header.
- Server hashes the key with SHA-256 and looks up `payment_api_keys.key_hash`.
- Key must be `active` and `revoked_at` must be null.
- `last_used_at` is updated on each request.
- Rate limit: **60 requests per minute per API key**.
- No PII is returned in the response — only `{ ok, matched, status }`.

**Creating API Keys (Admin):**
1. Go to Admin → Payment Verification → API Keys (or use server functions).
2. Create a key with a label (e.g., `Android App`).
3. The plaintext key is shown **once only** — save it securely.
4. Configure the Android app with the plaintext key.

**Rotating / Revoking:**
- Rotate generates a new key, invalidating the old one.
- Revoke sets `revoked_at` and `status = 'revoked'`.

## Notes

- Auth (`auth.users`) সবসময় primary Supabase-এ থাকবে। শুধু heavy transactional data shards-এ যাবে।
- Cross-shard read merge (order history সব shard থেকে একসাথে দেখানো) — Phase 2 কাজ। এখন writes route হচ্ছে, reads primary + active shard থেকে হচ্ছে।
