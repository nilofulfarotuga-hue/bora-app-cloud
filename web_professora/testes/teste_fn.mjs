// Teste da Edge Function professora-live (sem segredos: só o código de aparelho de teste).
const FN = 'https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/professora-live';
const aparelho = process.argv[2] || 'f0'.repeat(16);
const modo = process.argv[3] || 'entrar';
const post = async (b) => { const r = await fetch(FN, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ aparelho, ...b }) }); return [r.status, await r.json()]; };
if (modo === 'entrar') console.log(JSON.stringify(await post({ action: 'entrar' })));
if (modo === 'token') { const [s, j] = await post({ action: 'token' }); console.log(s, JSON.stringify({ ...j, token: j.token ? j.token.slice(0, 14) + '…' : null })); }
if (modo === 'selftest') {
  const setup = {
    generationConfig: { responseModalities: ['AUDIO'], speechConfig: { voiceConfig: { prebuiltVoiceConfig: { voiceName: 'Kore' } } } },
    systemInstruction: { parts: [{ text: 'Whatever the user says, answer only with the Portuguese word "abacaxi", nothing else.' }] },
    outputAudioTranscription: {},
  };
  const [s, j] = await post({ action: 'selftest', setup, send: [{ realtimeInput: { text: 'Olá, tudo bem?' } }], waitMs: 25000 });
  const textos = (j.resultado?.log || []).map((m) => m.serverContent?.outputTranscription?.text).filter(Boolean).join('');
  console.log(s, JSON.stringify({ ok: j.ok, motivo: j.motivo, detalhe: j.detalhe, fim: j.resultado?.motivo, audio: j.resultado?.chunks_audio, fala: textos, primeiro: j.resultado?.log?.[0] }).slice(0, 1500));
}
if (modo === 'pulso') console.log(JSON.stringify(await post({ action: 'pulso', sessao: process.argv[4], segundos: 60 })));
