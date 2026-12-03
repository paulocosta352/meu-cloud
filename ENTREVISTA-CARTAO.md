# Meu Cloud — cartão de entrevista (2 min)

> Resumo do `ENTREVISTA-RESUMO.md`. Ler de cima para baixo: cada passo é uma frase a dizer.

## Passo 1 — O que é
Um **Google Drive pessoal**: ficheiros, fotos e vídeos da família guardados num PC em casa, sem pagar cloud.
Acede-se por uma app (Android e Web) a partir de qualquer sítio.

## Passo 2 — As linguagens (o quê e porquê)
| Linguagem / tecnologia | Onde | Em poucas palavras |
|---|---|---|
| **TypeScript** (Node 26) | Servidor | JavaScript com tipos: apanha erros antes de correr. O Node corre-o diretamente, sem build. |
| **Fastify** | Servidor | Framework HTTP rápido para a API. |
| **SQL / SQLite** | Base de dados | BD num só ficheiro, sem servidor à parte. Só guarda metadados; os ficheiros ficam no disco. |
| **Dart + Flutter** | App | Um só código para Android e Web (e no futuro iOS). |
| **Kotlin** (pouco) | Android nativo | Escolher pastas no Android (`MethodChannel`). |
| **Bash / PowerShell / YAML** | Scripts e CI | Verificações, instaladores e GitHub Actions. |

## Passo 3 — A arquitetura (em 3 frases)
1. Duas partes que só falam por **HTTP (API REST)**; toda a segurança está no servidor.
2. Servidor em **camadas**: rotas → serviço → repositório, com **injeção de dependências**.
3. App: ecrã → repositório → `ApiClient`; nos testes troca-se o `ApiClient` por um *fake*.

## Passo 4 — As metodologias
- **Testes automáticos em todo o lado:** ~3940 testes (Vitest no servidor, flutter_test na app, Chrome real para código web).
- **TDD nos bugs:** primeiro um teste que falha, depois a correção (ex.: o bug do tutorial).
- **CI/CD:** GitHub Actions corre análise e testes a cada mudança (Ubuntu e Windows) e gera os instaladores por *tag*.
- **Git com branches e Pull Requests:** cada funcionalidade num PR revisto antes do *merge*.
- **Medir antes de otimizar:** *benchmarks* antes e depois (ex.: Recentes 320 → 85 ms).
- **Road test manual:** 67 verificações num telemóvel real antes do *merge*: os testes provam o código, não a usabilidade.
- **Agentes de IA como equipa:** um agente escreve testes, outro revê; eu decido e verifico.
- **Segurança por desenho:** guardar hashes em vez de segredos, encriptação ponta a ponta no cofre.

## Passo 5 — O que a app faz (destaques)
Uploads retomáveis · backup automático de fotos · links públicos e partilhas · versões e Lixo ·
pesquisa dentro de PDFs/Word · fotos em cronologia e mapa · **cofre encriptado** (nem o servidor lê) ·
**backup encriptado e incremental** para S3/SFTP · saúde dos discos e alertas · instaladores para Windows, Linux e macOS.

## Passo 6 — Uma decisão de que me orgulho
**Uploads retomáveis:** o ponto onde continuar é o **tamanho do ficheiro no disco**, não um valor na BD,
por isso nunca fica dessincronizado; no fim um `rename` atómico garante que não há ficheiros meio escritos.

## Passo 7 — Um bug com história
O login na web falhava **sem erro**: o armazenamento seguro usa WebCrypto, que só existe em HTTPS.
*Lição:* o problema estava no ambiente, não no código.

## Passo 8 — Limitações (com honestidade)
Falta testar em hardware real (domínio e router, discos verdadeiros, backup num destino real),
assinar os instaladores e publicar nas lojas (iOS pelo Codemagic).
