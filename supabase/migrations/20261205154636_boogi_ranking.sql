-- 부기야, 부탁해! living-lab ranking. Holds only a random participant code,
-- an optional nickname, reward points and 부기 level: no names, phone
-- numbers or medicine data. Tables are closed to API clients; the app goes
-- through the functions below.
create table public.boogi_ranking (
  participant text primary key check (participant ~ '^BG-[A-Z0-9]{6}$'),
  nickname text not null default '' check (char_length(nickname) <= 10),
  week_start date not null,
  week_points integer not null default 0 check (week_points between 0 and 2000),
  total_points integer not null default 0 check (total_points between 0 and 1000000),
  level integer not null default 1 check (level between 1 and 10000),
  updated_at timestamptz not null default now()
);

create table public.boogi_ranking_secrets (
  participant text primary key
    references public.boogi_ranking (participant) on delete cascade,
  secret_hash text not null
);

alter table public.boogi_ranking enable row level security;
alter table public.boogi_ranking_secrets enable row level security;
revoke all on public.boogi_ranking, public.boogi_ranking_secrets
  from anon, authenticated;

-- Creates or updates one participant's row. The first call stores a hash of
-- the phone's random secret; later calls must send the same secret, so no
-- one else can overwrite the row.
create function public.boogi_submit(
  p_participant text,
  p_secret text,
  p_nickname text,
  p_week_start date,
  p_week_points integer,
  p_total_points integer,
  p_level integer
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_hash text := encode(sha256(convert_to(coalesce(p_secret, ''), 'UTF8')), 'hex');
  v_saved text;
  v_today date := (now() at time zone 'Asia/Seoul')::date;
begin
  if char_length(coalesce(p_secret, '')) < 24 then
    raise exception 'invalid secret';
  end if;
  if extract(isodow from p_week_start) <> 1
     or p_week_start < v_today - 7 or p_week_start > v_today + 1 then
    raise exception 'invalid week';
  end if;
  select secret_hash into v_saved
    from public.boogi_ranking_secrets where participant = p_participant;
  if v_saved is not null and v_saved <> v_hash then
    raise exception 'not allowed';
  end if;
  insert into public.boogi_ranking as r
    (participant, nickname, week_start, week_points, total_points, level, updated_at)
  values
    (p_participant, left(btrim(coalesce(p_nickname, '')), 10), p_week_start,
     p_week_points, p_total_points, p_level, now())
  on conflict (participant) do update set
    nickname = excluded.nickname,
    week_start = excluded.week_start,
    week_points = excluded.week_points,
    total_points = excluded.total_points,
    level = excluded.level,
    updated_at = now();
  if v_saved is null then
    insert into public.boogi_ranking_secrets (participant, secret_hash)
    values (p_participant, v_hash);
  end if;
end;
$$;

-- Removes a participant who stops taking part.
create function public.boogi_leave(p_participant text, p_secret text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.boogi_ranking r
  using public.boogi_ranking_secrets s
  where r.participant = p_participant
    and s.participant = r.participant
    and s.secret_hash = encode(sha256(convert_to(coalesce(p_secret, ''), 'UTF8')), 'hex');
end;
$$;

-- Ranking for this week (Monday, Korean time) or all time.
create function public.boogi_leaderboard(p_period text default 'week')
returns table (rank bigint, participant text, nickname text, points integer, level integer)
language sql
stable
security definer
set search_path = ''
as $$
  with scored as (
    select r.participant, r.nickname, r.level,
      case
        when p_period = 'all' then r.total_points
        when r.week_start = date_trunc('week', now() at time zone 'Asia/Seoul')::date
          then r.week_points
        else 0
      end as points
    from public.boogi_ranking r
  )
  select rank() over (order by s.points desc), s.participant, s.nickname, s.points, s.level
  from scored s
  where s.points > 0
  order by s.points desc, s.participant
  limit 100;
$$;

revoke execute on function public.boogi_submit(text, text, text, date, integer, integer, integer),
  public.boogi_leave(text, text), public.boogi_leaderboard(text) from public;
grant execute on function public.boogi_submit(text, text, text, date, integer, integer, integer),
  public.boogi_leave(text, text), public.boogi_leaderboard(text) to anon, authenticated;
