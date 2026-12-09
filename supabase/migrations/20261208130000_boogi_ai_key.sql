-- The shared 부기 AI's Gemini key, kept in Supabase Vault under the name
-- boogi_gemini_key. The operator puts it there once (never in git):
--
--   select vault.create_secret('<Gemini key>', 'boogi_gemini_key',
--     'Gemini key for the boogi-ai Edge Function');
--
-- and replaces it with vault.update_secret(id, '<new key>'). Only the
-- boogi-ai Edge Function, which calls with the service role, can read it.
-- An Edge Function secret named GEMINI_KEY, when set, is used instead.
create or replace function public.boogi_ai_key()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select decrypted_secret
  from vault.decrypted_secrets
  where name = 'boogi_gemini_key'
  order by updated_at desc
  limit 1;
$$;

revoke all on function public.boogi_ai_key() from public, anon, authenticated;
grant execute on function public.boogi_ai_key() to service_role;
