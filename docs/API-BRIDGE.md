# API do bridge (resumo)
Base local do bridge FastAPI; autenticação delegada ao Drupal, bearer temporário.
- Copilot: `POST/GET /copilot/proposals`, `POST /copilot/proposals/{id}/decision`,
  `POST /copilot/proposals/{id}/result`, `GET /copilot/audit`
- Token de serviço: `POST/GET/DELETE /copilot/service-tokens` (coordenação;
  escopos `proposals:create`/`proposals:result`, expiração padrão 90 dias)
- Identidade/missões/revisão/oportunidades: ver rotas em `bridge/main.py` e
  CHANGELOG. Extensionista recebe 403 nas rotas de decisão do Copilot.
