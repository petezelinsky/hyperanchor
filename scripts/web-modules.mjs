// Lets node import the web's own TypeScript (src/…) as the app's build does: "@/…" is src/, imports leave out the
// extension, and the types are dropped. ios-fixtures.mjs registers it before it imports the web's code:
//   register("./web-modules.mjs", import.meta.url);
//   const dates = await import("../src/lib/dates.ts");

import { statSync } from "node:fs";
import { readFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const SRC = new URL("../src/", import.meta.url).href;
const isFile = (url) => statSync(new URL(url), { throwIfNoEntry: false })?.isFile() ?? false;

export async function resolve(specifier, context, next) {
  const local = specifier.startsWith("@/")
    ? new URL(specifier.slice(2), SRC).href
    : /^\.\.?\//.test(specifier) && context.parentURL?.startsWith(SRC)
      ? new URL(specifier, context.parentURL).href
      : null;
  if (local) for (const ext of ["", ".ts", ".tsx", "/index.ts"]) if (isFile(local + ext)) return { url: local + ext, shortCircuit: true };
  return next(specifier, context);
}

export async function load(url, context, next) {
  if (!url.startsWith(SRC) || !/\.tsx?$/.test(url)) return next(url, context);
  const path = fileURLToPath(url);
  const { outputText } = ts.transpileModule(await readFile(path, "utf8"), {
    fileName: path,
    compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022, jsx: ts.JsxEmit.ReactJSX },
  });
  return { format: "module", source: outputText, shortCircuit: true };
}
