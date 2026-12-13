-- 부기야, 부탁해! 0.3.4: the ranking shows the name she gave when the app
-- first started (up to 20 letters, as the name screen allows) instead of
-- a nickname or the participant code. Rows without a name, from older
-- versions of the app, are kept but not listed until they send one.
alter table public.boogi_ranking
  drop constraint boogi_ranking_nickname_check;
alter table public.boogi_ranking
  add constraint boogi_ranking_nickname_check check (char_length(nickname) <= 20);

create or replace function public.boogi_submit(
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
    (p_participant, left(btrim(coalesce(p_nickname, '')), 20), p_week_start,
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

-- Ranking for this week (Monday, Korean time) or all time; only rows
-- that carry a name.
create or replace function public.boogi_leaderboard(p_period text default 'week')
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
    where r.nickname <> ''
  )
  select rank() over (order by s.points desc), s.participant, s.nickname, s.points, s.level
  from scored s
  where s.points > 0
  order by s.points desc, s.participant
  limit 100;
$$;

revoke execute on function public.boogi_submit(text, text, text, date, integer, integer, integer),
  public.boogi_leaderboard(text) from public;
grant execute on function public.boogi_submit(text, text, text, date, integer, integer, integer),
  public.boogi_leaderboard(text) to anon, authenticated;
