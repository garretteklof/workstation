import {
  readFileSync,
  writeFileSync,
  renameSync,
  mkdirSync,
  rmSync,
  statSync,
} from "node:fs";
import { resolve } from "node:path";
import { spawnSync } from "node:child_process";

function fail(message: string): never {
  throw new Error(message);
}
function run(executable: string, args: string[], capture = false): string {
  const result = spawnSync(executable, args, {
    encoding: "utf8",
    stdio: capture ? ["ignore", "pipe", "inherit"] : "inherit",
  });
  if (result.error) throw result.error;
  if (result.status !== 0)
    fail(`${executable} exited with ${result.status ?? result.signal}`);
  return result.stdout ?? "";
}
export function capture(
  root: string,
  argv: string[],
  getHost = () =>
    run("/usr/sbin/scutil", ["--get", "LocalHostName"], true)
      .trim()
      .toLowerCase(),
) {
  const [brew, action, ...args] = argv;
  if (!brew || action !== "install")
    fail("Expected a Homebrew install command.");
  const local = args.includes("--local");
  const unmanaged = args.includes("--unmanaged");
  if (local && unmanaged) fail("Choose either --local or --unmanaged.");
  const forwarded = args.filter((a) => a !== "--local" && a !== "--unmanaged");
  if (unmanaged) {
    run(brew, ["install", ...forwarded]);
    return;
  }
  const flags = forwarded.filter((a) => a.startsWith("-"));
  if (flags.some((a) => !["--formula", "--cask"].includes(a)))
    fail(
      "Unsupported managed install flag. Use brew install --unmanaged or command brew install.",
    );
  if (flags.includes("--formula") && flags.includes("--cask"))
    fail("Choose one package type.");
  const names = forwarded.filter((a) => !a.startsWith("-"));
  if (
    !names.length ||
    names.some(
      (n) =>
        !/^[A-Za-z0-9][A-Za-z0-9+_.@-]*(?:\/[A-Za-z0-9][A-Za-z0-9+_.@-]*){0,2}$/.test(
          n,
        ) || n.split("/").length === 2,
    )
  )
    fail("Use package names or tap-qualified names, not file paths.");
  const host = getHost();
  if (host !== "rashard" && host !== "rashan")
    fail(`Unknown workstation host: ${host}. Use an unmanaged install.`);
  const paths = ["macos", "rashard", "rashan"].map((h) =>
    resolve(root, `mise/config.${h}.toml`),
  );
  const target = paths[local ? (host === "rashard" ? 1 : 2) : 0]!;
  const lock = resolve(root, "mise/.brew-capture.lock");
  mkdirSync(lock); // Fail closed on simultaneous edits by another wrapper.
  try {
    const originals = new Map(paths.map((p) => [p, readFileSync(p, "utf8")]));
    const entries: string[] = [];
    for (const name of names) {
      // Resolve package type before changing the machine. Explicit type disambiguates.
      const info = JSON.parse(
        run(brew, ["info", "--json=v2", ...flags, name], true),
      ) as {
        formulae?: { full_name: string }[];
        casks?: { full_token: string; token: string }[];
      };
      const candidates = [
        ...(info.formulae ?? []).map((f) => `brew:${f.full_name}`),
        ...(info.casks ?? []).map(
          (c) => `brew-cask:${c.full_token || c.token}`,
        ),
      ];
      if (candidates.length !== 1)
        fail(`Cannot resolve ${name} uniquely; specify --formula or --cask.`);
      const key = candidates[0]!;
      if (!/^(brew|brew-cask):[A-Za-z0-9+_.@/-]+$/.test(key))
        fail(`Unexpected package identifier: ${key}`);
      for (const [p, content] of originals) {
        if (
          content
            .split(/\r?\n/)
            .some((line) => line.trimStart().startsWith(`"${key}" =`)) &&
          p !== target
        )
          fail(
            `${key} is already declared in ${p}; use that scope or move the declaration explicitly.`,
          );
      }
      entries.push(key);
    }
    const original = originals.get(target)!;
    const header = /^\[bootstrap\.packages\][ \t]*$/m;
    if (!header.test(original)) fail("Package table missing.");
    const additions = [...new Set(entries)].filter(
      (key) =>
        !original
          .split(/\r?\n/)
          .some((line) => line.trimStart().startsWith(`"${key}" =`)),
    );
    const updated = original.replace(
      header,
      (match) =>
        match +
        additions.map((key) => `\n"${key}" = { os = "macos" }`).join(""),
    );
    run(brew, ["install", ...forwarded]);
    if (updated !== original) {
      for (const [p, content] of originals)
        if (readFileSync(p, "utf8") !== content)
          fail(
            "Config changed during install; package installed but not recorded. Review and retry.",
          );
      const temp = `${target}.capture-${process.pid}`;
      try {
        writeFileSync(temp, updated, {
          flag: "wx",
          mode: statSync(target).mode & 0o777,
        });
        renameSync(temp, target);
      } finally {
        rmSync(temp, { force: true });
      }
      console.log(
        `Recorded in ${target}. Review and synchronize Git; apply Mise on the peer.`,
      );
    }
  } finally {
    rmSync(lock, { recursive: true, force: true });
  }
}
if (import.meta.main)
  try {
    capture(resolve(import.meta.dir, "../.."), process.argv.slice(2));
  } catch (error) {
    console.error(
      `brew capture: ${error instanceof Error ? error.message : String(error)}`,
    );
    process.exitCode = 1;
  }
