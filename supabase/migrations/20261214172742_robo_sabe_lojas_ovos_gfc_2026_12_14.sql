-- APLICADA em produção pela Claude.ai a 14/12/2026 (versão 20261214172742, por MCP). Cópia tal e qual para o repo
-- (regra 5 do AGENTS.md); não voltar a aplicar. run_id robo-sabe-tudo-2026-12-14.

-- 14/12/2026 (pedido do Danilo): o robô do WhatsApp/telefone tem de saber tudo dos ovos, do Guarda FC
-- e de cada loja que entra na app, sozinho. Caso Lariza: queria carapau 1,5 kg e o robô não soube procurar.

-- 1) Lições fixas (entram em todas as conversas; máx. 300 caracteres cada, é o que o cérebro lê)
insert into public.voz_licoes (tipo, regra, motivo, estado, vezes, origem, canal) values
('conhecimento', 'Ovos: loja Ovos Fulfaro na app. Ovos frescos classe L, castanhos: caixa de 30 a 7,90 € e de 60 a 14,90 € (2,98 € a dúzia); estes preços podes dizer. Entrega grátis todos os dias 10-12h, 14-16h ou 18-20h, desde 16/12; sem entrega na hora. Link: https://app.boraguarda.com/#/loja/ovos-frescos-guarda', 'danilo 14/12: robô tem de saber tudo dos ovos', 'ativa', 10, 'admin', 'todos'),
('comportamento', 'Se dizem que no hiper a dúzia de ovos é mais barata: os nossos são todos classe L e entregues em casa; a dúzia barata do hiper costuma ser ovo M ou S. Quem quer comprar (ovos ou outra coisa) pede sempre pela app, com o link direto da loja; nunca aceitas pedido nem morada pela conversa.', 'danilo 14/12: ovos vs hiper e pedido só pela app', 'ativa', 10, 'admin', 'todos'),
('comportamento', 'Produto sem loja dita (ex.: carapau, peixe, fruta): chama lojas_abertas tipo mercados e procurar_produtos em cada mercado aberto; diz em quais há, com o link direto: https://app.boraguarda.com/#/loja/ + continente-guarda, auchan-guarda, pingodoce-guarda, intermarche-guarda ou mercadona-guarda.', 'caso Lariza 14/12: carapau não encontrado', 'ativa', 10, 'admin', 'todos'),
('comportamento', 'Peso ou quantidade certa (ex.: 1,5 kg de carapau) ou produto que não está na app: pede-se pelos Favores (ecrã inicial da app > Favores), a escrever o que quer e de que loja; o estafeta compra e leva a casa. Não inventes truques no carrinho.', 'danilo 14/12: peso certo vai pelos Favores', 'ativa', 10, 'admin', 'todos'),
('comportamento', 'Para saber o que uma loja vende, as condições dela ou o link direto, usa procurar_no_livro com o nome da loja: cada loja da app tem lá a ficha. Não adivinhes o que a pessoa quer (nem por promoções): se não disse o produto, pergunta qual é.', 'danilo 14/12: fichas automáticas das lojas', 'ativa', 10, 'admin', 'todos'),
('conhecimento', 'Guarda FC: a Bora é patrocinadora do clube. Site oficial guardafcsad.com (jogos, resultados, notícias). Camisola: 20 €, nome +5 €, número +5 €. A loja do clube na app ainda não abriu: enquanto procurar_loja não a mostrar, diz que abre em breve. Nunca fales de contratos nem de quem faz o site.', 'danilo 14/12: robô tem de saber do Guarda FC', 'ativa', 10, 'admin', 'todos');

-- 2) Ficha automática de cada loja no livro do robô (assistant_knowledge, lido por procurar_no_livro).
--    Loja nova aprovada e visível = ficha ativa na hora; escondida/em breve/desligada = ficha desligada.
create or replace function public._robo_loja_visivel(r public.restaurants)
returns boolean language sql stable security definer set search_path = public as $$
  select r.name !~* '(demo|teste)'
     and r.approval_status = 'approved'
     and coalesce(r.is_active_admin, true)
     and not coalesce(r.coming_soon, false)
     and not coalesce(r.so_lista_permissao, false)
     and not public.is_demo_restaurant(r.id)
$$;

create or replace function public._robo_ficha_loja(p_id text)
returns void language plpgsql security definer set search_path = public as $$
declare
  r public.restaurants;
  v_topic text := 'loja-auto:' || p_id;
  v_tipo text;
  v_txt text;
  v_ativa boolean;
begin
  select * into r from public.restaurants where id = p_id;
  if not found then
    update public.assistant_knowledge set active = false, updated_at = now() where topic = v_topic;
    return;
  end if;
  v_ativa := public._robo_loja_visivel(r);
  v_tipo := case r.category
    when 'restaurant' then 'restaurante' when 'supermarket' then 'supermercado'
    when 'pharmacy' then 'farmácia' when 'store' then 'loja' when 'festas' then 'encomendas para festas'
    else coalesce(r.category, 'loja') end;
  v_txt := r.name || ' (' || v_tipo || ', ' ||
           case when coalesce(r.is_partner, false) then 'parceira da Bora' else 'loja não parceira' end || ').'
           || coalesce(' ' || nullif(trim(r.about_text), ''), '')
           || ' Pede-se na app, link direto: https://app.boraguarda.com/#/loja/' || r.id;
  update public.assistant_knowledge
     set title = 'Loja na app: ' || r.name, content = v_txt, active = v_ativa, updated_at = now()
   where topic = v_topic;
  if not found then
    insert into public.assistant_knowledge (topic, title, content, active, sort_order)
    values (v_topic, 'Loja na app: ' || r.name, v_txt, v_ativa, 50);
  end if;
end $$;

create or replace function public._robo_ficha_loja_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  begin
    perform public._robo_ficha_loja(coalesce(new.id, old.id));
  exception when others then
    raise warning '_robo_ficha_loja falhou para %: %', coalesce(new.id, old.id), sqlerrm;
  end;
  return null;
end $$;

create trigger trg_robo_ficha_loja_ins
  after insert on public.restaurants
  for each row execute function public._robo_ficha_loja_trg();

create trigger trg_robo_ficha_loja_upd
  after update on public.restaurants
  for each row
  when (old.name is distinct from new.name
     or old.about_text is distinct from new.about_text
     or old.approval_status is distinct from new.approval_status
     or old.coming_soon is distinct from new.coming_soon
     or old.so_lista_permissao is distinct from new.so_lista_permissao
     or old.is_active_admin is distinct from new.is_active_admin
     or old.category is distinct from new.category
     or old.is_partner is distinct from new.is_partner)
  execute function public._robo_ficha_loja_trg();

create trigger trg_robo_ficha_loja_del
  after delete on public.restaurants
  for each row execute function public._robo_ficha_loja_trg();

-- 3) Fichas de todas as lojas que já existem
select public._robo_ficha_loja(id) from public.restaurants;
