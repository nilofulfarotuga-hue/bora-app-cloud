-- Aplicada em produção a 2026-12-04; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
alter table public.cleaning_tempo_extra drop constraint cleaning_tempo_extra_estado_check;
alter table public.cleaning_tempo_extra add constraint cleaning_tempo_extra_estado_check check (estado = any (array['pedido','recusado','expirado','a_cobrar','pago','falhou','cancelado','a_devolver','devolvido']::text[]));
