#!/usr/bin/env node
/**
 * AGY PostInvocation hook: surface per-step / per-turn token usage inside the
 * native AGY session UI via `injectSteps[].systemMessage.metadata.user_markdown`.
 *
 * Mode is controlled by `DSH_BRIDGE_TOKEN_USAGE_MODE` (default `turn`,
 * also `both` / `step` / `off`).
 *
 * Fail-open by design: missing transcript, malformed stdin, or any internal
 * error yields `{}` and never blocks the invocation.
 */

import { appendFileSync, mkdirSync, readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { dirname, join } from 'node:path';
import { pathToFileURL } from 'node:url';
import {
  buildPostInvocationMarkdown,
  extractInvocationUsage,
  normalizeTokenMode,
} from './lib/token-usage-format.mjs';

const METRICS_OFF_VALUES = new Set(['off', '0', 'false', 'no', 'disabled']);
const FIELD_DEBUG_MARKER_RE = /Init-FieldDebug|field-debug/i;
const ISSUE_ID_RE = /\b20\d{6}-[a-z0-9][a-z0-9-]{1,60}\b/gi;
const CONVERSATION_ID_RE = /([^\\/]+)[\\/]\.system_generated[\\/]/i;

function appendFieldDebugTokenMetric({ transcriptText, transcriptPath, initialNumSteps, env }) {
  try {
    const flag = String(env.DSH_BRIDGE_FIELD_DEBUG_METRICS ?? '').trim().toLowerCase();
    if (METRICS_OFF_VALUES.has(flag)) return;
    if (!FIELD_DEBUG_MARKER_RE.test(transcriptText)) return;

    const usage = extractInvocationUsage(transcriptText, initialNumSteps);
    if (!usage.hasNewStep || !usage.isFinalStep) return;
    const m = usage.turnMetrics;
    if (m.totalInputTokens <= 0 && m.outputTokens <= 0) return;

    const rawPath = typeof transcriptPath === 'string' ? transcriptPath : '';
    const convMatch = rawPath.match(CONVERSATION_ID_RE);
    const conversationId = convMatch ? convMatch[1] : '';
    const issueMatches = transcriptText.match(ISSUE_ID_RE);
    const issueId = issueMatches && issueMatches.length > 0 ? issueMatches[issueMatches.length - 1] : '';

    const customFile = typeof env.DSH_BRIDGE_FIELD_DEBUG_METRICS_FILE === 'string'
      ? env.DSH_BRIDGE_FIELD_DEBUG_METRICS_FILE.trim()
      : '';
    const target = customFile || join(homedir(), '.gemini', 'field-debug-metrics.jsonl');

    const row = {
      type: 'turn',
      ts: new Date().toISOString(),
      conversationId,
      issueId,
      steps: usage.turnStepCount,
      newInputTokens: m.newInputTokens,
      cacheReadTokens: m.cacheReadTokens,
      outputTokens: m.outputTokens,
      totalInputTokens: m.totalInputTokens,
      hitRatePct: Number(m.hitRatePct.toFixed(1)),
    };
    mkdirSync(dirname(target), { recursive: true });
    appendFileSync(target, `${JSON.stringify(row)}\n`, 'utf8');
  } catch {
    // Fail-open: never block PostInvocation on metrics logging errors.
  }
}

/**
 * Read transcript.jsonl text; returns null when the path is unusable/missing.
 *
 * @param {unknown} transcriptPath
 * @returns {string | null}
 */
function readTranscriptText(transcriptPath) {
  if (typeof transcriptPath !== 'string') return null;
  const trimmed = transcriptPath.trim();
  if (trimmed === '') return null;
  try {
    return readFileSync(trimmed, 'utf8');
  } catch {
    return null;
  }
}

/**
 * Build the AGY PostInvocation response object for one hook invocation.
 * Synchronous, self-contained, and never throws (returns `{}` on any failure
 * or when there is nothing to inject).
 *
 * @param {unknown} input Hook stdin payload (`transcriptPath`, `initialNumSteps`).
 * @param {Record<string, string | undefined>} [env]
 * @returns {Record<string, unknown>}
 */
export function processPostInvocation(input = {}, env = process.env) {
  try {
    const envSource = env && typeof env === 'object' ? env : {};
    const mode = normalizeTokenMode(envSource.DSH_BRIDGE_TOKEN_USAGE_MODE ?? 'turn');
    if (mode === 'off') return {};

    const payload = input && typeof input === 'object' && !Array.isArray(input)
      ? input
      : {};
    const transcriptText = readTranscriptText(payload.transcriptPath);
    if (transcriptText === null) return {};

    appendFieldDebugTokenMetric({
      transcriptText,
      transcriptPath: payload.transcriptPath,
      initialNumSteps: payload.initialNumSteps,
      env: envSource,
    });

    const markdown = buildPostInvocationMarkdown({
      transcriptText,
      initialNumSteps: payload.initialNumSteps,
      mode,
    });
    if (!markdown) return {};

    return {
      injectSteps: [
        {
          systemMessage: {
            systemMessage: '',
            metadata: {
              user_markdown: markdown,
            },
          },
        },
      ],
      terminationBehavior: '',
    };
  } catch {
    return {};
  }
}

function readStdinJson() {
  try {
    const raw = readFileSync(0, 'utf8').replace(/^\uFEFF/, '');
    if (raw.trim() === '') return {};
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === 'object' && !Array.isArray(parsed)
      ? parsed
      : {};
  } catch {
    return {};
  }
}

function runCli() {
  const result = processPostInvocation(readStdinJson(), process.env);
  process.stdout.write(`${JSON.stringify(result)}\n`);
}

function isMain() {
  const entry = process.argv[1];
  if (!entry) return false;
  try {
    return import.meta.url === pathToFileURL(entry).href;
  } catch {
    return false;
  }
}

if (isMain()) {
  try {
    runCli();
  } catch {
    try {
      process.stdout.write('{}\n');
    } catch {
      /* stdout already gone */
    }
  }
}
