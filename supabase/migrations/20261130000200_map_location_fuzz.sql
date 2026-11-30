-- Rozmycie lokalizacji na mapie: każda pinezka jest przesunięta o 50–100 m w losowym kierunku.
-- Przesunięcie losujemy RAZ przy zapisie zgłoszenia i przechowujemy w map_location:
--   * nie da się go odtworzyć z kodu ani z danych zgłoszenia (repozytorium jest publiczne),
--   * kolejne zapytania zwracają ten sam punkt, więc uśrednianie nie zdradzi prawdziwego miejsca.
-- Prawdziwa lokalizacja (location) zostaje tylko do weryfikacji (granice miasta, cooldown) i nie trafia na mapę.

create function public.fuzz_location(p_location extensions.geography)
returns extensions.geography
language sql
volatile
set search_path = ''
as $$
  select extensions.st_project(p_location, 50 + random() * 50, random() * 2 * pi())
$$;

revoke execute on function public.fuzz_location(extensions.geography) from public, anon, authenticated;
grant execute on function public.fuzz_location(extensions.geography) to service_role;

alter table public.sightings add column map_location extensions.geography(Point, 4326);

create function public.sightings_set_map_location()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' or new.location is distinct from old.location then
    new.map_location := public.fuzz_location(new.location);
  end if;
  return new;
end;
$$;

revoke execute on function public.sightings_set_map_location() from public, anon, authenticated;

create trigger sightings_set_map_location
  before insert or update of location on public.sightings
  for each row execute function public.sightings_set_map_location();

update public.sightings set map_location = public.fuzz_location(location) where map_location is null;
alter table public.sightings alter column map_location set not null;

create index sightings_map_location_geom_idx on public.sightings using gist ((map_location::extensions.geometry));

-- Mapa: współrzędne i filtr widoku liczone z rozmytego punktu (filtr po prawdziwym punkcie
-- pozwalałby zawężać widok, aż zostanie tylko prawdziwe miejsce).
drop function public.sightings_in_view(double precision, double precision, double precision, double precision);

create function public.sightings_in_view(
  p_west double precision,
  p_south double precision,
  p_east double precision,
  p_north double precision
)
returns table (
  id uuid,
  lon double precision,
  lat double precision,
  rats integer,
  created_at timestamptz,
  photo_path text,
  nickname text,
  is_mine boolean,
  skin text,
  title text
)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id,
         extensions.st_x(s.map_location::extensions.geometry),
         extensions.st_y(s.map_location::extensions.geometry),
         least(coalesce(s.rats_detected, 0), public.config_int('max_rats_per_photo')),
         s.created_at,
         s.photo_path,
         case when p.show_nickname_on_map then p.nickname end,
         s.user_id = (select auth.uid()),
         skin_item.content ->> 'skin',
         case when p.show_nickname_on_map then title_item.content ->> 'label' end
    from public.sightings s
    join public.profiles p on p.id = s.user_id
    left join public.reward_items skin_item on skin_item.id = p.active_pin_skin
    left join public.reward_items title_item on title_item.id = p.active_title
   where s.status in ('accepted', 'accepted_no_points')
     and s.public_on_map
     and not s.hidden
     and s.created_at > now() - make_interval(days => public.config_int('pin_fade_days'))
     and s.photo_bucket = 'map-photos'
     and extensions.st_intersects(
           s.map_location::extensions.geometry,
           extensions.st_makeenvelope(greatest(p_west, -180), greatest(p_south, -90), least(p_east, 180), least(p_north, 90), 4326)
         )
   order by s.created_at desc
   limit 500
$$;

revoke execute on function public.sightings_in_view(double precision, double precision, double precision, double precision) from public, anon, authenticated;
grant execute on function public.sightings_in_view(double precision, double precision, double precision, double precision) to authenticated;
