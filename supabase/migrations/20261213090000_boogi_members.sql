-- 부기 회원(어르신) 명단: 처음 켤 때 "동의하고 시작"을 누른 분만.
--   이름, 1:1로 연결한 가족 한 명(호칭·이름·전화번호), 코인·포인트·레벨,
--   최근 7일 복약률, 앱 버전, 마지막으로 보낸 때.
-- 약 이름, 건강 기록, 사진, 목소리, 위치는 오지 않습니다.
-- 테이블은 API에 닫혀 있고, 앱은 boogi_member_sync / boogi_member_leave만 부릅니다.
-- 휴대폰의 무작위 비밀값이 맞아야 자기 줄을 고치거나 지울 수 있어요.
-- 관리자 사이트(admin/index.html)는 boogi_member_admin(관리자 암호)으로 읽습니다.
-- 암호는 리빙랩과 같은 Vault의 'boogi_lab_admin'입니다(저장소에는 없음).

create table public.boogi_members (
  participant text primary key check (participant ~ '^BG-[A-Z0-9]{6}$'),
  secret_hash text not null,
  name text not null check (char_length(name) between 1 and 20),
  family_relation text check (char_length(family_relation) <= 10),
  family_name text check (char_length(family_name) <= 20),
  family_phone text check (family_phone ~ '^\+?[0-9]{7,15}$'),
  coins integer not null default 0 check (coins between 0 and 1000000),
  week_points integer not null default 0 check (week_points between 0 and 100000),
  week_start date,
  total_points integer not null default 0 check (total_points between 0 and 1000000),
  level integer not null default 1 check (level between 1 and 1000),
  title text check (char_length(title) <= 20),
  rate7 integer check (rate7 between 0 and 100),
  app_version text check (char_length(app_version) <= 20),
  os text check (char_length(os) <= 20),
  joined_at timestamptz not null default now(),
  seen_at timestamptz not null default now()
);

alter table public.boogi_members enable row level security;
revoke all on table public.boogi_members from anon, authenticated;

create function public.boogi_member_sync(
  p_participant text,
  p_secret text,
  p_member jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_hash text := encode(sha256(convert_to(coalesce(p_secret, ''), 'UTF8')), 'hex');
  v_saved text;
  v_name text := btrim(coalesce(p_member ->> 'name', ''));
  v_phone text := nullif(btrim(coalesce(p_member ->> 'familyPhone', '')), '');
  v_today date := (now() at time zone 'Asia/Seoul')::date;
begin
  if char_length(coalesce(p_secret, '')) < 24 then
    raise exception 'invalid secret';
  end if;
  if coalesce(p_participant, '') !~ '^BG-[A-Z0-9]{6}$' then
    raise exception 'invalid participant';
  end if;
  if jsonb_typeof(p_member) <> 'object' or octet_length(p_member::text) > 4000
     or char_length(v_name) not between 1 and 20
     or (v_phone is not null and v_phone !~ '^\+?[0-9]{7,15}$') then
    raise exception 'invalid data';
  end if;
  select secret_hash into v_saved
    from public.boogi_members where participant = p_participant;
  if v_saved is not null and v_saved <> v_hash then
    raise exception 'not allowed';
  end if;
  if v_saved is null and (select count(*) from public.boogi_members) >= 5000 then
    raise exception 'full';
  end if;

  insert into public.boogi_members as m (
    participant, secret_hash, name, family_relation, family_name, family_phone,
    coins, week_points, week_start, total_points, level, title, rate7,
    app_version, os, seen_at)
  values (
    p_participant, v_hash, v_name,
    nullif(left(btrim(coalesce(p_member ->> 'familyRelation', '')), 10), ''),
    nullif(left(btrim(coalesce(p_member ->> 'familyName', '')), 20), ''),
    v_phone,
    least(greatest(coalesce((p_member ->> 'coins')::integer, 0), 0), 1000000),
    least(greatest(coalesce((p_member ->> 'weekPoints')::integer, 0), 0), 100000),
    v_today - (extract(isodow from v_today)::integer - 1),
    least(greatest(coalesce((p_member ->> 'totalPoints')::integer, 0), 0), 1000000),
    least(greatest(coalesce((p_member ->> 'level')::integer, 1), 1), 1000),
    left(p_member ->> 'title', 20),
    case when jsonb_typeof(p_member -> 'rate7') = 'number'
      then least(greatest((p_member ->> 'rate7')::integer, 0), 100) end,
    left(p_member ->> 'appVersion', 20),
    left(p_member ->> 'os', 20),
    now())
  on conflict (participant) do update set
    name = excluded.name,
    family_relation = excluded.family_relation,
    family_name = excluded.family_name,
    family_phone = excluded.family_phone,
    coins = excluded.coins,
    week_points = excluded.week_points,
    week_start = excluded.week_start,
    total_points = excluded.total_points,
    level = excluded.level,
    title = excluded.title,
    rate7 = excluded.rate7,
    app_version = excluded.app_version,
    os = excluded.os,
    seen_at = now();
end;
$$;

create function public.boogi_member_leave(p_participant text, p_secret text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.boogi_members
    where participant = p_participant
      and secret_hash = encode(sha256(convert_to(coalesce(p_secret, ''), 'UTF8')), 'hex');
end;
$$;

-- 관리자 사이트가 쓰는 전체 명단. 관리자 암호가 Vault의 'boogi_lab_admin'과
-- 같을 때만 돌려줍니다. 지난주 포인트는 이번 주로 세지 않습니다.
create function public.boogi_member_admin(p_key text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_key text;
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  v_week date := v_today - (extract(isodow from v_today)::integer - 1);
begin
  select decrypted_secret into v_key from vault.decrypted_secrets
    where name = 'boogi_lab_admin' order by updated_at desc limit 1;
  if v_key is null or char_length(v_key) < 16 or p_key is distinct from v_key then
    perform pg_sleep(1);
    raise exception 'not allowed';
  end if;
  return jsonb_build_object(
    'format', 'boogi-members-v1',
    'createdAt', now(),
    'weekStart', v_week,
    'members', coalesce((
      select jsonb_agg(jsonb_build_object(
        'participant', participant, 'name', name,
        'familyRelation', family_relation, 'familyName', family_name,
        'familyPhone', family_phone, 'coins', coins,
        'weekPoints', case when week_start = v_week then week_points else 0 end,
        'totalPoints', total_points, 'level', level, 'title', title,
        'rate7', rate7, 'appVersion', app_version, 'os', os,
        'joinedAt', joined_at, 'seenAt', seen_at)
        order by total_points desc, name)
      from public.boogi_members), '[]'::jsonb)
  );
end;
$$;

revoke execute on function public.boogi_member_sync(text, text, jsonb),
  public.boogi_member_leave(text, text),
  public.boogi_member_admin(text) from public;
grant execute on function public.boogi_member_sync(text, text, jsonb),
  public.boogi_member_leave(text, text),
  public.boogi_member_admin(text) to anon, authenticated;
