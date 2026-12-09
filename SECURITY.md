# Segurança do meu-cloud

## Reportar uma falha de segurança

Se encontrares uma vulnerabilidade, **não abras um issue público**. Envia os detalhes para
**[EMAIL PARA FALHAS DE SEGURANÇA]** (o mesmo de `backend/src/legal/vendor.ts`), com:

- a versão do meu-cloud e o sistema (Windows, Linux, macOS);
- os passos para reproduzir e o impacto que vês;
- se quiseres, o teu nome para os agradecimentos.

**O que prometemos:**
- Resposta a confirmar a receção em **3 dias úteis**.
- Avaliação e prazo de correção em **10 dias úteis**.
- Correção gratuita para todas as versões dentro do período de suporte, publicada como
  atualização assinada.
- Divulgação coordenada: publicamos os detalhes depois de a correção estar disponível (em
  regra até 90 dias), com o teu crédito se quiseres.

## Versões suportadas

Cada versão recebe atualizações de segurança durante **5 anos** a contar da compra (ver a
Licença). Recomendamos usar sempre a versão mais recente (Mais → Definições do servidor →
Atualizações).

## Processo interno (Cyber Resilience Act)

1. **Receber e registar** cada reporte (data, versão, gravidade CVSS).
2. **Vulnerabilidade explorada ativamente ou incidente grave:** alerta inicial à ENISA/CSIRT
   nacional na plataforma única de reporte em **24 h**, notificação em **72 h** e relatório
   final em **14 dias** depois de haver correção (incidentes graves: 1 mês).
3. Corrigir, testar e publicar a atualização (workflow de Release, assinada).
4. Avisar os clientes (aviso de atualização na app e notas da versão).
5. Registar em [`docs/security-audit.md`](docs/security-audit.md).

Ver também: [conformidade legal](docs/legal/compliance.md).
