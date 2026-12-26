// Regras de quem pode gravar a versão publicada (sem rede, para se poderem testar).
export const REPO = 'nilofulfarotuga-hue/bora-app-cloud';
export const REPO_ID = '1208597042';
export const AUDIENCIA = 'bora-versao-publicada';
export const EMISSOR = 'https://token.actions.githubusercontent.com';

const PRODUCAO = 'refs/heads/autonomous-night-2026-04-29';

/** Cada plataforma só pode ser gravada pelo seu workflow, no ramo certo. */
export const PLATAFORMAS: Record<string, { chave: string; workflows: string[] }> = {
  android: {
    chave: 'app_latest_version_code',
    workflows: [`${REPO}/.github/workflows/build_android.yml@${PRODUCAO}`],
  },
  ios: {
    chave: 'app_latest_version_code_ios',
    workflows: [
      // o agendamento corre sempre do ramo por defeito (main)
      `${REPO}/.github/workflows/ios_aviso_versao.yml@refs/heads/main`,
      `${REPO}/.github/workflows/ios_aviso_versao.yml@${PRODUCAO}`,
    ],
  },
};

const EVENTOS = ['push', 'schedule', 'workflow_dispatch'];

/** null = pode; texto = porque não pode. */
export function recusa(claims: Record<string, unknown>, plataforma: string): string | null {
  const p = Object.hasOwn(PLATAFORMAS, plataforma) ? PLATAFORMAS[plataforma] : undefined;
  if (!p) return 'plataforma desconhecida';
  if (claims.repository !== REPO || claims.repository_id !== REPO_ID) return 'outro repositorio';
  if (!EVENTOS.includes(String(claims.event_name))) return 'evento nao permitido';
  if (!p.workflows.includes(String(claims.workflow_ref))) return 'workflow ou ramo nao permitido';
  return null;
}

/** Nunca baixa o número e recusa saltos absurdos. */
export function decidir(atual: number, build: unknown): 'gravar' | 'nada' | 'invalido' {
  if (typeof build !== 'number' || !Number.isSafeInteger(build) || build <= 0) return 'invalido';
  if (build <= atual) return 'nada';
  return build - atual > 1000 ? 'invalido' : 'gravar';
}
