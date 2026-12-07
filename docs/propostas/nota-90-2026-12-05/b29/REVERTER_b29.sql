-- B29 · REVERTER (NÃO é migração; só se corre à mão se a Claude.ai/Danilo decidirem
-- tirar a Porta certa). Primeiro desligar: select public.admin_porta_certa_configurar(false);
-- As fotos no balde order-photos ficam (são do estafeta que as tirou).
-- Só objetos NOVOS do B29; nada de produção que já existisse antes.
drop policy if exists order_photos_select_porta_certa_estafeta on storage.objects;
drop function if exists public.admin_porta_certa_desativar(uuid, text);
drop function if exists public.admin_porta_certa_editar_nota(uuid, text);
drop function if exists public.admin_porta_certa_configurar(boolean);
drop function if exists public.admin_porta_certa_listar(text, integer);
drop function if exists public.estafeta_porta_certa_guardar(text, double precision, double precision, text, text);
drop function if exists public.estafeta_porta_certa_ler(text);
drop function if exists public._porta_certa_estafeta_ve_foto(text);
drop function if exists public._porta_certa_do_pedido(text);
drop function if exists public._porta_certa_mesma_morada_perto(text, text);
drop function if exists public._porta_certa_numeros(text);
drop function if exists public._porta_certa_chave_pedido(text, numeric, numeric);
drop function if exists public._porta_certa_chave(text);
drop function if exists public._porta_certa_inteiro(text, integer);
drop function if exists public._porta_certa_ligada();
drop table if exists public.portas_certas;
delete from public.platform_settings
 where key in ('feature_porta_certa', 'porta_certa_raio_metros', 'porta_certa_distancia_max_metros');
