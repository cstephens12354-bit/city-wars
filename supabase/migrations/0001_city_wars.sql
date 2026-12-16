-- City Wars Supabase schema (Free-plan compatible starter backend)
-- Apply this file once in Supabase SQL Editor. Never expose a service_role key in the game.

create extension if not exists pgcrypto;

create table if not exists public.city_players (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null unique,
  war_bucks bigint not null default 500 check (war_bucks >= 0),
  heat integer not null default 0 check (heat between 0 and 100),
  last_income_at timestamptz not null default now(),
  last_heat_decay_at timestamptz not null default now(),
  last_attack_at timestamptz,
  last_police_at timestamptz,
  starter_x integer,
  starter_y integer,
  created_at timestamptz not null default now()
);

create table if not exists public.city_tiles (
  x integer not null check (x between 0 and 49),
  y integer not null check (y between 0 and 49),
  terrain text not null,
  owner_id uuid references public.city_players(id) on delete set null,
  primary key (x, y)
);

create table if not exists public.city_businesses (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.city_players(id) on delete cascade,
  x integer not null,
  y integer not null,
  business_type text not null check (business_type in ('hot_dog', 'coffee', 'shop', 'cafe', 'diner', 'supermarket', 'hotel', 'warehouse')),
  level integer not null default 1 check (level between 1 and 10),
  security integer not null default 0 check (security between 0 and 2),
  insured boolean not null default false,
  reputation integer not null default 100 check (reputation between 0 and 100),
  closed_until timestamptz,
  last_attacked_at timestamptz,
  effect_type text,
  effect_until timestamptz,
  created_at timestamptz not null default now(),
  foreign key (x, y) references public.city_tiles(x, y),
  unique (x, y)
);

create table if not exists public.city_transactions (
  id bigint generated always as identity primary key,
  player_id uuid not null references public.city_players(id) on delete cascade,
  amount bigint not null,
  reason text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.city_events (
  id bigint generated always as identity primary key,
  actor_id uuid references public.city_players(id) on delete set null,
  event_type text not null,
  message text not null,
  created_at timestamptz not null default now()
);

create index if not exists city_businesses_owner_idx on public.city_businesses(owner_id);
create index if not exists city_events_created_idx on public.city_events(created_at desc);
create index if not exists city_transactions_player_created_idx on public.city_transactions(player_id, created_at desc);

-- Keep map generation deterministic and identical to the client.
create or replace function public.city_terrain_base(p_x integer, p_y integer)
returns text
language plpgsql
immutable
as $$
declare
  river_x integer;
begin
  if abs(p_x - 10) <= 2 and abs(p_y - 35) <= 2
     and abs(p_x - 10) + abs(p_y - 35) <= 4 then
    return 'water';
  end if;

  river_x := 39 + round(sin(p_y::double precision * 0.22) * 2.0)::integer;
  if p_x = river_x then
    if p_y in (8, 18, 28, 38) then return 'bridge'; end if;
    return 'water';
  end if;

  if p_x in (5, 15, 25, 35, 45) or p_y in (8, 18, 28, 38) then
    return 'road';
  end if;

  if p_x between 27 and 34 and p_y between 30 and 36 then
    if p_x in (30, 31) or p_y = 33 then return 'path'; end if;
    return 'park';
  end if;

  if ((p_x * 13 + p_y * 17) % 31 = 0) or ((p_x * 7 + p_y * 19) % 43 = 0) then
    return 'tree';
  end if;

  return 'grass';
end;
$$;

create or replace function public.city_terrain_kind(p_x integer, p_y integer)
returns text
language plpgsql
immutable
as $$
begin
  if public.city_terrain_base(p_x, p_y) <> 'grass' then
    return public.city_terrain_base(p_x, p_y);
  end if;

  if public.city_terrain_base(p_x + 1, p_y) = 'water'
     or public.city_terrain_base(p_x - 1, p_y) = 'water'
     or public.city_terrain_base(p_x, p_y + 1) = 'water'
     or public.city_terrain_base(p_x, p_y - 1) = 'water' then
    return 'shore';
  end if;

  return 'grass';
end;
$$;

insert into public.city_tiles(x, y, terrain)
select x, y, public.city_terrain_kind(x, y)
from generate_series(0, 49) as x
cross join generate_series(0, 49) as y
on conflict (x, y) do nothing;

create or replace function public.city_base_income(p_type text)
returns integer
language sql
immutable
as $$
  select case p_type
    when 'hot_dog' then 2
    when 'coffee' then 4
    when 'shop' then 6
    when 'cafe' then 9
    when 'diner' then 13
    when 'supermarket' then 24
    when 'hotel' then 38
    when 'warehouse' then 20
    else 0
  end;
$$;

create or replace function public.city_business_income(p_business public.city_businesses)
returns integer
language plpgsql
stable
as $$
declare
  v_income numeric;
begin
  if p_business.closed_until is not null and p_business.closed_until > now() then
    return 0;
  end if;

  v_income := public.city_base_income(p_business.business_type)
    * (1 + (greatest(1, p_business.level) - 1) * 0.25);

  if p_business.x <= 15 and p_business.y <= 18 then
    v_income := v_income * 1.25;
  elsif p_business.x >= 36 then
    v_income := v_income * 1.20;
  elsif p_business.x >= 25 and p_business.y >= 20 then
    v_income := v_income * 1.12;
  end if;

  if exists (
    select 1 from public.city_tiles t
    where t.terrain in ('park', 'shore')
      and (
        (t.x = p_business.x + 1 and t.y = p_business.y)
        or (t.x = p_business.x - 1 and t.y = p_business.y)
        or (t.x = p_business.x and t.y = p_business.y + 1)
        or (t.x = p_business.x and t.y = p_business.y - 1)
      )
  ) then
    v_income := v_income * 1.05;
  end if;

  if p_business.effect_until is not null and p_business.effect_until > now()
     and p_business.effect_type in ('price', 'supply') then
    v_income := v_income * 0.75;
  end if;

  v_income := v_income * (0.5 + (p_business.reputation / 200.0));
  return greatest(0, ceil(v_income)::integer);
end;
$$;

-- Automatically create a player and reserve a free roadside starter plot on sign-up.
create or replace function public.handle_new_city_player()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_username text;
  v_x integer;
  v_y integer;
begin
  v_username := lower(regexp_replace(
    coalesce(
      nullif(trim(new.raw_user_meta_data ->> 'username'), ''),
      'Player-' || substr(replace(new.id::text, '-', ''), 1, 6)
    ),
    '[^a-zA-Z0-9_-]', '', 'g'
  ));
  if length(v_username) < 3 then
    v_username := 'player-' || substr(replace(new.id::text, '-', ''), 1, 6);
  end if;
  if exists (select 1 from public.city_players p where p.username = v_username) then
    v_username := left(v_username, 18) || '-' || substr(replace(new.id::text, '-', ''), 1, 6);
  end if;

  insert into public.city_players(id, username)
  values (new.id, v_username)
  on conflict (id) do nothing;

  select t.x, t.y into v_x, v_y
  from public.city_tiles t
  where t.terrain = 'grass'
    and t.owner_id is null
    and exists (
      select 1 from public.city_tiles n
      where n.terrain in ('road', 'bridge')
        and (
          (n.x = t.x + 1 and n.y = t.y)
          or (n.x = t.x - 1 and n.y = t.y)
          or (n.x = t.x and n.y = t.y + 1)
          or (n.x = t.x and n.y = t.y - 1)
        )
    )
  order by abs(t.x - 24) + abs(t.y - 24), t.y, t.x
  for update skip locked
  limit 1;

  if v_x is not null then
    update public.city_tiles set owner_id = new.id where x = v_x and y = v_y;
    update public.city_players set starter_x = v_x, starter_y = v_y where id = new.id;
  end if;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created_city_player on auth.users;
create trigger on_auth_user_created_city_player
after insert on auth.users
for each row execute procedure public.handle_new_city_player();

-- Accrue up to eight hours of earnings using server time; never trust the mobile clock.
create or replace function public.city_state()
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_player public.city_players;
  v_minutes integer;
  v_income bigint;
  v_earned bigint;
  v_heat_minutes integer;
  v_target public.city_businesses;
  v_risk integer;
  v_fine integer;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;

  select * into v_player from public.city_players where id = v_uid for update;
  if not found then raise exception 'Player profile not found'; end if;

  update public.city_businesses
  set reputation = 100, effect_type = null, effect_until = null
  where effect_type = 'vandal' and effect_until is not null and effect_until <= now();

  update public.city_businesses
  set effect_type = null, effect_until = null
  where effect_type in ('price', 'supply') and effect_until is not null and effect_until <= now();

  v_minutes := least(480, greatest(0, floor(extract(epoch from (now() - v_player.last_income_at)) / 60)::integer));
  select coalesce(sum(public.city_business_income(b)), 0)::bigint
    into v_income
  from public.city_businesses b where b.owner_id = v_uid;

  v_earned := v_income * v_minutes;
  v_heat_minutes := greatest(0, floor(extract(epoch from (now() - v_player.last_heat_decay_at)) / 60)::integer);

  update public.city_players
  set war_bucks = war_bucks + v_earned,
      last_income_at = case
        when extract(epoch from (now() - v_player.last_income_at)) >= 28800 then now()
        else v_player.last_income_at + make_interval(mins => v_minutes)
      end,
      heat = greatest(0, heat - (v_heat_minutes * 2)),
      last_heat_decay_at = last_heat_decay_at + make_interval(mins => v_heat_minutes)
  where id = v_uid
  returning * into v_player;

  if v_earned > 0 then
    insert into public.city_transactions(player_id, amount, reason)
    values (v_uid, v_earned, 'Business earnings');
  end if;

  -- Heat creates a periodic police risk, but upgraded security and insurance soften it.
  if v_player.heat >= 70
     and (v_player.last_police_at is null or v_player.last_police_at <= now() - interval '10 minutes') then
    select * into v_target
    from public.city_businesses
    where owner_id = v_uid
    order by random()
    limit 1
    for update;

    update public.city_players set last_police_at = now() where id = v_uid;

    if found and random() * 100 < greatest(5, v_player.heat - 50 - (v_target.security * 22)) then
      if v_target.security >= 2 then
        insert into public.city_events(actor_id, event_type, message)
        values (null, 'police', 'A police inspection was deterred by upgraded business security');
      else
        if v_target.insured then
          v_fine := 40;
          update public.city_businesses
          set insured = false, closed_until = now() + interval '1 minute'
          where id = v_target.id;
          insert into public.city_events(actor_id, event_type, message)
          values (null, 'police', 'Police disrupted an insured business; insurance reduced the loss');
        else
          v_fine := 120;
          update public.city_businesses
          set closed_until = now() + interval '3 minutes'
          where id = v_target.id;
          insert into public.city_events(actor_id, event_type, message)
          values (null, 'police', 'Police raided a business following repeated sabotage activity');
        end if;

        v_fine := least(v_player.war_bucks, v_fine);
        update public.city_players
        set war_bucks = war_bucks - v_fine
        where id = v_uid
        returning * into v_player;

        if v_fine > 0 then
          insert into public.city_transactions(player_id, amount, reason)
          values (v_uid, -v_fine, 'Police fine');
        end if;
      end if;
    end if;

    select * into v_player from public.city_players where id = v_uid;
  end if;

  return jsonb_build_object(
    'player', to_jsonb(v_player),
    'my_tiles', coalesce((
      select jsonb_agg(jsonb_build_object('x', t.x, 'y', t.y) order by t.y, t.x)
      from public.city_tiles t where t.owner_id = v_uid
    ), '[]'::jsonb),
    'other_tiles', coalesce((
      select jsonb_agg(jsonb_build_object('x', t.x, 'y', t.y, 'owner', p.username) order by t.y, t.x)
      from public.city_tiles t
      join public.city_players p on p.id = t.owner_id
      where t.owner_id <> v_uid
    ), '[]'::jsonb),
    'my_businesses', coalesce((
      select jsonb_agg(to_jsonb(b) order by b.y, b.x)
      from public.city_businesses b where b.owner_id = v_uid
    ), '[]'::jsonb),
    'other_businesses', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', b.id, 'x', b.x, 'y', b.y, 'type', b.business_type,
        'level', b.level, 'security', b.security, 'owner', p.username,
        'closed_until', b.closed_until, 'last_attacked_at', b.last_attacked_at,
        'effect_type', b.effect_type, 'effect_until', b.effect_until,
        'reputation', b.reputation
      ) order by b.y, b.x)
      from public.city_businesses b
      join public.city_players p on p.id = b.owner_id
      where b.owner_id <> v_uid
    ), '[]'::jsonb),
    'events', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', e.id, 'event_type', e.event_type, 'message', e.message,
        'actor', coalesce(p.username, 'City'), 'created_at', e.created_at
      ) order by e.created_at desc)
      from (
        select * from public.city_events
        order by created_at desc
        limit 30
      ) e
      left join public.city_players p on p.id = e.actor_id
    ), '[]'::jsonb)
  );
end;
$$;

create or replace function public.buy_city_plot(p_x integer, p_y integer)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_tile public.city_tiles;
  v_player public.city_players;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  select * into v_player from public.city_players where id = v_uid for update;
  select * into v_tile from public.city_tiles where x = p_x and y = p_y for update;
  if not found then raise exception 'Tile not found'; end if;
  if v_tile.terrain <> 'grass' then raise exception 'This tile cannot be developed'; end if;
  if v_tile.owner_id is not null then raise exception 'This tile is already owned'; end if;
  if not exists (
    select 1 from public.city_tiles n
    where ((n.x = p_x + 1 and n.y = p_y)
        or (n.x = p_x - 1 and n.y = p_y)
        or (n.x = p_x and n.y = p_y + 1)
        or (n.x = p_x and n.y = p_y - 1))
      and n.terrain in ('road', 'bridge')
  ) then raise exception 'Choose a plot beside a road'; end if;
  if v_player.war_bucks < 50 then raise exception 'Not enough War Bucks'; end if;

  update public.city_players set war_bucks = war_bucks - 50 where id = v_uid;
  update public.city_tiles set owner_id = v_uid where x = p_x and y = p_y;
  insert into public.city_transactions(player_id, amount, reason) values (v_uid, -50, 'Land purchase');
  insert into public.city_events(actor_id, event_type, message)
  values (v_uid, 'land', 'Purchased a plot at tile ' || (p_x + 1) || ', ' || (p_y + 1));
  return jsonb_build_object('success', true, 'x', p_x, 'y', p_y, 'cost', 50);
end;
$$;

create or replace function public.build_city_business(p_x integer, p_y integer, p_type text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_player public.city_players;
  v_tile public.city_tiles;
  v_land_cost integer := 0;
  v_cost integer;
  v_business public.city_businesses;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  v_cost := case p_type
    when 'hot_dog' then 150
    when 'coffee' then 250
    when 'shop' then 400
    when 'cafe' then 700
    when 'diner' then 1000
    when 'supermarket' then 2000
    when 'hotel' then 3800
    when 'warehouse' then 1800
    else null
  end;
  if v_cost is null then raise exception 'Unknown business type'; end if;

  select * into v_player from public.city_players where id = v_uid for update;
  select * into v_tile from public.city_tiles where x = p_x and y = p_y for update;
  if not found then raise exception 'Tile not found'; end if;
  if v_tile.terrain <> 'grass' then raise exception 'Businesses need a clear grass plot'; end if;
  if v_tile.owner_id is not null and v_tile.owner_id <> v_uid then raise exception 'This plot belongs to another player'; end if;
  if exists (select 1 from public.city_businesses where x = p_x and y = p_y) then raise exception 'This plot is occupied'; end if;
  if not exists (
    select 1 from public.city_tiles n
    where ((n.x = p_x + 1 and n.y = p_y)
        or (n.x = p_x - 1 and n.y = p_y)
        or (n.x = p_x and n.y = p_y + 1)
        or (n.x = p_x and n.y = p_y - 1))
      and n.terrain in ('road', 'bridge')
  ) then raise exception 'Businesses need road access'; end if;

  if v_tile.owner_id is null then v_land_cost := 50; end if;
  if v_player.war_bucks < v_cost + v_land_cost then raise exception 'Not enough War Bucks'; end if;

  update public.city_players set war_bucks = war_bucks - (v_cost + v_land_cost) where id = v_uid;
  update public.city_tiles set owner_id = v_uid where x = p_x and y = p_y;
  insert into public.city_businesses(owner_id, x, y, business_type)
  values (v_uid, p_x, p_y, p_type) returning * into v_business;
  insert into public.city_transactions(player_id, amount, reason)
  values (v_uid, -(v_cost + v_land_cost), 'Built ' || p_type);
  insert into public.city_events(actor_id, event_type, message)
  values (v_uid, 'business', 'Opened a ' || replace(p_type, '_', ' ') || ' business');

  return jsonb_build_object('success', true, 'business', to_jsonb(v_business), 'cost', v_cost + v_land_cost);
end;
$$;

create or replace function public.upgrade_city_business(p_business_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_business public.city_businesses;
  v_cost integer;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  select * into v_business from public.city_businesses
    where id = p_business_id and owner_id = v_uid for update;
  if not found then raise exception 'Business not found'; end if;
  if v_business.level >= 10 then raise exception 'Business is already at maximum level'; end if;
  v_cost := public.city_base_income(v_business.business_type) * 75 * v_business.level;
  update public.city_players set war_bucks = war_bucks - v_cost
    where id = v_uid and war_bucks >= v_cost;
  if not found then raise exception 'Not enough War Bucks'; end if;
  update public.city_businesses set level = level + 1 where id = p_business_id returning * into v_business;
  insert into public.city_transactions(player_id, amount, reason)
  values (v_uid, -v_cost, 'Business upgrade');
  insert into public.city_events(actor_id, event_type, message)
  values (v_uid, 'upgrade', 'Upgraded a business to level ' || v_business.level);
  return jsonb_build_object('success', true, 'business', to_jsonb(v_business), 'cost', v_cost);
end;
$$;

create or replace function public.set_city_security(p_business_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_business public.city_businesses;
  v_cost integer;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  select * into v_business from public.city_businesses where id = p_business_id and owner_id = v_uid for update;
  if not found then raise exception 'Business not found'; end if;
  if v_business.security >= 2 then raise exception 'Security is already at maximum'; end if;
  v_cost := 300 * (v_business.security + 1);
  update public.city_players set war_bucks = war_bucks - v_cost
    where id = v_uid and war_bucks >= v_cost;
  if not found then raise exception 'Not enough War Bucks'; end if;
  update public.city_businesses set security = security + 1 where id = p_business_id returning * into v_business;
  insert into public.city_transactions(player_id, amount, reason) values (v_uid, -v_cost, 'Business security');
  insert into public.city_events(actor_id, event_type, message)
  values (v_uid, 'defence', 'Improved security at a business');
  return jsonb_build_object('success', true, 'business', to_jsonb(v_business), 'cost', v_cost);
end;
$$;

create or replace function public.insure_city_business(p_business_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_business public.city_businesses;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  select * into v_business from public.city_businesses where id = p_business_id and owner_id = v_uid for update;
  if not found then raise exception 'Business not found'; end if;
  if v_business.insured then raise exception 'Business is already insured'; end if;
  update public.city_players set war_bucks = war_bucks - 350 where id = v_uid and war_bucks >= 350;
  if not found then raise exception 'Not enough War Bucks'; end if;
  update public.city_businesses set insured = true where id = p_business_id returning * into v_business;
  insert into public.city_transactions(player_id, amount, reason) values (v_uid, -350, 'Business insurance');
  insert into public.city_events(actor_id, event_type, message)
  values (v_uid, 'defence', 'Insured a business');
  return jsonb_build_object('success', true, 'business', to_jsonb(v_business), 'cost', 350);
end;
$$;

create or replace function public.attack_city_business(p_business_id uuid, p_attack_type text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_player public.city_players;
  v_target public.city_businesses;
  v_target_created_at timestamptz;
  v_cost integer;
  v_heat integer;
  v_duration integer;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  select * into v_player from public.city_players where id = v_uid for update;
  select * into v_target from public.city_businesses where id = p_business_id for update;
  if not found then raise exception 'Target business not found'; end if;
  if v_target.owner_id = v_uid then raise exception 'You cannot attack your own business'; end if;

  select created_at into v_target_created_at
  from public.city_players where id = v_target.owner_id;
  if v_target_created_at > now() - interval '24 hours' then
    raise exception 'This player has 24-hour new-player protection';
  end if;
  if v_target.last_attacked_at is not null
     and v_target.last_attacked_at > now() - interval '10 minutes' then
    raise exception 'This business is protected from further attacks for a short time';
  end if;

  v_cost := case p_attack_type when 'fire' then 250 when 'vandal' then 150 when 'price' then 200 when 'supply' then 180 else null end;
  v_heat := case p_attack_type when 'fire' then 22 when 'vandal' then 10 when 'price' then 8 when 'supply' then 12 else null end;
  v_duration := case p_attack_type when 'fire' then 300 when 'vandal' then 600 when 'price' then 900 when 'supply' then 720 else null end;
  if v_cost is null then raise exception 'Unknown attack type'; end if;
  if v_player.last_attack_at is not null and v_player.last_attack_at > now() - interval '60 seconds' then
    raise exception 'Attack cooldown is active';
  end if;
  if v_player.heat >= 95 then raise exception 'Heat is too high to launch another attack'; end if;
  update public.city_players set war_bucks = war_bucks - v_cost
    where id = v_uid and war_bucks >= v_cost;
  if not found then raise exception 'Not enough War Bucks'; end if;

  v_duration := round(v_duration * (1.0 - (v_target.security * 0.18)))::integer;
  if p_attack_type = 'fire' then
    update public.city_businesses
    set closed_until = now() + make_interval(secs => v_duration),
        last_attacked_at = now()
    where id = p_business_id;
  elsif p_attack_type = 'vandal' then
    update public.city_businesses
    set reputation = greatest(20, reputation - 15),
        effect_type = 'vandal', effect_until = now() + make_interval(secs => v_duration),
        last_attacked_at = now()
    where id = p_business_id;
  else
    update public.city_businesses
    set effect_type = p_attack_type,
        effect_until = now() + make_interval(secs => v_duration),
        last_attacked_at = now()
    where id = p_business_id;
  end if;

  update public.city_players set heat = least(100, heat + v_heat), last_attack_at = now() where id = v_uid;
  insert into public.city_transactions(player_id, amount, reason) values (v_uid, -v_cost, 'Sabotage: ' || p_attack_type);
  insert into public.city_events(actor_id, event_type, message)
  values (v_uid, 'attack', 'Launched ' || replace(p_attack_type, '_', ' ') || ' against a rival business');
  return jsonb_build_object('success', true, 'attack', p_attack_type, 'target_business', p_business_id, 'duration_seconds', v_duration, 'heat_added', v_heat);
end;
$$;

create or replace function public.city_leaderboard()
returns jsonb
language sql
security definer
set search_path = public, pg_temp
stable
as $$
  select coalesce(jsonb_agg(to_jsonb(rank_row) order by rank_row.net_worth desc), '[]'::jsonb)
  from (
    select p.id, p.username, p.war_bucks,
      p.war_bucks + coalesce(sum(public.city_base_income(b.business_type) * 250), 0)::bigint as net_worth,
      count(b.id)::integer as business_count
    from public.city_players p
    left join public.city_businesses b on b.owner_id = p.id
    group by p.id
    order by net_worth desc
    limit 100
  ) as rank_row;
$$;

-- Public read access for city visibility; all economy mutations go through the RPCs above.
alter table public.city_players enable row level security;
alter table public.city_tiles enable row level security;
alter table public.city_businesses enable row level security;
alter table public.city_transactions enable row level security;
alter table public.city_events enable row level security;

drop policy if exists city_players_public_read on public.city_players;
create policy city_players_public_read on public.city_players for select to authenticated using (true);
drop policy if exists city_tiles_public_read on public.city_tiles;
create policy city_tiles_public_read on public.city_tiles for select to authenticated using (true);
drop policy if exists city_businesses_public_read on public.city_businesses;
create policy city_businesses_public_read on public.city_businesses for select to authenticated using (true);
drop policy if exists city_transactions_own_read on public.city_transactions;
create policy city_transactions_own_read on public.city_transactions for select to authenticated using (player_id = auth.uid());
drop policy if exists city_events_public_read on public.city_events;
create policy city_events_public_read on public.city_events for select to authenticated using (true);

revoke all on public.city_players, public.city_tiles, public.city_businesses, public.city_transactions, public.city_events from anon, authenticated;
grant select on public.city_players, public.city_tiles, public.city_businesses, public.city_events to authenticated;
grant select on public.city_transactions to authenticated;

grant execute on function public.city_state() to authenticated;
grant execute on function public.buy_city_plot(integer, integer) to authenticated;
grant execute on function public.build_city_business(integer, integer, text) to authenticated;
grant execute on function public.upgrade_city_business(uuid) to authenticated;
grant execute on function public.set_city_security(uuid) to authenticated;
grant execute on function public.insure_city_business(uuid) to authenticated;
grant execute on function public.attack_city_business(uuid, text) to authenticated;
grant execute on function public.city_leaderboard() to authenticated;
