import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync, existsSync, rmSync, symlinkSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { packagesFor, policyWithPdfRead, ensurePdfPolicy, smokePdf } from '../scripts/markdown_deps.mjs';

test('supported distros receive the LaTeX/PDF toolchain and unsupported distros fail', () => {
  assert.ok(packagesFor('debian').includes('texlive-latex-extra'));
  assert.ok(packagesFor('arch').includes('texlive-mathscience'));
  assert.throws(() => packagesFor('unknown'), /Debian\/Ubuntu and Arch/);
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
