# AGENTS.md — NERUDS Control Center

Guia para agentes de IA e desenvolvedores. Leia antes de qualquer mudança.

## O que é
Aplicativo Flutter (`app/`) + bridge FastAPI (`bridge/`) para operadores
alimentarem o portal neruds.org com fluxos guiados. Dois modos: **Simples**
(padrão, tarefas passo a passo) e **Avançado** (navegação completa + console
Copilot). Propostas de IA só avançam com aprovação humana e auditoria.

## Regras invioláveis
1. IA nunca publica sozinha: propõe, humano aprova/recusa. Rascunho é padrão.
2. Toda automação é reversível e registrada em trilha de auditoria.
3. Não alterar nem publicar em produção (neruds.org) sem aprovação explícita
   do Rafael. Merge em `main` não é deploy.
4. Nunca commitar segredos, `.env`, tokens, keystores, bancos runtime,
   planilhas institucionais brutas ou dados pessoais.
5. Não automatizar decisões da coordenação (autenticidade de itens, textos
   institucionais, validação de dados de pesquisadores, aprovação final).
6. Token de serviço do Muse: escopos mínimos (`proposals:create`,
   `proposals:result`), nunca aprova, revogável, hash em repouso.

## Arquitetura
- `app/` Flutter (Windows/Web/Android), modo persistido, fluxos guiados.
- `bridge/` FastAPI: auth delegada ao Drupal, missões, revisão, identidade,
  oportunidades, Copilot (`/copilot/proposals`, `/decision`, `/result`,
  `/audit`, `/copilot/service-tokens`).
- Drupal é a fonte de verdade de identidade/autorização; bridge não persiste
  senhas; sessões em memória com TTL.

## Comandos
```bash
cd app && flutter pub get && dart analyze lib test && flutter test
cd bridge && uv run pytest -q
```
Reverta mudanças em `app/pubspec.lock`/`analysis_options.yaml` geradas por
`pub get` se não forem o objeto do PR.

## Fluxo de trabalho
Issue → branch `feat|fix|docs|ops/<descricao>` → PR com testes e changelog →
revisão humana → merge. Releases por tag `vX.Y.Z` (SemVer), notas a partir do
CHANGELOG (Keep a Changelog). Nunca force-push em `main`.
