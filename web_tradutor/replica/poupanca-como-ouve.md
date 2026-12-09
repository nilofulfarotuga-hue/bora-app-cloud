# Modo Poupança — como "espera a pessoa acabar e traduz" sem Gemini Live

Escolha: **vez a vez, com passagem automática** (como o SayHi e o Google com a deteção desligada), não deteção automática de quem fala.

Porquê: o reconhecimento de voz do telemóvel (Web Speech API) só ouve UMA língua de cada vez (`recognition.lang`). Não sabe descobrir a língua nem distinguir duas pessoas. A deteção "quem fala" só é possível no modo Voz natural (Gemini Live).

Como funciona:
1. Toca-se no microfone do lado de quem vai falar (baixo = eu, cima = a outra pessoa). Ouve na língua desse lado.
2. `continuous = true` e `interimResults = true`; o texto aparece enquanto a pessoa fala.
3. A página tem o seu próprio relógio de silêncio: 1,3 s depois da última palavra (2,5 s com "Esperar mais" no menu), um anel laranja enche à volta do botão e a frase fecha. Assim não corta à primeira pausa (a queixa número um das outras apps).
4. Traduz no servidor e diz a tradução com a melhor voz do telemóvel para essa língua. O microfone está desligado enquanto a voz fala (não se ouve a si próprio).
5. Quando a voz acaba, começa sozinho a ouvir o OUTRO lado ("Passar a vez sozinho", ligado por defeito). Se em 12 s ninguém disser nada, descansa e o botão desse lado pisca a pedir um toque.
6. "Descobrir sozinho": a voz não consegue descobrir a língua, por isso, na primeira vez, o lado da outra pessoa mostra uma grelha "Tap your language · Toque na sua língua" virada para ela. Por escrito a língua é descoberta pelo servidor (`de:'auto'`).

Diferenças por navegador (o que se sabe; falta prova num telemóvel real):
- Chrome no Android: tem `webkitSpeechRecognition` (precisa de internet, usa os servidores da Google). Em modo contínuo repete o texto anterior em cada resultado final: a página junta só a versão mais comprida. Às vezes pára sozinho depois de uns segundos de silêncio: a página volta a ligar durante 12 s.
- Safari no iPhone (iOS 14.5 ou mais): tem `webkitSpeechRecognition`. Não fecha sozinho em modo contínuo: o relógio de silêncio da página trata disso. Pode recusar começar a ouvir sem um toque (depois da voz falar): nesse caso o botão do outro lado pisca e pede um toque.
- Firefox: não tem reconhecimento de voz. A página avisa e abre a caixa de escrever; a Voz natural continua possível.
- Testado automaticamente (Playwright, Chrome e WebKit sem janela): a lógica, o servidor imitado e os ecrãs. O reconhecimento verdadeiro e as vozes verdadeiras só se provam num telemóvel.
