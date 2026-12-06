-- Missao vps-disco-cheio-04-12 (04/12/2026).
-- Marca "ja avisado" do vigia de pedidos atrasados do WhatsApp da loja.
-- Antes vivia num ficheiro JSON no disco da VPS: com o disco cheio o ficheiro ficou vazio e o
-- mesmo pedido (879a702d, rejeitado desde 17/11) foi avisado 566 vezes ao Telegram do Danilo.
-- Agora a marca fica aqui: a chave primaria garante UM aviso por pedido, mesmo com duas portas
-- (PC e VPS) a correr o mesmo codigo, e mesmo que o WhatsApp falhe.
-- Nao toca em orders (so guarda o id como texto, sem chave estrangeira).

create table if not exists public.whatsapp_avisos_atraso (
  order_id        text primary key,
  avisado_em      timestamptz not null default now(),
  porta           text,
  minutos         integer,
  cliente_avisado boolean not null default false,
  telegram_ok     boolean,
  detalhe         text
);

comment on table public.whatsapp_avisos_atraso is
  'Vigia de atrasos do WhatsApp da loja: um registo por pedido ja avisado (cliente e/ou Telegram). Escreve so a chave de servico.';

alter table public.whatsapp_avisos_atraso enable row level security;
-- Sem politicas: anon e authenticated nao leem nem escrevem; a chave de servico do cerebro passa ao lado do RLS.
