-- 약을 등록할 때 찍은 약봉투(처방전) 사진 (앱 0.3.7부터, 약 챙김 기록에
-- 동의한 분만). 관리자가 어떤 약을 어떻게 드시는지 봉투 글씨 그대로 볼 수
-- 있게요. 휴대폰이 긴 쪽 1600픽셀 JPEG로 줄여 보내고, 한 분에 최근 10장만,
-- 180일까지 둡니다. 전체가 150MB를 넘으면 더 받지 않아요(무료 DB 500MB).
-- 회원 줄을 지우거나 "약 챙김 기록은 그만 보내기"를 누르면 함께 지워져요.

create table public.boogi_member_envelopes (
  participant text not null
    references public.boogi_members (participant) on delete cascade,
  -- When it was photographed, in Korean local time.
  taken_at timestamp not null,
  -- The medicine names read from it and registered.
  names jsonb not null default '[]'::jsonb check (jsonb_typeof(names) = 'array'),
  photo bytea not null check (octet_length(photo) between 200 and 900000),
  created_at timestamptz not null default now(),
  primary key (participant, taken_at)
);

alter table public.boogi_member_envelopes enable row level security;
revoke all on table public.boogi_member_envelopes from anon, authenticated;

create function public.boogi_member_envelope_put(
  p_participant text,
  p_secret text,
  p_taken text,
  p_names jsonb,
  p_photo text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_now timestamp := now() at time zone 'Asia/Seoul';
  v_taken timestamp;
  v_photo bytea;
  v_names jsonb;
begin
  if not public.boogi_member_owns(p_participant, p_secret) then
    raise exception 'not allowed';
  end if;
  begin
    v_taken := p_taken::timestamp;
    v_photo := decode(coalesce(p_photo, ''), 'base64');
  exception when others then
    raise exception 'invalid data';
  end;
  if v_taken < v_now - interval '180 days' or v_taken > v_now + interval '1 day'
     or octet_length(v_photo) not between 200 and 900000
     or substring(v_photo from 1 for 3) <> '\xffd8ff'::bytea
     or jsonb_typeof(p_names) is distinct from 'array'
     or jsonb_array_length(p_names) > 30
     or octet_length(p_names::text) > 3000 then
    raise exception 'invalid data';
  end if;
  select coalesce(jsonb_agg(left(value, 40)), '[]'::jsonb) into v_names
    from jsonb_array_elements_text(p_names);

  delete from public.boogi_member_envelopes
    where taken_at < v_now - interval '180 days';
  if not exists (select 1 from public.boogi_member_envelopes
                   where participant = p_participant and taken_at = v_taken)
     and (select coalesce(sum(octet_length(photo)), 0)
            from public.boogi_member_envelopes) > 150000000 then
    raise exception 'full';
  end if;

  insert into public.boogi_member_envelopes as e (participant, taken_at, names, photo)
  values (p_participant, v_taken, v_names, v_photo)
  on conflict (participant, taken_at) do update
    set names = excluded.names, photo = excluded.photo, created_at = now();

  -- The latest ten per person.
  delete from public.boogi_member_envelopes
    where participant = p_participant
      and taken_at not in (
        select taken_at from public.boogi_member_envelopes
          where participant = p_participant
          order by taken_at desc limit 10);
end;
$$;

create or replace function public.boogi_member_care_leave(p_participant text, p_secret text)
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
  delete from public.boogi_member_envelopes where participant = p_participant;
end;
$$;

create or replace function public.boogi_member_care_admin(p_key text, p_participant text)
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
      '[]'::jsonb),
    'envelopes', coalesce((
      select jsonb_agg(jsonb_build_object(
          'takenAt', to_char(taken_at, 'YYYY-MM-DD"T"HH24:MI:SS'),
          'names', names,
          'bytes', octet_length(photo))
        order by taken_at desc)
      from public.boogi_member_envelopes where participant = p_participant),
      '[]'::jsonb));
end;
$$;

create function public.boogi_member_envelope_admin(
  p_key text,
  p_participant text,
  p_taken text
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_taken timestamp;
begin
  if not public.boogi_admin_ok(p_key) then
    raise exception 'not allowed';
  end if;
  begin
    v_taken := p_taken::timestamp;
  exception when others then
    raise exception 'invalid data';
  end;
  return (
    select jsonb_build_object(
      'takenAt', to_char(taken_at, 'YYYY-MM-DD"T"HH24:MI:SS'),
      'names', names,
      -- encode() breaks base64 into lines; the page wants it whole.
      'jpeg', translate(encode(photo, 'base64'), E'\n', ''))
    from public.boogi_member_envelopes
    where participant = p_participant and taken_at = v_taken);
end;
$$;

-- The dose photo, also without line breaks.
create or replace function public.boogi_member_photo_admin(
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
      'jpeg', translate(encode(photo, 'base64'), E'\n', ''))
    from public.boogi_member_photos
    where participant = p_participant and due = v_due);
end;
$$;

revoke execute on function public.boogi_member_envelope_put(text, text, text, jsonb, text),
  public.boogi_member_envelope_admin(text, text, text) from public;
grant execute on function public.boogi_member_envelope_put(text, text, text, jsonb, text),
  public.boogi_member_envelope_admin(text, text, text) to anon, authenticated;
