alter function public.generate_order_number() set search_path = public;
alter function public.orders_touch_updated_at() set search_path = public;
alter function public.normalize_order_status(text) set search_path = public;
alter function public.order_status_rank(text) set search_path = public;
revoke execute on function public.normalize_order_status(text) from public, anon;
revoke execute on function public.order_status_rank(text) from public, anon;
revoke execute on function public.generate_order_number() from public, anon, authenticated;
