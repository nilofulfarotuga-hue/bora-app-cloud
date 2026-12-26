import { assertEquals } from 'https://deno.land/std@0.224.0/assert/mod.ts';
import { decidir, recusa, REPO, REPO_ID } from './regras.ts';

const P = 'refs/heads/autonomous-night-2026-04-29';
const wf = (f: string, ref: string) => `${REPO}/.github/workflows/${f}@${ref}`;
const base = { repository: REPO, repository_id: REPO_ID, event_name: 'push', workflow_ref: wf('build_android.yml', P) };

Deno.test('quem pode gravar', () => {
  assertEquals(recusa(base, 'android'), null);
  assertEquals(recusa({ ...base, event_name: 'schedule', workflow_ref: wf('ios_aviso_versao.yml', 'refs/heads/main') }, 'ios'), null);
});
Deno.test('quem nao pode', () => {
  for (const [c, p] of [
    [{ ...base, repository: 'outro/repo' }, 'android'],
    [{ ...base, repository_id: '1' }, 'android'],
    [{ ...base, event_name: 'pull_request' }, 'android'],
    [{ ...base, workflow_ref: wf('build_android.yml', 'refs/heads/ai/x') }, 'android'],
    [base, 'ios'],
    [base, 'toString'],
    [{}, 'android'],
  ] as const) assertEquals(typeof recusa(c, p), 'string');
});
Deno.test('so sobe', () => {
  assertEquals([decidir(871, 883), decidir(883, 883), decidir(883, 871)], ['gravar', 'nada', 'nada']);
  assertEquals([decidir(1, 99999), decidir(1, '5'), decidir(1, 2.5), decidir(1, -1)], Array(4).fill('invalido'));
});
