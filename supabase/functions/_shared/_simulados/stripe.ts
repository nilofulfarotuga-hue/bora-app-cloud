// Stripe SIMULADA para testes (nunca fala com a Stripe). Só o que o núcleo do webhook usa ao arrancar:
// verificar a assinatura devolve o próprio corpo como evento.
export default class StripeSimulada {
  webhooks = {
    // deno-lint-ignore require-await
    constructEventAsync: async (corpo: string, assinatura: string) => {
      if (assinatura !== 't=1,v1=ok') throw new Error('assinatura errada');
      return JSON.parse(corpo);
    },
  };
  paymentIntents = {
    // deno-lint-ignore require-await
    retrieve: async () => { throw new Error('não devia ler a Stripe neste teste'); },
  };
  constructor(_chave: string, _opcoes?: unknown) {}
  static createFetchHttpClient() { return {}; }
}
