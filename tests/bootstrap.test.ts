import { expect, test } from "bun:test";
import {
  existsSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  rmSync,
  statSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const root = join(import.meta.dir, "..");
const groups = ["⬅️leftside", "🎓tutorials", "🔬homelab", "🪽hermes"];
const localOnly = ["⬅️leftside/2622mo.land", "🔬homelab/tv-outpaint"];

const repos = {
  "⬅️leftside/LDC": "leftsideio/LDC",
  "⬅️leftside/badger-state-timing": "leftsideio/badger-state-timing",
  "⬅️leftside/website": "leftsideio/website",
  "🔬homelab/lbtv0": "garretteklof/lbtv0",
  "🔬homelab/pennygaffe": "garretteklof/prohibition",
  "🔬homelab/workstation": "garretteklof/workstation",
  "🪽hermes/footon": "garretteklof/footon",
};

function isolated(run: (home: string) => void) {
  const home = mkdtempSync(join(realpathSync(tmpdir()), "workstation-test-"));
  try {
    run(home);
  } finally {
    rmSync(home, { recursive: true, force: true });
  }
}

function mise(home: string, ...args: string[]) {
  const result = Bun.spawnSync({
    cmd: ["mise", ...args],
    cwd: root,
    env: {
      HOME: home,
      PATH: process.env.PATH,
      LANG: "en_US.UTF-8",
      MISE_TRUSTED_CONFIG_PATHS: `${root}:${home}`,
      MISE_CEILING_PATHS: join(root, ".."),
      MISE_LOCKFILE: "false",
      GIT_CONFIG_NOSYSTEM: "1",
      GIT_CONFIG_GLOBAL: "/dev/null",
    },
  });
  return {
    code: result.exitCode,
    output: result.stdout.toString() + result.stderr.toString(),
  };
}

for (const host of ["rashard", "rashan", "firebat"]) {
  test(`${host}: exact development hierarchy and remotes, without cloning`, () =>
    isolated((home) => {
      const base = join(home, "💻dev");
      const { code, output } = mise(
        home,
        "-E",
        host,
        "bootstrap",
        "--only",
        "files,repos",
        "--dry-run",
      );
      expect(code, output).toBe(0);
      const lines = output.split("\n");
      const prefix = "would create directory ";
      const dirs = lines
        .filter((line) => line.startsWith(prefix + base))
        .map((line) => line.slice(prefix.length));
      expect(dirs.sort(), output).toEqual(
        [base, ...[...groups, ...localOnly].map((p) => `${base}/${p}`)].sort(),
      );
      const clones = lines.filter((line) => /^git clone /.test(line));
      expect(clones.sort()).toEqual(
        Object.entries(repos)
          .map(
            ([path, remote]) =>
              `git clone git@github.com:${remote}.git ${base}/${path}`,
          )
          .sort(),
      );
      expect(existsSync(base)).toBe(false);
    }));
}

test("dotfiles keep existing SSH settings and private key files across repeated apply", () =>
  isolated((home) => {
    mkdirSync(join(home, ".ssh"), { mode: 0o700 });
    const config = join(home, ".ssh/config");
    const key = join(home, ".ssh/id_ed25519");
    const local =
      "Host rashan\n    User my-local-user\n    IdentitiesOnly no\n    IdentityFile ~/.ssh/local_key\nHost last\n    User other\n";
    writeFileSync(config, local, { mode: 0o600 });
    writeFileSync(key, "not a real private key", { mode: 0o600 });
    for (let i = 0; i < 2; i++) {
      const { code, output } = mise(home, "-E", "firebat", "dotfiles", "apply");
      expect(code, output).toBe(0);
    }
    const content = readFileSync(config, "utf8");
    expect(content.startsWith(local)).toBe(true);
    expect(content.match(/Include /g)).toHaveLength(1);
    const snippet = join(home, ".ssh/config.d/workstation");
    // OpenSSH expands ~/ with the account database, not the test's HOME.
    const fixture = join(home, "resolved-ssh-config");
    writeFileSync(
      fixture,
      content.replace("~/.ssh/config.d/workstation", `"${snippet}"`),
    );
    const resolved = Bun.spawnSync({
      cmd: ["ssh", "-G", "-F", fixture, "rashan"],
    });
    expect(resolved.exitCode, resolved.stderr.toString()).toBe(0);
    expect(resolved.stdout.toString()).toContain("hostname 100.66.163.41\n");
    expect(resolved.stdout.toString()).toContain("user my-local-user\n");
    expect(resolved.stdout.toString()).toContain("identitiesonly no\n");
    expect(resolved.stdout.toString().match(/^identityfile .*$/m)?.[0]).toBe(
      "identityfile ~/.ssh/local_key",
    );
    expect(readFileSync(key, "utf8")).toBe("not a real private key");
    expect(statSync(join(home, ".ssh/config.d/workstation")).mode & 0o777).toBe(
      0o600,
    );
  }));

test("deploying shared tools leaves personal global Mise config alone", () =>
  isolated((home) => {
    const config = join(home, ".config/mise");
    mkdirSync(config, { recursive: true });
    const personal = join(config, "config.toml");
    const managed = join(config, "conf.d/workstation.toml");
    const local = "[settings]\njobs = 2\n";
    writeFileSync(personal, local);
    const { code, output } = mise(home, "-E", "firebat", "dotfiles", "apply");
    expect(code, output).toBe(0);
    expect(readFileSync(personal, "utf8")).toBe(local);
    expect(lstatSync(managed).isFile()).toBe(true);
    expect(readFileSync(managed, "utf8")).toBe(
      readFileSync(join(root, "config/common.toml"), "utf8"),
    );
  }));

test.skipIf(process.platform !== "darwin")(
  "macOS refuses to deploy through the legacy Hammerspoon directory link",
  () =>
    isolated((home) => {
      const previous = join(home, "old-hammerspoon");
      mkdirSync(previous);
      symlinkSync(previous, join(home, ".hammerspoon"));
      const { code, output } = mise(home, "-E", "rashard", "dotfiles", "apply");
      expect(code, output).not.toBe(0);
      expect(output).toContain(
        "Back up and replace the ~/.hammerspoon symlink",
      );
      expect(existsSync(join(previous, "init.lua"))).toBe(false);
    }),
);

test.skipIf(process.platform !== "darwin")(
  "Rashan seeds only laptop layouts and does not overwrite an edited layout",
  () =>
    isolated((home) => {
      const hammerspoon = join(home, ".hammerspoon");
      const layout = join(hammerspoon, "layouts/laptop/Dev (Emily's).json");
      const apply = () => mise(home, "-E", "rashan", "dotfiles", "apply");
      const first = apply();
      expect(first.code, first.output).toBe(0);
      expect(JSON.parse(readFileSync(layout, "utf8"))).not.toHaveLength(0);
      expect(existsSync(join(hammerspoon, "layouts/desktop"))).toBe(false);
      writeFileSync(layout, "[]\n");
      const again = apply();
      expect(again.code, again.output).toBe(0);
      expect(readFileSync(layout, "utf8")).toBe("[]\n");
    }),
);
