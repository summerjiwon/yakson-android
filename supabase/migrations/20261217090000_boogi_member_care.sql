-- 관리자가 어르신 이름을 누르면 보는 약 챙김 기록 (앱 0.3.7부터).
--   "운영 기관에 보내기"에 더해 약 챙김 기록에도 동의한 분만 옵니다.
--   최근 14일 복약(약 이름, 드신 시각, 어떻게 기록했는지), 부기 전화·알림에
--   어떻게 답했는지, 휴대폰 알림 설정, "사진 찍고 먹었어요" 사진.
--   사진은 28일이 지나면 지워요. 건강 기록, 목소리, 위치는 오지 않습니다.
-- 테이블은 API에 닫혀 있고, 앱은 boogi_member_care_sync /
-- boogi_member_photo_put / boogi_member_care_leave만 부릅니다. 휴대폰의
-- 무작위 비밀값이 boogi_members 줄과 맞아야 해요. 그 줄을 지우면(설정의
-- "운영 기관에 그만 보내기") 이 기록과 사진도 함께 지워져요.
-- 관리자 사이트는 관리자 암호(Vault 'boogi_lab_admin')로 읽습니다.

create table public.boogi_member_care (
  participant text primary key
    references public.boogi_members (participant) on delete cascade,
  care jsonb not null check (jsonb_typeof(care) = 'object'),
  updated_at timestamptz not null default now()
);

create table public.boogi_member_photos (
  participant text not null
    references public.boogi_members (participant) on delete cascade,
  -- The dose time the photo was for, in Korean local time.
  due timestamp not null,
  taken_at timestamp,
  photo bytea not null check (octet_length(photo) between 200 and 300000),
  created_at timestamptz not null default now(),
  primary key (participant, due)
);

alter table public.boogi_member_care enable row level security;
alter table public.boogi_member_photos enable row level security;
revoke all on table public.boogi_member_care, public.boogi_member_photos
  from anon, authenticated;

-- True when the secret belongs to the participant's member row.
create function public.boogi_member_owns(p_participant text, p_secret text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select char_length(coalesce(p_secret, '')) >= 24 and exists (
    select 1 from public.boogi_members
      where participant = p_participant
        and secret_hash = encode(sha256(convert_to(p_secret, 'UTF8')), 'hex'));
$$;

create function public.boogi_member_care_sync(
  p_participant text,
  p_secret text,
  p_care jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.boogi_member_owns(p_participant, p_secret) then
    raise exception 'not allowed';
  end if;
  if jsonb_typeof(p_care) is distinct from 'object'
     or octet_length(p_care::text) > 200000
     or jsonb_typeof(p_care -> 'doses') is distinct from 'array'
     or jsonb_typeof(p_care -> 'alarms') is distinct from 'array' then
    raise exception 'invalid data';
  end if;
  insert into public.boogi_member_care as c (participant, care, updated_at)
  values (p_participant, p_care, now())
  on conflict (participant) do update set care = excluded.care, updated_at = now();
end;
$$;

-- One "사진 찍고 먹었어요" photo (JPEG, base64). Sending the same dose
-- time again replaces it. Photos older than 28 days are dropped, and the
-- table holds at most 3000 so the free database stays small.
create function public.boogi_member_photo_put(
  p_participant text,
  p_secret text,
  p_due text,
  p_taken text,
  p_photo text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_now timestamp := now() at time zone 'Asia/Seoul';
  v_due timestamp;
  v_taken timestamp;
  v_photo bytea;
begin
  if not public.boogi_member_owns(p_participant, p_secret) then
    raise exception 'not allowed';
  end if;
  begin
    v_due := p_due::timestamp;
    v_taken := nullif(p_taken, '')::timestamp;
    v_photo := decode(coalesce(p_photo, ''), 'base64');
  exception when others then
    raise exception 'invalid data';
  end;
  if v_due < v_now - interval '28 days' or v_due > v_now + interval '1 day'
     or octet_length(v_photo) not between 200 and 300000
     or substring(v_photo from 1 for 3) <> '\xffd8ff'::bytea then
    raise exception 'invalid data';
  end if;

  delete from public.boogi_member_photos
    where due < v_now - interval '28 days';
  if not exists (select 1 from public.boogi_member_photos
                   where participant = p_participant and due = v_due)
     and (select count(*) from public.boogi_member_photos) >= 3000 then
    raise exception 'full';
  end if;

  insert into public.boogi_member_photos as p (participant, due, taken_at, photo)
  values (p_participant, v_due, v_taken, v_photo)
  on conflict (participant, due) do update
    set taken_at = excluded.taken_at, photo = excluded.photo, created_at = now();
end;
$$;

-- "약 챙김 기록은 그만 보내기": the records and photos go, the member row stays.
create function public.boogi_member_care_leave(p_participant text, p_secret text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.boogi_member_owns(p_participant, p_secret) then
    return;
  end if;
  delete from public.boogi_member_care where participant = p_participant;
  delete from public.boogi_member_photos where participant = p_participant;
end;
$$;

-- The admin passcode check shared by the admin functions below.
create function public.boogi_admin_ok(p_key text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_key text;
begin
  select decrypted_secret into v_key from vault.decrypted_secrets
    where name = 'boogi_lab_admin' order by updated_at desc limit 1;
  if v_key is null or char_length(v_key) < 16 or p_key is distinct from v_key then
    perform pg_sleep(1);
    return false;
  end if;
  return true;
end;
$$;

-- What one senior's phone sent, for the admin site's detail view: the
-- records and the list of photos (their dose times, not the pictures).
create function public.boogi_member_care_admin(p_key text, p_participant text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.boogi_admin_ok(p_key) then
    raise exception 'not allowed';
  end if;
  return jsonb_build_object(
    'participant', p_participant,
    'care', (select care from public.boogi_member_care
               where participant = p_participant),
    'updatedAt', (select updated_at from public.boogi_member_care
                    where participant = p_participant),
    'photos', coalesce((
      select jsonb_agg(jsonb_build_object(
          'due', to_char(due, 'YYYY-MM-DD"T"HH24:MI:SS'),
          'takenAt', to_char(taken_at, 'YYYY-MM-DD"T"HH24:MI:SS'),
          'bytes', octet_length(photo))
        order by due desc)
      from public.boogi_member_photos where participant = p_participant),
      '[]'::jsonb));
end;
$$;

-- One photo as base64, opened when the admin looks at it.
create function public.boogi_member_photo_admin(
  p_key text,
  p_participant text,
  p_due text
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_due timestamp;
begin
  if not public.boogi_admin_ok(p_key) then
    raise exception 'not allowed';
  end if;
  begin
    v_due := p_due::timestamp;
  exception when others then
    raise exception 'invalid data';
  end;
  return (
    select jsonb_build_object(
      'due', to_char(due, 'YYYY-MM-DD"T"HH24:MI:SS'),
      'takenAt', to_char(taken_at, 'YYYY-MM-DD"T"HH24:MI:SS'),
      'jpeg', encode(photo, 'base64'))
    from public.boogi_member_photos
    where participant = p_participant and due = v_due);
end;
$$;

-- The member list now also carries each senior's latest care summary
-- (today's doses, the phone's alarm settings) and photo count.
create or replace function public.boogi_member_admin(p_key text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  v_week date := v_today - (extract(isodow from v_today)::integer - 1);
begin
  if not public.boogi_admin_ok(p_key) then
    raise exception 'not allowed';
  end if;
  return jsonb_build_object(
    'format', 'boogi-members-v2',
    'createdAt', now(),
    'today', v_today,
    'weekStart', v_week,
    'members', coalesce((
      select jsonb_agg(jsonb_build_object(
        'participant', m.participant, 'name', m.name,
        'familyRelation', m.family_relation, 'familyName', m.family_name,
        'familyPhone', m.family_phone, 'coins', m.coins,
        'weekPoints', case when m.week_start = v_week then m.week_points else 0 end,
        'totalPoints', m.total_points, 'level', m.level, 'title', m.title,
        'rate7', m.rate7, 'appVersion', m.app_version, 'os', m.os,
        'joinedAt', m.joined_at, 'seenAt', m.seen_at,
        'care', (
          select jsonb_build_object(
            'updatedAt', c.updated_at,
            'day', c.care -> 'day',
            'today', c.care -> 'today',
            'setup', c.care -> 'setup',
            'call', c.care -> 'call',
            'photos', (select count(*) from public.boogi_member_photos p
                         where p.participant = m.participant))
          from public.boogi_member_care c where c.participant = m.participant))
        order by m.total_points desc, m.name)
      from public.boogi_members m), '[]'::jsonb)
  );
end;
$$;

revoke execute on function public.boogi_member_owns(text, text),
  public.boogi_admin_ok(text) from public, anon, authenticated;
revoke execute on function public.boogi_member_care_sync(text, text, jsonb),
  public.boogi_member_photo_put(text, text, text, text, text),
  public.boogi_member_care_leave(text, text),
  public.boogi_member_care_admin(text, text),
  public.boogi_member_photo_admin(text, text, text) from public;
grant execute on function public.boogi_member_care_sync(text, text, jsonb),
  public.boogi_member_photo_put(text, text, text, text, text),
  public.boogi_member_care_leave(text, text),
  public.boogi_member_care_admin(text, text),
  public.boogi_member_photo_admin(text, text, text) to anon, authenticated;
