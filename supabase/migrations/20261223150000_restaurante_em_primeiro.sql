-- parceiros-primeiro (pedido do Danilo, 23/12/2026 12:19).
-- Só dados: a chave nova que diz que restaurante parceiro fica no topo da
-- lista de Restaurantes (ordem "Recomendadas") e até que dia (inclusive, dia
-- de Lisboa). Depois dessa data a loja roda com os outros parceiros.
--
-- is_secret = false: a app lê-a sem sessão pela RPC get_setting (que já
-- devolve qualquer chave não secreta a anon). Nenhuma função muda.
-- O painel (Filtros de Descoberta > Restaurante em primeiro) altera-a depois
-- pela admin_update_setting, que só atualiza chaves que já existem.
--
-- Aplicar FORA das janelas 11:30-14:30 e 18:30-22:30 (hora de Lisboa).
-- Idempotente: se a chave já existir, não mexe no valor.

insert into public.platform_settings (key, value, description, category, is_secret)
values (
  'restaurante_em_primeiro',
  '{"loja":"churrasqueira-do-mileu-guarda","ate":"2027-01-06"}'::jsonb,
  'Restaurante parceiro fixo no topo da lista de Restaurantes (ordem Recomendadas) até o dia "ate" (inclusive, dia de Lisboa). Depois roda com os outros parceiros. {"loja": null} = nenhum. Pedido do Danilo 23/12/2026.',
  'discovery',
  false
)
on conflict (key) do nothing;
