/**
 * Default checks for a problem: the calls a judge would run, seeded into the Run panel's
 * scratch pad the first time the owner opens it.
 *
 * The one hard problem here is the method name. NeetCode and LeetCode disagree on several
 * (`hasDuplicate` vs `containsDuplicate`, `isAnagram` vs `isAnagram`, and so on), and the
 * owner may type either — or their own. The bank authors each check against NeetCode's name,
 * and `seedChecks` rewrites it to whatever single public method the owner's own solution
 * defines, so a default check never fails for the one reason that has nothing to do with
 * the answer. Problems whose checks construct their own class (`Trie()`, `Codec()`) are left
 * exactly as authored: only `Solution().<name>(` is rewritten.
 */

/** The owner's own method, when their solution defines exactly one public one. */
export function solutionMethod(solution: string): string {
  const names = new Set<string>();
  const scanner = /^\s*def\s+([A-Za-z_]\w*)\s*\(/gm;
  for (let m = scanner.exec(solution); m !== null; m = scanner.exec(solution)) {
    const name = m[1];
    if (name === undefined || name.startsWith("_")) continue;
    names.add(name);
  }
  return names.size === 1 ? [...names][0]! : "";
}

/** The method the authored checks call on `Solution()`, when they agree on one. */
export function authoredMethod(checks: readonly string[]): string {
  const names = new Set<string>();
  for (const check of checks) {
    const scanner = /Solution\(\)\s*\.\s*([A-Za-z_]\w*)\s*\(/g;
    for (let m = scanner.exec(check); m !== null; m = scanner.exec(check)) {
      if (m[1] !== undefined) names.add(m[1]);
    }
  }
  return names.size === 1 ? [...names][0]! : "";
}

/**
 * The scratch pad's starting contents: one check per line, renamed to match the solution.
 * Returns "" when the problem ships no checks, so the placeholder shows instead.
 */
export function seedChecks(checks: readonly string[], solution: string): string {
  if (checks.length === 0) return "";

  const authored = authoredMethod(checks);
  const mine = solutionMethod(solution);
  const rename = authored !== "" && mine !== "" && authored !== mine;

  return (
    checks
      .map((check) =>
        rename
          ? check.replace(
              new RegExp(`(Solution\\(\\)\\s*\\.\\s*)${authored}(?=\\s*\\()`, "g"),
              `$1${mine}`,
            )
          : check,
      )
      .join("\n") + "\n"
  );
}
