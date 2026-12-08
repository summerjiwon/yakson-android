-- Shared 부기 AI for the 부기 app: the Gemini key stays on the server as the
-- Edge Function secret GEMINI_KEY, and the boogi-ai function forwards the
-- app's requests to Gemini. Nothing the person sends is kept here: only how
-- many requests each phone made each day, so one phone (or someone who
-- copied the public key) cannot use up the free allowance for everyone.
create table if not exists public.boogi_ai_usage (
  day date not null,
  device text not null check (char_length(device) between 1 and 40),
  requests integer not null default 0,
  primary key (day, device)
);
comment on table public.boogi_ai_usage is
  'Requests per phone per day to the shared 부기 AI (boogi-ai Edge Function). No request content is stored.';
alter table public.boogi_ai_usage enable row level security;
revoke all on public.boogi_ai_usage from anon, authenticated;

-- Counts one request and says whether it may go ahead. Called only by the
-- boogi-ai Edge Function with the service role.
create or replace function public.boogi_ai_take(
  p_device text,
  p_device_limit integer default 60,
  p_total_limit integer default 1000
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_day date := (now() at time zone 'Asia/Seoul')::date;
  v_total integer;
  v_mine integer;
begin
  if p_device is null or char_length(p_device) not between 1 and 40 then
    return false;
  end if;
  select coalesce(sum(requests), 0) into v_total
    from public.boogi_ai_usage where day = v_day;
  if v_total >= p_total_limit then
    return false;
  end if;
  insert into public.boogi_ai_usage as u (day, device, requests)
    values (v_day, p_device, 1)
    on conflict (day, device) do update set requests = u.requests + 1
    returning requests into v_mine;
  return v_mine <= p_device_limit;
end;
$$;
revoke all on function public.boogi_ai_take(text, integer, integer) from public, anon, authenticated;
grant execute on function public.boogi_ai_take(text, integer, integer) to service_role;

-- Keeps 60 days of counts.
select cron.schedule(
  'boogi-ai-usage-trim',
  '17 4 * * *',
  $$delete from public.boogi_ai_usage where day < (now() at time zone 'Asia/Seoul')::date - 60$$
);
