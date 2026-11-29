import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('saúde dos discos (rotas)', () => {
  let t: TestContext;
  let admin: TestUser;
  let ana: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    admin = await t.createUser('admin', 'admin');
    ana = await t.createUser('ana');
  });
  afterEach(async () => {
    await t.close();
  });

  const get = (url: string, who?: TestUser, headers: Record<string, string> = {}) =>
    t.app.inject({ url: `${API}/admin/health${url}`, headers: { ...who?.auth, ...headers } });
  const post = (url: string, who?: TestUser, headers: Record<string, string> = {}) =>
    t.app.inject({
      method: 'POST',
      url: `${API}/admin/health${url}`,
      headers: { ...who?.auth, ...headers },
    });

  const degraded = { name: 'tank', state: 'DEGRADED', capacityPercent: 10 };

  describe('permissões', () => {
    it('sem sessão devolve 401', async () => {
      expect((await get('')).statusCode).toBe(401);
      expect((await get('/alerts/count')).statusCode).toBe(401);
      expect((await post('/check')).statusCode).toBe(401);
    });

    it('um utilizador normal recebe 403', async () => {
      expect((await get('', ana)).statusCode).toBe(403);
      expect((await get('/alerts/count', ana)).statusCode).toBe(403);
      expect((await post('/check', ana)).statusCode).toBe(403);
    });
  });

  describe('GET /', () => {
    it('faz uma verificação se ainda não houve nenhuma', async () => {
      t.probes.source = 'smartctl';
      t.probes.poolList = [degraded];
      expect(t.container.healthService.snapshot).toBeNull();
      const res = await get('', admin);
      expect(res.statusCode).toBe(200);
      const body = res.json();
      expect(body.source).toBe('smartctl');
      expect(body.storageAvailable).toBe(true);
      expect(body.pools).toEqual([degraded]);
      expect(body.disks).toEqual([]);
      expect(body.space.length).toBeGreaterThanOrEqual(1);
      expect(typeof body.checkedAt).toBe('string');
      expect(body.alerts.active).toHaveLength(1);
      expect(body.alerts.resolved).toEqual([]);
    });

    it('depois disso devolve a última verificação sem ler os discos outra vez', async () => {
      const first = (await get('', admin)).json();
      t.probes.poolList = [degraded]; // mudança que só uma nova verificação veria
      const second = (await get('', admin)).json();
      expect(second.checkedAt).toBe(first.checkedAt);
      expect(second.pools).toEqual([]);
    });

    it('sem leitura possível dos discos devolve source null', async () => {
      const res = await get('', admin);
      expect(res.json().source).toBeNull();
      expect(res.json().disks).toEqual([]);
    });
  });

  describe('POST /check', () => {
    it('verifica de novo e devolve o resultado atualizado', async () => {
      await get('', admin);
      t.probes.poolList = [degraded];
      const res = await post('/check', admin);
      expect(res.statusCode).toBe(200);
      expect(res.json().pools).toEqual([degraded]);
      expect(res.json().alerts.active).toHaveLength(1);
    });

    it('os alertas resolvidos aparecem em resolved', async () => {
      t.probes.poolList = [degraded];
      await post('/check', admin);
      t.probes.poolList = [];
      const res = await post('/check', admin);
      expect(res.json().alerts.active).toEqual([]);
      expect(res.json().alerts.resolved).toHaveLength(1);
    });
  });

  describe('GET /alerts/count', () => {
    it('devolve zeros quando não há alertas', async () => {
      const res = await get('/alerts/count', admin);
      expect(res.statusCode).toBe(200);
      expect(res.json()).toEqual({ warning: 0, critical: 0 });
    });

    it('conta os alertas ativos por gravidade', async () => {
      t.probes.poolList = [degraded, { name: 'b', state: 'ONLINE', capacityPercent: 85 }];
      await post('/check', admin);
      expect((await get('/alerts/count', admin)).json()).toEqual({ warning: 1, critical: 1 });
    });

    it('não faz verificação por si', async () => {
      await get('/alerts/count', admin);
      expect(t.container.healthService.snapshot).toBeNull();
    });
  });

  describe('língua', () => {
    it('Accept-Language en devolve as mensagens em inglês', async () => {
      t.probes.poolList = [degraded];
      const res = await get('', admin, { 'accept-language': 'en' });
      expect(res.json().alerts.active[0].message).toBe(
        'ZFS pool tank is DEGRADED: one of the disks failed',
      );
    });

    it('sem Accept-Language devolve português', async () => {
      t.probes.poolList = [degraded];
      const res = await get('', admin);
      expect(res.json().alerts.active[0].message).toContain('tank');
      expect(res.json().alerts.active[0].message).not.toContain('ZFS pool');
    });

    it('POST /check também respeita Accept-Language', async () => {
      t.probes.poolList = [degraded];
      const res = await post('/check', admin, { 'accept-language': 'en' });
      expect(res.json().alerts.active[0].message).toContain('ZFS pool tank');
    });
  });

  describe('migração 15', () => {
    it('a tabela health_alerts existe e recusa duas ativas com a mesma chave', () => {
      const insert = () =>
        t.container.db
          .prepare(
            `INSERT INTO health_alerts (key, severity, message_key, params, first_seen, last_seen)
             VALUES ('k', 'warning', 'm', '{}', 'x', 'x')`,
          )
          .run();
      insert();
      expect(insert).toThrow();
    });

    it('permite repetir a chave se a anterior estiver resolvida', () => {
      const db = t.container.db;
      db.prepare(
        `INSERT INTO health_alerts (key, severity, message_key, params, first_seen, last_seen, resolved_at)
         VALUES ('k', 'warning', 'm', '{}', 'x', 'x', 'y')`,
      ).run();
      expect(() =>
        db
          .prepare(
            `INSERT INTO health_alerts (key, severity, message_key, params, first_seen, last_seen)
             VALUES ('k', 'warning', 'm', '{}', 'x', 'x')`,
          )
          .run(),
      ).not.toThrow();
    });

    it('recusa gravidade inválida', () => {
      expect(() =>
        t.container.db
          .prepare(
            `INSERT INTO health_alerts (key, severity, message_key, params, first_seen, last_seen)
             VALUES ('k', 'info', 'm', '{}', 'x', 'x')`,
          )
          .run(),
      ).toThrow();
    });
  });
});
