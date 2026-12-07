// Tagged templates: html`...` escapes its values, css`...` builds a constructable stylesheet.

const RAW = Symbol("raw");

export interface Raw {
  readonly [RAW]: true;
  readonly text: string;
}

export function raw(text: string): Raw {
  return { [RAW]: true, text } as Raw;
}

const ESCAPES: Readonly<Record<string, string>> = {
  "&": "&amp;",
  "<": "&lt;",
  ">": "&gt;",
  '"': "&quot;",
  "'": "&#39;",
};

function isRaw(value: unknown): value is Raw {
  return typeof value === "object" && value !== null && RAW in value;
}

function escapeText(value: unknown): string {
  return String(value).replace(/[&<>"']/g, (ch) => ESCAPES[ch]);
}

export function html(strings: TemplateStringsArray, ...values: unknown[]): string {
  let out = strings[0];
  values.forEach((value, i) => {
    out += (isRaw(value) ? value.text : escapeText(value)) + strings[i + 1];
  });
  return out;
}

export function css(strings: TemplateStringsArray, ...values: unknown[]): CSSStyleSheet {
  const text = strings.reduce(
    (acc, part, i) => acc + part + (i < values.length ? String(values[i]) : ""),
    "",
  );
  const sheet = new CSSStyleSheet();
  sheet.replaceSync(text);
  return sheet;
}
