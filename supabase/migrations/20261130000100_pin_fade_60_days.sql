-- Pinezki widoczne na mapie przez 60 dni (mało zgłoszeń na starcie — mapa nie powinna być pusta).
update public.app_config set value = '60' where key = 'pin_fade_days';
