-- 20/12/2026 (missão whatsapp-definitivo, teste real do Danilo no iPhone, conversa 931992662).
-- A página do link (web/pagar.html) dizia "Pedido feito por telefone por Teste" e "segue para o restaurante" num
-- pedido de ovos feito pelo WhatsApp. A página nova já não erra sem isto (fica neutra); com isto diz o canal certo
-- ("pelo WhatsApp" / "por telefone") e "restaurante" só quando a loja é mesmo um restaurante.
-- Só acrescenta 2 campos de leitura (canal, tipo_loja) à resposta; nenhum valor, preço ou pagamento muda.
-- O link sem ".html" já sai assim pelo vendedor do WhatsApp (linkDePagar); o /pagar.html continua a redirecionar.

create or replace function public.pedido_telefone_ver(p_codigo text)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  v_p      record;
  v_loja   text;
  v_cat    text;
  v_estado text;
  v_ord    text;
begin
  if p_codigo is null or p_codigo !~ '^[0-9a-f]{64}$' then
    return jsonb_build_object('ok', false, 'motivo', 'invalido');
  end if;
  select * into v_p from public.pedidos_telefone where codigo = p_codigo;
  if not found or v_p.dados_apagados_em is not null then
    return jsonb_build_object('ok', false, 'motivo', 'invalido');
  end if;
  select name, category into v_loja, v_cat from public.restaurants where id = v_p.restaurant_id;
  if v_p.order_id is not null then
    select status into v_ord from public.orders where id = v_p.order_id;
  end if;
  v_estado := case
    when v_p.estado in ('por_pagar', 'a_pagar') and v_p.link_expira_em < now() then 'expirado'
    else v_p.estado end;
  return jsonb_build_object(
    'ok', true,
    'estado', v_estado,
    'estado_texto', case v_estado
        when 'por_pagar' then 'À espera do pagamento.'
        when 'a_pagar'   then 'Pagamento a decorrer.'
        when 'pago'      then case v_ord
                                when 'onTheWay' then 'Pago. O pedido vai a caminho.'
                                when 'pickedUp' then 'Pago. O estafeta já levantou o pedido.'
                                when 'preparing' then 'Pago. A loja está a preparar o pedido.'
                                else 'Pago. O pedido está a ser tratado.' end
        when 'entregue'  then 'Pago e entregue. Obrigado!'
        when 'cancelado' then 'Este pedido foi cancelado.'
        else 'Este link já não está ativo.' end,
    'pode_pagar', v_estado in ('por_pagar', 'a_pagar'),
    'loja', v_loja,
    'tipo_loja', v_cat,
    'canal', coalesce(v_p.canal, 'telefone'),
    'para', split_part(coalesce(v_p.nome_quem_liga, ''), ' ', 1),
    'pagador', v_p.pagador,
    'itens', (select coalesce(jsonb_agg(jsonb_build_object('nome', i->>'nome', 'quantidade', (i->>'quantidade')::integer)), '[]'::jsonb)
                from jsonb_array_elements(v_p.itens) i),
    'cobrar_cents', v_p.cobrar_cents,
    'total_texto', public._b38_eur(v_p.cobrar_cents),
    'expira_hora', to_char(v_p.link_expira_em at time zone 'Europe/Lisbon', 'HH24:MI'),
    'terminado', v_estado in ('entregue', 'cancelado', 'expirado'));
end;
$function$;

-- A página do link continua a abrir sem sessão (anon), como antes.
grant execute on function public.pedido_telefone_ver(text) to anon, authenticated;
