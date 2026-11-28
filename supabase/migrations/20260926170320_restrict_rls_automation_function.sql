-- The trigger can invoke its trigger function without exposing it as an RPC.
-- Keep the project-level RLS automation helper off the PostgREST API roles.
revoke all on function public.rls_auto_enable() from public, anon, authenticated;
