import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AppError } from '../../src/errors/app-error.ts';
import type { UpdateStatus } from '../../src/modules/updates/updates.service.ts';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

// SEGURANÇA: o serviço de atualizações é simulado (spyOn). Nada de rede nem de instaladores.

const BASE = `${API}/admin/updates`;

const STATUS: UpdateStatus = {
  currentVersion: '1.0.0',
  latest: { version: '2.0.0', publishedAt: '2026-12-01T00:00:00.000Z', notes: 'novo' },
  updateAvailable: true,
  canInstall: true,
  installKind: 'deb',
  auto: false,
  checkedAt: null,
  state: 'idle',
  error: null,
};

describe('atualizações (rotas)', () => {
  let t: TestContext;
  let admin: TestUser;
  let ana: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    admin = await t.createUser('admin', 'admin');
    ana = await t.createUser('ana');
  });

  afterEach(async () => {
    vi.restoreAllMocks();
    await t.close();
  });

  const req = (
    who: TestUser | null,
    method: 'GET' | 'POST' | 'PUT',
    url: string,
    payload?: object,
  ) =>
    t.app.inject({
      method,
      url: `${BASE}${url}`,
      headers: { ...who?.auth },
      ...(payload ? { payload } : {}),
    });

  const routes = [
    ['GET', ''],
    ['POST', '/check'],
    ['POST', '/install'],
    ['PUT', '/settings'],
  ] as const;

  it.each(routes)('%s %s sem sessão dá 401', async (method, url) => {
    expect((await req(null, method, url, { auto: true })).statusCode).toBe(401);
  });

  it.each(routes)('%s %s por um não-admin dá 403 e não chama o serviço', async (method, url) => {
    const svc = t.container.updatesService;
    const spies = [vi.spyOn(svc, 'check'), vi.spyOn(svc, 'install'), vi.spyOn(svc, 'setAuto')];
    expect((await req(ana, method, url, { auto: true })).statusCode).toBe(403);
    for (const s of spies) expect(s).not.toHaveBeenCalled();
  });

  it('o admin vê o estado, sem ter procurado ainda', async () => {
    const res = await req(admin, 'GET', '');
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({
      latest: null,
      updateAvailable: false,
      auto: false,
      state: 'idle',
    });
  });

  it('POST /check devolve o estado após procurar', async () => {
    const spy = vi.spyOn(t.container.updatesService, 'check').mockResolvedValue(STATUS);
    const res = await req(admin, 'POST', '/check');
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ updateAvailable: true, latest: { version: '2.0.0' } });
    expect(spy).toHaveBeenCalledOnce();
  });

  it('POST /check propaga o erro de assinatura inválida (502)', async () => {
    vi.spyOn(t.container.updatesService, 'check').mockRejectedValue(
      new AppError('UPDATE_BAD_SIGNATURE'),
    );
    const res = await req(admin, 'POST', '/check');
    expect(res.statusCode).toBe(502);
  });

  it('POST /install responde 202 com o estado', async () => {
    const spy = vi
      .spyOn(t.container.updatesService, 'install')
      .mockResolvedValue({ ...STATUS, state: 'installing' });
    const res = await req(admin, 'POST', '/install');
    expect(res.statusCode).toBe(202);
    expect(res.json()).toMatchObject({ state: 'installing' });
    expect(spy).toHaveBeenCalledOnce();
  });

  it('POST /install sem atualização disponível dá 409', async () => {
    vi.spyOn(t.container.updatesService, 'install').mockRejectedValue(new AppError('UPDATE_NONE'));
    expect((await req(admin, 'POST', '/install')).statusCode).toBe(409);
  });

  it('PUT /settings liga e desliga a instalação automática', async () => {
    const on = await req(admin, 'PUT', '/settings', { auto: true });
    expect(on.statusCode).toBe(200);
    expect(on.json().auto).toBe(true);
    expect((await req(admin, 'GET', '')).json().auto).toBe(true);
    const off = await req(admin, 'PUT', '/settings', { auto: false });
    expect(off.json().auto).toBe(false);
  });

  it.each([{}, { auto: 'sim' }])('PUT /settings recusa o corpo %j', async (body) => {
    expect((await req(admin, 'PUT', '/settings', body)).statusCode).toBe(400);
  });
});
