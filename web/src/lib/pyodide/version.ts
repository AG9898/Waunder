/**
 * The Pyodide build the practice runner loads. It must match the `pyodide` devDependency in
 * package.json, which provides the types and runs web/scripts/check-repo-tasks.mjs, so a
 * scenario is validated in exactly the runtime the browser uses.
 */
export const PYODIDE_VERSION = "314.0.8";
export const PYODIDE_INDEX_URL = `https://cdn.jsdelivr.net/pyodide/v${PYODIDE_VERSION}/full/`;
