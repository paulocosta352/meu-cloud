# Declaração de acessibilidade — Meu Cloud

Última revisão: 2026-12-14.

O Meu Cloud (app web, Android, iOS, Windows, macOS e Linux) procura cumprir as
**WCAG 2.1, nível AA**, a norma usada pelo Ato Europeu de Acessibilidade
(Diretiva (UE) 2019/882) e pela EN 301 549.

## Estado

**Parcialmente conforme.** Os pontos verificados estão abaixo, e as limitações
conhecidas estão na secção seguinte.

### O que está verificado

Os testes automáticos em `frontend/test/accessibility/guidelines_test.dart` correm em
todas as alterações. Correm em tema claro e escuro, nos ecrãs de login, registo,
assistente de instalação, ficheiros (lista e grelha), A minha conta, Fotos, Cofre,
Definições do servidor, Atualizações, aceitação dos Termos e partilha pública.

| Critério WCAG                  | Como                                                                              |
| ------------------------------ | --------------------------------------------------------------------------------- |
| 1.4.3 Contraste (mínimo)       | Regra `textContrastGuideline` do Flutter: texto com contraste ≥ 4,5:1 (3:1 grande) |
| 2.5.5 / 2.5.8 Tamanho do alvo  | Regras de alvo de toque Android (48 px) e iOS (44 pt)                             |
| 4.1.2 Nome, função, valor      | Regra `labeledTapTargetGuideline`: todos os botões e caixas têm nome              |
| 1.1.1 Conteúdo não textual     | Botões só com ícone têm dica; miniaturas e marcadores do mapa têm descrição       |
| 3.1.1 Língua da página         | O `<html lang>` da app web segue a língua do browser (pt/en)                      |
| 1.4.4 Redimensionar texto      | A app respeita o tamanho de letra do sistema (sem limite fixo)                    |
| Temas claro e escuro           | As regras acima correm nos dois temas                                             |

Além disso:

- **Leitores de ecrã:** a app usa a semântica nativa do Flutter (TalkBack, VoiceOver,
  NVDA/JAWS na web através da árvore de acessibilidade).
- **Sem WebGL:** quando o browser não consegue mostrar a app, aparece um aviso em
  texto em vez de uma página em branco.

## Limitações conhecidas

- **Revisão manual com leitor de ecrã:** ainda não foi feita de ponta a ponta. Por
  fazer: TalkBack, VoiceOver e NVDA.
- **Estados não verificados:** os testes automáticos não cobrem diálogos abertos,
  menus, mensagens de erro nem ecrãs estreitos (telemóvel em modo retrato) da lista
  de ficheiros.
- **Pré-visualizações:** o leitor de vídeo e as pré-visualizações de documentos
  dependem dos controlos do sistema e da qualidade do ficheiro original. Não há
  legendas automáticas.
- **Mapa das Fotos:** os mosaicos do mapa vêm de um serviço externo e não são
  descritos. Os marcadores são anunciados como "N fotos neste local".

## Contacto

Para comunicar um problema de acessibilidade, escreva para [EMAIL DE CONTACTO]
(definido em `backend/src/legal/vendor.ts`). Respondemos em até 30 dias.
