# Conformidade legal

O que a lei exige ao meu-cloud para ser vendido, o que já está feito e o que falta. Estado em
2026-12-09.

> **Isto não é aconselhamento jurídico.** É um levantamento técnico para preparar a conversa
> com um advogado de direito digital, que deve rever tudo (e os textos da Licença e dos
> Termos) **antes da primeira venda**.

## O ponto de partida: quem é responsável por quê

O meu-cloud é **software que o cliente instala no seu próprio equipamento**. Isto define
quase tudo:

| Papel | Quem | Responde por |
| --- | --- | --- |
| **Fabricante / vendedor** | quem vende o meu-cloud | o **produto**: segurança, atualizações, garantia, licença |
| **Responsável pelo tratamento** (RGPD) | o **cliente** (administrador do servidor) | os dados das pessoas que usam o servidor dele |
| Utilizadores | as pessoas convidadas | o que guardam e partilham |

O vendedor **não aloja nem vê** os dados. Por isso não é "prestador de serviços de
alojamento" (Regulamento dos Serviços Digitais) nem subcontratante dos dados dos clientes.

## União Europeia

### 1. Cyber Resilience Act (Regulamento (UE) 2024/2847) — o mais importante
Aplica-se a todo o software com elementos digitais vendido na UE.

| Prazo | Obrigação | Estado |
| --- | --- | --- |
| **Já em vigor (11-09-2026)** | Reportar à ENISA/CSIRT, em 24 h, vulnerabilidades **exploradas ativamente** e incidentes graves | ⚠️ Processo escrito em [`SECURITY.md`](../../SECURITY.md); falta registar-se na plataforma de reporte da ENISA |
| 11-12-2027 | Segurança desde a conceção e por defeito | ✅ Em grande parte (ver [auditoria](../security-audit.md)): sem portas abertas desnecessárias, passwords cifradas, atualizações assinadas, HTTPS |
| 11-12-2027 | Avaliação de riscos documentada | ✅ Começada: [auditoria de segurança](../security-audit.md) |
| 11-12-2027 | Gestão de vulnerabilidades: contacto público, política de divulgação, correções sem custo | ✅ [`SECURITY.md`](../../SECURITY.md) e atualizações gratuitas; ⚠️ falta o email real |
| 11-12-2027 | **Período de suporte** declarado (em regra ≥ 5 anos) | ✅ Na Licença: 5 anos (`backend/src/legal/vendor.ts`) |
| 11-12-2027 | **SBOM** (lista de componentes) | ✅ Cada Release publica `meu-cloud-<versão>-sbom.cdx.json` (CycloneDX 1.5: pacotes npm com licenças + pacotes Dart) |
| 11-12-2027 | Atualizações de segurança separadas das funcionais quando possível | ⚠️ Hoje só há um canal: decidir |
| 11-12-2027 | Documentação técnica, declaração UE de conformidade, **marcação CE** | ❌ Falta (produto "por defeito": autoavaliação, sem organismo notificado) |
| 11-12-2027 | Instruções de utilização seguras para o cliente | ⚠️ `docs/install.md` e guia; juntar uma secção "Usar com segurança" |

### 2. RGPD (Regulamento (UE) 2016/679)
- **O cliente é o responsável** pelos dados do servidor dele. O meu-cloud dá-lhe as
  ferramentas: ✅ Termos e privacidade aceites por cada conta (versão e data guardadas), ✅
  apagar conta, ✅ descarregar ficheiros, ✅ cofre encriptado, ✅ backups encriptados,
  ✅ sem rastreio nem publicidade.
- **O vendedor trata poucos dados:** o IP do servidor quando procura atualizações (no GitHub)
  e os dados de vendas e suporte. ✅ Explicado na Licença; ⚠️ quando houver loja/suporte,
  falta a política de privacidade do site de vendas.
- ✅ Portabilidade: "A minha conta" → **Exportar os meus dados** descarrega um ZIP com a
  conta, os links (sem o endereço secreto), as partilhas, os favoritos, os pedidos, todos os
  ficheiros pessoais e o Cofre (encriptado, como está), em formatos abertos (JSON + ficheiros).
- ✅ Sem cookies: a app guarda só a sessão, a língua e o tema (estritamente necessários, sem
  banner de consentimento).

### 3. Responsabilidade por produtos defeituosos (Diretiva (UE) 2024/2853)
Passa a incluir **software** (transposição até 09-12-2026). Um defeito que cause, por
exemplo, **perda de dados** pode dar direito a indemnização e **não pode ser excluído** por
contrato.
- ✅ A Licença não tenta excluir esta responsabilidade.
- Proteção prática: testes automáticos, verificação dos backups, avisos claros, registo das
  correções. ⚠️ Considerar um **seguro de responsabilidade civil** profissional.

### 4. Consumidores: conteúdos digitais (Diretiva (UE) 2019/770; em PT, DL 84/2021)
- Garantia legal de conformidade e **dever de fornecer atualizações** durante o período
  esperado. ✅ Coberto pelo período de suporte.
- Venda à distância: **direito de livre resolução de 14 dias** (perde-se se o consumidor
  pedir para começar já e o reconhecer). ❌ Falta na página de venda.
- ❌ Em Portugal: identificação do vendedor no site, **Livro de Reclamações Eletrónico** e
  informação sobre resolução alternativa de litígios.

### 5. Acessibilidade (Ato Europeu de Acessibilidade, Diretiva (UE) 2019/882)
Em vigor desde 28-06-2025 para comércio eletrónico. Isenta **microempresas** (< 10 pessoas e
≤ 2 M€). Mesmo assim, a app segue as WCAG 2.1 AA: testes automáticos de contraste, tamanho
dos alvos e nomes dos botões em todos os ecrãs principais (tema claro e escuro). Ver a
[declaração de acessibilidade](accessibility.md). ⚠️ Falta a revisão manual com leitor de
ecrã (TalkBack, VoiceOver, NVDA), e a loja também tem de ser acessível.

### 6. Regulamento dos Serviços Digitais (DSA)
Não se aplica ao vendedor (não aloja conteúdos). O **cliente** que abra o servidor ao público
(links públicos) pode ter deveres de "alojamento"; os Termos já preveem a remoção de conteúdos
ilegais. ✅

## Resto do mundo

| Onde | O que pede | Estado |
| --- | --- | --- |
| **EUA** — exportação (EAR) | Software com encriptação: classificação **5D992 "mass market"**; em geral basta autoclassificação. A App Store pergunta isto | ⚠️ Fazer a autoclassificação e responder na App Store |
| EUA — privacidade | Leis estaduais (ex.: Califórnia, CCPA) aplicam-se a empresas grandes; o desenho "dados no cliente" já ajuda | ✅ por desenho |
| Reino Unido | UK GDPR, igual ao RGPD na prática | ✅ coberto pelos mesmos textos |
| Brasil | LGPD, parecida com o RGPD | ✅ coberto; ⚠️ traduzir para PT-BR se vender lá |
| Lojas de apps | Apple/Google exigem política de privacidade com URL e "rótulos" de privacidade | ❌ Falta quando as apps forem para as lojas |
| Sanções | Não vender a países/pessoas sancionados | ✅ Na Licença; ⚠️ a loja deve bloquear |

## Open source
- ✅ A app tem "Licenças de código aberto" (gerada pelo Flutter com todas as dependências).
- ✅ Servidor: cada instalador leva `THIRD-PARTY-NOTICES.txt` (Node.js e cada pacote npm, com o
  texto da licença), gerado por `packaging/third-party.mjs`.
- ✅ O Release **falha** se entrar uma dependência com copyleft forte (GPL/AGPL/SSPL) que
  obrigasse a abrir o código. Aceites: permissivas, MPL-2.0 e LGPL (o libvips do `sharp` é uma
  biblioteca à parte que o cliente pode substituir; o texto da LGPL vai nos avisos).

## O que foi feito nesta fase
- Textos da **Licença** e dos **Termos e privacidade** (PT e EN) em `backend/src/legal/`.
- Aceitação obrigatória: Licença + Termos no assistente; Termos no registo; contas antigas ou
  versão nova → ecrã de aceitação no login. Versão e data guardadas por conta.
- "A minha conta" → Termos, Licença e Licenças de código aberto.
- [`SECURITY.md`](../../SECURITY.md): como reportar falhas e o processo do CRA.

## Antes de vender (por ordem)
1. Preencher os dados do vendedor em `backend/src/legal/vendor.ts` (nome, NIF, morada,
   emails) e decidir o **período de suporte**.
2. **Advogado** revê a Licença, os Termos e este levantamento.
3. Registar a empresa/atividade e a conta na plataforma de reporte da ENISA.
4. ~~SBOM e `THIRD-PARTY-NOTICES` automáticos no workflow de Release~~ (feito).
5. Página de venda: identificação, preço, 14 dias, Livro de Reclamações, privacidade.
6. Documentação técnica + declaração UE de conformidade + marcação CE (até 11-12-2027).
7. ~~Exportar dados de uma conta num pacote (portabilidade)~~ (feito).
