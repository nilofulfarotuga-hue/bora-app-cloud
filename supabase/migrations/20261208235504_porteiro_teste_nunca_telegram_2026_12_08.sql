-- Já aplicada em produção (schema_migrations 20261208235504; reaplicada igual pela ronda-2h 09/12 00:20 UTC).
-- Origem: livro sql-porteiro-teste-nunca-telegram-2026-12-08 (md5 19fb7457), e2e 26771.
-- Todo o cartão com "[TESTE]" na primeira linha nasce já tratado (destino "nenhum"): fica no painel, nunca vai ao Telegram.
create or replace function public._porteiro_testes_fora_do_telegram()
returns trigger language plpgsql set search_path to 'public' as $f$
begin
  if split_part(coalesce(new.texto, ''), E'\n', 1) like '%[TESTE]%' then
    new.tratado_em := now();
    new.resultado := jsonb_build_object('ok', true, 'destino', 'nenhum', 'nivel', new.nivel,
      'motivo', 'teste:true nunca vai ao Telegram (regra do Danilo, 08/12/2026)');
  end if;
  return new;
end $f$;

create or replace trigger trg_porteiro_testes_fora_do_telegram
  before insert on public.porteiro_entrada
  for each row execute function public._porteiro_testes_fora_do_telegram();
