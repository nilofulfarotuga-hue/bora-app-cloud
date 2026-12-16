# Processos presos e serviços em baixo

- Tarefa do despacho em "executando" há mais de 20 minutos: o `emerson.py` fecha-a sozinho como falhada
  (`recuperar_presas`). O zelador só confirma que não se repete com o mesmo agente.
- Contentores: `docker ps` mostra quem está de pé. Um contentor em baixo reporta-se com o nome e a hora; reiniciar
  é pedido ao Claude Code (nunca `docker restart` do hermes no meio de uma conversa).
- Verificar se um serviço está vivo NUNCA ligando-se a ele quando ligar tem efeito (atender, gravar, avisar):
  erros-aprendidos 08/12 (7 chamadas falsas na central de voz). Usar o PID, a porta reservada ou o registo.
- Gateway do Hermes sem resposta: ver `gateway.pid` e o fim de `hermes.log`, depois reportar.
