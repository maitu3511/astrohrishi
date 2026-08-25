-- ==============================================================================
-- PRODUCTION SUPABASE DATABASE SCHEMA FOR ASTRO WITH HRISHI
-- Self-contained, idempotent, production-ready schema with robust RLS,
-- role-based authorization, immutable payment audit triggers, tracking RPCs,
-- and official catalog seed.
-- ==============================================================================

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- ==============================================================================
-- 1. PROFILES TABLE
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email text,
  full_name text,
  phone text,
  address text,
  city text,
  state text,
  pincode text,
  avatar_url text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public profiles are readable by everyone" ON public.profiles;
CREATE POLICY "Public profiles are readable by everyone"
  ON public.profiles FOR SELECT
  USING (true);

DROP POLICY IF EXISTS "Users can insert their own profile" ON public.profiles;
CREATE POLICY "Users can insert their own profile"
  ON public.profiles FOR INSERT
  WITH CHECK (auth.uid() = id);

DROP POLICY IF EXISTS "Users can update their own profile" ON public.profiles;
CREATE POLICY "Users can update their own profile"
  ON public.profiles FOR UPDATE
  USING (auth.uid() = id);

CREATE OR REPLACE FUNCTION public.check_phone_exists(p_phone text)
RETURNS boolean LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles 
    WHERE phone = p_phone AND phone IS NOT NULL AND phone <> ''
  );
$$;
GRANT EXECUTE ON FUNCTION public.check_phone_exists(text) TO anon, authenticated;


-- ==============================================================================
-- 2. USER ROLES TABLE
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.user_roles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('admin', 'customer', 'moderator')),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(user_id, role)
);

ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid, _role text)
RETURNS boolean AS $$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id AND role = _role
  );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean AS $$
BEGIN
  RETURN public.has_role(auth.uid(), 'admin');
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION public.is_order_admin()
RETURNS boolean AS $$
BEGIN
  RETURN public.has_role(auth.uid(), 'admin');
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

DROP POLICY IF EXISTS "Admins can view all roles" ON public.user_roles;
CREATE POLICY "Admins can view all roles"
  ON public.user_roles FOR SELECT
  USING (public.is_admin() OR auth.uid() = user_id);

DROP POLICY IF EXISTS "Admins can manage roles" ON public.user_roles;
CREATE POLICY "Admins can manage roles"
  ON public.user_roles FOR ALL
  USING (public.is_admin());

-- Trigger to create profile automatically on auth.users signup
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger AS $$
BEGIN
  INSERT INTO public.profiles (id, email, full_name, phone, created_at, updated_at)
  VALUES (
    NEW.id,
    NEW.email,
    coalesce(NEW.raw_user_meta_data->>'full_name', NEW.raw_user_meta_data->>'name', ''),
    coalesce(NEW.raw_user_meta_data->>'phone', ''),
    now(),
    now()
  )
  ON CONFLICT (id) DO UPDATE
  SET email = EXCLUDED.email,
      full_name = CASE WHEN profiles.full_name IS NULL OR profiles.full_name = '' THEN EXCLUDED.full_name ELSE profiles.full_name END,
      phone = CASE WHEN profiles.phone IS NULL OR profiles.phone = '' THEN EXCLUDED.phone ELSE profiles.phone END,
      updated_at = now();

  -- Auto-grant admin role for designated administrative emails
  IF lower(coalesce(NEW.email, '')) IN ('maitrimehta3511@gmail.com', 'astro.with.hrishi@gmail.com') THEN
    INSERT INTO public.user_roles (user_id, role)
    VALUES (NEW.id, 'admin')
    ON CONFLICT (user_id, role) DO NOTHING;
  END IF;

  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();


-- ==============================================================================
-- 3. PRODUCTS TABLE
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.products (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  slug text NOT NULL UNIQUE,
  price numeric NOT NULL CHECK (price >= 0),
  original_price numeric CHECK (original_price >= 0),
  rating numeric NOT NULL DEFAULT 4.9,
  reviews_count integer NOT NULL DEFAULT 0,
  image_url text,
  images text[] DEFAULT '{}',
  category text NOT NULL DEFAULT 'Bracelets',
  in_stock boolean NOT NULL DEFAULT true,
  stock_quantity integer NOT NULL DEFAULT 100,
  description text,
  benefits text[] DEFAULT '{}',
  material text,
  how_to_wear text,
  who_should_wear text,
  energization text,
  authenticity text,
  care_instructions text,
  variants text[] DEFAULT '{}',
  is_featured boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Products are viewable by everyone" ON public.products;
CREATE POLICY "Products are viewable by everyone"
  ON public.products FOR SELECT
  USING (true);

DROP POLICY IF EXISTS "Admins can insert products" ON public.products;
CREATE POLICY "Admins can insert products"
  ON public.products FOR INSERT
  WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "Admins can update products" ON public.products;
CREATE POLICY "Admins can update products"
  ON public.products FOR UPDATE
  USING (public.is_admin());

DROP POLICY IF EXISTS "Admins can delete products" ON public.products;
CREATE POLICY "Admins can delete products"
  ON public.products FOR DELETE
  USING (public.is_admin());


-- ==============================================================================
-- 4. ORDERS TABLE
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.orders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_number text NOT NULL UNIQUE,
  user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  customer_name text NOT NULL,
  customer_email text,
  customer_phone text NOT NULL,
  address text,
  shipping_address text,
  city text,
  state text,
  pincode text,
  order_notes text,
  items jsonb NOT NULL DEFAULT '[]'::jsonb,
  subtotal numeric NOT NULL DEFAULT 0,
  discount numeric NOT NULL DEFAULT 0,
  shipping numeric NOT NULL DEFAULT 0,
  gst numeric NOT NULL DEFAULT 0,
  total numeric NOT NULL DEFAULT 0,
  currency text NOT NULL DEFAULT 'INR',
  status text NOT NULL DEFAULT 'PENDING_PAYMENT',
  payment_status text NOT NULL DEFAULT 'pending',
  payment_method text,
  payment_id text,
  payment_reference text,
  transaction_id text,
  razorpay_order_id text,
  paid_at timestamptz,
  payment_verified_at timestamptz,
  verification_status text,
  courier_name text,
  tracking_number text,
  awb_number text,
  tracking_url text,
  estimated_delivery_date date,
  shipping_note text,
  cancellation_reason text,
  dispatched_at timestamptz,
  delivered_at timestamptz,
  cancelled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_orders_user_id ON public.orders(user_id);
CREATE INDEX IF NOT EXISTS idx_orders_order_number ON public.orders(order_number);
CREATE INDEX IF NOT EXISTS idx_orders_razorpay_order_id ON public.orders(razorpay_order_id);
CREATE INDEX IF NOT EXISTS idx_orders_payment_status ON public.orders(payment_status);
CREATE INDEX IF NOT EXISTS idx_orders_status ON public.orders(status);

ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Customers can view their own orders" ON public.orders;
CREATE POLICY "Customers can view their own orders"
  ON public.orders FOR SELECT
  USING (auth.uid() = user_id OR public.is_admin());

DROP POLICY IF EXISTS "Customers can insert their own orders" ON public.orders;
CREATE POLICY "Customers can insert their own orders"
  ON public.orders FOR INSERT
  WITH CHECK (
    (auth.uid() = user_id OR user_id IS NULL)
    AND coalesce(payment_status, 'pending') = 'pending'
    AND coalesce(status, 'PENDING_PAYMENT') IN ('PENDING_PAYMENT', 'pending')
  );

DROP POLICY IF EXISTS "Admins can update fulfillment details" ON public.orders;
CREATE POLICY "Admins can update fulfillment details"
  ON public.orders FOR UPDATE
  USING (public.is_admin());

DROP POLICY IF EXISTS "Admins can delete orders" ON public.orders;
CREATE POLICY "Admins can delete orders"
  ON public.orders FOR DELETE
  USING (public.is_admin());


-- ==============================================================================
-- 5. PAYMENT INTEGRITY TRIGGER (PREVENTS CLIENT TAMPERING)
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.enforce_order_payment_integrity()
RETURNS trigger AS $$
BEGIN
  -- Service role / Edge functions execute with supabase_admin / service_role
  IF current_user IN ('service_role', 'supabase_admin', 'postgres') THEN
    RETURN NEW;
  END IF;

  -- Client inserts MUST be initialized as pending
  IF TG_OP = 'INSERT' THEN
    NEW.payment_status := 'pending';
    NEW.status := 'PENDING_PAYMENT';
    NEW.payment_id := NULL;
    NEW.transaction_id := NULL;
    NEW.paid_at := NULL;
    NEW.payment_verified_at := NULL;
    NEW.verification_status := NULL;
    IF NEW.address IS NULL AND NEW.shipping_address IS NOT NULL THEN
      NEW.address := NEW.shipping_address;
    END IF;
    IF NEW.shipping_address IS NULL AND NEW.address IS NOT NULL THEN
      NEW.shipping_address := NEW.address;
    END IF;
    RETURN NEW;
  END IF;

  -- Client updates can NEVER mark an order paid or change payment credentials
  IF TG_OP = 'UPDATE' THEN
    NEW.payment_status := OLD.payment_status;
    NEW.payment_id := OLD.payment_id;
    NEW.transaction_id := OLD.transaction_id;
    NEW.razorpay_order_id := OLD.razorpay_order_id;
    NEW.paid_at := OLD.paid_at;
    NEW.payment_verified_at := OLD.payment_verified_at;
    NEW.verification_status := OLD.verification_status;
    NEW.total := OLD.total;
    NEW.subtotal := OLD.subtotal;
    NEW.discount := OLD.discount;
    NEW.shipping := OLD.shipping;
    NEW.gst := OLD.gst;
    NEW.currency := OLD.currency;

    -- Non-admins cannot change order status
    IF NOT public.is_admin() THEN
      NEW.status := OLD.status;
    END IF;

    NEW.updated_at := now();
    RETURN NEW;
  END IF;

  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS trg_orders_payment_integrity ON public.orders;
CREATE TRIGGER trg_orders_payment_integrity
  BEFORE INSERT OR UPDATE ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.enforce_order_payment_integrity();


-- ==============================================================================
-- 6. ORDER ITEMS TABLE
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.order_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  product_id uuid REFERENCES public.products(id) ON DELETE SET NULL,
  product_name text NOT NULL,
  product_image text,
  price numeric NOT NULL CHECK (price >= 0),
  quantity integer NOT NULL DEFAULT 1 CHECK (quantity > 0),
  subtotal numeric,
  variant text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_order_items_order_id ON public.order_items(order_id);
ALTER TABLE public.order_items ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view order items for their orders" ON public.order_items;
CREATE POLICY "Users can view order items for their orders"
  ON public.order_items FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = order_items.order_id
      AND (o.user_id = auth.uid() OR public.is_admin())
    )
  );

DROP POLICY IF EXISTS "Users can insert order items" ON public.order_items;
CREATE POLICY "Users can insert order items"
  ON public.order_items FOR INSERT
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = order_items.order_id
      AND (o.user_id = auth.uid() OR o.user_id IS NULL)
    )
  );

DROP POLICY IF EXISTS "Admins can manage order items" ON public.order_items;
CREATE POLICY "Admins can manage order items"
  ON public.order_items FOR ALL
  USING (public.is_admin());


-- ==============================================================================
-- 7. ORDER STATUS HISTORY TABLE & RPCs
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.order_status_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  old_status text,
  new_status text NOT NULL,
  note text,
  changed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  changed_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_order_status_history_order_id ON public.order_status_history(order_id);
ALTER TABLE public.order_status_history ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view history of their orders" ON public.order_status_history;
CREATE POLICY "Users can view history of their orders"
  ON public.order_status_history FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = order_status_history.order_id
      AND (o.user_id = auth.uid() OR public.is_admin())
    )
  );

DROP POLICY IF EXISTS "Admins can insert status history" ON public.order_status_history;
CREATE POLICY "Admins can insert status history"
  ON public.order_status_history FOR INSERT
  WITH CHECK (public.is_admin() OR current_user IN ('service_role', 'supabase_admin'));

CREATE OR REPLACE FUNCTION public.normalize_order_status(s text)
RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE lower(coalesce(s, ''))
    WHEN 'pending_payment' THEN 'pending_payment'
    WHEN 'payment_failed' THEN 'payment_failed'
    WHEN 'paid' THEN 'paid'
    WHEN 'processing' THEN 'processing'
    WHEN 'packed' THEN 'packed'
    WHEN 'shipped' THEN 'shipped'
    WHEN 'out_for_delivery' THEN 'out_for_delivery'
    WHEN 'delivered' THEN 'delivered'
    WHEN 'cancelled' THEN 'cancelled'
    WHEN 'refund_initiated' THEN 'refund_initiated'
    WHEN 'refunded' THEN 'refunded'
    ELSE 'pending_payment'
  END;
$$;

CREATE OR REPLACE FUNCTION public.order_status_rank(s text)
RETURNS int LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE public.normalize_order_status(s)
    WHEN 'pending_payment' THEN 0
    WHEN 'paid' THEN 1
    WHEN 'processing' THEN 2
    WHEN 'packed' THEN 3
    WHEN 'shipped' THEN 4
    WHEN 'out_for_delivery' THEN 5
    WHEN 'delivered' THEN 6
    ELSE -1
  END;
$$;

CREATE OR REPLACE FUNCTION public.admin_update_order_status(
  p_order_id uuid,
  p_status text,
  p_note text DEFAULT null,
  p_cancellation_reason text DEFAULT null
) RETURNS public.orders
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_order public.orders;
  v_new text := public.normalize_order_status(p_status);
  v_old text;
  v_old_rank int;
  v_new_rank int;
BEGIN
  IF NOT public.is_order_admin() THEN
    RAISE EXCEPTION 'not_authorised' USING errcode = '42501';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'order_not_found';
  END IF;

  v_old := public.normalize_order_status(v_order.status);
  IF v_old = v_new THEN RETURN v_order; END IF;

  v_old_rank := public.order_status_rank(v_old);
  v_new_rank := public.order_status_rank(v_new);

  IF v_old_rank >= 0 AND v_new_rank >= 0 AND v_new_rank < v_old_rank THEN
    RAISE EXCEPTION 'invalid_transition';
  END IF;
  IF v_old IN ('refunded') THEN RAISE EXCEPTION 'invalid_transition'; END IF;
  IF v_old = 'cancelled' AND v_new NOT IN ('refund_initiated','refunded') THEN
    RAISE EXCEPTION 'invalid_transition';
  END IF;

  UPDATE public.orders SET
    status = v_new,
    cancellation_reason = CASE WHEN v_new = 'cancelled' THEN coalesce(p_cancellation_reason, cancellation_reason) ELSE cancellation_reason END,
    payment_status = CASE
      WHEN v_new = 'refunded' THEN 'refunded'
      WHEN v_new = 'payment_failed' THEN 'failed'
      ELSE payment_status END,
    updated_at = now()
  WHERE id = p_order_id
  RETURNING * INTO v_order;

  INSERT INTO public.order_status_history (order_id, old_status, new_status, note, changed_by, changed_at)
  VALUES (p_order_id, v_old, v_new, p_note, auth.uid(), now());

  RETURN v_order;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_update_order_shipping(
  p_order_id uuid,
  p_courier_name text DEFAULT null,
  p_tracking_number text DEFAULT null,
  p_tracking_url text DEFAULT null,
  p_estimated_delivery_date date DEFAULT null,
  p_shipping_note text DEFAULT null
) RETURNS public.orders
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_order public.orders;
BEGIN
  IF NOT public.is_order_admin() THEN
    RAISE EXCEPTION 'not_authorised' USING errcode = '42501';
  END IF;

  IF p_tracking_url IS NOT NULL AND btrim(p_tracking_url) <> '' AND p_tracking_url !~* '^https?://' THEN
    RAISE EXCEPTION 'invalid_tracking_url';
  END IF;

  UPDATE public.orders SET
    courier_name = nullif(btrim(coalesce(p_courier_name, courier_name, '')), ''),
    tracking_number = nullif(btrim(coalesce(p_tracking_number, tracking_number, '')), ''),
    tracking_url = nullif(btrim(coalesce(p_tracking_url, tracking_url, '')), ''),
    estimated_delivery_date = coalesce(p_estimated_delivery_date, estimated_delivery_date),
    shipping_note = nullif(btrim(coalesce(p_shipping_note, shipping_note, '')), ''),
    updated_at = now()
  WHERE id = p_order_id
  RETURNING * INTO v_order;

  IF NOT FOUND THEN RAISE EXCEPTION 'order_not_found'; END IF;
  RETURN v_order;
END;
$$;

-- 8. Public tracking lookup (order number + email/phone)
CREATE TABLE IF NOT EXISTS public.order_lookup_attempts (
  id bigserial PRIMARY KEY,
  fingerprint text NOT NULL,
  attempted_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_lookup_attempts ON public.order_lookup_attempts (fingerprint, attempted_at DESC);
ALTER TABLE public.order_lookup_attempts ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.track_order(p_order_number text, p_contact text)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_order public.orders;
  v_contact text := lower(btrim(coalesce(p_contact, '')));
  v_digits text := regexp_replace(coalesce(p_contact, ''), '\D', '', 'g');
  v_number text := upper(btrim(coalesce(p_order_number, '')));
  v_fp text;
  v_attempts int;
BEGIN
  IF v_number = '' OR v_contact = '' THEN
    RETURN jsonb_build_object('error', 'invalid_input');
  END IF;

  -- Rate limit lookups
  v_fp := md5(v_contact);
  DELETE FROM public.order_lookup_attempts WHERE attempted_at < now() - interval '1 day';
  SELECT count(*) INTO v_attempts FROM public.order_lookup_attempts
  WHERE fingerprint = v_fp AND attempted_at > now() - interval '15 minutes';
  IF v_attempts >= 20 THEN
    RETURN jsonb_build_object('error', 'rate_limited');
  END IF;
  INSERT INTO public.order_lookup_attempts (fingerprint) VALUES (v_fp);

  SELECT * INTO v_order FROM public.orders
  WHERE upper(order_number) = v_number
    AND (
      lower(coalesce(customer_email, '')) = v_contact
      OR (length(v_digits) >= 10 AND right(regexp_replace(coalesce(customer_phone, ''), '\D', '', 'g'), 10) = right(v_digits, 10))
    )
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('error', 'not_found');
  END IF;

  RETURN jsonb_build_object(
    'order', jsonb_build_object(
      'id', v_order.id,
      'order_number', v_order.order_number,
      'created_at', v_order.created_at,
      'status', public.normalize_order_status(v_order.status),
      'payment_status', v_order.payment_status,
      'payment_method', v_order.payment_method,
      'customer_name', v_order.customer_name,
      'address', coalesce(v_order.address, v_order.shipping_address),
      'city', v_order.city,
      'state', v_order.state,
      'pincode', v_order.pincode,
      'subtotal', v_order.subtotal,
      'shipping', v_order.shipping,
      'discount', v_order.discount,
      'total', v_order.total,
      'courier_name', v_order.courier_name,
      'tracking_number', v_order.tracking_number,
      'tracking_url', v_order.tracking_url,
      'estimated_delivery_date', v_order.estimated_delivery_date,
      'shipping_note', v_order.shipping_note,
      'cancellation_reason', v_order.cancellation_reason
    ),
    'items', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'product_name', oi.product_name,
        'product_image', oi.product_image,
        'quantity', oi.quantity,
        'price', oi.price,
        'subtotal', coalesce(oi.subtotal, oi.price * oi.quantity),
        'variant', oi.variant)
        ORDER BY oi.created_at)
      FROM public.order_items oi WHERE oi.order_id = v_order.id
    ), v_order.items),
    'history', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'old_status', h.old_status,
        'new_status', h.new_status,
        'note', h.note,
        'changed_at', h.changed_at)
        ORDER BY h.changed_at)
      FROM public.order_status_history h WHERE h.order_id = v_order.id
    ), '[]'::jsonb)
  );
END;
$$;


-- ==============================================================================
-- 9. REVIEWS TABLE
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  author_name text NOT NULL,
  rating integer NOT NULL CHECK (rating >= 1 AND rating <= 5),
  comment text NOT NULL,
  verified_purchase boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_reviews_product_id ON public.reviews(product_id);
ALTER TABLE public.reviews ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Reviews are viewable by everyone" ON public.reviews;
CREATE POLICY "Reviews are viewable by everyone"
  ON public.reviews FOR SELECT
  USING (true);

DROP POLICY IF EXISTS "Authenticated users can create reviews" ON public.reviews;
CREATE POLICY "Authenticated users can create reviews"
  ON public.reviews FOR INSERT
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can delete their own reviews or admins" ON public.reviews;
CREATE POLICY "Users can delete their own reviews or admins"
  ON public.reviews FOR DELETE
  USING (auth.uid() = user_id OR public.is_admin());


-- ==============================================================================
-- 10. WISHLISTS TABLE
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.wishlists (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(user_id, product_id)
);

CREATE INDEX IF NOT EXISTS idx_wishlists_user_id ON public.wishlists(user_id);
ALTER TABLE public.wishlists ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view their own wishlist" ON public.wishlists;
CREATE POLICY "Users can view their own wishlist"
  ON public.wishlists FOR SELECT
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can manage their own wishlist" ON public.wishlists;
CREATE POLICY "Users can manage their own wishlist"
  ON public.wishlists FOR ALL
  USING (auth.uid() = user_id);


-- ==============================================================================
-- 11. COUPONS TABLE
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.coupons (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  discount_percent numeric CHECK (discount_percent >= 0 AND discount_percent <= 100),
  discount_amount numeric CHECK (discount_amount >= 0),
  min_order_amount numeric NOT NULL DEFAULT 0,
  active boolean NOT NULL DEFAULT true,
  expires_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.coupons ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Active coupons are readable by authenticated users" ON public.coupons;
CREATE POLICY "Active coupons are readable by authenticated users"
  ON public.coupons FOR SELECT
  USING (active = true OR public.is_admin());

DROP POLICY IF EXISTS "Admins can manage coupons" ON public.coupons;
CREATE POLICY "Admins can manage coupons"
  ON public.coupons FOR ALL
  USING (public.is_admin());


-- ==============================================================================
-- 12. PAYMENT EVENTS TABLE (IDEMPOTENT LEDGER)
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.payment_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id text NOT NULL UNIQUE,
  event_type text NOT NULL,
  payment_id text,
  razorpay_order_id text,
  amount numeric,
  currency text DEFAULT 'INR',
  payload jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_payment_events_payment_id ON public.payment_events(payment_id);
CREATE INDEX IF NOT EXISTS idx_payment_events_razorpay_order_id ON public.payment_events(razorpay_order_id);

ALTER TABLE public.payment_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins can view payment events" ON public.payment_events;
CREATE POLICY "Admins can view payment events"
  ON public.payment_events FOR SELECT
  USING (public.is_admin());


-- ==============================================================================
-- 13. VISITOR LEADS TABLE
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.visitor_leads (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  phone text NOT NULL,
  page_source text,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.visitor_leads ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Anyone can insert visitor leads" ON public.visitor_leads;
CREATE POLICY "Anyone can insert visitor leads"
  ON public.visitor_leads FOR INSERT
  WITH CHECK (true);

DROP POLICY IF EXISTS "Admins can view visitor leads" ON public.visitor_leads;
CREATE POLICY "Admins can view visitor leads"
  ON public.visitor_leads FOR SELECT
  USING (public.is_admin());


-- ==============================================================================
-- 14. SEED OFFICIAL CATALOG PRODUCTS
-- ==============================================================================
INSERT INTO public.products (id, name, slug, price, original_price, rating, reviews_count, image_url, images, category, in_stock, stock_quantity, description, benefits, material, is_featured)
VALUES
  (
    '00000000-0000-0000-0000-000000000001',
    'Tiger Eye Bracelet',
    'tiger-eye-bracelet',
    1299,
    2499,
    4.9,
    148,
    '/assets/products/tiger-eye.png',
    ARRAY['/assets/products/tiger-eye.png', '/assets/products/tiger-eye-hero.png', '/assets/products/tiger-eye-wrist.png'],
    'Bracelets',
    true,
    100,
    'Handcrafted from Grade-A natural golden Tiger Eye beads. Energized for courage, protection, mental clarity, and abundance.',
    ARRAY['Boosts confidence & willpower', 'Shields against evil eye & negative energy', 'Enhances focus and decision making'],
    'Natural Grade-A Golden Tiger Eye (8mm)',
    true
  ),
  (
    '00000000-0000-0000-0000-000000000002',
    'Navgrah Shanti Bracelet',
    'navgrah-shanti-bracelet',
    1499,
    2999,
    4.95,
    212,
    '/assets/products/navgrah.png',
    ARRAY['/assets/products/navgrah.png', '/assets/products/navgrah-hero.png', '/assets/products/navgrah-wrist.png'],
    'Bracelets',
    true,
    100,
    'Harmonizes all nine planetary energies (Navagrahas). Vedic energized for balance, overall prosperity, and planetary protection.',
    ARRAY['Balances 9 planetary influences', 'Promotes peace, prosperity, and good health', 'Reduces planetary doshas'],
    '9 Authentic Gemstones with Lava Stone (8mm)',
    true
  ),
  (
    '00000000-0000-0000-0000-000000000003',
    'Rudraksha Crystal Combination Bracelet',
    'rudraksha-crystal-bracelet',
    1199,
    2199,
    4.88,
    96,
    '/assets/products/rudraksha.png',
    ARRAY['/assets/products/rudraksha.png', '/assets/products/rudraksha-hero.png', '/assets/products/rudraksha-wrist.png'],
    'Bracelets',
    true,
    100,
    'Authentic 5 Mukhi Indonesian Rudraksha paired with pure natural Clear Quartz crystal for deep meditation, calm, and protection.',
    ARRAY['Calms stress and anxiety', 'Amplifies spiritual consciousness', 'Maintains optimal blood pressure balance'],
    '5 Mukhi Rudraksha & Clear Quartz (8mm)',
    true
  ),
  (
    '00000000-0000-0000-0000-000000000004',
    'Natural Pyrite Bracelet',
    'natural-pyrite-bracelet',
    1399,
    2799,
    4.92,
    178,
    '/assets/products/pyrite.png',
    ARRAY['/assets/products/pyrite.png', '/assets/products/pyrite-hero.png', '/assets/products/pyrite-wrist.png'],
    'Bracelets',
    true,
    100,
    'Known as Fool''s Gold, Pyrite is a potent stone of financial abundance, good luck, wealth attraction, and psychic protection.',
    ARRAY['Attracts wealth, business growth, and luck', 'Blocks environmental pollution & negative vibes', 'Strengthens self-confidence and leadership'],
    'Pure Natural Peruvian Pyrite (8mm)',
    true
  ),
  (
    '00000000-0000-0000-0000-000000000005',
    'Seven Chakra Balancing Bracelet',
    'seven-chakra-bracelet',
    999,
    1999,
    4.87,
    134,
    '/assets/products/seven-chakra.png',
    ARRAY['/assets/products/seven-chakra.png', '/assets/products/seven-chakra-hero.png'],
    'Bracelets',
    true,
    100,
    'Aligns and cleanses all seven energy centers of your body. Handcrafted with Amethyst, Lapis, Turquoise, Imperial Stone, Tiger Eye, Amber, and Onyx.',
    ARRAY['Aligns 7 Chakras for vitality', 'Enhances emotional balance and inner tranquility', 'Increases physical and spiritual energy flow'],
    '7 Natural Healing Gemstones (8mm)',
    false
  ),
  (
    '00000000-0000-0000-0000-000000000006',
    'Natural Green Aventurine Bracelet',
    'green-aventurine-bracelet',
    1099,
    2199,
    4.85,
    88,
    '/assets/products/green-aventurine.png',
    ARRAY['/assets/products/green-aventurine.png', '/assets/products/green-aventurine-hero.png'],
    'Bracelets',
    true,
    100,
    'The Stone of Opportunity and abundance. Energized for new opportunities, career growth, financial good luck, and heart chakra healing.',
    ARRAY['Attracts luck in business & career', 'Supports heart chakra healing and love', 'Inspires optimism and a zest for life'],
    'Natural Grade-A Green Aventurine (8mm)',
    false
  ),
  (
    '00000000-0000-0000-0000-000000000007',
    'Natural Black Obsidian Bracelet',
    'black-obsidian-bracelet',
    1199,
    2299,
    4.91,
    115,
    '/assets/products/black-obsidian.png',
    ARRAY['/assets/products/black-obsidian.png', '/assets/products/black-obsidian-hero.png'],
    'Bracelets',
    true,
    100,
    'A powerful psychic shield against negative vibrations, psychic attacks, and harmful electromagnetic fields (EMF).',
    ARRAY['Shields against evil eye and negative attachments', 'Grounds spiritual energy into the physical body', 'Aids emotional detox and shadow work'],
    'Natural Volcanic Black Obsidian (8mm)',
    false
  ),
  (
    '00000000-0000-0000-0000-000000000008',
    'Amethyst Crystal Healing Bracelet',
    'amethyst-bracelet',
    1299,
    2599,
    4.89,
    142,
    '/assets/products/amethyst.png',
    ARRAY['/assets/products/amethyst.png', '/assets/products/amethyst-hero.png'],
    'Bracelets',
    true,
    100,
    'Stone of spiritual awakening, calm minds, and restful sleep. Activates the Third Eye and Crown Chakras.',
    ARRAY['Promotes deep relaxation and restful sleep', 'Enhances intuition, meditation, and inner wisdom', 'Relieves mental fatigue and headache tension'],
    'Natural Deep Purple Amethyst (8mm)',
    false
  ),
  (
    '00000000-0000-0000-0000-000000000009',
    'Rose Quartz Unconditional Love Bracelet',
    'rose-quartz-bracelet',
    1099,
    2199,
    4.94,
    167,
    '/assets/products/rose-quartz.png',
    ARRAY['/assets/products/rose-quartz.png', '/assets/products/rose-quartz-hero.png'],
    'Bracelets',
    true,
    100,
    'The premier stone of heart healing, unconditional self-love, compassionate relationships, and romantic harmony.',
    ARRAY['Attracts harmonious relationships & romantic love', 'Heals emotional trauma and fosters self-compassion', 'Soothes anger, jealousy, and resentment'],
    'Natural Madagascar Rose Quartz (8mm)',
    false
  ),
  (
    '00000000-0000-0000-0000-000000000010',
    'Sphatik (Clear Quartz) Mala',
    'sphatik-mala',
    1899,
    3799,
    4.96,
    79,
    '/assets/products/sphatik.png',
    ARRAY['/assets/products/sphatik.png', '/assets/products/sphatik-hero.png'],
    'Malas',
    true,
    50,
    '108+1 beads of pure natural Himalayan Clear Quartz crystal (Sphatik). Enhances memory, cools the mind, and purifies aura.',
    ARRAY['Cools body temperature and reduces anger', 'Amplifies chanting and mantra vibrations tenfold', 'Purifies aura from planetary malefic effects'],
    '108+1 Natural Himalayan Clear Quartz (6mm)',
    false
  ),
  (
    '00000000-0000-0000-0000-000000000011',
    'Authentic 5 Mukhi Rudraksha Mala',
    '5-mukhi-rudraksha-mala',
    1599,
    3199,
    4.93,
    126,
    '/assets/products/rudraksha-mala.png',
    ARRAY['/assets/products/rudraksha-mala.png', '/assets/products/rudraksha-hero.png'],
    'Malas',
    true,
    50,
    '108+1 original Nepali 5-Mukhi Rudraksha beads strung in traditional knotted thread. Ideal for daily japa, peace, and health.',
    ARRAY['Auspicious for Lord Shiva japa and meditation', 'Regulates blood pressure and calms nervous system', 'Brings peace, longevity, and spiritual enlightenment'],
    '108+1 Certified 5 Mukhi Rudraksha (7mm)',
    false
  )
ON CONFLICT (id) DO UPDATE
SET
  name = EXCLUDED.name,
  slug = EXCLUDED.slug,
  price = EXCLUDED.price,
  original_price = EXCLUDED.original_price,
  rating = EXCLUDED.rating,
  reviews_count = EXCLUDED.reviews_count,
  image_url = EXCLUDED.image_url,
  images = EXCLUDED.images,
  category = EXCLUDED.category,
  in_stock = EXCLUDED.in_stock,
  stock_quantity = EXCLUDED.stock_quantity,
  description = EXCLUDED.description,
  benefits = EXCLUDED.benefits,
  material = EXCLUDED.material,
  is_featured = EXCLUDED.is_featured,
  updated_at = now();

-- Default promo coupon
INSERT INTO public.coupons (code, discount_percent, min_order_amount, active)
VALUES ('WELCOME10', 10, 500, true)
ON CONFLICT (code) DO NOTHING;
