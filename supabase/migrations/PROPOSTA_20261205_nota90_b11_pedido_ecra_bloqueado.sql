-- PROPOSTA (05/12/2026) — missão nota-90-2026-12-05, bloco B11 "Pedido no ecrã bloqueado".
-- NÃO aplicada por este bloco: o orquestrador revê e aplica tal como está.
--
-- O QUE FAZ
--   Cria UMA linha em platform_settings: o interruptor
--   `feature_pedido_ecra_bloqueado`, DESLIGADO (regra da missão: só se liga
--   depois de a app que o usa estar publicada nas 3 lojas). Mais nada: nenhuma tabela, função,
--   política ou coluna nova.
--
-- PORQUÊ
--   A app nova (Android) mostra o pedido em curso do cliente no ecrã bloqueado:
--   um aviso fixo e silencioso, com barra de progresso pelos passos do pedido e
--   a hora prevista de chegada; tocar abre o seguimento. Como toda a função
--   nova, nasce com interruptor no painel (Definições da plataforma, categoria
--   CLIENTE). Na app o valor de recurso é DESLIGADO: enquanto esta linha não
--   existir, ou se a leitura falhar, não aparece aviso nenhum. No iPhone e na
--   web o interruptor não faz nada (não há esta função lá).
--
-- NÃO MEXE EM DINHEIRO: nenhum preço, taxa, comissão, token ou carteira. Não
-- lê nem escreve em pedidos, estafetas, carteiras ou movimentos.
--
-- IDEMPOTENTE: correr outra vez não muda nada (on conflict do nothing), por
-- isso nunca desfaz o que o admin tiver gravado no painel.
--
-- COMO SE LIGA (depois da app publicada nas 3)
--   painel > Definições da plataforma > CLIENTE >
--   feature_pedido_ecra_bloqueado = true.
--
-- COMO SE REVERTE
--   Só desligar (recomendado): painel > Definições da plataforma > CLIENTE >
--   feature_pedido_ecra_bloqueado = false. A app deixa de mostrar o aviso e
--   tira os que estiverem no telemóvel na volta seguinte.
--   Apagar de vez:
--     delete from public.platform_settings where key = 'feature_pedido_ecra_bloqueado';

insert into public.platform_settings (key, value, description, category)
values ('feature_pedido_ecra_bloqueado', 'false'::jsonb,
        'Pedido na tela bloqueada (Android): enquanto o pedido do cliente está em andamento, o celular mostra um aviso fixo e silencioso com a barra de progresso e a hora prevista de chegada; tocar abre o acompanhamento. O aviso sai sozinho na entrega ou no cancelamento. Desligado: o app não mostra esse aviso e retira os que estiverem no celular. No iPhone e na web ainda não existe.',
        'cliente')
on conflict (key) do nothing;
