import { expect, test } from "bun:test";
import {
  existsSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  renameSync,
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
  test(`${host}: native Mise config discovery`, () =>
    isolated((home) => {
      const { code, output } = mise(home, "-E", host, "config", "ls", "--no-header");
      expect(code, output).toBe(0);
      expect(output).toContain("/mise/config.toml");
      expect(output).toContain(`/mise/config.${host}.toml`);
      expect(output).toContain(`/mise/config.${host === "firebat" ? "linux" : "macos"}.toml`);
      expect(output).not.toContain("/mise.toml");
      expect(output).not.toContain("/config/hosts/");
    }));

  test(`${host}: full bootstrap preview preserves repository inventory without writes`, () =>
    isolated((home) => {
      const base = join(home, "💻dev");
      const { code, output } = mise(
        home,
        "-E",
        host,
        "bootstrap",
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
      expect(existsSync(join(home, ".zshrc"))).toBe(false);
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
      readFileSync(join(root, "mise/common.toml"), "utf8"),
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

for (const host of ["rashard", "rashan"]) {
  test.skipIf(process.platform !== "darwin")(
    `${host}: link both layout profiles after the real directory is backed up`,
    () =>
      isolated((home) => {
        const target = join(home, ".hammerspoon/layouts");
        const backup = join(home, "layouts-backup");
        const source = join(root, "dotfiles/hammerspoon/layouts");
        const local = "[{\"app\":\"Saved Window\"}]\n";
        mkdirSync(join(target, "desktop"), { recursive: true });
        writeFileSync(join(target, "desktop/Dev.json"), local);
        const apply = () => mise(home, "-E", host, "dotfiles", "apply", target);
        const conflict = apply();
        expect(conflict.code, conflict.output).not.toBe(0);
        expect(readFileSync(join(target, "desktop/Dev.json"), "utf8")).toBe(local);
        renameSync(target, backup);
        for (let i = 0; i < 2; i++) {
          const result = apply();
          expect(result.code, result.output).toBe(0);
          expect(lstatSync(target).isSymbolicLink()).toBe(true);
          expect(realpathSync(target)).toBe(realpathSync(source));
        }
        expect(readFileSync(join(backup, "desktop/Dev.json"), "utf8")).toBe(local);
        for (const path of ["desktop/Dev.json", "laptop/Dev (Emily's).json"]) {
          expect(JSON.parse(readFileSync(join(target, path), "utf8"))).not.toHaveLength(0);
        }
        for (const name of ["Plan", "Surf"]) {
          expect(JSON.parse(readFileSync(join(target, `desktop/${name}.json`), "utf8"))).toEqual([]);
        }
      }),
  );
}
