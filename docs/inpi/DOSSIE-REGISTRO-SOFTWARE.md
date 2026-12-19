# Dossiê de aptidão — Registro de Programa de Computador (INPI)
> Preparação apenas. Nada foi protocolado. O protocolo é ato do titular.

## Identificação
- Título: NERUDS Control Center
- Versão objeto: v1.0.0 (tag de release correspondente)
- Linguagens/ambiente: Dart/Flutter (app multiplataforma) e Python/FastAPI (bridge)
- Campo de aplicação: gestão editorial assistida de portal institucional,
  fluxos guiados para operadores, propostas de IA com aprovação humana
- Resumo funcional: aplicativo em dois modos (Simples guiado e Avançado) e
  bridge que integra ao Drupal do portal, com missões, revisão, identidade de
  extensionistas, radar de oportunidades e console Copilot auditado.

## Autores e titular (preencher — não inventar)
- Autor(es): nome completo, CPF, nacionalidade, profissão, endereço — [Rafael/coordenação]
- Titular: pessoa física ou jurídica, CNPJ se houver — [definir: UFT/NERUDS/TrioVia?]
- Vínculo empregatício/cessão de direitos, se aplicável — [documentar]
- Data de criação/publicação anterior, se houver — [confirmar]

## Depósito do código-fonte
O INPI exige o resumo digital (hash) do código-fonte na petição eletrônica
(e-Software), gerado a partir dos arquivos depositados. Procedimento:
1. Congelar a versão na tag v1.0.0.
2. Gerar o manifesto: `git ls-files app bridge | sort | xargs sha256sum > SHA256SUMS.txt`
   (o workflow de release já anexa esse manifesto).
3. Gerar o hash consolidado conforme a ferramenta/instrução vigente do INPI
   no ato do protocolo e guardar cópia íntegra do fonte da tag.
Manifesto/hash desta preparação: gerar após autorização de processar o repo
e congelamento da tag — não calculado aqui para não divergir do depósito.

## Checklist do titular
- [ ] Definir autores e titular e reunir documentos/cessões
- [ ] Conta gov.br e cadastro no INPI (e-INPI) do titular/representante
- [ ] Emitir e pagar a GRU do serviço de registro de programa de computador
      (conferir valor vigente na tabela oficial do INPI)
- [ ] Preencher a petição no e-Software com os dados acima e o hash do fonte
- [ ] Acompanhar exigências/publicação na RPI e guardar o certificado
