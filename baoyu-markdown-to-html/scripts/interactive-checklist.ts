const CHECKBOX_STYLE =
  "margin-right:0.35em;vertical-align:middle;cursor:pointer;flex-shrink:0;margin-top:0.2em;";
const LABEL_STYLE =
  "display:flex;align-items:flex-start;gap:0.25em;cursor:pointer;margin:0.2em 0;";
const INLINE_LABEL_STYLE =
  "display:inline-flex;align-items:center;margin-right:0.75em;cursor:pointer;white-space:nowrap;";

const TASK_LIST_PREFIX = /^(?:•\s*)?\[\s*([xX]?)\s*\]\s*/;
const INLINE_BOX_PATTERN = /□\s*([^□<]+?)(?=\s*□|$)/g;

interface ChecklistState {
  nextId: number;
}

function createCheckbox(
  state: ChecklistState,
  options: {
    checked?: boolean;
    group?: string;
    labelHtml?: string;
    inline?: boolean;
  },
): string {
  const id = state.nextId;
  state.nextId += 1;

  const checkedAttr = options.checked ? " checked" : "";
  const groupAttr = options.group
    ? ` data-checklist-group="${escapeHtmlAttribute(options.group)}"`
    : "";
  const input = `<input type="checkbox" data-checklist-id="${id}"${groupAttr}${checkedAttr} `
    + `style="${CHECKBOX_STYLE}">`;

  if (options.inline) {
    const labelText = options.labelHtml ?? "";
    return `<label style="${INLINE_LABEL_STYLE}">${input}<span>${labelText}</span></label>`;
  }

  const labelText = options.labelHtml ?? "";
  return `<label style="${LABEL_STYLE}">${input}<span>${labelText}</span></label>`;
}

function escapeHtmlText(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
}

function escapeHtmlAttribute(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/"/g, "&quot;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
}

function stripHtmlText(value: string): string {
  return value
    .replace(/<[^>]+>/g, "")
    .replace(/&nbsp;/g, " ")
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, "\"")
    .trim();
}

function transformTaskListItems(html: string, state: ChecklistState): string {
  const ulPattern = /<ul([^>]*)>([\s\S]*?)<\/ul>/gi;

  return html.replace(ulPattern, (ulMatch, ulAttrs, ulInner) => {
    let hasChecklist = false;
    const transformedInner = ulInner.replace(
      /<li([^>]*)>([\s\S]*?)<\/li>/gi,
      (liMatch: string, liAttrs: string, liInner: string) => {
        const taskMatch = liInner.match(TASK_LIST_PREFIX);
        if (!taskMatch) {
          return liMatch;
        }

        hasChecklist = true;
        const checked = taskMatch[1] !== "";
        const rest = liInner.slice(taskMatch[0].length);
        const checkbox = createCheckbox(state, { checked, labelHtml: rest });
        const liStyleMatch = /style="([^"]*)"/i.exec(liAttrs);
        const mergedLiStyle = liStyleMatch
          ? `${liStyleMatch[1]};list-style:none;margin:0.2em 0;`
          : "list-style:none;margin:0.2em 0;";
        const newLiAttrs = liStyleMatch
          ? liAttrs.replace(liStyleMatch[0], `style="${mergedLiStyle}"`)
          : `${liAttrs} style="${mergedLiStyle}"`;
        return `<li${newLiAttrs}>${checkbox}</li>`;
      },
    );

    if (!hasChecklist) {
      return ulMatch;
    }

    const styleMatch = /style="([^"]*)"/i.exec(ulAttrs);
    const existingStyle = styleMatch?.[1] ?? "";
    const mergedStyle = `${existingStyle};list-style:none;padding-left:0;margin-left:0;`.replace(/^;/, "");
    const newUlAttrs = styleMatch
      ? ulAttrs.replace(styleMatch[0], `style="${mergedStyle}"`)
      : `${ulAttrs} style="${mergedStyle}"`;

    return `<ul${newUlAttrs}>${transformedInner}</ul>`;
  });
}

function transformInlineBoxCells(html: string, state: ChecklistState): string {
  return html.replace(/<td([^>]*)>([\s\S]*?)<\/td>/gi, (tdMatch, tdAttrs, tdInner) => {
    if (!tdInner.includes("□") || !INLINE_BOX_PATTERN.test(tdInner)) {
      INLINE_BOX_PATTERN.lastIndex = 0;
      return tdMatch;
    }
    INLINE_BOX_PATTERN.lastIndex = 0;

    const plainText = stripHtmlText(tdInner);
    if (!plainText.includes("□")) {
      return tdMatch;
    }

    const group = `inline-${state.nextId}`;
    let output = "";
    let lastIndex = 0;
    let match: RegExpExecArray | null;
    INLINE_BOX_PATTERN.lastIndex = 0;

    while ((match = INLINE_BOX_PATTERN.exec(tdInner)) !== null) {
      output += tdInner.slice(lastIndex, match.index);
      const labelText = escapeHtmlText(match[1]!.trim());
      output += createCheckbox(state, {
        group,
        labelHtml: labelText,
        inline: true,
      });
      lastIndex = match.index + match[0].length;
    }

    output += tdInner.slice(lastIndex);
    return `<td${tdAttrs}>${output}</td>`;
  });
}

function transformTableCheckboxColumns(html: string, state: ChecklistState): string {
  let tableIndex = 0;

  return html.replace(/<table([^>]*)>([\s\S]*?)<\/table>/gi, (tableMatch, tableAttrs, tableInner) => {
    const currentTableIndex = tableIndex;
    tableIndex += 1;

    const headerMatch = /<thead[^>]*>([\s\S]*?)<\/thead>/i.exec(tableInner)
      ?? /<tbody[^>]*>\s*<tr[^>]*>([\s\S]*?)<\/tr>/i.exec(tableInner);
    if (!headerMatch) {
      return tableMatch;
    }

    const headerCells = [...headerMatch[1]!.matchAll(/<th([^>]*)>([\s\S]*?)<\/th>/gi)];
    const checkboxColumnIndex = headerCells.findIndex((cell) => stripHtmlText(cell[2]!) === "□");
    if (checkboxColumnIndex < 0) {
      return tableMatch;
    }

    let rowIndex = 0;
    const transformedInner = tableInner.replace(
      /<tr([^>]*)>([\s\S]*?)<\/tr>/gi,
      (rowMatch, rowAttrs, rowInner) => {
        if (rowIndex === 0 && /<th/i.test(rowInner)) {
          rowIndex += 1;
          return rowMatch;
        }
        rowIndex += 1;

        const cells = [...rowInner.matchAll(/<td([^>]*)>([\s\S]*?)<\/td>/gi)];
        if (checkboxColumnIndex >= cells.length) {
          return rowMatch;
        }

        const targetCell = cells[checkboxColumnIndex]!;
        const cellInner = targetCell[2]!;
        if (stripHtmlText(cellInner) !== "" || cellInner.includes("checkbox")) {
          return rowMatch;
        }

        const checkbox = createCheckbox(state, {});
        const newCell = `<td${targetCell[1]!}>${checkbox}</td>`;
        let cellCursor = 0;
        let rebuiltRow = "";
        for (let i = 0; i < cells.length; i += 1) {
          const cell = cells[i]!;
          const cellStart = rowInner.indexOf(cell[0], cellCursor);
          rebuiltRow += rowInner.slice(cellCursor, cellStart);
          rebuiltRow += i === checkboxColumnIndex ? newCell : cell[0];
          cellCursor = cellStart + cell[0].length;
        }
        rebuiltRow += rowInner.slice(cellCursor);
        return `<tr${rowAttrs}>${rebuiltRow}</tr>`;
      },
    );

    void currentTableIndex;
    return `<table${tableAttrs}>${transformedInner}</table>`;
  });
}

export function injectInteractiveChecklists(html: string): { html: string; count: number } {
  const state: ChecklistState = { nextId: 0 };

  let result = html;
  result = transformTaskListItems(result, state);
  result = transformTableCheckboxColumns(result, state);
  result = transformInlineBoxCells(result, state);

  return { html: result, count: state.nextId };
}

export function injectChecklistPersistenceScript(html: string, storageKey: string): string {
  const escapedKey = escapeHtmlAttribute(storageKey);
  const script = `<script>
(function () {
  var STORAGE_KEY = "${escapedKey}";
  function readState() {
    try {
      var raw = localStorage.getItem(STORAGE_KEY);
      if (!raw) return { checked: [], groups: {} };
      var parsed = JSON.parse(raw);
      return {
        checked: Array.isArray(parsed.checked) ? parsed.checked : [],
        groups: parsed.groups && typeof parsed.groups === "object" ? parsed.groups : {}
      };
    } catch (e) {
      return { checked: [], groups: {} };
    }
  }
  function writeState(state) {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
    } catch (e) {}
  }
  function collectState() {
    var checked = [];
    var groups = {};
    document.querySelectorAll("input[data-checklist-id]").forEach(function (input) {
      var id = Number(input.getAttribute("data-checklist-id"));
      if (!Number.isFinite(id)) return;
      if (input.checked) checked.push(id);
      var group = input.getAttribute("data-checklist-group");
      if (group && input.checked) groups[group] = id;
    });
    return { checked: checked, groups: groups };
  }
  function applySavedState(state) {
    var hasSaved = state.checked.length > 0 || Object.keys(state.groups).length > 0;
    if (!hasSaved) return;
    document.querySelectorAll("input[data-checklist-id]").forEach(function (input) {
      input.checked = false;
    });
    state.checked.forEach(function (id) {
      var input = document.querySelector('input[data-checklist-id="' + id + '"]');
      if (input) input.checked = true;
    });
    Object.keys(state.groups).forEach(function (group) {
      var id = state.groups[group];
      var input = document.querySelector('input[data-checklist-id="' + id + '"]');
      if (input) input.checked = true;
    });
  }
  function onChange(event) {
    var input = event.target;
    if (!input || !input.getAttribute || !input.getAttribute("data-checklist-id")) return;
    var group = input.getAttribute("data-checklist-group");
    if (group && input.checked) {
      document.querySelectorAll('input[data-checklist-group="' + group + '"]').forEach(function (peer) {
        if (peer !== input) peer.checked = false;
      });
    }
    writeState(collectState());
  }
  document.addEventListener("DOMContentLoaded", function () {
    applySavedState(readState());
    document.addEventListener("change", onChange);
  });
})();
</script>`;

  if (html.includes("</body>")) {
    return html.replace("</body>", `${script}\n</body>`);
  }
  return `${html}\n${script}`;
}

export function applyInteractiveChecklist(
  html: string,
  storageKey: string,
): { html: string; count: number } {
  const { html: withChecklists, count } = injectInteractiveChecklists(html);
  if (count === 0) {
    return { html, count: 0 };
  }
  return {
    html: injectChecklistPersistenceScript(withChecklists, storageKey),
    count,
  };
}
