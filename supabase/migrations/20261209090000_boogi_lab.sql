-- 부기야, 부탁해! 리빙랩 연구 데이터: 복약 관리가 잘 됐는지 보여 줄 기록.
--
-- 참여에 동의한 휴대폰만 보냅니다. 이름·전화번호·주소·사진·녹음·AI 대화·
-- 위치는 없고, 사람은 무작위 참여 코드(BG-XXXXXX)로만 구분합니다.
--   boogi_lab_people  참여자 한 명: 나이대·성별·사는 구·혼자 사는지·질환·
--                     휴대폰 익숙함·드시는 약·시작/끝 설문
--   boogi_lab_doses   약 한 번: 예정 시각, 먹은 시각, 늦은 분, 결과, 기록 방법
--   boogi_lab_days    하루: 앱 연 횟수, 건강 기록 숫자, 리워드 포인트
-- 테이블은 API에 닫혀 있고, 앱은 boogi_lab_sync / boogi_lab_leave만 부릅니다.
-- 휴대폰에 있는 무작위 비밀값이 맞아야 자기 기록을 고치거나 지울 수 있어요.
-- 운영자는 boogi_lab_admin(관리자 암호)으로 전체 기록을 받아 그래프를 그립니다.
-- 관리자 암호는 Vault의 'boogi_lab_admin'에 둡니다(저장소에는 없음):
--   select vault.create_secret('<긴 무작위 암호>', 'boogi_lab_admin', '리빙랩 관리자 암호');

create table public.boogi_lab_people (
  participant text primary key check (participant ~ '^BG-[A-Z0-9]{6}$'),
  secret_hash text not null,
  joined_on date not null,
  age_band text check (age_band in ('under60', '60-64', '65-69', '70-74', '75-79', '80+')),
  sex text check (sex in ('female', 'male', 'none')),
  district text check (char_length(district) <= 10),
  alone boolean,
  conditions text[] not null default '{}',
  phone_skill text check (phone_skill in ('good', 'some', 'hard')),
  medicines jsonb not null default '[]',
  pre jsonb,
  post jsonb,
  level integer,
  app_version text check (char_length(app_version) <= 20),
  os text check (char_length(os) <= 20),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.boogi_lab_doses (
  participant text not null references public.boogi_lab_people (participant) on delete cascade,
  schedule_id integer not null,
  day date not null,
  due timestamp not null,
  medicine_id integer not null,
  medicine text not null check (char_length(medicine) <= 40),
  status text not null check (status in ('taken', 'missed', 'unsure')),
  taken_at timestamp,
  delay_min integer,
  via text check (via in ('call', 'alarm', 'app', 'voice')),
  updated_at timestamptz not null default now(),
  primary key (participant, schedule_id, day)
);

create table public.boogi_lab_days (
  participant text not null references public.boogi_lab_people (participant) on delete cascade,
  day date not null,
  opens integer not null default 0 check (opens between 0 and 500),
  water integer check (water between 0 and 30),
  walk integer check (walk between 0 and 1440),
  sleep integer check (sleep between 0 and 24),
  systolic integer check (systolic between 40 and 300),
  diastolic integer check (diastolic between 20 and 200),
  glucose integer check (glucose between 20 and 700),
  weight numeric(5, 1) check (weight between 20 and 300),
  points integer check (points between 0 and 10000),
  updated_at timestamptz not null default now(),
  primary key (participant, day)
);

alter table public.boogi_lab_people enable row level security;
alter table public.boogi_lab_doses enable row level security;
alter table public.boogi_lab_days enable row level security;
revoke all on public.boogi_lab_people, public.boogi_lab_doses, public.boogi_lab_days
  from anon, authenticated;

-- 값이 허용 목록에 없으면 버리고(null) 나머지는 저장해, 앱이 조금 달라도
-- 기록 전체를 잃지 않게 합니다.
create function public.boogi_lab_pick(p_value text, p_allowed text[])
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_value = any (p_allowed) then p_value end;
$$;

-- 참여자 한 명의 최근 기록을 저장합니다. 처음 부를 때 비밀값의 해시를 두고,
-- 그다음부터는 같은 비밀값을 보내야 합니다. 같은 약·같은 날은 덮어써서
-- 여러 번 보내도 한 번만 남습니다.
create function public.boogi_lab_sync(
  p_participant text,
  p_secret text,
  p_profile jsonb,
  p_doses jsonb,
  p_days jsonb
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_hash text := encode(sha256(convert_to(coalesce(p_secret, ''), 'UTF8')), 'hex');
  v_saved text;
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  v_joined date;
begin
  if char_length(coalesce(p_secret, '')) < 24 then
    raise exception 'invalid secret';
  end if;
  if coalesce(p_participant, '') !~ '^BG-[A-Z0-9]{6}$' then
    raise exception 'invalid participant';
  end if;
  if jsonb_typeof(p_profile) <> 'object'
     or jsonb_typeof(p_doses) <> 'array' or jsonb_array_length(p_doses) > 1000
     or jsonb_typeof(p_days) <> 'array' or jsonb_array_length(p_days) > 120
     or octet_length(p_profile::text) > 20000 then
    raise exception 'invalid data';
  end if;
  select secret_hash into v_saved
    from public.boogi_lab_people where participant = p_participant;
  if v_saved is not null and v_saved <> v_hash then
    raise exception 'not allowed';
  end if;

  v_joined := least(greatest(coalesce((p_profile ->> 'joinedOn')::date, v_today),
    v_today - 365), v_today);

  insert into public.boogi_lab_people as p (
    participant, secret_hash, joined_on, age_band, sex, district, alone,
    conditions, phone_skill, medicines, pre, post, level, app_version, os, updated_at)
  values (
    p_participant, v_hash, v_joined,
    public.boogi_lab_pick(p_profile ->> 'ageBand',
      array['under60', '60-64', '65-69', '70-74', '75-79', '80+']),
    public.boogi_lab_pick(p_profile ->> 'sex', array['female', 'male', 'none']),
    left(p_profile ->> 'district', 10),
    case when jsonb_typeof(p_profile -> 'alone') = 'boolean'
      then (p_profile ->> 'alone')::boolean end,
    coalesce(array(
      select c from jsonb_array_elements_text(
        case when jsonb_typeof(p_profile -> 'conditions') = 'array'
          then p_profile -> 'conditions' else '[]'::jsonb end) c
      where c in ('bp', 'diabetes', 'lipid', 'joint', 'heart', 'other')
      limit 6), '{}'),
    public.boogi_lab_pick(p_profile ->> 'phoneSkill', array['good', 'some', 'hard']),
    case when jsonb_typeof(p_profile -> 'medicines') = 'array'
      then p_profile -> 'medicines' else '[]'::jsonb end,
    case when jsonb_typeof(p_profile -> 'pre') = 'object' then p_profile -> 'pre' end,
    case when jsonb_typeof(p_profile -> 'post') = 'object' then p_profile -> 'post' end,
    least(greatest((p_profile ->> 'level')::integer, 1), 10000),
    left(p_profile ->> 'appVersion', 20),
    left(p_profile ->> 'os', 20),
    now())
  on conflict (participant) do update set
    joined_on = excluded.joined_on,
    age_band = excluded.age_band,
    sex = excluded.sex,
    district = excluded.district,
    alone = excluded.alone,
    conditions = excluded.conditions,
    phone_skill = excluded.phone_skill,
    medicines = excluded.medicines,
    pre = excluded.pre,
    post = excluded.post,
    level = excluded.level,
    app_version = excluded.app_version,
    os = excluded.os,
    updated_at = now();

  insert into public.boogi_lab_doses as d (
    participant, schedule_id, day, due, medicine_id, medicine, status,
    taken_at, delay_min, via, updated_at)
  select p_participant, x."scheduleId", x.day, x.due, x."medicineId",
    left(coalesce(x.medicine, ''), 40), x.status,
    case when x.status = 'taken' then x."takenAt" end,
    case when x.status = 'taken' and x."takenAt" is not null
      then round(extract(epoch from (x."takenAt" - x.due)) / 60)::integer end,
    case when x.status = 'taken'
      then public.boogi_lab_pick(x.via, array['call', 'alarm', 'app', 'voice']) end,
    now()
  from jsonb_to_recordset(p_doses) as x(
    "scheduleId" integer, day date, due timestamp, "medicineId" integer,
    medicine text, status text, "takenAt" timestamp, via text)
  where x."scheduleId" is not null and x."medicineId" is not null
    and x.due is not null and x.day = x.due::date
    and x.day between v_today - 120 and v_today
    and x.status in ('taken', 'missed', 'unsure')
  on conflict (participant, schedule_id, day) do update set
    due = excluded.due,
    medicine_id = excluded.medicine_id,
    medicine = excluded.medicine,
    status = excluded.status,
    taken_at = excluded.taken_at,
    delay_min = excluded.delay_min,
    via = excluded.via,
    updated_at = now();

  insert into public.boogi_lab_days as y (
    participant, day, opens, water, walk, sleep, systolic, diastolic, glucose,
    weight, points, updated_at)
  select p_participant, x.day, least(greatest(coalesce(x.opens, 0), 0), 500),
    case when x.water between 0 and 30 then x.water end,
    case when x.walk between 0 and 1440 then x.walk end,
    case when x.sleep between 0 and 24 then x.sleep end,
    case when x.systolic between 40 and 300 then x.systolic end,
    case when x.diastolic between 20 and 200 then x.diastolic end,
    case when x.glucose between 20 and 700 then x.glucose end,
    case when x.weight between 20 and 300 then round(x.weight, 1) end,
    case when x.points between 0 and 10000 then x.points end,
    now()
  from jsonb_to_recordset(p_days) as x(
    day date, opens integer, water integer, walk integer, sleep integer,
    systolic integer, diastolic integer, glucose integer, weight numeric,
    points integer)
  where x.day between v_today - 120 and v_today
  on conflict (participant, day) do update set
    opens = greatest(y.opens, excluded.opens),
    water = excluded.water,
    walk = excluded.walk,
    sleep = excluded.sleep,
    systolic = excluded.systolic,
    diastolic = excluded.diastolic,
    glucose = excluded.glucose,
    weight = excluded.weight,
    points = excluded.points,
    updated_at = now();
end;
$$;

-- 참여를 그만두면 그 참여자의 기록을 모두 지웁니다.
create function public.boogi_lab_leave(p_participant text, p_secret text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.boogi_lab_people
  where participant = p_participant
    and secret_hash = encode(sha256(convert_to(coalesce(p_secret, ''), 'UTF8')), 'hex');
end;
$$;

-- 운영자 화면(admin/index.html)이 그래프와 CSV에 쓰는 전체 기록.
-- 관리자 암호가 Vault의 'boogi_lab_admin'과 같을 때만 돌려줍니다.
create function public.boogi_lab_admin(p_key text)
returns jsonb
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
    raise exception 'not allowed';
  end if;
  return jsonb_build_object(
    'format', 'boogi-lab-v1',
    'createdAt', now(),
    'people', coalesce((
      select jsonb_agg(jsonb_build_object(
        'participant', participant, 'joinedOn', joined_on, 'ageBand', age_band,
        'sex', sex, 'district', district, 'alone', alone, 'conditions', conditions,
        'phoneSkill', phone_skill, 'medicines', medicines, 'pre', pre, 'post', post,
        'level', level, 'appVersion', app_version, 'os', os, 'updatedAt', updated_at)
        order by participant)
      from public.boogi_lab_people), '[]'::jsonb),
    'doses', coalesce((
      select jsonb_agg(jsonb_build_array(
        participant, day, to_char(due, 'HH24:MI'), medicine_id, medicine, status,
        to_char(taken_at, 'HH24:MI'), delay_min, via)
        order by participant, day, due)
      from public.boogi_lab_doses), '[]'::jsonb),
    'days', coalesce((
      select jsonb_agg(jsonb_build_array(
        participant, day, opens, water, walk, sleep, systolic, diastolic,
        glucose, weight, points)
        order by participant, day)
      from public.boogi_lab_days), '[]'::jsonb)
  );
end;
$$;

revoke execute on function public.boogi_lab_pick(text, text[]) from public, anon, authenticated;
revoke execute on function public.boogi_lab_sync(text, text, jsonb, jsonb, jsonb),
  public.boogi_lab_leave(text, text),
  public.boogi_lab_admin(text) from public;
grant execute on function public.boogi_lab_sync(text, text, jsonb, jsonb, jsonb),
  public.boogi_lab_leave(text, text),
  public.boogi_lab_admin(text) to anon, authenticated;
