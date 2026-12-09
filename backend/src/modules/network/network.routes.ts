import { Readable } from 'node:stream';
import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import { AppError } from '../../errors/app-error.ts';
import type { AuthGuards } from '../../http/auth-guards.ts';
import { testInternet } from './network.service.ts';

/** Tamanho máximo de um teste de velocidade entre a app e o servidor. */
const MAX_TEST_BYTES = 200 * 1024 * 1024;
const CHUNK = Buffer.alloc(256 * 1024);

/** Dados de teste em stream (zeros; não ocupam memória nem disco). */
function testStream(total: number): Readable {
  let sent = 0;
  return new Readable({
    read() {
      if (sent >= total) {
        this.push(null);
        return;
      }
      const n = Math.min(CHUNK.length, total - sent);
      sent += n;
      this.push(n === CHUNK.length ? CHUNK : CHUNK.subarray(0, n));
    },
  });
}

/**
 * /api/v1/network — teste de velocidade entre a app e o servidor (qualquer pessoa com sessão)
 * e, só para o admin, o tráfego em tempo real e o teste de internet do servidor.
 */
export function networkRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { networkMonitor: monitor } = container;
    app.addHook('onRequest', guards.authenticate);
    // O envio de teste chega em bruto e é só contado (não fica em lado nenhum).
    app.addContentTypeParser('application/octet-stream', (_request, payload, done) => {
      done(null, payload);
    });

    // A app descarrega isto e mede quanto tempo demorou.
    // Sem limite, uma conta podia repetir o teste sem parar e ocupar a ligação toda.
    const speedtestLimit = { rateLimit: { max: 20, timeWindow: '1 minute' } };

    app.get<{ Querystring: { bytes: number } }>(
      '/speedtest/download',
      {
        config: speedtestLimit,
        schema: {
          querystring: {
            type: 'object',
            additionalProperties: false,
            properties: {
              bytes: { type: 'integer', minimum: 1, maximum: MAX_TEST_BYTES, default: 10_000_000 },
            },
          },
        },
      },
      async (request, reply) =>
        reply
          .header('Content-Type', 'application/octet-stream')
          .header('Content-Length', request.query.bytes)
          .header('Cache-Control', 'no-store')
          .send(testStream(request.query.bytes)),
    );

    // A app envia isto; o servidor conta os bytes e diz quanto tempo demoraram a chegar.
    app.put('/speedtest/upload', { config: speedtestLimit }, async (request) => {
      const t0 = performance.now();
      let bytes = 0;
      for await (const chunk of request.body as Readable) {
        bytes += (chunk as Buffer).length;
        if (bytes > MAX_TEST_BYTES) throw new AppError('FILE_TOO_LARGE');
      }
      return { bytes, serverMs: Math.round(performance.now() - t0) };
    });

    app.get('/traffic', { onRequest: [guards.requireAdmin] }, async () => monitor.traffic());

    app.post(
      '/internet-test',
      {
        onRequest: [guards.requireAdmin],
        config: { rateLimit: { max: 3, timeWindow: '1 minute' } },
      },
      async () => {
        try {
          return await testInternet();
        } catch {
          throw new AppError('INTERNET_TEST_FAILED');
        }
      },
    );
  };
}
