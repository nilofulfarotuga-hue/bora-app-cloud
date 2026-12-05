// deno test supabase/functions/push-clientes-alvo/categoria_test.ts
// Notificações à escolha (nota-90-2026-12-05 · B12): a decisão da Edge push-clientes-alvo.
import { assertEquals } from 'https://deno.land/std@0.224.0/assert/mod.ts';
import { categoriaDoPush, decidirEnvio } from './categoria.ts';

const ANA = '00000000-0000-0000-0000-00000000000a';
const BRUNO = '00000000-0000-0000-0000-00000000000b';
const CARLA = '00000000-0000-0000-0000-00000000000c';

Deno.test('os avisos do dia e o lembrete do check-in têm categoria de marketing', () => {
  assertEquals(categoriaDoPush('restaurante_do_dia'), 'restaurante_do_dia');
  assertEquals(categoriaDoPush('checkin_diario'), 'checkin');
  assertEquals(categoriaDoPush(' Restaurante_Do_Dia '), 'restaurante_do_dia');
});

Deno.test('pedidos e avisos operacionais não têm categoria: nunca são filtrados', () => {
  for (const tipo of ['admin_message', 'order_status', 'chat', 'checkin_premio', 'new_order_offer', '', undefined, null, 42]) {
    assertEquals(categoriaDoPush(tipo), null, `tipo ${String(tipo)}`);
  }
});

Deno.test('receita do dia e clientes parados ficam com a regra que já têm no servidor', () => {
  assertEquals(categoriaDoPush('receita_do_dia'), null);
  assertEquals(categoriaDoPush('reativacao'), null);
});

Deno.test('quem chama pode dizer a categoria; uma categoria que não é de marketing não tira o filtro', () => {
  assertEquals(categoriaDoPush('admin_message', 'promocoes'), 'promocoes');
  assertEquals(categoriaDoPush('novidade_loja', 'lojas_favoritas'), 'lojas_favoritas');
  assertEquals(categoriaDoPush('restaurante_do_dia', 'pedidos'), 'restaurante_do_dia');
  assertEquals(categoriaDoPush('admin_message', 'pedidos'), null);
  assertEquals(categoriaDoPush('admin_message', { a: 1 }), null);
});

Deno.test('push operacional vai a todos, sem perguntar à base', () => {
  const d = decidirEnvio({ categoria: null, pedidos: [ANA, BRUNO, ANA] });
  assertEquals(d, { enviar: true, userIds: [ANA, BRUNO], filtrados: 0, motivo: 'operacional' });
});

Deno.test('a do dia: quem desligou não recebe', () => {
  const d = decidirEnvio({ categoria: 'restaurante_do_dia', pedidos: [ANA, BRUNO, CARLA], permitidos: [BRUNO] });
  assertEquals(d, { enviar: true, userIds: [BRUNO], filtrados: 2, motivo: 'preferencias' });
});

Deno.test('a base nunca acrescenta ninguém que não tenha sido pedido', () => {
  const d = decidirEnvio({ categoria: 'checkin', pedidos: [ANA], permitidos: [ANA, BRUNO, CARLA] });
  assertEquals(d, { enviar: true, userIds: [ANA], filtrados: 0, motivo: 'preferencias' });
});

Deno.test('todos desligaram: não sobra ninguém', () => {
  const d = decidirEnvio({ categoria: 'promocoes', pedidos: [ANA, BRUNO], permitidos: [] });
  assertEquals(d, { enviar: true, userIds: [], filtrados: 2, motivo: 'preferencias' });
});

Deno.test('migração por aplicar (função em falta): envia como hoje', () => {
  for (const code of ['PGRST202', '42883']) {
    const d = decidirEnvio({ categoria: 'checkin', pedidos: [ANA, BRUNO], erro: { code, message: 'function not found' } });
    assertEquals(d, { enviar: true, userIds: [ANA, BRUNO], filtrados: 0, motivo: 'preferencias_por_aplicar' });
  }
});

Deno.test('a base falhou por outro motivo: marketing não sai', () => {
  assertEquals(
    decidirEnvio({ categoria: 'restaurante_do_dia', pedidos: [ANA], erro: { code: '57014', message: 'timeout' } }),
    { enviar: false, erro: 'preferencias_indisponiveis' },
  );
  assertEquals(
    decidirEnvio({ categoria: 'restaurante_do_dia', pedidos: [ANA], erro: { message: 'fetch failed' } }),
    { enviar: false, erro: 'preferencias_indisponiveis' },
  );
  assertEquals(
    decidirEnvio({ categoria: 'restaurante_do_dia', pedidos: [ANA], permitidos: null }),
    { enviar: false, erro: 'preferencias_indisponiveis' },
  );
});
