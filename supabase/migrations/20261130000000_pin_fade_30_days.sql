-- Pinezki widoczne na mapie przez 30 dni zamiast 7 (mało zgłoszeń na starcie — mapa nie powinna być pusta).
update public.app_config set value = '30' where key = 'pin_fade_days';
