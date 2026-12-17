import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..', '..');
const PKG = path.join(ROOT, 'packaging');

const read = (...p: string[]) => fs.readFileSync(path.join(ROOT, ...p), 'utf8');

const SHELL_SCRIPTS = [
  'packaging/linux/after-install.sh',
  'packaging/linux/before-remove.sh',
  'packaging/linux/build-deb.sh',
  'packaging/linux/install.sh',
  'packaging/linux/uninstall.sh',
  'packaging/macos/build-pkg.sh',
  'packaging/macos/uninstall.sh',
  'packaging/macos/scripts/postinstall',
  'packaging/macos/scripts/preinstall',
];

const LF_ONLY = [
  ...SHELL_SCRIPTS,
  'packaging/build-bundle.mjs',
  'packaging/linux/meu-cloud.service',
  'packaging/macos/pt.meucloud.server.plist',
];

const hasSh = spawnSync('sh', ['-c', 'exit 0']).status === 0;

/** Verificador mínimo de XML bem formado: etiquetas equilibradas, um só elemento raiz. */
function assertWellFormedXml(xml: string): void {
  const body = xml
    .replace(/<\?[\s\S]*?\?>/g, '')
    .replace(/<!--[\s\S]*?-->/g, '')
    .replace(/<!DOCTYPE[^>]*>/g, '');
  const stack: string[] = [];
  let roots = 0;
  const re = /<(\/?)([A-Za-z][\w:.-]*)((?:"[^"]*"|'[^']*'|[^>"'])*?)(\/?)>/g;
  let last = 0;
  for (let m = re.exec(body); m; m = re.exec(body)) {
    const between = body.slice(last, m.index);
    if (stack.length === 0 && between.trim() !== '') throw new Error('texto fora da raiz');
    last = re.lastIndex;
    const [, closing, name, , selfClose] = m;
    if (closing) {
      if (stack.pop() !== name) throw new Error(`etiqueta </${name}> sem par`);
    } else if (selfClose) {
      if (stack.length === 0) roots++;
    } else {
      if (stack.length === 0) roots++;
      stack.push(name!);
    }
  }
  if (body.slice(last).trim() !== '') throw new Error('texto depois da raiz');
  if (stack.length) throw new Error(`etiqueta <${stack.at(-1)}> por fechar`);
  if (roots !== 1) throw new Error(`esperava 1 elemento raiz, há ${roots}`);
}

describe('packaging: fins de linha', () => {
  it.each(LF_ONLY)('%s usa só LF', (file) => {
    expect(read(file)).not.toContain('\r');
  });
});

describe('packaging: scripts de shell', () => {
  it.each(SHELL_SCRIPTS)('%s começa por #!/bin/sh', (file) => {
    expect(read(file).startsWith('#!/bin/sh\n')).toBe(true);
  });

  it.skipIf(!hasSh).each(SHELL_SCRIPTS)('%s passa sh -n', (file) => {
    const r = spawnSync('sh', ['-n', path.join(ROOT, file)], { encoding: 'utf8' });
    expect(r.stderr).toBe('');
    expect(r.status).toBe(0);
  });
});

describe('packaging: XML', () => {
  it('o verificador rejeita XML mal formado', () => {
    expect(() => assertWellFormedXml('<a><b></a>')).toThrow();
    expect(() => assertWellFormedXml('<a></a><b></b>')).toThrow();
    expect(() => assertWellFormedXml('<a><b>')).toThrow();
  });

  it('o plist do macOS é XML bem formado com as chaves do LaunchDaemon', () => {
    const plist = read('packaging/macos/pt.meucloud.server.plist');
    assertWellFormedXml(plist);
    expect(plist).toContain('<plist version="1.0">');
    for (const key of [
      'Label',
      'ProgramArguments',
      'WorkingDirectory',
      'EnvironmentVariables',
      'RunAtLoad',
      'KeepAlive',
    ]) {
      expect(plist).toContain(`<key>${key}</key>`);
    }
    expect(plist).toContain('<string>pt.meucloud.server</string>');
  });

  it('o WinSW do Windows é XML bem formado com o serviço configurado', () => {
    const xml = read('packaging/windows/MeuCloudService.xml');
    assertWellFormedXml(xml);
    expect(xml).toContain('<id>MeuCloud</id>');
    expect(xml).toContain('<executable>%BASE%\\..\\node\\node.exe</executable>');
    expect(xml).toContain('<arguments>src\\server.ts</arguments>');
    expect(xml).toContain('<startmode>Automatic</startmode>');
    expect(xml).toContain('name="CONFIG_DIR"');
    expect(xml).toContain('name="WEB_DIR"');
  });
});

describe('packaging: unit systemd', () => {
  const unit = read('packaging/linux/meu-cloud.service');

  it('tem as secções [Unit], [Service] e [Install]', () => {
    for (const s of ['[Unit]', '[Service]', '[Install]']) expect(unit).toContain(s);
  });

  it('arranca o Node incluído a partir de /opt/meu-cloud', () => {
    expect(unit).toMatch(/^ExecStart=\/opt\/meu-cloud\/node\/bin\/node src\/server\.ts$/m);
    expect(unit).toMatch(/^WorkingDirectory=\/opt\/meu-cloud\/app\/backend$/m);
    expect(unit).toMatch(/^Environment=WEB_DIR=\/opt\/meu-cloud\/app\/web$/m);
    expect(unit).toMatch(/^Environment=CONFIG_DIR=\/etc\/meu-cloud$/m);
  });

  it('reinicia em caso de falha e arranca com o sistema', () => {
    expect(unit).toMatch(/^Restart=on-failure$/m);
    expect(unit).toMatch(/^WantedBy=multi-user\.target$/m);
  });

  it('as definições não ficam legíveis por outros (UMask=0077)', () => {
    expect(unit).toMatch(/^UMask=0077$/m);
  });
});

describe('packaging: Inno Setup coerente com build-bundle.mjs', () => {
  const iss = read('packaging/windows/meu-cloud.iss');
  const bundle = read('packaging/build-bundle.mjs');
  const wf = read('.github/workflows/release.yml');

  it('o ficheiro do serviço referido no .iss existe', () => {
    expect(iss).toContain('Source: "MeuCloudService.xml"');
    expect(fs.existsSync(path.join(PKG, 'windows', 'MeuCloudService.xml'))).toBe(true);
  });

  it('o .iss espera o Node em node\\node.exe, tal como o build-bundle.mjs o produz', () => {
    expect(iss).toContain('{app}\\node\\node.exe');
    expect(bundle).toContain("path.join(out, 'node')");
    expect(bundle).toContain('node.exe');
  });

  it('o XML do serviço e o build-bundle.mjs usam a mesma estrutura app\\backend e app\\web', () => {
    const xml = read('packaging/windows/MeuCloudService.xml');
    expect(xml).toContain('app\\backend');
    expect(xml).toContain('app\\web');
    expect(bundle).toContain("'app', 'backend'");
    expect(bundle).toContain("'app', 'web'");
  });

  it('o caminho do código do assistente no .iss corresponde ao CONFIG_DIR do serviço', () => {
    const xml = read('packaging/windows/MeuCloudService.xml');
    expect(xml).toContain('%ProgramData%\\MeuCloud\\config');
    expect(iss).toContain('{commonappdata}\\MeuCloud\\config\\setup-code.txt');
  });

  it('as opções de compilação do .iss são as que o workflow passa', () => {
    for (const d of ['BundleDir', 'WinSW', 'AppVersion']) {
      expect(iss).toContain(d);
      expect(wf).toContain(`/D${d}=`);
    }
  });

  it('o nome do instalador gerado é o que o workflow procura', () => {
    expect(iss).toContain('OutputBaseFilename=MeuCloud-Setup-{#AppVersion}-x64');
    expect(iss).toContain('OutputDir=..\\..\\dist');
    expect(wf).toContain('dist\\MeuCloud-Setup-*.exe');
  });
});

describe('packaging: workflow de release', () => {
  const wf = read('.github/workflows/release.yml');

  it.each([
    ['Windows x64', 'windows-latest'],
    ['Linux x64', 'ubuntu-latest'],
    ['Linux arm64', 'ubuntu-24.04-arm'],
    ['macOS Apple Silicon', 'macos-latest'],
    ['macOS Intel', 'macos-15-intel'],
  ])('compila para %s (%s)', (name, runner) => {
    expect(wf).toContain(`name: ${name}, os: ${runner}`);
  });

  it('verifica o SHA-256 do WinSW (64 hexadecimais) antes de o usar', () => {
    expect(wf).toMatch(/^\s*WINSW_SHA256: [0-9a-f]{64}$/m);
    expect(wf).toContain('Get-FileHash dist\\WinSW-x64.exe -Algorithm SHA256');
    expect(wf).toContain('$hash -ne $env:WINSW_SHA256');
  });

  it('o WinSW vem de uma versão fixa (https)', () => {
    expect(wf).toMatch(
      /WINSW_URL: https:\/\/github\.com\/winsw\/winsw\/releases\/download\/v\d+\.\d+\.\d+\//,
    );
  });

  it('só publica em tags v*', () => {
    expect(wf).toContain("startsWith(github.ref, 'refs/tags/v')");
  });
});

describe('packaging: .gitignore', () => {
  it('ignora a pasta dist/ dos instaladores', () => {
    const lines = read('.gitignore')
      .split('\n')
      .map((l) => l.trim());
    expect(lines).toContain('dist/');
  });
});

describe('packaging: build-bundle.mjs', () => {
  const script = path.join(PKG, 'build-bundle.mjs');

  // Lança o Node num processo à parte: com a suite toda em paralelo pode passar dos 5 s.
  it(
    'sem app web compilada falha com erro claro antes de descarregar ou criar nada',
    { timeout: 30_000 },
    () => {
      const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-bundle-'));
      try {
        const web = path.join(tmp, 'web-inexistente');
        const out = path.join(tmp, 'saida');
        const r = spawnSync(
          process.execPath,
          [script, '--web', web, '--out', out, '--version', '0.0.0'],
          { encoding: 'utf8', timeout: 20_000 },
        );
        expect(r.status).toBe(1);
        expect(r.stderr).toContain('Erro: Não há app web em');
        expect(r.stderr).toContain('flutter build web');
        // Não chegou a descarregar o Node nem a criar a pasta de saída.
        expect(r.stdout).not.toContain('Node ');
        expect(fs.existsSync(out)).toBe(false);
      } finally {
        fs.rmSync(tmp, { recursive: true, force: true });
      }
    },
  );

  it('pasta web sem index.html também falha com erro claro', () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-bundle-'));
    try {
      const web = path.join(tmp, 'web');
      fs.mkdirSync(web);
      const out = path.join(tmp, 'saida');
      const r = spawnSync(process.execPath, [script, '--web', web, '--out', out], {
        encoding: 'utf8',
        timeout: 20_000,
      });
      expect(r.status).toBe(1);
      expect(r.stderr).toContain('Não há app web em');
      expect(fs.existsSync(out)).toBe(false);
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  });
});
