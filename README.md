# Astro with Hrishi — Production E-Commerce & Astrology Platform

A production-grade, secure Vedic astrology and spiritual e-commerce web application built with React, TypeScript, Tailwind CSS, Supabase (PostgreSQL, Auth, RLS, Storage), and Razorpay payments via Supabase Edge Functions.

---

## 🚀 Architecture Overview

- **Frontend**: React 18, Vite, Tailwind CSS, Lucide Icons, Recharts, Sonner.
- **Backend & Database**: Supabase PostgreSQL with strict Row Level Security (RLS), custom functions, triggers, and storage buckets.
- **Payment Processing**: Server-authoritative Razorpay integration via Supabase Edge Functions (`create-razorpay-order`, `verify-razorpay-payment`, `razorpay-webhook`).
- **Hosting**: Netlify with client-side SPA routing (`public/_redirects` and `netlify.toml`).

---

## 🔒 Security Architecture

1. **Untrusted Frontend Rule**:
   - Product pricing, discount calculations, and taxes are strictly calculated and validated server-side in Edge Functions.
   - Browser client inputs are treated as untrusted.

2. **Tamper-Proof Payment Ledger**:
   - `orders` table triggers (`trg_orders_force_safe_insert_status` & `trg_orders_protect_payment_fields`) strictly prevent client-side elevation to `PAID` or tampering with price and payment IDs.
   - Only `service_role` (Edge Functions) can record verified payments.

3. **Rate-Limited Public Tracking**:
   - `public.track_order(order_number, contact)` provides enumeration-protected public order tracking with contact verification and rate limiting (10 attempts per 15 mins).

4. **Secret Management**:
   - `RAZORPAY_KEY_SECRET` and `RAZORPAY_WEBHOOK_SECRET` are never exposed in client code or Git repository. They exist solely as Supabase Edge Function secrets.

---

## 📦 Database Setup (1-Click Deployment)

The complete, deterministic database schema is located at `/supabase/schema.sql`.

To initialize on a fresh Supabase project:
1. Open the **SQL Editor** in your [Supabase Dashboard](https://app.supabase.com).
2. Copy and paste the contents of `supabase/schema.sql`.
3. Click **Run**.

This script sets up:
- Custom role types and `user_roles` table
- `profiles`, `products`, `orders`, `order_items`, `order_status_history`, `order_admin_notes`, `payment_events`, `addresses`, `wishlist_items`, `product_reviews`, `coupons`, `notifications`, `login_history`, `appointments`, `blog_posts`, `gallery_items`, `videos`, `testimonials`, `contact_messages`, `visitor_leads` tables.
- All RLS policies, indexing, and tamper-protection triggers.
- Storage buckets (`shop-images`, `testimonials`) with public read and authenticated write access.
- Seed data for 11 products and standard coupons.

---

## ⚡ Supabase Edge Functions

Deploy the payment Edge Functions using the Supabase CLI:

```bash
# 1. Login to Supabase CLI
supabase login

# 2. Link your project
supabase link --project-ref <your-supabase-project-id>

# 3. Set Edge Function Secrets
supabase secrets set RAZORPAY_KEY_ID="rzp_live_xxxxxxxxxxxxxx"
supabase secrets set RAZORPAY_KEY_SECRET="your_razorpay_key_secret"
supabase secrets set RAZORPAY_WEBHOOK_SECRET="your_razorpay_webhook_secret"

# 4. Deploy all functions
supabase functions deploy create-razorpay-order
supabase functions deploy verify-razorpay-payment
supabase functions deploy razorpay-webhook --no-verify-jwt
```

---

## 💳 Razorpay Webhook Configuration

In your [Razorpay Dashboard](https://dashboard.razorpay.com) -> **Settings** -> **Webhooks**:

- **Webhook URL**: `https://<your-project-ref>.supabase.co/functions/v1/razorpay-webhook`
- **Secret**: The same value set in `RAZORPAY_WEBHOOK_SECRET`
- **Active Events**:
  - `payment.captured`
  - `payment.failed`
  - `refund.processed`
  - `refund.created`

---

## 🌐 Environment Variables

### Frontend Environment Variables (Netlify UI / `.env`)
```env
VITE_SUPABASE_URL=https://<your-project-ref>.supabase.co
VITE_SUPABASE_PUBLISHABLE_KEY=sb_publishable_xxxxxxxxxxxxxxxx
VITE_SUPABASE_PROJECT_ID=<your-project-ref>
```

### Backend / Supabase Secrets (Never in frontend)
```env
RAZORPAY_KEY_ID=rzp_live_xxxxxxxxxxxxxx
RAZORPAY_KEY_SECRET=xxxxxxxxxxxxxxxxxxxxxxxx
RAZORPAY_WEBHOOK_SECRET=xxxxxxxxxxxxxxxxxxxxxxxx
SUPABASE_SERVICE_ROLE_KEY=eyJh... (auto-managed in Supabase Edge runtime)
```

---

## 🛠 Local Development

```bash
# Install dependencies
npm install

# Start development server
npm run dev

# Build for production
npm run build

# Run linter
npm run lint
```
