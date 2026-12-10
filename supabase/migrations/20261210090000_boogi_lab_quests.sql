-- 리빙랩 기록에 더하는 것 (2026-12-10 피드백):
--   boogi_lab_doses.proof      약 사진으로 인증하고 먹었는지 (사진 자체는 보내지 않음)
--   boogi_lab_doses.med_group  약 종류(혈압약·당뇨약 …): 종류별 복약률을 보려고
--   boogi_lab_days.outing      그날 바깥 나들이를 다녀왔는지 (위치는 보내지 않음)
-- boogi_lab_admin은 doses 줄 끝에 proof, med_group을, days 줄 끝에 outing을
-- 덧붙여 돌려줍니다(format 'boogi-lab-v2').

alter table public.boogi_lab_doses
  add column proof boolean not null default false,
  add column med_group text check (med_group in ('diabetes', 'pressure', 'lipid',
    'heart', 'brain', 'mind', 'thyroid', 'bone', 'urine', 'stomach', 'cold',
    'allergy', 'antibiotic', 'pain', 'supplement', 'other'));

alter table public.boogi_lab_days
  add column outing boolean;

create or replace function public.boogi_lab_sync(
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
    taken_at, delay_min, via, proof, med_group, updated_at)
  select p_participant, x."scheduleId", x.day, x.due, x."medicineId",
    left(coalesce(x.medicine, ''), 40), x.status,
    case when x.status = 'taken' then x."takenAt" end,
    case when x.status = 'taken' and x."takenAt" is not null
      then round(extract(epoch from (x."takenAt" - x.due)) / 60)::integer end,
    case when x.status = 'taken'
      then public.boogi_lab_pick(x.via, array['call', 'alarm', 'app', 'voice']) end,
    x.status = 'taken' and coalesce(x.proof, false),
    public.boogi_lab_pick(x."group", array['diabetes', 'pressure', 'lipid', 'heart', 'brain', 'mind', 'thyroid', 'bone', 'urine', 'stomach', 'cold', 'allergy', 'antibiotic', 'pain', 'supplement', 'other']),
    now()
  from jsonb_to_recordset(p_doses) as x(
    "scheduleId" integer, day date, due timestamp, "medicineId" integer,
    medicine text, status text, "takenAt" timestamp, via text, proof boolean,
    "group" text)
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
    proof = excluded.proof,
    med_group = excluded.med_group,
    updated_at = now();

  insert into public.boogi_lab_days as y (
    participant, day, opens, water, walk, sleep, systolic, diastolic, glucose,
    weight, points, outing, updated_at)
  select p_participant, x.day, least(greatest(coalesce(x.opens, 0), 0), 500),
    case when x.water between 0 and 30 then x.water end,
    case when x.walk between 0 and 1440 then x.walk end,
    case when x.sleep between 0 and 24 then x.sleep end,
    case when x.systolic between 40 and 300 then x.systolic end,
    case when x.diastolic between 20 and 200 then x.diastolic end,
    case when x.glucose between 20 and 700 then x.glucose end,
    case when x.weight between 20 and 300 then round(x.weight, 1) end,
    case when x.points between 0 and 10000 then x.points end,
    x.outing,
    now()
  from jsonb_to_recordset(p_days) as x(
    day date, opens integer, water integer, walk integer, sleep integer,
    systolic integer, diastolic integer, glucose integer, weight numeric,
    points integer, outing boolean)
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
    outing = excluded.outing,
    updated_at = now();
end;
$$;

create or replace function public.boogi_lab_admin(p_key text)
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
    'format', 'boogi-lab-v2',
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
        to_char(taken_at, 'HH24:MI'), delay_min, via, proof, med_group)
        order by participant, day, due)
      from public.boogi_lab_doses), '[]'::jsonb),
    'days', coalesce((
      select jsonb_agg(jsonb_build_array(
        participant, day, opens, water, walk, sleep, systolic, diastolic,
        glucose, weight, points, outing)
        order by participant, day)
      from public.boogi_lab_days), '[]'::jsonb)
  );
end;
$$;

