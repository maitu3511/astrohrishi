import { useEffect, useMemo, useRef, useState } from "react";
import { useLocation, useNavigate } from "react-router-dom";
import { motion } from "framer-motion";
import { ArrowLeft, ShieldCheck, Truck, Lock, CheckCircle2 } from "lucide-react";
import PageLayout from "@/components/PageLayout";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import { useAuth } from "@/hooks/useAuth";
import { useCart, type CartItem } from "@/lib/cart";
import { resolveImages } from "@/lib/productImages";
import { deliveryEstimate, inr, shippingFor, gstFor } from "@/lib/shop";
import { supabase, SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY } from "@/integrations/supabase/client";
import OrderConfirmationDialog from "@/components/shop/OrderConfirmationDialog";
import PaymentFailedDialog from "@/components/shop/PaymentFailedDialog";
import type { ReceiptData } from "@/lib/receipt";
import { toast } from "sonner";

const logo = "/assets/brand-logo-light.png";

/** Safe payment data returned by the server — never contains any secret. */
type PaySession = {
  key_id: string;
  razorpay_order_id: string;
  amount: number;
  currency: string;
  order_id: string;
  order_number: string | null;
  customer?: { name: string; email: string; contact: string };
};

declare global {
  interface Window {
    Razorpay?: any;
  }
}

const RAZORPAY_SCRIPT = "https://checkout.razorpay.com/v1/checkout.js";

const paymentEndpoints = (name: string) => {
  const supabaseUrl = (SUPABASE_URL || "").replace(/\/$/, "");
  return [supabaseUrl ? `${supabaseUrl}/functions/v1/${name}` : ""].filter(Boolean);
};

const callPaymentFunction = async <T,>(name: string, body: unknown): Promise<T> => {
  const { data: sessionData } = await supabase.auth.getSession();
  const accessToken = sessionData.session?.access_token;
  if (!accessToken) throw new Error("Please sign in to continue.");

  let lastError = "Payment service is unavailable right now. Please try again.";

  for (const url of paymentEndpoints(name)) {
    let response: Response;
    try {
      response = await fetch(url, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          apikey: SUPABASE_PUBLISHABLE_KEY,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(body),
      });
    } catch (networkError) {
      console.error(`Payment API ${name} network error`, networkError);
      continue;
    }

    const contentType = response.headers.get("content-type") ?? "";
    if (!contentType.includes("application/json")) {
      console.warn(`Payment API ${name} not available at ${url} (${response.status})`);
      lastError = "Payment service is not deployed yet. Please try again shortly.";
      continue;
    }

    const payload = await response.json().catch(() => null);
    if (!response.ok || !payload) {
      const message =
        typeof payload?.error === "string" ? payload.error : `Payment request failed (${response.status}).`;
      console.warn(`Payment API ${name} response:`, response.status, message);
      throw new Error(message);
    }
    return payload as T;
  }

  throw new Error(lastError);
};

/** Loaded lazily — only when the customer actually starts a payment. */
const loadRazorpay = () =>
  new Promise<void>((resolve, reject) => {
    if (window.Razorpay) return resolve();
    const s = document.createElement("script");
    s.src = RAZORPAY_SCRIPT;
    s.async = true;
    s.onload = () => resolve();
    s.onerror = () => reject(new Error("Unable to load Razorpay payment gateway. Please check your internet connection and try again."));
    document.body.appendChild(s);
  });

type FormState = {
  full_name: string;
  email: string;
  phone: string;
  address: string;
  city: string;
  state: string;
  pincode: string;
  notes: string;
};

const STATES = [
  "Andhra Pradesh","Arunachal Pradesh","Assam","Bihar","Chhattisgarh","Goa","Gujarat","Haryana",
  "Himachal Pradesh","Jharkhand","Karnataka","Kerala","Madhya Pradesh","Maharashtra","Manipur",
  "Meghalaya","Mizoram","Nagaland","Odisha","Punjab","Rajasthan","Sikkim","Tamil Nadu","Telangana",
  "Tripura","Uttar Pradesh","Uttarakhand","West Bengal","Delhi","Jammu and Kashmir","Ladakh",
  "Chandigarh","Puducherry","Andaman and Nicobar Islands","Dadra and Nagar Haveli and Daman and Diu","Lakshadweep",
];

const SAVED_FORM_KEY = "astro_checkout_form";
const LAST_ORDER_KEY = "astro_last_order";

const Checkout = () => {
  const nav = useNavigate();
  const loc = useLocation();
  const { user } = useAuth();
  const { items, clear } = useCart();

  const [form, setForm] = useState<FormState>(() => {
    try {
      const saved = localStorage.getItem(SAVED_FORM_KEY);
      if (saved) {
        return JSON.parse(saved);
      }
    } catch (e) {
      console.warn("Could not read saved checkout form", e);
    }
    return {
      full_name: "",
      email: "",
      phone: "",
      address: "",
      city: "",
      state: "Gujarat",
      pincode: "",
      notes: "",
    };
  });
  const [processing, setProcessing] = useState(false);
  const [confirmed, setConfirmed] = useState(false);
  const [receipt, setReceipt] = useState<ReceiptData | null>(null);
  const [failure, setFailure] = useState<{ reference: string | null; reason: string | null } | null>(null);
  const [pendingSession, setPendingSession] = useState<PaySession | null>(null);
  const pendingSessionRef = useRef<PaySession | null>(null);

  // Save form data to localStorage on change so details are preserved
  useEffect(() => {
    try {
      localStorage.setItem(SAVED_FORM_KEY, JSON.stringify(form));
    } catch (e) {
      console.warn("Could not cache checkout form", e);
    }
  }, [form]);

  useEffect(() => {
    if (user) {
      setForm((f) => ({
        ...f,
        full_name: f.full_name || "",
        email: user.email || f.email,
        phone: f.phone || "",
      }));
      supabase
        .from("profiles")
        .select("full_name, phone")
        .eq("id", user.id)
        .maybeSingle()
        .then(({ data }) => {
          if (data) {
            setForm((f) => ({
              ...f,
              full_name: data.full_name || f.full_name,
              phone: data.phone || f.phone,
            }));
          }
        });
    }
  }, [user]);

  const buyNowItems: CartItem[] = useMemo(() => {
    const state = loc.state as { items?: CartItem[] } | null;
    return state?.items ?? [];
  }, [loc.state]);

  const cartItems = items.length > 0 ? items : buyNowItems;

  const subtotal = cartItems.reduce((s, i) => s + i.price * i.quantity, 0);
  const shipping = shippingFor(subtotal);
  const gst = gstFor(subtotal);
  const total = subtotal + shipping + gst;

  if (cartItems.length === 0 && !confirmed) {
    return (
      <PageLayout title="Checkout">
        <div className="container max-w-md py-32 text-center">
          <p className="text-cosmic-silver/70 mb-4">Your cart is empty.</p>
          <Button onClick={() => nav("/shop")} className="bg-gradient-gold text-primary-foreground">
            Browse Shop
          </Button>
        </div>
      </PageLayout>
    );
  }

  const validate = () => {
    if (!form.full_name.trim() || form.full_name.trim().length < 2) return "Please enter your full name";
    if (!form.email.trim() || !/^\S+@\S+\.\S+$/.test(form.email)) return "Please enter a valid email";
    if (!form.phone.trim() || form.phone.replace(/\D/g, "").length < 10) return "Please enter a valid 10-digit mobile number";
    if (!form.address.trim() || form.address.trim().length < 5) return "Please enter your full address";
    if (!form.city.trim()) return "Please enter your city";
    if (!form.state.trim()) return "Please select your state from the dropdown";
    if (!form.pincode.trim() || !/^\d{6}$/.test(form.pincode)) return "Please enter a valid 6-digit pincode";
    return null;
  };

  /** Builds the receipt only after server-verified payment and opens the confirmation popup. */
  const finishConfirmed = (
    confirmedOrderNumber: string | null,
    confirmedPaymentId: string | null,
    internalOrderId?: string
  ) => {
    const orderNum = confirmedOrderNumber || pendingSessionRef.current?.order_number || `ORD-${Date.now().toString().slice(-6)}`;
    const payId = confirmedPaymentId || `pay_${Date.now()}`;
    const internalId = internalOrderId || pendingSessionRef.current?.order_id || "";

    const receiptPayload: ReceiptData = {
      order_number: orderNum,
      order_id: internalId,
      payment_id: payId,
      payment_method: "razorpay",
      payment_status: "PAID",
      paid_at: new Date().toISOString(),
      customer_name: form.full_name.trim(),
      customer_phone: form.phone.trim(),
      customer_email: form.email.trim(),
      address: form.address.trim(),
      city: form.city.trim(),
      state: form.state.trim(),
      pincode: form.pincode.trim(),
      items: cartItems.map((i) => ({
        name: i.name,
        image: resolveImages({ image_url: i.image_url } as any)[0],
        price: i.price,
        quantity: i.quantity,
        variant: i.variant ?? null,
      })),
      subtotal,
      discount: 0,
      shipping,
      gst,
      total,
    };

    try {
      localStorage.setItem(LAST_ORDER_KEY, JSON.stringify(receiptPayload));
    } catch (e) {
      console.warn("Could not cache last order receipt", e);
    }

    setReceipt(receiptPayload);
    setPendingSession(null);
    setConfirmed(true);
    setProcessing(false);
    clear();
    toast.success("Payment verified! Your order has been placed & confirmed.");
  };

  const handlePay = async () => {
    const err = validate();
    if (err) return toast.error(err);
    if (!user) return toast.error("Please sign in to continue.");

    setProcessing(true);
    setFailure(null);

    try {
      // 1. Create internal order + Razorpay order on server
      let session = pendingSession;
      if (!session) {
        const orderPayload = {
          items: cartItems.map((i) => ({
            product_id: i.product_id || i.id,
            quantity: i.quantity,
            variant: i.variant ?? null,
          })),
          full_name: form.full_name.trim(),
          email: form.email.trim(),
          phone: form.phone.trim(),
          address: form.address.trim(),
          city: form.city.trim(),
          state: form.state.trim(),
          pincode: form.pincode.trim(),
          notes: form.notes.trim() || null,
        };

        session = await callPaymentFunction<PaySession>("create-razorpay-order", orderPayload);
        setPendingSession(session);
      }

      pendingSessionRef.current = session;

      // 2. Load the checkout script and open Razorpay modal
      await loadRazorpay();

      const options: any = {
        key: session.key_id,
        amount: session.amount,
        currency: session.currency || "INR",
        order_id: session.razorpay_order_id,
        name: "Astro With Hrishi",
        description: `Order ${session.order_number ?? ""}`,
        image: logo,
        prefill: {
          name: session.customer?.name ?? form.full_name,
          email: session.customer?.email ?? form.email,
          contact: session.customer?.contact ?? form.phone,
        },
        theme: { color: "#C9A227" },
        method: {
          upi: true,
          card: true,
          netbanking: true,
          wallet: false,
          paylater: false,
          emi: false,
        },
        handler: async (response: any) => {
          try {
            toast.loading("Verifying payment with bank & Razorpay...", { id: "verify-pay" });
            const verification = await callPaymentFunction<{
              status: string;
              order_id: string;
              order_number: string;
              payment_id: string;
            }>("verify-razorpay-payment", {
              order_id: session?.order_id,
              razorpay_payment_id: response.razorpay_payment_id,
              razorpay_signature: response.razorpay_signature,
            });

            if (verification.status === "paid") {
              toast.success("Payment verified successfully!", { id: "verify-pay" });
              finishConfirmed(verification.order_number, verification.payment_id, verification.order_id);
            } else {
              toast.info("Payment received! Awaiting final bank confirmation.", { id: "verify-pay" });
              setProcessing(false);
              nav(`/track-order?order=${encodeURIComponent(verification.order_number || "")}`);
            }
          } catch (verifyErr: any) {
            console.error("Payment verification error", verifyErr);
            toast.error(verifyErr.message || "Payment verification failed", { id: "verify-pay" });
            setProcessing(false);
            setFailure({
              reference: session?.order_number ?? session?.order_id ?? null,
              reason: verifyErr.message || "Verification failed",
            });
          }
        },
        modal: {
          backdropclose: false,
          escape: false,
          confirm_close: true,
          ondismiss: async () => {
            setProcessing(false);
            // Check if webhook or background verification confirmed it
            if (session?.order_id) {
              const { data: ord } = await supabase
                .from("orders")
                .select("payment_status, status, order_number, payment_id")
                .eq("id", session.order_id)
                .maybeSingle();

              if (ord && (ord.payment_status === "paid" || ord.status === "PAID")) {
                finishConfirmed(ord.order_number, ord.payment_id, session.order_id);
                return;
              }
            }
            toast.info("Payment window closed. If money was debited, your order will automatically be confirmed upon verification.");
          },
        },
      };

      const rz = new window.Razorpay(options);
      rz.on("payment.failed", (failedEvent: any) => {
        setProcessing(false);
        setFailure({
          reference: session?.order_number ?? session?.order_id ?? null,
          reason: typeof failedEvent?.error?.description === "string" ? failedEvent.error.description : null,
        });
      });
      rz.open();
    } catch (paymentError: any) {
      console.error("Payment flow failed", paymentError);
      setProcessing(false);
      toast.error(paymentError instanceof Error ? paymentError.message : "Payment service is temporarily unavailable. Please try again.");
    }
  };

  if (confirmed && receipt) {
    return (
      <PageLayout title="Order Confirmed">
        <div className="container max-w-2xl pt-28 pb-16">
          <div className="glass-gold rounded-3xl p-6 sm:p-8 text-center mb-6 border border-gold/30">
            <motion.div initial={{ scale: 0 }} animate={{ scale: 1 }} className="mx-auto mb-4">
              <div className="h-20 w-20 rounded-full bg-emerald-500/20 flex items-center justify-center mx-auto border border-emerald-500/40">
                <CheckCircle2 className="h-10 w-10 text-emerald-400" />
              </div>
            </motion.div>
            <span className="inline-block px-3.5 py-1 rounded-full bg-emerald-500/20 text-emerald-300 text-xs font-semibold uppercase tracking-wider mb-3">
              ✓ Payment Verified by Razorpay
            </span>
            <h1 className="font-display text-2xl sm:text-3xl text-gradient-gold mb-2">Order Confirmed & Booked!</h1>
            <p className="text-cosmic-silver/80 text-sm mb-1">
              Thank you for ordering with Astro With Hrishi, <strong className="text-cosmic-silver">{receipt.customer_name}</strong>.
            </p>
            <p className="text-xs text-cosmic-silver/60">
              Order ID: <span className="font-mono text-gold font-bold">{receipt.order_number ?? receipt.order_id}</span> · Estimated Delivery: {deliveryEstimate()}
            </p>
          </div>

          <div className="glass-gold rounded-2xl p-5 mb-6 space-y-4">
            <h3 className="font-semibold text-cosmic-silver text-sm border-b border-gold/20 pb-2">Ordered Items</h3>
            <div className="space-y-3">
              {receipt.items.map((it, idx) => (
                <div key={`${it.name}-${idx}`} className="flex gap-3 items-center">
                  <img src={it.image} alt={it.name} className="h-14 w-14 rounded-lg object-cover border border-gold/20" />
                  <div className="flex-1 min-w-0">
                    <div className="text-sm font-semibold text-cosmic-silver line-clamp-1">{it.name}</div>
                    {it.variant && <div className="text-xs text-cosmic-silver/60">{it.variant}</div>}
                    <div className="text-xs text-cosmic-silver/70">{inr(it.price)} × {it.quantity}</div>
                  </div>
                  <div className="text-sm text-gold font-semibold">{inr(it.price * it.quantity)}</div>
                </div>
              ))}
            </div>

            <div className="border-t border-gold/20 pt-3 space-y-1.5 text-xs text-cosmic-silver/70">
              <div className="flex justify-between"><span>Payment ID</span><span className="font-mono text-cosmic-silver">{receipt.payment_id ?? "—"}</span></div>
              <div className="flex justify-between"><span>Delivery Address</span><span className="text-cosmic-silver text-right">{receipt.address}, {receipt.city}, {receipt.state} - {receipt.pincode}</span></div>
              <div className="flex justify-between"><span>Contact</span><span className="text-cosmic-silver">{receipt.customer_phone}</span></div>
              <div className="flex justify-between text-sm font-bold text-gradient-gold pt-2 border-t border-gold/20">
                <span>Total Amount Paid</span><span>{inr(receipt.total)}</span>
              </div>
            </div>

            <div className="grid sm:grid-cols-2 gap-2 pt-2">
              <Button onClick={() => nav(`/track-order?order=${encodeURIComponent(receipt.order_number ?? "")}`)} className="bg-gradient-gold text-primary-foreground font-medium">
                <Truck className="h-4 w-4 mr-2" /> Track Order Status
              </Button>
              <Button onClick={() => nav("/orders")} variant="outline" className="border-gold/30 text-cosmic-silver">
                <ShieldCheck className="h-4 w-4 mr-2" /> View in My Orders
              </Button>
            </div>
          </div>
        </div>
        <OrderConfirmationDialog
          open
          data={receipt}
          onTrack={() => nav(`/track-order?order=${encodeURIComponent(receipt.order_number ?? "")}`)}
          onContinue={() => nav("/shop")}
        />
      </PageLayout>
    );
  }

  return (
    <PageLayout title="Checkout">
      <div className="container max-w-5xl pt-28 pb-16">
        <button onClick={() => nav(-1)} className="flex items-center gap-2 text-sm text-cosmic-silver/70 hover:text-gold mb-6">
          <ArrowLeft className="h-4 w-4" /> Back
        </button>

        <div className="grid lg:grid-cols-[1fr_400px] gap-6">
          {/* Left: customer details form */}
          <div>
            <h2 className="font-display text-xl text-gradient-gold mb-4">Delivery Details</h2>
            <div className="glass-gold rounded-2xl p-5 space-y-4">
              <div className="grid sm:grid-cols-2 gap-3">
                <div>
                  <label className="text-xs text-cosmic-silver/70 mb-1 block">Full Name *</label>
                  <Input value={form.full_name} onChange={(e) => setForm({ ...form, full_name: e.target.value })} className="bg-background/40 border-gold/20" placeholder="Your full name" />
                </div>
                <div>
                  <label className="text-xs text-cosmic-silver/70 mb-1 block">Mobile Number *</label>
                  <Input value={form.phone} onChange={(e) => setForm({ ...form, phone: e.target.value })} className="bg-background/40 border-gold/20" placeholder="10-digit mobile" maxLength={10} />
                </div>
              </div>
              <div>
                <label className="text-xs text-cosmic-silver/70 mb-1 block">Email *</label>
                <Input value={form.email} onChange={(e) => setForm({ ...form, email: e.target.value })} className="bg-background/40 border-gold/20" placeholder="your@email.com" />
              </div>
              <div>
                <label className="text-xs text-cosmic-silver/70 mb-1 block">Full Address *</label>
                <Textarea value={form.address} onChange={(e) => setForm({ ...form, address: e.target.value })} className="bg-background/40 border-gold/20 min-h-[70px]" placeholder="House no, building, street, area" />
              </div>
              <div className="grid sm:grid-cols-3 gap-3">
                <div>
                  <label className="text-xs text-cosmic-silver/70 mb-1 block">City *</label>
                  <Input value={form.city} onChange={(e) => setForm({ ...form, city: e.target.value })} className="bg-background/40 border-gold/20" placeholder="City" />
                </div>
                <div>
                  <label className="text-xs text-cosmic-silver/70 mb-1 block">State *</label>
                  <select value={form.state} onChange={(e) => setForm({ ...form, state: e.target.value })} className="w-full h-10 rounded-md bg-background/40 border border-gold/20 px-3 text-sm text-cosmic-silver">
                    {STATES.map((s) => <option key={s} value={s}>{s}</option>)}
                  </select>
                </div>
                <div>
                  <label className="text-xs text-cosmic-silver/70 mb-1 block">Pincode *</label>
                  <Input value={form.pincode} onChange={(e) => setForm({ ...form, pincode: e.target.value })} className="bg-background/40 border-gold/20" placeholder="6-digit" maxLength={6} />
                </div>
              </div>
              <div>
                <label className="text-xs text-cosmic-silver/70 mb-1 block">Order Notes (optional)</label>
                <Textarea value={form.notes} onChange={(e) => setForm({ ...form, notes: e.target.value })} className="bg-background/40 border-gold/20 min-h-[50px]" placeholder="Any special instructions..." />
              </div>
            </div>

            <div className="flex items-center gap-4 mt-4 text-xs text-cosmic-silver/60">
              <span className="flex items-center gap-1"><Lock className="h-3.5 w-3.5 text-gold" /> Secure Payment</span>
              <span className="flex items-center gap-1"><ShieldCheck className="h-3.5 w-3.5 text-gold" /> 100% Authentic</span>
              <span className="flex items-center gap-1"><Truck className="h-3.5 w-3.5 text-gold" /> By {deliveryEstimate()}</span>
            </div>
          </div>

          {/* Right: order summary */}
          <div>
            <h2 className="font-display text-xl text-gradient-gold mb-4">Order Summary</h2>
            <div className="glass-gold rounded-2xl p-5">
              <div className="space-y-3 mb-4 max-h-[300px] overflow-y-auto">
                {cartItems.map((i) => (
                  <div key={i.id} className="flex gap-3">
                    <img src={resolveImages({ image_url: i.image_url } as any)[0]} alt={i.name} className="h-14 w-14 rounded-lg object-cover border border-gold/20" />
                    <div className="flex-1 min-w-0">
                      <div className="text-sm font-semibold text-cosmic-silver line-clamp-1">{i.name}</div>
                      {i.variant && <div className="text-xs text-cosmic-silver/60">{i.variant}</div>}
                      <div className="text-xs text-cosmic-silver/70 mt-0.5">
                        {inr(i.price)} × {i.quantity}
                      </div>
                    </div>
                    <div className="text-sm text-gold font-semibold whitespace-nowrap">
                      {inr(i.price * i.quantity)}
                    </div>
                  </div>
                ))}
              </div>

              <div className="space-y-1.5 text-sm border-t border-gold/20 pt-4">
                <div className="flex justify-between text-cosmic-silver/70"><span>Subtotal</span><span>{inr(subtotal)}</span></div>
                <div className="flex justify-between text-cosmic-silver/70"><span>Shipping</span><span>{shipping === 0 ? "FREE" : inr(shipping)}</span></div>
                <div className="flex justify-between text-cosmic-silver/70"><span>GST (3%)</span><span>{inr(gst)}</span></div>
                <div className="flex justify-between text-base font-bold text-gradient-gold pt-2 border-t border-gold/20">
                  <span>Total</span><span>{inr(total)}</span>
                </div>
              </div>

              <Button
                onClick={handlePay}
                disabled={processing}
                className="w-full mt-5 bg-gradient-gold text-primary-foreground font-semibold h-12 glow-gold"
              >
                {processing ? "Opening Payment Gateway..." : `Proceed to Pay (${inr(total)})`}
              </Button>

              <p className="text-[11px] text-cosmic-silver/50 text-center mt-2.5">
                100% secure payment · UPI (GPay, PhonePe, Paytm), QR & Cards.
              </p>
            </div>
          </div>
        </div>
      </div>

      <PaymentFailedDialog
        open={Boolean(failure)}
        onOpenChange={(next) => { if (!next) setFailure(null); }}
        reference={failure?.reference ?? null}
        reason={failure?.reason ?? null}
        amount={total}
        onRetry={() => { setFailure(null); void handlePay(); }}
        onBackToCart={() => nav("/cart")}
      />
    </PageLayout>
  );
};

export default Checkout;
