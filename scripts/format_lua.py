"""Format changed Lua files with StyLua while preserving Xmake DSL groups."""
import argparse
import hashlib
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[1]
MARKER = "-- xmake-format-scope"
GROUP = re.compile(r"^(?:rule|target|option|package)\(")
GROUP_END = re.compile(r"^(?:rule|target|option|package)_end\(")
STYLUA_VERSION = "2.7.0"
STYLUA_ARCHIVES = {
    ("Windows", "x86_64"): ("windows-x86_64", "137708771affeb81cafae6f16fdc34c8c180a9948f7fb1782379bc46edc43c50"),
    ("Windows", "aarch64"): ("windows-aarch64", "6fa69e78cbb7780d16f9f25da8aad5b9e72db821475c29f5dee24fe4e02e788f"),
    ("Darwin", "x86_64"): ("macos-x86_64", "c09647cf6c73b12f943b9423503663e5dc993ba9962fb844e515616aaa595e6d"),
    ("Darwin", "aarch64"): ("macos-aarch64", "34490cc709eecb943296cd4604580a723d875d456a61cf7403875bfd49e486dc"),
    ("Linux", "x86_64"): ("linux-x86_64-musl", "aabe53d02e8f13a8a105a4d440f0352cb6eb4f22989f337c79bc5ef659277856"),
    ("Linux", "aarch64"): ("linux-aarch64-musl", "04c0c2d6a92a1eed9cdde7062bf3c117001f763cd98385e06757b7efd3a86c5c"),
}


def cached_stylua():
    system = platform.system()
    machine = platform.machine().lower()
    architecture = {"amd64": "x86_64", "arm64": "aarch64"}.get(machine, machine)
    asset = STYLUA_ARCHIVES.get((system, architecture))
    if asset is None:
        raise RuntimeError(f"No automatic StyLua download for {system}/{machine}; use --stylua <path>")
    name, expected = asset
    directory = ROOT / ".tools/stylua" / STYLUA_VERSION / name
    binary = "stylua.exe" if system == "Windows" else "stylua"
    executable = directory / binary
    if executable.is_file():
        return executable

    directory.mkdir(parents=True, exist_ok=True)
    url = f"https://github.com/JohnnyMorganz/StyLua/releases/download/v{STYLUA_VERSION}/stylua-{name}.zip"
    print(f"Downloading StyLua v{STYLUA_VERSION}: {url}", flush=True)
    with tempfile.TemporaryDirectory(prefix="download-", dir=directory) as temporary:
        archive = Path(temporary) / "stylua.zip"
        request = urllib.request.Request(url, headers={"User-Agent": "xmake-rules-format-lua"})
        with urllib.request.urlopen(request, timeout=60) as response, archive.open("wb") as output:
            shutil.copyfileobj(response, output)
        with archive.open("rb") as downloaded:
            actual = hashlib.file_digest(downloaded, "sha256").hexdigest()
        if actual != expected:
            raise RuntimeError(f"StyLua archive checksum mismatch: expected {expected}, got {actual}")
        staged = Path(temporary) / binary
        with zipfile.ZipFile(archive) as package, package.open(binary) as source, staged.open("wb") as output:
            shutil.copyfileobj(source, output)
        staged.chmod(0o755)
        try:
            os.link(staged, executable)
        except FileExistsError:
            pass  # Another invocation installed the same pinned version first.
    print(f"Cached StyLua: {executable}")
    return executable


def wrap_groups(source):
    if MARKER in source:
        raise ValueError("Source contains a reserved formatter marker")
    lines = []
    grouped = False
    for line in source.splitlines(keepends=True):
        if grouped and line.strip() and not line[0].isspace():
            lines.append("end " + MARKER + "\n")
            grouped = False
        lines.append(line)
        if GROUP.match(line):
            lines.append("do " + MARKER + "\n")
            grouped = True
    if grouped:
        lines.append("end " + MARKER + "\n")
    return "".join(lines)


def changed_files():
    tracked = subprocess.check_output(
        ["git", "diff", "HEAD", "--name-only", "-z", "--", "*.lua"], cwd=ROOT, text=True, encoding="utf-8"
    )
    untracked = subprocess.check_output(
        ["git", "ls-files", "--others", "--exclude-standard", "-z", "--", "*.lua"], cwd=ROOT, text=True, encoding="utf-8"
    )
    return sorted({ROOT / name for name in (tracked + untracked).split("\0") if name and not name.startswith("modules/vendor/")})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--stylua", type=Path)
    parser.add_argument("files", nargs="*", type=Path)
    args = parser.parse_args()
    files = [file for file in (args.files or changed_files()) if file.is_file()]
    if not files:
        print("Lua format check: 0 files" if args.check else "Lua format complete: 0 files")
        return 0
    try:
        formatter = args.stylua.expanduser().resolve() if args.stylua else shutil.which("stylua") or cached_stylua()
        if not Path(formatter).is_file():
            parser.error(f"StyLua executable not found: {formatter}")
    except (OSError, RuntimeError, zipfile.BadZipFile) as error:
        parser.error(str(error))
    different = []
    for file in files:
        if not file.is_file():
            continue
        source = file.read_text(encoding="utf-8")
        wrapped = wrap_groups(source)
        result = subprocess.run(
            [str(formatter), "--config-path", str(ROOT / ".stylua.toml"), "--verify", "-"],
            input=wrapped, text=True, encoding="utf-8", capture_output=True, check=True
        )
        lines = result.stdout.splitlines(keepends=True)
        output = []
        for index, line in enumerate(lines):
            if MARKER not in line:
                output.append(line)
            elif line.startswith("end ") and index + 1 < len(lines) and not GROUP_END.match(lines[index + 1]):
                output.append("\n")
        formatted = "".join(output)
        if source != formatted:
            different.append(file)
            if args.check:
                print(f"Needs formatting: {file}")
            else:
                file.write_text(formatted, encoding="utf-8", newline="\n")
                print(f"Formatted: {file}")
    if args.check and different:
        return 1
    print(f"Lua format {'check' if args.check else 'complete'}: {len(files)} files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
