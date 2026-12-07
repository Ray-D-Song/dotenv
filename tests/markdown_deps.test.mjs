import test from 'node:test';
import assert from 'node:assert/strict';
import { chmodSync, mkdtempSync, mkdirSync, readFileSync, writeFileSync, existsSync, rmSync, symlinkSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { treeSitterVersion, packagesFor, policyWithPdfRead, ensurePdfPolicy, smokePdf, smokeTex, treeSitterAsset, markdownPaths, markdownPath, installMacPackages, latexFiles } from '../scripts/markdown_deps.mjs';

test('stable Neovim 0.11 and 0.12 use supported parser APIs', () => {
  for (const [version, cli] of [['0.11.5', '0.25.10'], ['0.12.7', '0.26.10']]) {
    assert.equal(treeSitterVersion(() => `NVIM v${version}\nBuild type: Release`), cli);
  }
  for (const version of ['0.10.4', '0.13.0', '0.12.0-dev-123']) {
    assert.throws(() => treeSitterVersion(() => `NVIM v${version}\n`), /requires stable Neovim/);
  }
});

test('supported distros receive the LaTeX/PDF toolchain and unsupported distros fail', () => {
  assert.ok(packagesFor('debian').includes('texlive-latex-extra'));
  assert.ok(packagesFor('debian').includes('texlive-xetex'));
  assert.ok(packagesFor('debian').includes('texlive-lang-chinese'));
  assert.ok(packagesFor('arch').includes('texlive-mathscience'));
  assert.ok(packagesFor('mac').includes('texlive'));
  assert.throws(() => packagesFor('unknown'), /Debian\/Ubuntu, Arch Linux and macOS/);
});

test('CLI downloads select native Intel/Apple Silicon and Linux assets', () => {
  assert.equal(treeSitterAsset('darwin', 'arm64'), 'tree-sitter-macos-arm64.gz');
  assert.equal(treeSitterAsset('darwin', 'x64'), 'tree-sitter-macos-x64.gz');
  assert.equal(treeSitterAsset('linux', 'arm64'), 'tree-sitter-linux-arm64.gz');
  assert.equal(treeSitterAsset('linux', 'x64'), 'tree-sitter-linux-x64.gz');
  assert.throws(() => treeSitterAsset('win32', 'x64'), /Unsupported/);
  assert.throws(() => treeSitterAsset('darwin', 'riscv64'), /Unsupported/);
});

test('pinned CLI takes precedence over Homebrew; MacTeX is discoverable', () => {
  const dirs = markdownPaths({ platform: 'darwin', architecture: 'arm64', home: '/test-user', exists: () => true });
  assert.deepEqual(dirs, ['/test-user/.local/bin', '/opt/homebrew/bin', '/usr/local/bin', '/Library/TeX/texbin']);
  const intel = markdownPaths({ platform: 'darwin', architecture: 'x64', home: '/test-user', exists: path => path !== '/opt/homebrew/bin' });
  assert.deepEqual(intel, ['/test-user/.local/bin', '/usr/local/bin', '/Library/TeX/texbin']);
  assert.deepEqual(markdownPaths({ platform: 'linux', home: '/test-user' }), ['/test-user/.local/bin']);
  const path = markdownPath('/test-user/.local/share/mise/shims:/usr/bin:/opt/homebrew/bin', {
    platform: 'darwin', architecture: 'arm64', home: '/test-user', exists: () => true,
  }).split(':');
  assert.equal(path[0], '/test-user/.local/bin');
  assert.ok(path.indexOf('/test-user/.local/share/mise/shims') < path.indexOf('/opt/homebrew/bin'), 'Homebrew must not shadow a user-selected Neovim');
  assert.equal(path.filter(dir => dir === '/opt/homebrew/bin').length, 1);
});

test('macOS uses Homebrew without sudo and deduplicates macro dependencies', () => {
  const calls = [];
  installMacPackages(['ImageMagick', 'gs', 'xelatex', 'kpsewhich', ...latexFiles], (cmd, args) => calls.push([cmd, args]));
  assert.deepEqual(calls, [
    ['xcrun', ['--find', 'clang']],
    ['brew', ['install', 'imagemagick', 'ghostscript', 'texlive']],
  ]);
  calls.length = 0;
  installMacPackages([], (cmd, args) => calls.push([cmd, args]));
  assert.deepEqual(calls, [['xcrun', ['--find', 'clang']]], 'Already provisioned Macs do not reinstall packages');
});

test('existing MacTeX is reused when only an image converter is missing', () => {
  const calls = [];
  installMacPackages(['ImageMagick'], (cmd, args) => calls.push([cmd, args]));
  assert.deepEqual(calls[1], ['brew', ['install', 'imagemagick']]);
});

test('missing Xcode tools and failed Homebrew installs stop provisioning', () => {
  const calls = [];
  assert.throws(() => installMacPackages(['xelatex'], (cmd) => {
    calls.push(cmd);
    throw new Error('not installed');
  }), /xcode-select --install/);
  assert.deepEqual(calls, ['xcrun']);
  assert.throws(() => installMacPackages(['gs'], (cmd) => {
    if (cmd === 'brew') throw new Error('Homebrew failed');
  }), /Homebrew failed/);
});

test('PDF repair preserves rules and is idempotent', () => {
  const original = '<?xml version="1.0"?>\n<policymap>\n<policy domain="coder" rights="none" pattern="PS" />\n</policymap>\n';
  const updated = policyWithPdfRead(original);
  assert.ok(updated.includes('<policy domain="coder" rights="none" pattern="PS" />'));
  assert.match(updated, /rights="read" pattern="PDF"/);
  assert.doesNotMatch(updated, /rights="read\|write"/);
  assert.equal(policyWithPdfRead(updated), updated);
  assert.throws(() => policyWithPdfRead('not XML'), /safely extend/);
});

test('existing user policy is backed up once; failed repair can restore it', () => {
  const root = mkdtempSync(join(tmpdir(), 'dotenv-policy-test-'));
  try {
    const folder = join(root, 'ImageMagick');
    mkdirSync(folder);
    const file = join(folder, 'policy.xml');
    const original = '<policymap>\n<policy domain="resource" name="memory" value="256MiB" />\n</policymap>\n';
    writeFileSync(file, original);
    const repair = ensurePdfPolicy(root);
    assert.equal(readFileSync(repair.backup, 'utf8'), original);
    const once = readFileSync(file, 'utf8');
    assert.equal(ensurePdfPolicy(root).changed, false);
    assert.equal(readFileSync(file, 'utf8'), once);
    repair.restore();
    assert.equal(readFileSync(file, 'utf8'), original);
  } finally { rmSync(root, { recursive: true, force: true }); }
});

test('new user policy is removed on rollback and malformed files are untouched', () => {
  const root = mkdtempSync(join(tmpdir(), 'dotenv-policy-test-'));
  try {
    const repair = ensurePdfPolicy(root);
    assert.ok(existsSync(repair.file));
    repair.restore();
    assert.equal(existsSync(repair.file), false);
    writeFileSync(repair.file, 'invalid');
    assert.throws(() => ensurePdfPolicy(root), /safely extend/);
    assert.equal(readFileSync(repair.file, 'utf8'), 'invalid');
  } finally { rmSync(root, { recursive: true, force: true }); }
});

test('check-only mode reports failure without installing or changing user files', () => {
  const root = mkdtempSync(join(tmpdir(), 'dotenv-check-test-'));
  try {
    const result = spawnSync(process.execPath, ['scripts/markdown_deps.mjs', '--check'], {
      cwd: new URL('..', import.meta.url),
      env: { ...process.env, PATH: root, HOME: root, XDG_CONFIG_HOME: root },
      encoding: 'utf8',
    });
    assert.equal(result.status, 1);
    assert.match(result.stderr, /Markdown setup failed/);
    assert.equal(existsSync(join(root, 'ImageMagick')), false);
  } finally { rmSync(root, { recursive: true, force: true }); }
});

test('user policy symlinks never rewrite their target', () => {
  const root = mkdtempSync(join(tmpdir(), 'dotenv-policy-test-'));
  try {
    const target = join(root, 'system-policy.xml');
    writeFileSync(target, '<policymap>\n</policymap>\n');
    mkdirSync(join(root, 'ImageMagick'));
    symlinkSync(target, join(root, 'ImageMagick/policy.xml'));
    assert.throws(() => ensurePdfPolicy(root), /symlink/);
    assert.equal(readFileSync(target, 'utf8'), '<policymap>\n</policymap>\n');
  } finally { rmSync(root, { recursive: true, force: true }); }
});

test('compiler failures report the actual error and retain the diagnostic files', () => {
  const root = mkdtempSync(join(tmpdir(), 'dotenv-compile-error-'));
  try {
    const compiler = join(root, 'xelatex');
    writeFileSync(compiler, `#!/bin/sh
for arg in "$@"; do
  case "$arg" in -output-directory=*) workdir="\${arg#*=}" ;; esac
done
printf '%s\\n' 'Loading packages...' '! Package fontspec Error:' '(fontspec) The font "Latin Modern Math" cannot be found.' > "$workdir/check.log"
exit 1
`);
    chmodSync(compiler, 0o755);
    const moduleUrl = new URL('../scripts/markdown_deps.mjs', import.meta.url).href;
    const result = spawnSync(process.execPath, ['--input-type=module', '-e', `
      import {smokePdf} from ${JSON.stringify(moduleUrl)};
      try { smokePdf(); } catch (error) { console.error(error.message); process.exitCode = 1; }
    `], { env: { ...process.env, PATH: root, TMPDIR: root }, encoding: 'utf8' });
    assert.equal(result.status, 1);
    assert.match(result.stderr, /Latin Modern Math.*cannot be found/);
    assert.doesNotMatch(result.stderr, /Loading packages|node:internal/);
    const log = result.stderr.match(/Log: ([^\n]+)/)?.[1];
    assert.ok(log && existsSync(log), 'Reported log must survive cleanup');
    assert.ok(existsSync(join(log, '..', 'check.tex')));
  } finally { rmSync(root, { recursive: true, force: true }); }
});

test('TeX file fonts render with an empty OS font database', {
  skip: process.env.DOTENV_INTEGRATION_TESTS !== '1' || process.platform !== 'linux',
}, () => {
  const root = mkdtempSync(join(tmpdir(), 'dotenv-font-files-'));
  const previous = process.env.FONTCONFIG_FILE;
  try {
    const config = join(root, 'fonts.conf');
    writeFileSync(config, `<?xml version="1.0"?><fontconfig><cachedir>${root}/cache</cachedir></fontconfig>`);
    process.env.FONTCONFIG_FILE = config;
    // Prove this environment reproduces the reported name-lookup failure.
    const source = join(root, 'name-lookup.tex');
    writeFileSync(source, smokeTex.replace('{latinmodern-math.otf}', '{Latin Modern Math}'));
    const failed = spawnSync('xelatex', ['-no-shell-escape', '-halt-on-error', '-interaction=nonstopmode', `-output-directory=${root}`, source], { encoding: 'utf8', timeout: 120000 });
    assert.notEqual(failed.status, 0);
    assert.match(failed.stdout, /Latin Modern Math.*cannot be found/);
    // The shared template must resolve both math and Fandol fonts as TeX files.
    smokePdf();
  } finally {
    if (previous === undefined) delete process.env.FONTCONFIG_FILE; else process.env.FONTCONFIG_FILE = previous;
    rmSync(root, { recursive: true, force: true });
  }
});

test('real PDF denial is repaired per user and repeated conversion succeeds', { skip: process.env.DOTENV_INTEGRATION_TESTS !== '1' }, () => {
  const root = mkdtempSync(join(tmpdir(), 'dotenv-real-policy-'));
  const previous = { config: process.env.XDG_CONFIG_HOME, magick: process.env.MAGICK_CONFIGURE_PATH };
  try {
    const deny = join(root, 'deny');
    mkdirSync(deny);
    writeFileSync(join(deny, 'policy.xml'), '<policymap><policy domain="coder" rights="none" pattern="PDF" /></policymap>');
    process.env.MAGICK_CONFIGURE_PATH = deny;
    process.env.XDG_CONFIG_HOME = join(root, 'user');
    assert.throws(() => smokePdf(), /security policy|not authorized/i);
    smokePdf({ repairPolicy: true });
    const file = join(root, 'user/ImageMagick/policy.xml');
    const once = readFileSync(file, 'utf8');
    smokePdf({ repairPolicy: true });
    assert.equal(readFileSync(file, 'utf8'), once);
  } finally {
    for (const [key, value] of [['XDG_CONFIG_HOME', previous.config], ['MAGICK_CONFIGURE_PATH', previous.magick]]) {
      if (value === undefined) delete process.env[key]; else process.env[key] = value;
    }
    rmSync(root, { recursive: true, force: true });
  }
});
