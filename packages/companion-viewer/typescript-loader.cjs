"use strict";

const path = require("node:path");
const ts = require(path.join(__dirname, "../../apps/web/node_modules/typescript"));

module.exports = function transpile(source) {
  const result = ts.transpileModule(source, {
    fileName: this.resourcePath,
    compilerOptions: {
      target: ts.ScriptTarget.ES2020,
      module: ts.ModuleKind.ESNext,
      isolatedModules: true,
      sourceMap: false,
      removeComments: true,
    },
    reportDiagnostics: true,
  });
  const errors = (result.diagnostics || []).filter(
    (diagnostic) => diagnostic.category === ts.DiagnosticCategory.Error,
  );
  if (errors.length) {
    throw new Error(ts.formatDiagnosticsWithColorAndContext(errors, {
      getCanonicalFileName: (file) => file,
      getCurrentDirectory: () => path.join(__dirname, "../.."),
      getNewLine: () => "\n",
    }));
  }
  return result.outputText;
};
