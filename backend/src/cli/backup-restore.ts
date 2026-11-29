import fs from 'node:fs';
import path from 'node:path';
import { BackupRepo, WrongPasswordError } from '../modules/backup/backup.engine.ts';
import { restoreAll } from '../modules/backup/backup.service.ts';
import { createTarget, type TargetKind } from '../modules/backup/backup.targets.ts';
import { MARKER_FILENAME } from '../storage/storage-layout.ts';

/**
 * Ficheiro com o destino, para quando o servidor se perdeu (não há BD para o ler). Ex.:
 *   { "kind": "s3", "settings": { "endpoint": "...", "region": "...", "bucket": "...", "prefix": "" },
 *     "secrets": { "accessKeyId": "...", "secretAccessKey": "..." } }
 *   { "kind": "folder", "settings": { "path": "/mnt/usb/meu-cloud-backup" } }
 */
interface TargetFile {
  kind: TargetKind;
  settings: Record<string, unknown>;
  secrets?: Record<string, string>;
}

export function readTargetFile(file: string): TargetFile {
  const data = JSON.parse(fs.readFileSync(file, 'utf8')) as TargetFile;
  if (!['folder', 's3', 'sftp'].includes(data.kind) || typeof data.settings !== 'object') {
    throw new Error('Ficheiro do destino inválido (precisa de "kind" e "settings")');
  }
  return data;
}

async function openRepo(spec: TargetFile, password: string): Promise<BackupRepo> {
  const target = createTarget(spec.kind, spec.settings as never, spec.secrets ?? {});
  if (!(await target.get('config'))) {
    await target.close();
    throw new Error('Não há nenhum backup do meu-cloud nesse destino');
  }
  try {
    return (await BackupRepo.openOrCreate(target, password)).repo;
  } catch (err) {
    await target.close();
    if (err instanceof WrongPasswordError) throw new Error('Password errada', { cause: err });
    throw err;
  }
}

/** Lista os backups que há no destino. */
export async function listBackups(spec: TargetFile, password: string): Promise<string[]> {
  const repo = await openRepo(spec, password);
  try {
    return await repo.listSnapshots();
  } finally {
    await repo.target.close();
  }
}

/**
 * Restaura um backup inteiro para [to] (que tem de estar vazia ou não existir):
 *   <to>/storage   o armazenamento, já com a base de dados em system/meu-cloud.db
 *   <to>/discos    as pastas dos discos que estavam no backup
 */
export async function restoreBackup(
  spec: TargetFile,
  password: string,
  to: string,
  snapshot?: string,
  log: (line: string) => void = () => undefined,
): Promise<{ snapshot: string; files: number }> {
  const dest = path.resolve(to);
  if (fs.existsSync(dest) && fs.readdirSync(dest).length > 0) {
    throw new Error(`A pasta ${dest} não está vazia (o restauro não substitui nada)`);
  }
  const repo = await openRepo(spec, password);
  try {
    const all = await repo.listSnapshots();
    const id = snapshot ?? all.at(-1);
    if (!id || !all.includes(id)) throw new Error('Backup não encontrado');
    const snap = (await repo.readSnapshot(id))!;
    let n = 0;
    const files = await restoreAll(repo, snap, dest, () => {
      n++;
      if (n % 500 === 0) log(`  ${n} de ${snap.entries.length}…`);
    });
    // Marcador do armazenamento (o servidor só arranca num disco marcado).
    const storage = path.join(dest, 'storage');
    fs.mkdirSync(storage, { recursive: true });
    const marker = path.join(storage, MARKER_FILENAME);
    if (!fs.existsSync(marker)) {
      fs.writeFileSync(
        marker,
        `Meu Cloud storage root. Não apagar.\nrestored=${new Date().toISOString()}\n`,
      );
    }
    return { snapshot: id, files };
  } finally {
    await repo.target.close();
  }
}
