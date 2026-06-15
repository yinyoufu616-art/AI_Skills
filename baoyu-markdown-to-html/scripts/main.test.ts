import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import process from "node:process";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";

import {
  applyInteractiveChecklist,
  injectChecklistPersistenceScript,
  injectInteractiveChecklists,
} from "./interactive-checklist.ts";

const execFileAsync = promisify(execFile);
const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const SCRIPT_PATH = path.join(SCRIPT_DIR, "main.ts");
const RUNNER = process.env.BAOYU_TEST_RUNNER ?? process.execPath;

async function runCli(args: string[]): Promise<{ stdout: string; stderr: string }> {
  return execFileAsync(RUNNER, [SCRIPT_PATH, ...args], { cwd: SCRIPT_DIR });
}

async function makeTempDir(prefix: string): Promise<string> {
  return fs.mkdtemp(path.join(os.tmpdir(), prefix));
}

test("CLI forwards wrapper title and package render options", { timeout: 120_000 }, async () => {
  const root = await makeTempDir("baoyu-markdown-to-html-cli-");
  const markdownPath = path.join(root, "article.md");
  await fs.writeFile(markdownPath, "## Section\n\nParagraph with **bold** text.\n", "utf-8");

  const { stdout } = await runCli([
    markdownPath,
    "--theme", "grace",
    "--color", "red",
    "--font-family", "mono",
    "--font-size", "18",
    "--keep-title",
    "--title", "Overridden",
  ]);

  const result = JSON.parse(stdout.trim()) as {
    htmlPath: string;
    title: string;
  };

  assert.equal(result.title, "Overridden");

  const html = await fs.readFile(result.htmlPath, "utf-8");
  assert.match(html, /<title>Overridden<\/title>/);
  assert.match(html, /<h2[^>]*style="[^"]*background: #A93226/);
  assert.match(html, /<strong[^>]*style="[^"]*color: #A93226/);
  assert.match(
    html,
    /<body[^>]*style="[^"]*font-family: Menlo, Monaco, 'Courier New', monospace;[^"]*font-size: 18px/,
  );
});

test("CLI renders Obsidian wikilink images with alt text and Attachments fallback", { timeout: 120_000 }, async () => {
  const root = await makeTempDir("baoyu-markdown-to-html-wikilink-cli-");
  const attachmentsDir = path.join(root, "Attachments");
  await fs.mkdir(attachmentsDir, { recursive: true });
  await fs.writeFile(path.join(root, "a.png"), "a", "utf-8");
  await fs.writeFile(path.join(attachmentsDir, "b.webp"), "b", "utf-8");

  const markdownPath = path.join(root, "article.md");
  await fs.writeFile(
    markdownPath,
    [
      "## Section",
      "",
      "![[a.png]]",
      "",
      "![[b.webp|B alt]]",
    ].join("\n"),
    "utf-8",
  );

  const { stdout } = await runCli([
    markdownPath,
    "--keep-title",
  ]);

  const result = JSON.parse(stdout.trim()) as {
    contentImages: Array<{
      alt?: string;
      localPath: string;
      originalPath: string;
      placeholder: string;
    }>;
    htmlPath: string;
  };

  assert.deepEqual(
    result.contentImages.map(({ alt, localPath, originalPath, placeholder }) => ({
      alt,
      localPath,
      originalPath,
      placeholder,
    })),
    [
      {
        alt: "",
        localPath: path.join(root, "a.png"),
        originalPath: "a.png",
        placeholder: "MDTOHTMLIMGPH_1",
      },
      {
        alt: "B alt",
        localPath: path.join(attachmentsDir, "b.webp"),
        originalPath: "b.webp",
        placeholder: "MDTOHTMLIMGPH_2",
      },
    ],
  );

  const html = await fs.readFile(result.htmlPath, "utf-8");
  assert.match(html, /<img src="a\.png" data-local-path="[^"]+a\.png" alt=""/);
  assert.match(
    html,
    /<img src="b\.webp" data-local-path="[^"]+Attachments[^"]+b\.webp" alt="B alt"/,
  );
});

test("injectInteractiveChecklists converts GFM task list items", () => {
  const input = '<ul class="ul"><li class="listitem">• [ ] Todo item</li></ul>';
  const { html, count } = injectInteractiveChecklists(input);

  assert.equal(count, 1);
  assert.match(html, /<input type="checkbox" data-checklist-id="0"/);
  assert.match(html, /Todo item<\/span><\/label>/);
  assert.doesNotMatch(html, /\[ \]/);
  assert.match(html, /list-style:none/);
});

test("injectInteractiveChecklists marks checked GFM items", () => {
  const input = '<ul><li>• [x] Done item</li></ul>';
  const { html } = injectInteractiveChecklists(input);

  assert.match(html, /data-checklist-id="0"[^>]*checked/);
});

test("injectInteractiveChecklists converts inline box options as a radio group", () => {
  const input = '<table><tbody><tr><td>□通过 □失败</td></tr></tbody></table>';
  const { html, count } = injectInteractiveChecklists(input);

  assert.equal(count, 2);
  assert.match(html, /data-checklist-group="inline-0"/);
  assert.match(html, /<span>通过<\/span>/);
  assert.match(html, /<span>失败<\/span>/);
  assert.doesNotMatch(html, /□通过/);
});

test("injectInteractiveChecklists injects checkbox into empty table column", () => {
  const input = [
    "<table>",
    "<thead><th>步骤</th><th>操作</th><th>□</th></thead>",
    "<tbody><tr><td>A1</td><td>连接</td><td></td></tr></tbody>",
    "</table>",
  ].join("");

  const { html, count } = injectInteractiveChecklists(input);
  assert.equal(count, 1);
  assert.match(html, /<td><label[^>]*><input type="checkbox" data-checklist-id="0"/);
});

test("applyInteractiveChecklist adds persistence script", () => {
  const input = '<ul><li>• [ ] Item</li></ul>';
  const { html, count } = applyInteractiveChecklist(input, "baoyu-checklist:/tmp/test.md");

  assert.equal(count, 1);
  assert.match(html, /STORAGE_KEY = "baoyu-checklist:\/tmp\/test\.md"/);
  assert.match(html, /<script>[\s\S]*localStorage[\s\S]*<\/script>/);
});

test("injectChecklistPersistenceScript appends script when body tag missing", () => {
  const html = injectChecklistPersistenceScript("<div>content</div>", "baoyu-checklist:key");
  assert.match(html, /<script>[\s\S]*localStorage[\s\S]*<\/script>/);
});

test("CLI supports --interactive-checklist", { timeout: 120_000 }, async () => {
  const root = await makeTempDir("baoyu-markdown-to-html-checklist-");
  const markdownPath = path.join(root, "checklist.md");
  await fs.writeFile(
    markdownPath,
    [
      "## Checklist",
      "",
      "- [ ] First task",
      "- [x] Done task",
      "",
      "| 步骤 | 结果 | □ |",
      "|---|---|---|",
      "| A1 | ok | |",
      "",
      "| 字段 | 选项 |",
      "|---|---|",
      "| 结果 | □通过 □失败 |",
    ].join("\n"),
    "utf-8",
  );

  const { stdout } = await runCli([
    markdownPath,
    "--keep-title",
    "--interactive-checklist",
  ]);

  const result = JSON.parse(stdout.trim()) as {
    checklistCount?: number;
    htmlPath: string;
  };

  assert.ok((result.checklistCount ?? 0) >= 4);

  const html = await fs.readFile(result.htmlPath, "utf-8");
  assert.match(html, /data-checklist-id="/);
  assert.match(html, /STORAGE_KEY = "baoyu-checklist:/);
  assert.match(html, /data-checklist-group="/);
  assert.doesNotMatch(html, /• \[ \]/);
});
