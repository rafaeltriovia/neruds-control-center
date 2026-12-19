# NVIDIA NIM no NERUDS Control Center

A TrioVia entrou no NVIDIA Developer Program e foi aprovada/inscrita no
Inception. Isso libera, sem custo para prototipação:

- **NIM API hospedada** (build.nvidia.com): modelos abertos (Llama, Nemotron,
  DeepSeek, Qwen etc.) por endpoint compatível com OpenAI
  `https://integrate.api.nvidia.com/v1`, com chave `nvapi-...`. O tier gratuito
  é para pesquisa/desenvolvimento/testes, com limite de requisições por minuto
  (ordem de dezenas de RPM) e créditos iniciais de inferência — suficiente
  para o volume dos operadores, insuficiente para lote massivo.
- **Containers NIM** baixáveis para rodar modelos localmente (exige GPU NVIDIA).
- **SDKs/bibliotecas** e cursos gratuitos do DLI/Academy.

## Como o Control Center usa (regras inegociáveis)

A IA **propõe**, o humano **aprova ou recusa**, rascunho é o padrão e toda
sugestão entra na trilha de auditoria. O provedor nunca publica nem altera o
portal. Casos de uso previstos, nesta ordem:

1. Sugestão de metadados de publicações (área, linha, palavras-chave, tipo) —
   justamente o gargalo de taxonomia identificado.
2. Resumo curto para cartões.
3. Embeddings/busca semântica de publicações.
4. OCR/visão de capas e moderação assistida (modelos de visão do catálogo).

Arquitetura: `bridge/ai_provider.py` define a interface `AIProvider`; a
implementação `NvidiaNimProvider` é **opcional e desativada por padrão**.
Sem configuração, `get_provider()` retorna `None` e tudo funciona como hoje.

## Passo a passo para o Rafael ativar

1. Entrar em build.nvidia.com com a conta do Developer Program e gerar uma
   API key (`nvapi-...`). **Não colar a chave em chat, issue ou commit.**
2. Guardar a chave no cofre seguro e configurá-la só no ambiente do bridge:
   `NERUDS_AI_PROVIDER=nvidia-nim` e `NVIDIA_API_KEY=<chave>`.
3. Opcional: `NVIDIA_NIM_MODEL` / `NVIDIA_NIM_EMBED_MODEL` para trocar modelos.
4. Reiniciar o bridge e validar com uma publicação de teste, conferindo a
   sugestão como proposta no fluxo de aprovação existente.

Limites honestos: tier gratuito pode limitar (429) e os termos são de
pesquisa/desenvolvimento; para produção contínua, avaliar AI Enterprise ou
manter o Muse como provedor principal e o NIM como acelerador de protótipos.
