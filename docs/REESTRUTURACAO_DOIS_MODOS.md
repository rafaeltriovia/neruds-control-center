# Reestruturação em dois modos — Simples e Avançado (com Muse)

Proposta e primeira fatia implementada na branch `feat/dois-modos-muse`.
Princípios que continuam valendo (docs/ROADMAP.md): Drupal é a fonte de
verdade; extensionista sem SSH; IA nunca publica automaticamente; automação
auditável e reversível; UX para baixo domínio de TI.

## 1. Diagnóstico: o que é fraco hoje para o dia a dia

O Control Center já tem as peças certas (auth Drupal, snapshot/lacunas,
rascunhos com revisão, missões, oportunidades, identidade, ops/backup), mas
a experiência ainda é de "painel de sistema", não de "ferramenta de
trabalho":

- **A navegação expõe a arquitetura, não a tarefa.** Início, Conteúdo,
  Inventário, Monitoramento, Oportunidades e Administração são nomes de
  módulos. Quem entra pela primeira vez precisa traduzir "quero escrever
  uma notícia" para "Conteúdo", e "quero completar uma publicação" para
  "Inventário".
- **Todo mundo vê tudo.** Extensionista em rodízio, com pouco domínio de
  TI, enxerga monitoramento de infraestrutura e oportunidades (RSS) mesmo
  quando seu trabalho do dia é uma ficha só. Isso gera medo de clicar
  errado e pedidos de ajuda evitáveis.
- **O Início informa, mas não conduz.** Há painel de atenção e próxima
  ação recomendada (avanço real), porém cercados de cartões, números do
  portal e notícias recentes competindo pela atenção. Falta a pergunta
  simples: "o que você quer fazer hoje?", com poucas respostas grandes.
- **Linguagem de sistema vaza para a tela.** Termos como snapshot,
  lacunas, bundle, fila e status técnicos aparecem onde bastaria "o que
  falta nesta ficha" e "aguardando revisão".
- **A IA não tem um lugar seguro no fluxo.** O Muse já pesquisa,
  enriquece publicações e prepara correções fora do app, mas o registro
  disso vive em conversa e planilha. Sem uma caixa de propostas com
  aprovação humana e auditoria, usar IA no portal depende de confiança
  informal — o oposto do princípio "auditável e reversível".
- **Permissão e interface estão misturadas.** Hoje quem não pode revisar
  ainda navega pelas mesmas telas de quem pode. A interface deveria
  mostrar menos para quem precisa de menos, sem virar mecanismo de
  segurança (segurança continua no Drupal/bridge).

## 2. Personas

| Persona | Quem é | Precisa | Não precisa ver |
|---|---|---|---|
| Extensionista | Bolsista/operador em rodízio, pouca experiência digital | Criar notícia, continuar rascunho, completar ficha, saber a próxima pendência, pedir ajuda | Monitoramento, ops, RSS, administração, console de IA |
| Revisor(a) | Pessoa A/B da revisão cruzada | Fila de revisão, comparar proposta x fonte, aprovar/devolver com justificativa | Infraestrutura, contas |
| Coordenação | Valida, prioriza, publica | Tudo do revisor + publicar, contas, saúde do serviço, aprovar propostas do Muse | SSH, banco, deploy manual |
| Avançado(a) | Operador técnico (ex.: Rafael) usando Muse | Tudo + registrar propostas do Muse, acompanhar execução e auditoria, operar com escopo mínimo | Credenciais expostas, publicação automática |

## 3. Modo Simples (padrão)

Para extensionista e qualquer pessoa com pouca experiência digital.

- **Início = "O que você quer fazer hoje?"** com cartões grandes de
  tarefas do dia a dia, ligando às páginas existentes:
  Criar uma notícia · Continuar um rascunho · Completar uma publicação ·
  Ver minhas pendências · Pedir ajuda ou revisão.
- **Navegação curta:** Início, Conteúdo, Inventário. Monitoramento,
  Oportunidades, Muse e Administração somem (não são bloqueados por
  segurança; só não poluem a tela).
- **Regras de linguagem e forma:** botões grandes (alvo ≥ 48px, já é o
  padrão do tema), uma decisão por tela, frases curtas em linguagem
  comum, sempre dizer o próximo passo e o que acontece depois
  ("vira um rascunho para a equipe revisar", "nada é publicado sem
  revisão").
- **Erros acolhedores:** manter o texto digitado, dizer o que fazer em
  seguida, nunca mostrar código de erro como mensagem principal.
- **Continuidade:** onboarding e painel de atenção continuam no Início,
  abaixo das tarefas, para quem quer o contexto.

## 4. Modo Avançado

Para revisor, coordenação e operador técnico.

- Tudo do Simples, com o Início completo atual (atenção, inventário,
  oportunidades, portal agora).
- Navegação completa: + Monitoramento, Oportunidades, **Muse** e
  Administração (esta continua só para quem tem `can_admin_users`).
- **Console Muse** (`app/lib/copilot_page.dart`): lista propostas por
  status (pendentes, aprovadas, recusadas, executadas, falharam), mostra
  tipo, risco, descrição, quem propôs/decidiu e justificativas; aprovar
  ou recusar exige passar pelo diálogo que deixa claro que **aprovar não
  executa nem publica nada na hora**.
- A alternância Simples/Avançado fica visível no topo do app e explicada
  na Administração. Modo é preferência de interface, **não permissão**:
  trocar de modo não libera nada que a conta já não podia fazer.

## 5. Modelo de segurança da integração Muse

Fluxo obrigatório, sem atalhos:

```text
Muse propõe  ->  humano aprova/recusa  ->  execução com escopo mínimo
     ^                                                    |
     └──────────── resultado + auditoria imutável <───────┘
```

1. **Muse propõe.** Uma proposta é um registro na bridge
   (`POST /copilot/proposals`): tipo (lista curta e fechada), título,
   descrição em linguagem comum, payload estruturado e nível de risco.
   O payload é guardado com hash SHA-256 para detectar alteração entre
   proposta e execução.
2. **Humano decide.** Só quem pode revisar (`can_review`) aprova ou
   recusa, com justificativa (obrigatória na recusa). Extensionista não
   cria, não lista e não decide propostas (403).
3. **Execução fora da bridge, com escopo mínimo.** Nesta fatia a bridge
   **não executa nada**: proposta aprovada fica
   `aprovada_para_execucao`. Quem executa (Muse/operador) usa as
   credenciais e permissões normais do portal, limitadas ao tipo da
   proposta, e o padrão é sempre **rascunho**: criar/editar conteúdo não
   publicado. Publicar continua sendo ato humano separado, pelo fluxo
   de revisão/publicação que já existe.
4. **Resultado registrado.** `POST /copilot/proposals/{id}/result` marca
   `executada` ou `falhou`, com nota (o que foi feito, onde, como
   desfazer). Sem registro de resultado, a proposta aprovada fica
   visível como pendência de fechamento.
5. **Auditoria imutável.** Toda transição gera evento append-only em
   `copilot_audit` (criada, aprovada, recusada, executada, falhou), com
   ator e horário. `GET /copilot/audit` expõe a trilha para a
   coordenação. Eventos nunca são editados nem apagados pela API.
6. **Rollback.** Como o padrão é rascunho e cada execução registra o
   que tocou (ids/URLs na nota de resultado), desfazer é: apagar/arquivar
   o rascunho ou restaurar o campo anterior registrado no payload.
   Tipos de proposta que não têm rollback claro não entram na lista.
7. **Limites duros:** IA nunca publica automaticamente; proposta de
   tipo desconhecido é recusada pela bridge; segredos nunca vão no
   payload; produção só é tocada dentro de uma proposta aprovada e com
   o mesmo gate humano de qualquer publicação.

## 6. O que as fatias entregam

### Onda 3 (entregue nesta branch)

- **Token de serviço do Muse**: a coordenação cria na tela Muse
  (modo Avançado, seção "Acesso do Muse") um acesso com nome e validade
  padrão de 90 dias (teto 365). O segredo (`ncc_svc_...`) aparece **uma
  única vez**; a bridge guarda só o hash SHA-256, compara em tempo
  constante e registra criação, uso e revogação na auditoria.
- **Escopos fechados e mínimos**: `proposals:create` e
  `proposals:result`. Com o token, o Muse registra propostas (que
  nascem pendentes, como as demais) e resultados de propostas já
  aprovadas por uma pessoa. O token **não** aprova/recusa, não lista
  propostas, não gerencia tokens e não acessa nenhum outro endpoint
  (403 fora de escopo; 401 se inválido, expirado ou revogado), com
  limite de 60 requisições/minuto por token (429).
- Na auditoria, o ator é `muse (serviço: <nome do token>)`.
- Como o Muse usa (exemplo com placeholder, nunca commitar segredo):

  ```bash
  curl -X POST "$BRIDGE/copilot/proposals" \
    -H "Authorization: Bearer ncc_svc_<segredo-guardado-no-cofre>" \
    -H "Content-Type: application/json" \
    -d '{"kind":"completar_publicacao","title":"...","description":"...","payload":{},"risk":"baixo"}'
  ```

### Onda 2 (entregue nesta branch)

- **Modo persistido** entre aberturas (`shared_preferences`): a abertura
  restaura o último modo; sem nada salvo, Simples. O override
  `--dart-define=NERUDS_APP_MODE` continua mandando em build de bancada.
- **Fluxos guiados** (`app/lib/simple_flows.dart`), uma decisão por tela,
  "Passo X de Y", botões grandes e linguagem comum:
  - *Criar uma notícia*: título → texto → conferir → confirmação →
    rascunho para revisão (nunca publica direto; foto entra depois, com
    a revisão, pois o serviço atual não recebe imagem);
  - *Completar uma publicação*: lista do que falta por publicação
    (serviço de lacunas existente) e tela do que preencher, com abertura
    da ficha no portal;
  - *Minhas pendências*: rascunhos próprios aguardando ajuste/revisão +
    tarefas do inventário atribuídas à conta, numa lista só, com estado
    vazio amigável.
- Nenhum endpoint novo na bridge e nenhuma permissão nova: extensionista
  continua sem publicar.

### Onda 1

- Este documento.
- Bridge: `copilot_store.py` (SQLite no mesmo banco das missões, padrão
  dos outros stores) + endpoints `POST/GET /copilot/proposals`,
  `POST /copilot/proposals/{id}/decision`,
  `POST /copilot/proposals/{id}/result`, `GET /copilot/audit`, com
  testes (`bridge/tests/test_copilot.py`).
- App: `app_mode.dart` (enum + controlador), alternância visível,
  Início Simples com tarefas guiadas, navegação por modo e
  `copilot_page.dart` consumindo os endpoints novos.

## 7. Roadmap em ondas, com gates

| Onda | Entrega | Gate para avançar |
|---|---|---|
| 1 (esta) | Dois modos + caixa de propostas do Muse com aprovação e auditoria | Testes da bridge verdes; revisão do PR; conferência visual do app |
| 2 (entregue) | Persistir o modo entre aberturas; tarefas guiadas passo a passo (assistente de notícia, completar publicação, minhas pendências) | Extensionista real completa uma tarefa sem ajuda em teste acompanhado |
| 3 (entregue) | Muse registra propostas direto (token de serviço com escopo só de proposta/resultado, sem sessão humana) | Revisão de segurança do token feita na entrega; rate-limit e expiração do token ativos; expiração de propostas pendentes fica para a onda 4 |
| 4 | Execução assistida de tipos de baixo risco (ex.: criar rascunho) pela bridge, sempre gerando rascunho | Backup/restore testado; rollback demonstrado; aprovação da coordenação por tipo |
| 5 | Publicação continua manual; avaliar fila única de decisões (revisão de notícia + propostas Muse) | Métricas de tempo de decisão e de retrabalho da equipe |

Fora de escopo permanente: publicação automática por IA, acesso SSH para
extensionista, transformar o app em segundo CMS.
