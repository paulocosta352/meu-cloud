import fsp from 'node:fs/promises';
import path from 'node:path';
import type { Container } from '../../container.ts';
import { AppError } from '../../errors/app-error.ts';
import type { Language } from '../../i18n/i18n.ts';
import { toPublicUser } from '../users/users.types.ts';

/** Uma entrada do ZIP: um ficheiro do disco, um texto gerado, ou uma pasta vazia. */
export type ExportItem =
  { name: string; absolute: string } | { name: string; text: string } | { name: string; dir: true };

const README: Record<Language, string> = {
  pt: `Exportação dos teus dados do meu-cloud

conta.json        A tua conta: nome, email, língua, papel, quota e Termos aceites.
links.json        Os links públicos que criaste (sem o endereço secreto).
partilhas.json    As pastas que partilhaste e as que partilharam contigo.
favoritos.json    Os teus favoritos.
pedidos.json      Os pedidos de ficheiros que criaste.
ficheiros/        Todos os ficheiros do teu espaço pessoal, com as pastas.
cofre/            O teu Cofre, tal como está guardado: ENCRIPTADO. Só a app o abre,
                  com a password do Cofre (cofre/meta.json + um ficheiro por bloco).

Os ficheiros do espaço partilhado não estão aqui: pertencem a todos.
`,
  en: `Export of your meu-cloud data

conta.json        Your account: name, email, language, role, quota and accepted Terms.
links.json        The public links you created (without the secret address).
partilhas.json    Folders you shared and folders shared with you.
favoritos.json    Your favourites.
pedidos.json      The file requests you created.
ficheiros/        Every file in your personal space, with its folders.
cofre/            Your Vault as stored: ENCRYPTED. Only the app can open it, with the
                  Vault password (cofre/meta.json + one file per block).

Files in the shared space are not included: they belong to everyone.
`,
};

const json = (value: unknown) => JSON.stringify(value, null, 2) + '\n';

/** Tira dos objetos os campos secretos (tokens, hashes de passwords). */
function withoutSecrets<T extends object>(items: T[]): Partial<T>[] {
  return items.map((item) => {
    const copy = { ...item } as Record<string, unknown>;
    for (const key of ['token', 'passwordHash', 'tokenHash', 'url']) delete copy[key];
    return copy as Partial<T>;
  });
}

/**
 * Tudo o que é da conta, para descarregar num ZIP (direito de portabilidade do RGPD):
 * dados da conta, links, partilhas, favoritos, pedidos, ficheiros pessoais e o Cofre
 * (encriptado, como está). Os ficheiros não são lidos aqui: o ZIP lê-os em stream.
 */
export async function accountExport(
  container: Container,
  userId: number,
  lang: Language,
): Promise<{ name: string; items: ExportItem[] }> {
  const user = container.usersRepository.findById(userId);
  if (!user) throw new AppError('USER_NOT_FOUND');
  const accepted = container.db
    .prepare('SELECT legal_accepted_at FROM users WHERE id = ?')
    .get(userId) as { legal_accepted_at: string | null } | undefined;

  const items: ExportItem[] = [
    { name: 'LEIA-ME.txt', text: README[lang] ?? README.pt },
    {
      name: 'conta.json',
      text: json({
        ...toPublicUser(user),
        language: user.language,
        termsVersion: user.legalVersion,
        termsAcceptedAt: accepted?.legal_accepted_at ?? null,
        exportedAt: new Date().toISOString(),
      }),
    },
    { name: 'links.json', text: json(withoutSecrets(container.linksService.listMine(userId))) },
    {
      name: 'partilhas.json',
      text: json({
        shared: container.sharesService.listOutgoing(userId),
        sharedWithMe: container.sharesService.listIncoming(userId),
      }),
    },
    { name: 'favoritos.json', text: json(await container.favoritesService.list(userId)) },
    {
      name: 'pedidos.json',
      text: json(withoutSecrets(container.fileRequestsService.listMine(userId))),
    },
  ];

  // Ficheiros pessoais (todas as pastas, sem limite de quantidade; envios a meio ficam de fora).
  const personal = await container.layout.spaceRoot('personal', userId);
  items.push({ name: 'ficheiros/', dir: true });
  const walk = async (dir: string, name: string): Promise<void> => {
    const entries = await fsp.readdir(dir, { withFileTypes: true }).catch(() => []);
    for (const d of entries.sort((a, b) => a.name.localeCompare(b.name))) {
      if (d.name.endsWith('.part')) continue;
      const absolute = path.join(dir, d.name);
      if (d.isFile()) items.push({ name: `${name}${d.name}`, absolute });
      else if (d.isDirectory()) {
        items.push({ name: `${name}${d.name}/`, dir: true });
        await walk(absolute, `${name}${d.name}/`);
      }
      // Atalhos (symlinks) não são seguidos: nunca saem da pasta da conta.
    }
  };
  await walk(personal, 'ficheiros/');

  // O Cofre, tal como está (encriptado): sem a password ninguém o lê, nem o servidor.
  const vault = container.vaultService.getMeta(userId);
  if (vault) {
    items.push({ name: 'cofre/meta.json', text: json(vault) });
    for (const blob of await container.vaultService.listBlobs(userId)) {
      const { path: absolute } = await container.vaultService.blobPath(userId, blob.id);
      items.push({ name: `cofre/${blob.id}`, absolute });
    }
  }

  const day = new Date().toISOString().slice(0, 10);
  return { name: `meu-cloud-${user.username}-${day}`, items };
}
