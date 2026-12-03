import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import type { AccessSettings } from '../modules/access/access.service.ts';
import type { UpdatesSettings } from '../modules/updates/updates.service.ts';

/** O que o servidor guarda sozinho (não é preciso escrever nada num .env). */
export interface SavedSettings {
  /** Pasta do armazenamento escolhida no assistente inicial (ou ao mudar de disco). */
  storageDir?: string;
  /** Segredo dos tokens, gerado na primeira vez que o servidor arranca. */
  jwtSecret?: string;
  /** Depois de mudar de disco: onde ficou a cópia antiga (intacta) e quando se mudou. */
  previousStorageDir?: string | null;
  migratedAt?: string | null;
  /** Acesso de fora de casa (Tailscale, domínio público, porta HTTPS). */
  access?: Partial<AccessSettings>;
  /** Atualizações do servidor (instalar sozinho de madrugada ou só avisar). */
  updates?: Partial<UpdatesSettings>;
}

/**
 * `<CONFIG_DIR>/settings.json`: definições que o servidor gere sozinho, FORA do armazenamento
 * (é aqui que diz onde o armazenamento está). As variáveis de ambiente têm prioridade: quem
 * usa um .env ou Docker continua a mandar. Escrita atómica (ficheiro temporário + rename).
 */
export class SettingsFile {
  readonly dir: string;
  readonly file: string;

  constructor(dir: string) {
    this.dir = dir;
    this.file = path.join(dir, 'settings.json');
  }

  read(): SavedSettings {
    try {
      const data = JSON.parse(fs.readFileSync(this.file, 'utf8')) as SavedSettings;
      return typeof data === 'object' && data !== null ? data : {};
    } catch {
      return {};
    }
  }

  save(changes: SavedSettings): SavedSettings {
    const next = { ...this.read(), ...changes };
    fs.mkdirSync(this.dir, { recursive: true });
    const tmp = `${this.file}.tmp`;
    // 0o600: só o utilizador do servidor lê (tem o segredo dos tokens).
    fs.writeFileSync(tmp, `${JSON.stringify(next, null, 2)}\n`, { mode: 0o600 });
    fs.renameSync(tmp, this.file);
    return next;
  }

  /** O segredo dos tokens; cria um aleatório (48 bytes) se ainda não existir. */
  ensureJwtSecret(): string {
    const saved = this.read().jwtSecret;
    if (saved && saved.length >= 32) return saved;
    return this.save({ jwtSecret: crypto.randomBytes(48).toString('hex') }).jwtSecret!;
  }
}
