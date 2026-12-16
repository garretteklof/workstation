import { expect, test } from "bun:test";
import {
  mkdtempSync,
  mkdirSync,
  writeFileSync,
  readFileSync,
  rmSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { capture } from "../dotfiles/zsh/homebrew/  4capture";

function fixture(fn: (root: string, brew: string) => void) {
  const root = mkdtempSync(join(tmpdir(), "brew-capture-"));
  try {
    mkdirSync(join(root, "mise"));
    for (const host of ["macos", "rashard", "rashan"])
      writeFileSync(
        join(root, `mise/config.${host}.toml`),
        "[bootstrap.packages]\n# Preserve this comment\n",
      );
    const brew = join(root, "brew");
    writeFileSync(
      brew,
      `#!/bin/sh
case "$1" in
  info) printf '%s\\n' '{"formulae":[{"full_name":"mole"}],"casks":[]}' ;;
  install) for arg in "$@"; do [ "$arg" != fail ] || exit 9; done ;;
esac
exit 0
`,
      { mode: 0o755 },
    );
    fn(root, brew);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}
const config = (root: string, host: string) =>
  readFileSync(join(root, `mise/config.${host}.toml`), "utf8");
test("shared install is captured once and preserves comments", () =>
  fixture((root, brew) => {
    for (let i = 0; i < 2; i++)
      capture(root, [brew, "install", "mole"], () => "rashard");
    expect(config(root, "macos")).toBe(
      '[bootstrap.packages]\n"brew:mole" = { os = "macos" }\n# Preserve this comment\n',
    );
  }));
test("local install only updates host config", () =>
  fixture((root, brew) => {
    capture(root, [brew, "install", "--local", "mole"], () => "rashan");
    expect(config(root, "rashan")).toContain('"brew:mole"');
    expect(config(root, "macos")).not.toContain('"brew:mole"');
  }));
test("failed and unmanaged installs do not update config", () =>
  fixture((root, brew) => {
    expect(() =>
      capture(root, [brew, "install", "fail"], () => "rashard"),
    ).toThrow();
    capture(root, [brew, "install", "--unmanaged", "mole"], () => "rashard");
    expect(config(root, "macos")).not.toContain('"brew:mole"');
  }));
