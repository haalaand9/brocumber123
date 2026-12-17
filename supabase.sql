-- Run this entire file in Supabase SQL Editor.
-- It creates the visitor analytics table and a safe public function.

-- Replace older versions, including functions with different return types.
drop function if exists public.register_brocumber_visit(text, text);
drop function if exists public.update_brocumber_high_score(text, bigint);
drop function if exists public.list_brocumber_visitors();

create table if not exists public.visitors (
  id uuid primary key default gen_random_uuid(),
  visitor_id text unique,
  display_name text,
  visit_count bigint not null default 1,
  high_score bigint not null default 0,
  first_seen_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now()
);

create unique index if not exists visitors_visitor_id_idx
  on public.visitors (visitor_id);

alter table public.visitors enable row level security;

create or replace function public.register_brocumber_visit(
  p_visitor_id text,
  p_display_name text default null
)
returns table(result_visitor_id text, result_display_name text, result_visit_count bigint)
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_visitor_id is null or length(trim(p_visitor_id)) = 0 then
    raise exception 'visitor_id is required';
  end if;

  if length(p_visitor_id) > 100 then
    raise exception 'visitor_id is too long';
  end if;

  insert into public.visitors as v (visitor_id, display_name)
  values (p_visitor_id, nullif(trim(p_display_name), ''))
  on conflict (visitor_id) do update
  set
    display_name = coalesce(nullif(trim(p_display_name), ''), v.display_name),
    visit_count = v.visit_count + 1,
    last_seen_at = now();

  return query
  select public.visitors.visitor_id,
         public.visitors.display_name,
         public.visitors.visit_count
  from public.visitors
  where public.visitors.visitor_id = p_visitor_id;
end;
$$;

revoke all on function public.register_brocumber_visit(text, text) from public;
grant execute on function public.register_brocumber_visit(text, text) to anon, authenticated;

create or replace function public.update_brocumber_high_score(
  p_visitor_id text,
  p_score bigint
)
returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  result_score bigint;
begin
  if p_visitor_id is null or length(trim(p_visitor_id)) = 0 then
    raise exception 'visitor_id is required';
  end if;

  if p_score is null or p_score < 0 then
    raise exception 'score must be a non-negative number';
  end if;

  update public.visitors
  set high_score = greatest(public.visitors.high_score, p_score),
      last_seen_at = now()
  where visitor_id = p_visitor_id
  returning public.visitors.high_score into result_score;

  return coalesce(result_score, 0);
end;
$$;

revoke all on function public.update_brocumber_high_score(text, bigint) from public;
grant execute on function public.update_brocumber_high_score(text, bigint) to anon, authenticated;

create or replace function public.list_brocumber_visitors()
returns table(display_name text, visit_count bigint, high_score bigint, last_seen_at timestamptz)
language sql
security definer
set search_path = public
stable
as $$
  select v.display_name,
         v.visit_count,
         v.high_score,
         v.last_seen_at
  from public.visitors v
  where v.display_name is not null
    and length(trim(v.display_name)) > 0
  order by v.high_score desc, v.visit_count desc, v.last_seen_at desc
  limit 100;
$$;

revoke all on function public.list_brocumber_visitors() from public;
grant execute on function public.list_brocumber_visitors() to anon, authenticated;

alter table public.visitors
  add column if not exists high_score bigint;

alter table public.visitors
  alter column high_score set default 0;

update public.visitors
set high_score = 0
where high_score is null;

alter table public.visitors
  alter column high_score set not null;
