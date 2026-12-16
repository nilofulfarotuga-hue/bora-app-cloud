// 15/12/2026 (missão estafeta-sem-total, decisão do Danilo) — o estafeta NÃO
// vê quanto o cliente pagou (total, subtotal, taxa de serviço, markup).
// Padrão Uber Eats / Glovo / iFood: vê o que ganha, a distância, a loja, o
// cliente e os tokens. Dinheiro só aparece quando ele tem de fazer alguma
// coisa com ele: RECEBER à porta (dinheiro) e PAGAR na loja.
//
// Interruptor no painel admin (Configurações → `estafeta_ve_total_cliente`).
// Nasce DESLIGADO e, sem resposta do servidor, fica escondido.
// Só apresentação: nenhuma conta de preço, ganho, comissão ou acerto muda.
import '../services/interruptores_app.dart';

/// O estafeta pode ver o total do cliente? Leitura sem esperar (o último valor
/// conhecido; sem nada lido, `false`). Nunca lança.
bool estafetaVeTotalCliente() => InterruptoresApp.instance
    .ligadoAgora(InterruptoresApp.estafetaVeTotalCliente);

/// Lê o interruptor do servidor (para o próximo desenho já o ter). Chamar ao
/// abrir a app do estafeta. Nunca lança.
Future<bool> carregarEstafetaVeTotalCliente() => InterruptoresApp.instance
    .ligado(InterruptoresApp.estafetaVeTotalCliente);
