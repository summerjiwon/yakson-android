-- Family alerts for the 부기 app ("가족 안심 알림").
-- Only dose times (never medicine names), the family's ntfy topic and when
-- the app was last opened are kept. A cron job every 10 minutes tells the
-- family through ntfy.sh about a dose still not taken two hours after its
-- time, and about a day the app was not opened by 6 pm.
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron;

create table if not exists public.boogi_care (
  id uuid primary key default gen_random_uuid(),
  secret_hash text not null,
  topic text not null check (topic ~ '^boogi-[a-z0-9]{20,40}$'),
  call_name text not null check (char_length(call_name) between 1 and 20),
  tz_offset integer not null default 540 check (tz_offset between -720 and 840),
  slots jsonb not null default '[]'::jsonb,
  alerted text[] not null default '{}',
  last_seen timestamptz not null default now(),
  quiet_alerted_on date,
  created_at timestamptz not null default now()
);
comment on table public.boogi_care is
  'Family alert rows for the 부기 app: dose times only (no medicine names), the ntfy topic, and when the app was last opened.';
alter table public.boogi_care enable row level security;
revoke all on public.boogi_care from anon, authenticated;
create index if not exists boogi_care_topic_idx on public.boogi_care (topic);
create index if not exists boogi_care_created_idx on public.boogi_care (created_at);

-- Makes a row and returns its id and a secret only this phone keeps.
create or replace function public.boogi_care_link(p_topic text, p_name text)
returns json
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_secret text;
  v_id uuid;
begin
  if p_topic is null or p_topic !~ '^boogi-[a-z0-9]{20,40}$' then
    raise exception 'invalid topic' using errcode = '22023';
  end if;
  if p_name is null or char_length(btrim(p_name)) not between 1 and 20 then
    raise exception 'invalid name' using errcode = '22023';
  end if;
  if (select count(*) from public.boogi_care where created_at > now() - interval '1 hour') >= 60
     or (select count(*) from public.boogi_care) >= 5000
     or (select count(*) from public.boogi_care where topic = p_topic) >= 3 then
    raise exception 'busy' using errcode = 'P0001';
  end if;
  v_secret := encode(extensions.gen_random_bytes(24), 'hex');
  insert into public.boogi_care (secret_hash, topic, call_name)
  values (encode(sha256(convert_to(v_secret, 'UTF8')), 'hex'), p_topic, btrim(p_name))
  returning id into v_id;
  return json_build_object('id', v_id, 'secret', v_secret);
end;
$$;

-- Saves the next three days of dose times and marks the app as opened.
-- Returns false when the row is gone, so the phone links again.
create or replace function public.boogi_care_sync(
  p_id uuid, p_secret text, p_name text, p_offset integer, p_slots jsonb
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_slots jsonb;
begin
  if p_slots is null or jsonb_typeof(p_slots) <> 'array' then
    raise exception 'invalid slots' using errcode = '22023';
  end if;
  if p_offset is null or p_offset not between -720 and 840 then
    raise exception 'invalid offset' using errcode = '22023';
  end if;
  if p_name is null or char_length(btrim(p_name)) not between 1 and 20 then
    raise exception 'invalid name' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'k', left(t.e->>'k', 20),
           'at', (t.e->>'at')::timestamptz,
           'label', left(coalesce(t.e->>'label', ''), 16),
           'done', coalesce((t.e->>'done')::boolean, false)
         ) order by t.i), '[]'::jsonb)
    into v_slots
    from jsonb_array_elements(p_slots) with ordinality as t(e, i)
   where t.i <= 40 and jsonb_typeof(t.e) = 'object' and t.e ? 'k' and t.e ? 'at';
  update public.boogi_care c
     set slots = v_slots,
         call_name = btrim(p_name),
         tz_offset = p_offset,
         last_seen = now(),
         alerted = array(
           select a from unnest(c.alerted) a
            where a in (select s->>'k' from jsonb_array_elements(v_slots) s)
         )
   where c.id = p_id
     and c.secret_hash = encode(sha256(convert_to(coalesce(p_secret, ''), 'UTF8')), 'hex');
  return found;
end;
$$;

create or replace function public.boogi_care_unlink(p_id uuid, p_secret text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.boogi_care
   where id = p_id
     and secret_hash = encode(sha256(convert_to(coalesce(p_secret, ''), 'UTF8')), 'hex');
$$;

-- Runs every 10 minutes: tells the family about doses still not taken two
-- hours after their time, and about a day the app was never opened.
create or replace function public.boogi_care_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
  s jsonb;
  v_sent integer := 0;
  v_local timestamp;
  v_day date;
  v_midnight timestamptz;
  v_days integer;
begin
  delete from public.boogi_care where last_seen < now() - interval '30 days';
  for r in select * from public.boogi_care loop
    for s in
      select e from jsonb_array_elements(r.slots) e
       where not coalesce((e->>'done')::boolean, false)
         and (e->>'at')::timestamptz <= now() - interval '2 hours'
         and (e->>'at')::timestamptz > now() - interval '12 hours'
         and (e->>'at')::timestamptz > r.created_at
         and not ((e->>'k') = any (r.alerted))
    loop
      perform net.http_post(
        url := 'https://ntfy.sh/',
        body := jsonb_build_object(
          'topic', r.topic,
          'title', r.call_name || '께서 ' || coalesce(nullif(s->>'label', ''), '약 시간') || ' 약을 아직 안 드셨어요',
          'message', '약 시간이 2시간 지났어요. 전화 한번 드려 보세요.',
          'priority', 4,
          'tags', jsonb_build_array('pill')
        ),
        headers := '{"Content-Type": "application/json"}'::jsonb
      );
      update public.boogi_care set alerted = array_append(alerted, s->>'k') where id = r.id;
      v_sent := v_sent + 1;
    end loop;

    v_local := (now() at time zone 'UTC') + make_interval(mins => r.tz_offset);
    v_day := v_local::date;
    v_midnight := (v_day::timestamp - make_interval(mins => r.tz_offset)) at time zone 'UTC';
    if extract(hour from v_local) >= 18
       and r.last_seen < v_midnight
       and r.created_at < v_midnight
       and r.last_seen > now() - interval '7 days'
       and r.quiet_alerted_on is distinct from v_day then
      v_days := v_day - ((r.last_seen at time zone 'UTC') + make_interval(mins => r.tz_offset))::date;
      perform net.http_post(
        url := 'https://ntfy.sh/',
        body := jsonb_build_object(
          'topic', r.topic,
          'title', r.call_name || '께서 오늘 부기 앱을 안 여셨어요',
          'message', case when v_days <= 1
                       then '저녁 6시까지 한 번도 열지 않으셨어요. 안부 전화 한번 드려 보세요.'
                       else v_days || '일째 부기 앱을 열지 않으셨어요. 안부 전화 한번 드려 보세요.' end,
          'priority', 4,
          'tags', jsonb_build_array('house')
        ),
        headers := '{"Content-Type": "application/json"}'::jsonb
      );
      update public.boogi_care set quiet_alerted_on = v_day where id = r.id;
      v_sent := v_sent + 1;
    end if;
  end loop;
  return v_sent;
end;
$$;

revoke all on function public.boogi_care_link(text, text) from public;
revoke all on function public.boogi_care_sync(uuid, text, text, integer, jsonb) from public;
revoke all on function public.boogi_care_unlink(uuid, text) from public;
revoke all on function public.boogi_care_tick() from public, anon, authenticated;
grant execute on function public.boogi_care_link(text, text) to anon, authenticated;
grant execute on function public.boogi_care_sync(uuid, text, text, integer, jsonb) to anon, authenticated;
grant execute on function public.boogi_care_unlink(uuid, text) to anon, authenticated;

select cron.schedule('boogi-care-tick', '*/10 * * * *', 'select public.boogi_care_tick()');
