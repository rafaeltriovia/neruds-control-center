# Segurança e aprovação humana
Modelo de ameaças resumido: credencial vazada, proposta de IA maliciosa/errada,
operador sem experiência, automação irreversível.
Controles: Drupal como fonte de identidade; bridge sem persistir senhas;
sessões com TTL; rascunho padrão; decisão humana obrigatória para publicar;
auditoria append-only de propostas/decisões/resultados; token de serviço com
escopos mínimos, hash em repouso, rate-limit e revogação; segredos fora do Git.
