import { execFileSync } from 'node:child_process';
import { chmodSync, copyFileSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { arch, homedir, tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { gunzipSync } from 'node:zlib';
import { detectDistro } from './linux_install_deps.mjs';
import { downloadUrl, ensurePathInShellConfig } from './utils.mjs';

const TREE_SITTER_VERSIONS = { 11: '0.25.10', 12: '0.26.10' };
export const latexFiles = ['standalone.cls', 'varwidth.sty', 'preview.sty', 'xcolor.sty', 'amsmath.sty', 'amssymb.sty', 'amsfonts.sty', 'amscd.sty', 'mathtools.sty', 'fontspec.sty', 'unicode-math.sty', 'xeCJK.sty', 'latinmodern-math.otf', 'FandolSong-Regular.otf'];
const packages = {
  debian: ['imagemagick', 'ghostscript', 'texlive-latex-extra', 'texlive-latex-recommended', 'texlive-fonts-recommended', 'texlive-xetex', 'texlive-lang-chinese', 'fonts-noto-cjk', 'build-essential', 'curl', 'tar', 'git'],
  arch: ['imagemagick', 'ghostscript', 'texlive-latex', 'texlive-latexextra', 'texlive-latexrecommended', 'texlive-fontsrecommended', 'texlive-mathscience', 'texlive-xetex', 'texlive-langchinese', 'noto-fonts-cjk', 'base-devel', 'curl', 'tar', 'git'],
  mac: ['imagemagick', 'ghostscript', 'texlive', 'curl', 'git'],
};

export function packagesFor(distro) {
  if (!packages[distro]) throw new Error('Markdown dependencies support Debian/Ubuntu, Arch Linux and macOS only.');
  return [...packages[distro]];
}

export function treeSitterAsset(platform = process.platform, architecture = arch()) {
  const system = { linux: 'linux', darwin: 'macos' }[platform];
  const cpu = { x64: 'x64', arm64: 'arm64' }[architecture];
  if (!system || !cpu) throw new Error(`Unsupported tree-sitter platform: ${platform}/${architecture}`);
  return `tree-sitter-${system}-${cpu}.gz`;
}

export function markdownPaths({ platform = process.platform, architecture = arch(), home = homedir(), exists = existsSync } = {}) {
  const dirs = [join(home, '.local', 'bin')];
  if (platform === 'darwin') {
    // Cover Apple Silicon, Intel/Rosetta and existing MacTeX installations.
    const brewDirs = architecture === 'arm64' ? ['/opt/homebrew/bin', '/usr/local/bin'] : ['/usr/local/bin', '/opt/homebrew/bin'];
    dirs.push(...brewDirs.filter(exists));
    if (exists('/Library/TeX/texbin')) dirs.push('/Library/TeX/texbin');
  }
  return dirs;
}

export function markdownPath(current = process.env.PATH || '', options = {}) {
  const [localBin, ...fallbacks] = markdownPaths(options);
  // Keep user-selected Neovim/mise precedence. Only the pinned CLI directory
  // takes precedence; standard Homebrew/MacTeX locations fill missing paths.
  return [...new Set([localBin, ...current.split(':'), ...fallbacks])].join(':');
}

function withMarkdownPath() {
  process.env.PATH = markdownPath();
}

function run(command, args, options = {}) {
  return execFileSync(command, args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], timeout: 120000, ...options });
}

function available(command) {
  try { run('which', [command]); return true; } catch { return false; }
}

function magickCommand() {
  if (available('magick')) return 'magick';
  if (available('convert') && available('identify')) return 'convert';
  throw new Error('ImageMagick is missing (magick, or convert + identify).');
}

function missingTools() {
  const missing = ['xelatex', 'kpsewhich', 'gs', 'cc', 'curl', 'tar', 'git'].filter(cmd => !available(cmd));
  try { magickCommand(); } catch { missing.push('ImageMagick'); }
  for (const file of latexFiles) {
    try { if (!run('kpsewhich', [file]).trim()) missing.push(file); } catch { missing.push(file); }
  }
  return missing;
}

function checkMacCompiler(exec = run) {
  try { exec('xcrun', ['--find', 'clang']); } catch {
    throw new Error('macOS requires Xcode Command Line Tools. Run xcode-select --install, complete installation, then retry.');
  }
}

// Injectable executor lets Linux CI verify the macOS dispatch without running
// Homebrew or pretending to have performed a native macOS installation.
export function installMacPackages(missing, exec = run) {
  checkMacCompiler(exec);
  const needed = new Set();
  for (const tool of missing) {
    if (tool === 'ImageMagick') needed.add('imagemagick');
    else if (tool === 'gs') needed.add('ghostscript');
    else if (['xelatex', 'kpsewhich', ...latexFiles].includes(tool)) needed.add('texlive');
    else if (['curl', 'git'].includes(tool)) needed.add(tool);
  }
  if (needed.size) {
    exec('brew', ['install', ...needed], { stdio: 'inherit', timeout: 0 });
  }
  return [...needed];
}

export function treeSitterVersion(exec = run) {
  const version = exec('nvim', ['--version']).split('\n')[0];
  const match = version.match(/^NVIM v0\.(11|12)\.\d+\r?$/);
  if (!match) {
    throw new Error(`Markdown integration requires stable Neovim 0.11.x or 0.12.x; found ${version}.`);
  }
  // The legacy generator uses --no-bindings, removed in tree-sitter 0.26.
  return TREE_SITTER_VERSIONS[match[1]];
}

export function policyWithPdfRead(content) {
  const marker = '<!-- dotenv: PDF read for Markdown math -->';
  if (content.includes(marker)) return content;
  // Refuse to rewrite an unfamiliar/malformed document or unrelated rules.
  if (!/^\s*(?:<\?xml[^>]*>\s*)?(?:<!--[\s\S]*?-->\s*)*<policymap(?:\s[^>]*)?>/.test(content) || !/<\/policymap>\s*$/.test(content)) {
    throw new Error('Cannot safely extend the existing ImageMagick policy.xml; fix its XML manually.');
  }
  return content.replace(/<\/policymap>\s*$/, `  ${marker}\n  <policy domain="coder" rights="read" pattern="PDF" />\n</policymap>\n`);
}

export function ensurePdfPolicy(configHome = process.env.XDG_CONFIG_HOME || join(homedir(), '.config')) {
  const file = join(configHome, 'ImageMagick', 'policy.xml');
  let stat;
  try { stat = lstatSync(file); } catch (error) { if (error.code !== 'ENOENT') throw error; }
  if (stat?.isSymbolicLink()) throw new Error(`Refusing to rewrite symlink ${file}; use a regular user policy.xml before retrying.`);
  const existed = existsSync(file);
  const previous = existed ? readFileSync(file, 'utf8') : '<policymap>\n</policymap>\n';
  const next = policyWithPdfRead(previous);
  if (next === previous) return { file, changed: false, restore() {} };
  mkdirSync(dirname(file), { recursive: true });
  let backup;
  if (existed) {
    backup = `${file}.dotenv-backup`;
    // Keep the first pre-integration backup across subsequent runs.
    if (!existsSync(backup)) copyFileSync(file, backup);
  }
  writeFileSync(file, next);
  return {
    file, backup, changed: true,
    restore() { if (existed) writeFileSync(file, previous); else rmSync(file, { force: true }); },
  };
}

// Use exactly the Neovim template: ASCII-only smoke tests missed Unicode input.
const smokeValues = {
  packages: 'xcolor,amsmath,amssymb,amsfonts,amscd,mathtools',
  header: '', font_size: 'Large', color: '000000',
  content: String.raw`\[\boxed{d s = \begin{cases} \sqrt{1+y^{′2}} d x, & 曲 线 为 y=f(x) \\ \sqrt{1+x^{″2}} d y, & \text{曲线为 }x=g(y) \end{cases}}\]`,
};
export const smokeTex = readFileSync(new URL('../nvim/latex/math.tex', import.meta.url), 'utf8')
  .replace(/\$\{(\w+)\}/g, (_, key) => smokeValues[key]);

export function texErrorSummary(output) {
  const lines = output.split(/\r?\n/);
  const first = lines.findIndex(line => line.startsWith('!'));
  if (first >= 0) return lines.slice(first, first + 9).join('\n').trim();
  return lines.filter(line => line.trim()).slice(-5).join('\n') || 'XeLaTeX did not return diagnostic output.';
}

export function smokePdf({ repairPolicy = false } = {}) {
  const work = mkdtempSync(join(tmpdir(), 'dotenv-math-'));
  let preserveLog = false;
  try {
    writeFileSync(join(work, 'check.tex'), smokeTex);
    try {
      run('xelatex', ['-no-shell-escape', '-halt-on-error', '-interaction=nonstopmode', `-output-directory=${work}`, join(work, 'check.tex')]);
    } catch (error) {
      preserveLog = true;
      const log = join(work, 'check.log');
      const output = existsSync(log) ? readFileSync(log, 'utf8') : `${error.stdout || ''}\n${error.stderr || ''}\n${error.message}`;
      if (!existsSync(log)) writeFileSync(log, output);
      throw new Error(`XeLaTeX compilation failed:\n${texErrorSummary(output)}\nSource: ${join(work, 'check.tex')}\nLog: ${log}`);
    }
    const log = readFileSync(join(work, 'check.log'), 'utf8');
    if (/Missing character:/.test(log)) {
      preserveLog = true;
      throw new Error(`Formula font is missing required Unicode/Chinese glyphs. Log: ${join(work, 'check.log')}`);
    }
    const command = magickCommand();
    const convert = () => {
      run(command, ['-density', '144', `${work}/check.pdf[0]`, '-trim', join(work, 'check.png')]);
      const png = readFileSync(join(work, 'check.png'));
      if (!png.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10])) || png.length < 100) {
        throw new Error('Formula conversion did not produce a valid PNG.');
      }
    };
    try { convert(); } catch (error) {
      const detail = `${error.message}\n${error.stderr || ''}`;
      if (!repairPolicy || !/security policy|not authorized|IsCoderAuthorized/i.test(detail)) throw error;
      const policy = ensurePdfPolicy();
      try {
        convert();
        console.log(`✓ Enabled PDF read in ${policy.file}${policy.backup ? ` (backup: ${policy.backup})` : ''}`);
      } catch (retryError) {
        policy.restore();
        throw new Error(`PDF conversion is still blocked; user policy changes were rolled back. Check ImageMagick -list policy. ${retryError.message}`);
      }
    }
  } finally {
    if (!preserveLog) rmSync(work, { recursive: true, force: true });
  }
}

export function checkMarkdownDeps({ repairPolicy = false } = {}) {
  withMarkdownPath();
  if (process.platform === 'darwin') checkMacCompiler();
  const cliVersion = treeSitterVersion();
  const missing = missingTools();
  if (missing.length) throw new Error(`Missing Markdown dependencies: ${missing.join(', ')}`);
  const version = run('tree-sitter', ['--version']);
  if (!version.startsWith(`tree-sitter ${cliVersion} `) && version.trim() !== `tree-sitter ${cliVersion}`) {
    throw new Error(`Expected tree-sitter ${cliVersion}; found ${version.trim()}. Put ~/.local/bin first in PATH and rerun make install.`);
  }
  smokePdf({ repairPolicy });
  console.log('✓ Markdown system dependencies and LaTeX → PDF → PNG conversion verified.');
}

function installTreeSitter(localBin, cliVersion) {
  const target = join(localBin, 'tree-sitter');
  try {
    if (run('tree-sitter', ['--version']).trim().split(' ')[1] === cliVersion) return;
  } catch { /* missing */ }
  const asset = treeSitterAsset();
  const work = mkdtempSync(join(tmpdir(), 'dotenv-tree-sitter-'));
  try {
    const archive = join(work, asset);
    run('curl', ['-fLsS', '--retry', '2', '-o', archive, downloadUrl(`https://github.com/tree-sitter/tree-sitter/releases/download/v${cliVersion}/${asset}`)]);
    mkdirSync(localBin, { recursive: true });
    const staging = join(localBin, `.tree-sitter-${process.pid}`);
    try {
      writeFileSync(staging, gunzipSync(readFileSync(archive)));
      chmodSync(staging, 0o755);
      if (run(staging, ['--version']).trim().split(' ')[1] !== cliVersion) throw new Error('tree-sitter download version mismatch');
      renameSync(staging, target);
    } finally {
      rmSync(staging, { force: true });
    }
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
}

export async function installMarkdownDeps() {
  if (!['linux', 'darwin'].includes(process.platform)) throw new Error('Run this tool on macOS, inside WSL2 or on the Linux Neovim host.');
  const distro = process.platform === 'darwin' ? 'mac' : detectDistro();
  const required = packagesFor(distro);
  const localBin = join(homedir(), '.local', 'bin');
  const originalPath = process.env.PATH || '';
  withMarkdownPath();
  const cliVersion = treeSitterVersion();
  const missing = missingTools();
  let texliveBin;
  if (distro === 'mac') {
    const installed = installMacPackages(missing);
    if (installed.includes('texlive')) {
      // A pre-existing minimal BasicTeX must not shadow the full installation.
      texliveBin = join(run('brew', ['--prefix', 'texlive']).trim(), 'bin');
      process.env.PATH = `${localBin}:${texliveBin}:${process.env.PATH}`;
    }
  } else if (missing.length) {
    console.log(`Installing Markdown dependencies: ${missing.join(', ')}`);
    const privileged = (cmd, args) => run(process.getuid?.() === 0 ? cmd : 'sudo', process.getuid?.() === 0 ? args : [cmd, ...args], { stdio: 'inherit', timeout: 0 });
    if (distro === 'debian') {
      privileged('apt-get', ['update']);
      privileged('apt-get', ['install', '-y', ...required]);
    } else {
      privileged('pacman', ['-S', '--needed', '--noconfirm', ...required]);
    }
  }
  const remaining = missingTools();
  if (remaining.length) throw new Error(`Markdown dependencies still missing: ${remaining.join(', ')}`);
  installTreeSitter(localBin, cliVersion);
  checkMarkdownDeps({ repairPolicy: true });
  // Check the caller's original PATH, not the temporary PATH used by this run.
  const commandPath = process.env.PATH;
  try {
    process.env.PATH = originalPath;
    for (const dir of [...markdownPaths(), ...(texliveBin ? [texliveBin] : [])]) {
      ensurePathInShellConfig(dir, distro === 'mac' ? 'mac' : 'linux', { prepend: dir === localBin || dir === texliveBin });
    }
  } finally {
    process.env.PATH = commandPath;
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    if (!['linux', 'darwin'].includes(process.platform)) throw new Error('Run this tool on macOS, inside WSL2 or on the Linux Neovim host.');
    if (process.argv.includes('--check')) checkMarkdownDeps();
    else await installMarkdownDeps();
  } catch (error) {
    console.error(`✗ Markdown setup failed: ${error.message}`);
    process.exitCode = 1;
  }
}
