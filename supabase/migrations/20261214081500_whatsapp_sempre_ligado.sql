-- whatsapp-sempre-ligado-2026-12-14 (missao do Danilo, 14/12 07:53: "faz o WhatsApp funcionar").
--
-- (H) Os lembretes das 09:30 ao Danilo (lembretes_danilo.py) e os cartoes do suporte entram em whatsapp_saida com
--     porta_destino 'vps-baileys'. A 09-13/12 a VPS nao estava emparelhada (whatsapp_settings.vps_emparelhada=false):
--     o cerebro da VPS pegava na linha, punha-a na sua fila de memoria e a porta Baileys nunca a vinha buscar
--     (whatsapp_messages 2277, 2281, 2283, 2288, 2295 ficaram 'porta-muda'; nenhum chegou).
--     Agora: enquanto vps_emparelhada nao for true, o que nasce para 'vps-baileys' nasce para 'pc-extensao' (a porta
--     do PC, que drena whatsapp_saida e, se a extensao estiver calada, manda ao Danilo pelo Telegram).
--     Quando a VPS voltar a emparelhar (/emparelhada ligada=true), o desvio para sozinho.
--
-- (G) O porteiro do Telegram passa a aceitar ate 3 fotos por linha (anexos = [{nome, b64}]); a propaganda de
--     terceiros chega ao Danilo numa linha so, com no maximo 3 fotos e "+N fotos" (a 13/12 chegaram 13 fotos).
--
-- Nao mexe em dinheiro, pedidos nem estafetas. Sem DROP/DELETE.

create or replace function public.whatsapp_saida_porta_viva()
returns trigger
language plpgsql
set search_path to 'public'
as $function$
declare
  v_emparelhada boolean;
begin
  if coalesce(new.porta_destino, 'vps-baileys') = 'vps-baileys' then
    select (value = 'true'::jsonb) into v_emparelhada from whatsapp_settings where key = 'vps_emparelhada';
    if not coalesce(v_emparelhada, false) then
      new.porta_destino := 'pc-extensao';
    end if;
  end if;
  return new;
end;
$function$;

comment on function public.whatsapp_saida_porta_viva() is
  'whatsapp-sempre-ligado 14/12/2026: com a VPS por emparelhar, o que nasce para vps-baileys vai para a porta do PC (nunca porta-muda).';

-- Aplicada em producao pela Claude.ai a 14/12/2026 08:16 (MCP), com "create or replace trigger": o repo fica igual.
create or replace trigger trg_whatsapp_saida_porta_viva
  before insert on public.whatsapp_saida
  for each row execute function public.whatsapp_saida_porta_viva();

alter table public.porteiro_entrada add column if not exists anexos jsonb;
comment on column public.porteiro_entrada.anexos is
  'whatsapp-sempre-ligado 14/12/2026: ate 3 fotos [{nome, b64}] para o chat do Danilo; o texto diz "+N fotos" se havia mais.';

revoke execute on function public.whatsapp_saida_porta_viva() from public, anon;
