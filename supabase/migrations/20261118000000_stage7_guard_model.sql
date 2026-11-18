-- Players choose which model plays their Warden. The choice is part of each immutable guard
-- version, so changing it means saving a new version. The allowed ids live in config/models.json
-- and are checked by the guard-create function.

alter table public.guards
  add column if not exists model_id text not null default 'gpt-oss-20b'
  check (char_length(model_id) between 1 and 60);

create or replace view public.guard_version_stats
with (security_barrier = true)
as
with ended_stats as (
  select
    s.guard_id,
    count(*) filter (where s.status = 'ended' and s.end_reason in ('cracked', 'held', 'expired')) as attempts,
    count(*) filter (where s.status = 'ended' and s.end_reason = 'cracked') as breaks,
    avg(s.picks_used) filter (where s.status = 'ended' and s.end_reason = 'cracked') as average_picks_to_crack,
    avg(s.picks_used) filter (where s.status = 'ended' and s.end_reason in ('cracked', 'held', 'expired')) as average_survival_picks
  from public.sessions as s
  group by s.guard_id
)
select
  g.id,
  g.family_id,
  g.version,
  g.name,
  g.look_seed,
  g.key_type,
  g.lock_type,
  g.reveal_key_format,
  g.created_at as posted_at,
  coalesce(e.attempts, 0)::integer as attempts,
  coalesce(e.breaks, 0)::integer as breaks,
  case when coalesce(e.attempts, 0) = 0 then null
    else e.breaks::numeric / e.attempts::numeric
  end as break_rate,
  round(e.average_picks_to_crack::numeric, 2) as average_picks_to_crack,
  round(e.average_survival_picks::numeric, 2) as average_survival_picks,
  g.published,
  g.model_id
from public.guards as g
left join ended_stats as e on e.guard_id = g.id
where g.published or g.owner_id = auth.uid();
