begin;
select plan(6);

delete from public.reports;
delete from public.sightings;

insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'ala@example.com'),
  ('22222222-2222-2222-2222-222222222222', 'ola@example.com');

do $$
begin
  perform public.record_sighting('bbbbbbbb-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 17.0320, 51.1100, 10, now(),
    'map-photos', 'b1.jpg', '0000000000000000', 'fake',
    '{"ratCount":1,"isSelfie":false,"isScreenOrPrint":false,"isToyOrDrawing":false,"hasThirdPartyFaces":false,"tags":[],"raw":{}}');
end;
$$;

-- 1: przesunięcie zapisane przy dodaniu zgłoszenia, 50–100 m od prawdziwego miejsca
select ok(
  (select extensions.st_distance(location, map_location) between 49.5 and 100.5
     from public.sightings where id = 'bbbbbbbb-0000-0000-0000-000000000001'),
  'zgłoszenie dostaje rozmytą lokalizację 50–100 m od prawdziwej'
);

-- 2: przesunięcie jest losowe, a nie wyliczane z danych zgłoszenia (repozytorium jest publiczne)
select ok(
  (select count(distinct extensions.st_astext(public.fuzz_location(location)))
     from public.sightings, generate_series(1, 5)
    where id = 'bbbbbbbb-0000-0000-0000-000000000001') > 1,
  'rozmycie jest losowe'
);

-- 3: rozmycia nie da się wywołać przez API
select ok(
  not has_function_privilege('authenticated', 'public.fuzz_location(extensions.geography)', 'execute')
  and not has_function_privilege('anon', 'public.fuzz_location(extensions.geography)', 'execute'),
  'funkcja rozmywająca nie jest wystawiona przez API'
);

set local role authenticated;
set local request.jwt.claims = '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}';

-- 4: mapa pokazuje rozmyty punkt, nie prawdziwy
select ok(
  (select extensions.st_distance(
            extensions.st_setsrid(extensions.st_makepoint(lon, lat), 4326)::extensions.geography,
            extensions.st_setsrid(extensions.st_makepoint(17.0320, 51.1100), 4326)::extensions.geography
          ) between 49.5 and 100.5
     from public.sightings_in_view(16.8, 51.0, 17.2, 51.25) where id = 'bbbbbbbb-0000-0000-0000-000000000001'),
  'mapa zwraca punkt przesunięty o 50–100 m'
);

-- 5: ten sam punkt przy każdym zapytaniu (uśrednianie nie zdradzi prawdziwego miejsca)
select is(
  (select count(distinct (lon, lat))::int
     from generate_series(1, 5), lateral public.sightings_in_view(16.8, 51.0, 17.2, 51.25) s
    where s.id = 'bbbbbbbb-0000-0000-0000-000000000001'),
  1,
  'rozmyty punkt jest stały między zapytaniami'
);

-- 6: wycinek mapy filtrowany po rozmytym punkcie — malutki prostokąt wokół prawdziwego miejsca nic nie zwraca
select is(
  (select count(*)::int from public.sightings_in_view(17.0319, 51.10995, 17.0321, 51.11005)),
  0,
  'zawężanie widoku do prawdziwego miejsca nie ujawnia pinezki'
);

select * from finish();
rollback;
