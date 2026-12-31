#!/usr/bin/env node
import { execFileSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT_DIR = path.resolve(__dirname, '..');

const IGNORED_DIRS = new Set([
  '.git',
  '.build',
  'DerivedData',
  'node_modules',
  'bro-scanner.xcodeproj',
  'dist',
]);

const VENDORED_SWIFT_PREFIXES = ['src/App/Shared/BroDesign/'];

const PAID_SWIFT_PATTERN =
  /\b(?:import\s+CloudKit|CKContainer|NSUbiquitousKeyValueStore|ubiquityIdentityToken|url\(forUbiquityContainerIdentifier|registerForRemoteNotifications)\b/;

const PAID_ENTITLEMENT_PATTERN =
  /\b(?:aps-environment|com\.apple\.developer\.icloud-container-identifiers|com\.apple\.developer\.icloud-services|com\.apple\.developer\.ubiquity-kvstore-identifier|com\.apple\.developer\.applesignin|com\.apple\.security\.application-groups)\b/;

const DEBUG_ONLY_SYMBOL_PATTERN =
  /\b(?:generateSamplePages|generateLandscapeSamplePage|seedUITestFixtures)\b|BRO_SCANNER_UI_TEST_SEED/;

const TEST_SKIP_PATTERN = /\bXCTSkip\s*\(|\.disabled\s*\(/;
const TRACKED_SKIP_COMMENT_PATTERN = /\/\/\s*tracked-skip:\s*\S/;
const OPT_IN_SCREENSHOT_SKIP_PATTERN = /\bBRO_SCANNER_CAPTURE_SCREENSHOTS\b/;

const TEST_DOUBLE_TYPE_PATTERN =
  /\b(?:class|struct|actor|enum)\s+((?:Mock|Stub|Fake)[A-Za-z0-9_]*)\b/;
const URL_PROTOCOL_SUBCLASS_PATTERN =
  /\b(?:class|struct|actor)\s+([A-Za-z0-9_]+)\s*:[^{]*\bURLProtocol\b/;

/**
 * Strips Swift line comments, nested block comments, and optionally string literal interiors
 * while preserving exact line count so reported line numbers stay accurate.
 */
function stripSwift(source, { stripStrings = true } = {}) {
  let out = '';
  let i = 0;
  const len = source.length;
  let blockDepth = 0;

  while (i < len) {
    const ch = source[i];
    const next = source[i + 1];

    if (blockDepth > 0) {
      if (ch === '/' && next === '*') {
        blockDepth++;
        out += '  ';
        i += 2;
      } else if (ch === '*' && next === '/') {
        blockDepth--;
        out += '  ';
        i += 2;
      } else {
        out += ch === '\n' ? '\n' : ' ';
        i++;
      }
      continue;
    }

    if (ch === '/' && next === '/') {
      out += '  ';
      i += 2;
      while (i < len && source[i] !== '\n') {
        out += ' ';
        i++;
      }
      continue;
    }

    if (ch === '/' && next === '*') {
      blockDepth = 1;
      out += '  ';
      i += 2;
      continue;
    }

    // Raw string literals: #"..."# or #"""..."""#
    if (ch === '#') {
      let hashes = 0;
      while (i + hashes < len && source[i + hashes] === '#') hashes++;
      if (source[i + hashes] === '"') {
        const isMultiline =
          source[i + hashes + 1] === '"' && source[i + hashes + 2] === '"';
        const quoteLen = isMultiline ? 3 : 1;
        const openDelim = '#'.repeat(hashes) + '"'.repeat(quoteLen);
        out += openDelim;
        i += openDelim.length;
        const closeDelim = '"'.repeat(quoteLen) + '#'.repeat(hashes);
        while (i < len) {
          if (source.startsWith(closeDelim, i)) {
            out += closeDelim;
            i += closeDelim.length;
            break;
          }
          out += !stripStrings || source[i] === '\n' ? source[i] : ' ';
          i++;
        }
        continue;
      }
    }

    // Multi-line string literal """..."""
    if (ch === '"' && next === '"' && source[i + 2] === '"') {
      out += '"""';
      i += 3;
      while (i < len) {
        if (source[i] === '"' && source[i + 1] === '"' && source[i + 2] === '"') {
          out += '"""';
          i += 3;
          break;
        }
        out += !stripStrings || source[i] === '\n' ? source[i] : ' ';
        i++;
      }
      continue;
    }

    // Single-line string literal "..."
    if (ch === '"') {
      out += '"';
      i++;
      while (i < len) {
        if (source[i] === '\\' && i + 1 < len) {
          if (!stripStrings) {
            out += source[i] + source[i + 1];
          } else {
            out += source[i + 1] === '\n' ? ' \n' : '  ';
          }
          i += 2;
          continue;
        }
        if (source[i] === '"') {
          out += '"';
          i++;
          break;
        }
        out += !stripStrings || source[i] === '\n' ? source[i] : ' ';
        i++;
      }
      continue;
    }

    out += ch;
    i++;
  }

  return out;
}

function stripYamlComments(source) {
  return source
    .split('\n')
    .map((line) => {
      let inSingle = false;
      let inDouble = false;
      for (let i = 0; i < line.length; i++) {
        const ch = line[i];
        if (ch === "'" && !inDouble) inSingle = !inSingle;
        else if (ch === '"' && !inSingle && line[i - 1] !== '\\') inDouble = !inDouble;
        else if (ch === '#' && !inSingle && !inDouble) return line.slice(0, i);
      }
      return line;
    })
    .join('\n');
}

function sha256(buf) {
  return crypto.createHash('sha256').update(buf).digest('hex');
}

function walkFiles(dir, predicate, results = []) {
  if (!fs.existsSync(dir)) return results;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (IGNORED_DIRS.has(entry.name)) continue;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      walkFiles(full, predicate, results);
    } else if (entry.isFile()) {
      const rel = path.relative(ROOT_DIR, full).split(path.sep).join('/');
      if (predicate(rel, full)) results.push({ rel, full });
    }
  }
  return results;
}

function isVendoredSwift(rel) {
  return VENDORED_SWIFT_PREFIXES.some((prefix) => rel.startsWith(prefix));
}

function findPatternHits(text, pattern) {
  const hits = [];
  const lines = text.split('\n');
  lines.forEach((line, idx) => {
    if (pattern.test(line)) {
      hits.push({ line: idx + 1, text: line.trim() });
    }
  });
  return hits;
}

function isPositiveDebugExpr(expr) {
  return /\bDEBUG\b/.test(expr) && !/!\s*DEBUG\b/.test(expr);
}

// --- Rule evaluators (pure functions used by both live scan and --self-test) ---

function verifyLockfileEntries(entries, readFileBuffer) {
  const violations = [];
  for (const [relPath, expectedHash] of Object.entries(entries)) {
    const buf = readFileBuffer(relPath);
    if (buf === null) {
      violations.push({
        rule: 'SC-01',
        file: relPath,
        line: 1,
        message: 'Vendored BroDesign file listed in bro-design.lock.json is missing.',
      });
      continue;
    }
    const actualHash = sha256(buf);
    if (actualHash !== expectedHash) {
      violations.push({
        rule: 'SC-01',
        file: relPath,
        line: 1,
        message: `Vendored BroDesign file modified outside sync (expected ${expectedHash.slice(0, 12)}, got ${actualHash.slice(0, 12)}). Re-sync via bro-design/scripts/sync.mjs.`,
      });
    }
  }
  return violations;
}

function checkSC02Swift(relPath, source) {
  if (!relPath.startsWith('src/') || isVendoredSwift(relPath)) return [];
  const cleaned = stripSwift(source, { stripStrings: true });
  return findPatternHits(cleaned, PAID_SWIFT_PATTERN).map((hit) => ({
    rule: 'SC-02',
    file: relPath,
    line: hit.line,
    message: `Paid Apple Developer cloud/push API is forbidden: ${hit.text}`,
  }));
}

function checkSC02Config(relPath, source) {
  const cleaned =
    relPath.endsWith('.yml') || relPath.endsWith('.yaml')
      ? stripYamlComments(source)
      : source;
  return findPatternHits(cleaned, PAID_ENTITLEMENT_PATTERN).map((hit) => ({
    rule: 'SC-02',
    file: relPath,
    line: hit.line,
    message: `Paid Apple Developer entitlement is forbidden: ${hit.text}`,
  }));
}

function checkSC02BundleIsolation(relPath, projectYmlSource, targetName = 'bro-scanner') {
  const cleaned = stripYamlComments(projectYmlSource);
  const lines = cleaned.split('\n');
  let inTarget = false;
  let targetIndent = -1;
  let inConfigsDebug = false;
  let debugIndent = -1;
  let baseBundleId = null;
  let debugBundleId = null;

  for (const rawLine of lines) {
    if (!rawLine.trim()) continue;
    const indent = rawLine.length - rawLine.trimStart().length;
    const trimmed = rawLine.trim();

    if (inTarget && indent <= targetIndent) {
      inTarget = false;
      inConfigsDebug = false;
    }
    if (inConfigsDebug && indent <= debugIndent) {
      inConfigsDebug = false;
    }

    if (!inTarget && trimmed === `${targetName}:`) {
      inTarget = true;
      targetIndent = indent;
      continue;
    }

    if (!inTarget) continue;

    if (trimmed === 'Debug:') {
      inConfigsDebug = true;
      debugIndent = indent;
      continue;
    }

    const match = trimmed.match(/^PRODUCT_BUNDLE_IDENTIFIER:\s*["']?([^"'\s]+)["']?$/);
    if (match) {
      if (inConfigsDebug) {
        debugBundleId = match[1];
      } else if (baseBundleId === null) {
        baseBundleId = match[1];
      }
    }
  }

  if (!baseBundleId || !debugBundleId || baseBundleId === debugBundleId) {
    return [
      {
        rule: 'SC-02',
        file: relPath,
        line: 1,
        message: `Target "${targetName}" must keep distinct Release (${baseBundleId ?? 'missing'}) and Debug (${debugBundleId ?? 'missing'}) PRODUCT_BUNDLE_IDENTIFIER values.`,
      },
    ];
  }
  return [];
}

function checkSC03DebugGating(relPath, source) {
  if (!relPath.startsWith('src/') || isVendoredSwift(relPath)) return [];
  const cleaned = stripSwift(source, { stripStrings: false });
  const lines = cleaned.split('\n');
  const stack = [];
  const violations = [];

  lines.forEach((line, idx) => {
    const trimmed = line.trim();
    const ifMatch = trimmed.match(/^#if\s+(.+)$/);
    if (ifMatch) {
      stack.push({ isDebug: isPositiveDebugExpr(ifMatch[1]) });
      return;
    }
    const elseifMatch = trimmed.match(/^#elseif\s+(.+)$/);
    if (elseifMatch) {
      if (stack.length > 0) {
        stack[stack.length - 1].isDebug = isPositiveDebugExpr(elseifMatch[1]);
      }
      return;
    }
    if (/^#else\b/.test(trimmed)) {
      if (stack.length > 0) {
        stack[stack.length - 1].isDebug = false;
      }
      return;
    }
    if (/^#endif\b/.test(trimmed)) {
      if (stack.length > 0) stack.pop();
      return;
    }

    const inDebug = stack.some((frame) => frame.isDebug);
    if (!inDebug && DEBUG_ONLY_SYMBOL_PATTERN.test(line)) {
      violations.push({
        rule: 'SC-03',
        file: relPath,
        line: idx + 1,
        message: `Sample-scan generator or UI-test fixture seed must be gated inside #if DEBUG: ${trimmed}`,
      });
    }
  });

  return violations;
}

function checkSC04TestSkips(relPath, source) {
  if (!relPath.startsWith('tests/')) return [];
  const rawLines = source.split('\n');
  const cleanedLines = stripSwift(source, { stripStrings: false }).split('\n');
  const violations = [];

  cleanedLines.forEach((line, idx) => {
    if (!TEST_SKIP_PATTERN.test(line)) return;
    const prevRaw = idx > 0 ? rawLines[idx - 1] : '';
    const currRaw = rawLines[idx];
    if (
      TRACKED_SKIP_COMMENT_PATTERN.test(currRaw) ||
      TRACKED_SKIP_COMMENT_PATTERN.test(prevRaw)
    ) {
      return;
    }
    if (/\bXCTSkip\s*\(/.test(line)) {
      const windowText = cleanedLines.slice(Math.max(0, idx - 3), idx + 1).join('\n');
      if (OPT_IN_SCREENSHOT_SKIP_PATTERN.test(windowText)) {
        return;
      }
    }
    violations.push({
      rule: 'SC-04',
      file: relPath,
      line: idx + 1,
      message: `Skipped or disabled test without an opt-in screenshot guard or "// tracked-skip: <reason>" justification: ${line.trim()}`,
    });
  });

  return violations;
}

function checkSC05TestDoubles(relPath, source) {
  if (!relPath.startsWith('tests/')) return [];
  const cleaned = stripSwift(source, { stripStrings: true });
  const lines = cleaned.split('\n');
  const violations = [];

  lines.forEach((line, idx) => {
    const doubleMatch = line.match(TEST_DOUBLE_TYPE_PATTERN);
    if (doubleMatch) {
      violations.push({
        rule: 'SC-05',
        file: relPath,
        line: idx + 1,
        message: `Mock/Stub/Fake test double "${doubleMatch[1]}" is forbidden in tests/. Run real stores against temporary directories instead.`,
      });
      return;
    }
    const protoMatch = line.match(URL_PROTOCOL_SUBCLASS_PATTERN);
    if (protoMatch) {
      violations.push({
        rule: 'SC-05',
        file: relPath,
        line: idx + 1,
        message: `URLProtocol test double "${protoMatch[1]}" is forbidden in tests/.`,
      });
    }
  });

  return violations;
}

const TAB_BAR_MINIMIZE_ON_SCROLL_PATTERN = /\.tabBarMinimizeBehavior\s*\(\s*\.onScrollDown\s*\)/;

function checkSC06TabBarMinimize(relPath, source) {
  if (!relPath.startsWith('src/')) return [];
  const cleaned = stripSwift(source, { stripStrings: true });
  const lines = cleaned.split('\n');
  const violations = [];
  lines.forEach((line, idx) => {
    if (TAB_BAR_MINIMIZE_ON_SCROLL_PATTERN.test(line)) {
      violations.push({
        rule: 'SC-06',
        file: relPath,
        line: idx + 1,
        message: 'Do not enable .tabBarMinimizeBehavior(.onScrollDown) on FAB-bearing TabView shells (iOS 26 exposes no public collapse animation progress, causing hardware FAB lag/desync).',
      });
    }
  });
  return violations;
}

function findBroDesignAuditScript() {
  const candidates = [
    process.env.BRO_DESIGN_DIR,
    path.resolve(ROOT_DIR, '../bro-design'),
    '/Users/user/Documents/bro-design',
  ].filter(Boolean);

  for (const dir of candidates) {
    const script = path.join(dir, 'scripts/audit-drift.mjs');
    if (fs.existsSync(script)) return script;
  }
  return null;
}

// --- Self-test suite ---

function runSelfTest() {
  const failures = [];
  const assert = (ruleId, label, condition) => {
    if (!condition) failures.push(`[${ruleId}] ${label}`);
  };

  // SC-01: lockfile SHA-256 verification
  const goodBuf = Buffer.from('public enum BroColor {}\n');
  const goodHash = sha256(goodBuf);
  const sc01Bad = verifyLockfileEntries(
    { 'src/App/Shared/BroDesign/BroTokens.swift': goodHash },
    () => Buffer.from('public enum BroColor { /* hand-edited */ }\n')
  );
  const sc01Good = verifyLockfileEntries(
    { 'src/App/Shared/BroDesign/BroTokens.swift': goodHash },
    () => goodBuf
  );
  assert('SC-01', 'must catch modified vendored file', sc01Bad.length === 1);
  assert('SC-01', 'must allow matching lockfile hash', sc01Good.length === 0);

  // SC-02: Paid entitlements, cloud/push APIs, and Debug/Release bundle ID isolation
  const sc02BadSwift = checkSC02Swift(
    'src/App/BroScannerApp.swift',
    'import CloudKit\nUIApplication.shared.registerForRemoteNotifications()\n'
  );
  const sc02GoodSwift = checkSC02Swift(
    'src/App/BroScannerApp.swift',
    'import SwiftUI\n// import CloudKit\nlet note = "registerForRemoteNotifications()"\n'
  );
  const sc02BadConfig = checkSC02Config(
    'project.yml',
    'entitlements:\n  properties:\n    aps-environment: development\n    com.apple.security.application-groups: []\n'
  );
  const sc02GoodConfig = checkSC02Config(
    'project.yml',
    '# aps-environment is never enabled\nUIFileSharingEnabled: true\n'
  );
  const sc02BadBundle = checkSC02BundleIsolation(
    'project.yml',
    'targets:\n  bro-scanner:\n    settings:\n      base:\n        PRODUCT_BUNDLE_IDENTIFIER: local.bro-scanner.ios\n'
  );
  const sc02GoodBundle = checkSC02BundleIsolation(
    'project.yml',
    'targets:\n  bro-scanner:\n    settings:\n      base:\n        PRODUCT_BUNDLE_IDENTIFIER: local.bro-scanner.ios\n      configs:\n        Debug:\n          PRODUCT_BUNDLE_IDENTIFIER: local.bro-scanner.ios.debug\n'
  );
  assert('SC-02', 'must catch CloudKit and remote push registration in Swift', sc02BadSwift.length === 2);
  assert('SC-02', 'must allow local Swift code and ignore comments/strings', sc02GoodSwift.length === 0);
  assert('SC-02', 'must catch paid entitlements in config', sc02BadConfig.length === 2);
  assert('SC-02', 'must allow local config and ignore YAML comments', sc02GoodConfig.length === 0);
  assert('SC-02', 'must catch missing Debug bundle ID override', sc02BadBundle.length === 1);
  assert('SC-02', 'must allow distinct Release and Debug bundle IDs', sc02GoodBundle.length === 0);

  // SC-03: Sample-scan and UI-test fixture seeding must stay inside #if DEBUG
  const sc03BadUngated = checkSC03DebugGating(
    'src/App/Pages/Home/HomeView.swift',
    'let pages = DocumentImageProcessor.generateSamplePages(title: "Test")\n'
  );
  const sc03BadElse = checkSC03DebugGating(
    'src/App/BroScannerApp.swift',
    '#if DEBUG\nlet a = 1\n#else\nif env["BRO_SCANNER_UI_TEST_SEED"] == "seeded" {}\n#endif\n'
  );
  const sc03GoodDebug = checkSC03DebugGating(
    'src/App/BroScannerApp.swift',
    '#if DEBUG\n#if canImport(UIKit)\nlet pages = DocumentImageProcessor.generateSamplePages()\nlet seed = env["BRO_SCANNER_UI_TEST_SEED"]\n#endif\n#endif\n// generateSamplePages in comment\n'
  );
  assert('SC-03', 'must catch ungated sample generator call', sc03BadUngated.length === 1);
  assert('SC-03', 'must catch UI test seed inside #else branch', sc03BadElse.length === 1);
  assert('SC-03', 'must allow sample/seed symbols inside #if DEBUG and comments', sc03GoodDebug.length === 0);

  // SC-04: Block skipped/disabled tests without explicit tracked/opt-in reason
  const sc04BadSkip = checkSC04TestSkips(
    'tests/BroScannerTests/DocumentEditingTests.swift',
    '@Test(.disabled())\nfunc testCrop() {}\n'
  );
  const sc04BadXCTSkip = checkSC04TestSkips(
    'tests/BroScannerUITests/BroScannerUITests.swift',
    'func testFlaky() throws {\n    throw XCTSkip("flaky")\n}\n'
  );
  const sc04GoodOptIn = checkSC04TestSkips(
    'tests/BroScannerUITests/BroScannerUITests.swift',
    'guard env["BRO_SCANNER_CAPTURE_SCREENSHOTS"] == "1" else {\n    throw XCTSkip("Set BRO_SCANNER_CAPTURE_SCREENSHOTS=1 to capture screenshots.")\n}\n'
  );
  const sc04GoodTracked = checkSC04TestSkips(
    'tests/BroScannerTests/DocumentEditingTests.swift',
    '// tracked-skip: #42 waiting for simulator VisionKit support\n@Test(.disabled("tracked"))\nfunc testVisionKit() {}\n'
  );
  assert('SC-04', 'must catch Swift Testing .disabled() without tracked-skip', sc04BadSkip.length === 1);
  assert('SC-04', 'must catch XCTSkip without opt-in guard or tracked-skip', sc04BadXCTSkip.length === 1);
  assert('SC-04', 'must allow opt-in screenshot capture XCTSkip', sc04GoodOptIn.length === 0);
  assert('SC-04', 'must allow explicitly tracked-skip annotated test', sc04GoodTracked.length === 0);

  // SC-05: Block Mock/Stub/Fake/URLProtocol test doubles in tests/
  const sc05BadMock = checkSC05TestDoubles(
    'tests/BroScannerTests/DocumentFileStoreTests.swift',
    'final class MockDocumentFileStore {}\nclass FakeProtocol: URLProtocol {}\n'
  );
  const sc05GoodReal = checkSC05TestDoubles(
    'tests/BroScannerTests/DocumentFileStoreTests.swift',
    '// MockDocumentFileStore is forbidden\nlet label = "StubStore"\nstruct FixtureDocument {}\n'
  );
  assert('SC-05', 'must catch Mock/Fake/URLProtocol test doubles', sc05BadMock.length === 2);
  assert('SC-05', 'must allow real test fixtures and ignore comments/strings', sc05GoodReal.length === 0);

  // SC-06: Block .tabBarMinimizeBehavior(.onScrollDown) on FAB-bearing TabView shells
  const sc06Bad = checkSC06TabBarMinimize(
    'src/App/Layout/AppShell.swift',
    'TabView { HomeView() }\n  .tabBarMinimizeBehavior(.onScrollDown)\n'
  );
  const sc06Good = checkSC06TabBarMinimize(
    'src/App/Layout/AppShell.swift',
    '// .tabBarMinimizeBehavior(.onScrollDown) is blocked\nTabView { HomeView() }\n  .tint(BroColor.accent)\n'
  );
  assert('SC-06', 'must catch .tabBarMinimizeBehavior(.onScrollDown) in src/', sc06Bad.length === 1);
  assert('SC-06', 'must allow standard TabView and ignore comments', sc06Good.length === 0);

  if (failures.length > 0) {
    console.error('check-invariants self-test FAILED:');
    for (const f of failures) console.error(`  - ${f}`);
    process.exit(1);
  }
  console.log('check-invariants self-test passed (6 rules: SC-01..SC-06).');
  process.exit(0);
}

// --- Main repository scan ---

function runScan() {
  const violations = [];

  // SC-01A: Verify bro-design.lock.json hashes
  const lockPath = path.join(ROOT_DIR, 'bro-design.lock.json');
  if (!fs.existsSync(lockPath)) {
    violations.push({
      rule: 'SC-01',
      file: 'bro-design.lock.json',
      line: 1,
      message: 'bro-design.lock.json is missing.',
    });
  } else {
    const lock = JSON.parse(fs.readFileSync(lockPath, 'utf8'));
    violations.push(
      ...verifyLockfileEntries(lock.files ?? {}, (relPath) => {
        const abs = path.join(ROOT_DIR, relPath);
        return fs.existsSync(abs) ? fs.readFileSync(abs) : null;
      })
    );
  }

  // SC-01B: Run sibling bro-design drift auditor if available
  const auditScript = findBroDesignAuditScript();
  if (auditScript) {
    try {
      const output = execFileSync(process.execPath, [auditScript, ROOT_DIR], {
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'pipe'],
      }).trim();
      if (output) console.log(`[SC-01] ${output}`);
    } catch (err) {
      const detail = `${err.stdout ?? ''}\n${err.stderr ?? ''}`.trim();
      violations.push({
        rule: 'SC-01',
        file: 'bro-design-audit.json',
        line: 1,
        message: `bro-design drift audit failed:\n${detail}`,
      });
    }
  } else if (process.env.BRO_DESIGN_REQUIRE_AUDIT === '1') {
    violations.push({
      rule: 'SC-01',
      file: 'bro-design-audit.json',
      line: 1,
      message: 'BRO_DESIGN_REQUIRE_AUDIT=1 set, but bro-design/scripts/audit-drift.mjs was not found.',
    });
  } else {
    console.log('[SC-01] bro-design lockfile verified (sibling bro-design repo not found; skipped external drift scan).');
  }

  // SC-02 (Swift), SC-03, SC-06 across src/**/*.swift
  const swiftFiles = walkFiles(path.join(ROOT_DIR, 'src'), (rel) => rel.endsWith('.swift'));
  for (const { rel, full } of swiftFiles) {
    const source = fs.readFileSync(full, 'utf8');
    violations.push(...checkSC02Swift(rel, source));
    violations.push(...checkSC03DebugGating(rel, source));
    violations.push(...checkSC06TabBarMinimize(rel, source));
  }

  // SC-04, SC-05 across tests/**/*.swift
  const testSwiftFiles = walkFiles(path.join(ROOT_DIR, 'tests'), (rel) => rel.endsWith('.swift'));
  for (const { rel, full } of testSwiftFiles) {
    const source = fs.readFileSync(full, 'utf8');
    violations.push(...checkSC04TestSkips(rel, source));
    violations.push(...checkSC05TestDoubles(rel, source));
  }

  // SC-02 (Config, entitlements, Debug/Release bundle ID isolation)
  const projectYml = path.join(ROOT_DIR, 'project.yml');
  if (fs.existsSync(projectYml)) {
    const ymlText = fs.readFileSync(projectYml, 'utf8');
    violations.push(...checkSC02Config('project.yml', ymlText));
    violations.push(...checkSC02BundleIsolation('project.yml', ymlText, 'bro-scanner'));
  }
  const entitlementFiles = walkFiles(ROOT_DIR, (rel) => rel.endsWith('.entitlements'));
  for (const { rel, full } of entitlementFiles) {
    violations.push(...checkSC02Config(rel, fs.readFileSync(full, 'utf8')));
  }

  if (violations.length > 0) {
    console.error(`check-invariants FAILED (${violations.length} violation(s)):`);
    for (const v of violations) {
      console.error(`  [${v.rule}] ${v.file}:${v.line}: ${v.message}`);
    }
    process.exit(1);
  }

  console.log(
    `check-invariants passed (${swiftFiles.length} src + ${testSwiftFiles.length} test Swift files checked, 0 violations).`
  );
}

if (process.argv.includes('--self-test')) {
  runSelfTest();
} else {
  runScan();
}
