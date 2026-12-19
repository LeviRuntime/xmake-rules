"""Publish a tagged rule revision to LeviRuntime/xmake-repo."""

import argparse
import hashlib
import io
import os
from pathlib import Path
import re
import subprocess
import tarfile
from urllib.request import urlopen


ROOT = Path(__file__).resolve().parents[1]
VERSION = re.compile(r"(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)(?:-[0-9A-Za-z]+(?:[.-][0-9A-Za-z]+)*)?")


def git(repository, *arguments):
    return subprocess.check_output(["git", *arguments], cwd=repository, text=True).strip()


def update(repository, tag):
    version = tag[1:]
    if not tag.startswith("v") or not VERSION.fullmatch(version):
        raise ValueError("Expected a tag such as v1.2.3 or v1.2.3-rc.1")

    # Xmake treats a 64-character version hash as an archive checksum, not a Git revision.
    url = f"https://github.com/LeviRuntime/xmake-rules/archive/refs/tags/{tag}.tar.gz"
    with urlopen(url, timeout=60) as response:
        data = response.read()
    revision = git(ROOT, "rev-parse", "HEAD")
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
        if archive.pax_headers.get("comment") != revision:
            raise ValueError(f"Source archive for {tag} does not match the checked-out commit {revision}")
    checksum = hashlib.sha256(data).hexdigest()

    package = repository / "packages/x/xmake-rules"
    versions_file = package / "versions.txt"
    records = {}
    if versions_file.exists():
        for number, line in enumerate(versions_file.read_text(encoding="utf-8").splitlines(), 1):
            if not line.strip():
                continue
            fields = line.split()
            if (len(fields) != 2 or not VERSION.fullmatch(fields[0])
                    or not re.fullmatch(r"[0-9a-f]{64}", fields[1]) or fields[0] in records):
                raise ValueError(f"Invalid version record at {versions_file}:{number}")
            records[fields[0]] = fields[1]
    if version in records and records[version] != checksum:
        raise ValueError(f"Version {version} already has a different archive checksum")
    records[version] = checksum
    package.mkdir(parents=True, exist_ok=True)
    (package / "xmake.lua").write_bytes((ROOT / "templates/xmake-rules.xmake.lua").read_bytes())
    versions_file.write_text("".join(f"{name} {sha}\n" for name, sha in records.items()), encoding="utf-8")
    return version, revision


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repository", required=True, type=Path)
    parser.add_argument("--tag", default=os.environ.get("PACKAGE_TAG", ""))
    parser.add_argument("--commit", action="store_true", help="Commit and push the package update")
    args = parser.parse_args()
    repository = args.repository.resolve(strict=True)
    version, revision = update(repository, args.tag)
    if args.commit:
        git(repository, "config", "user.name", "github-actions[bot]")
        git(repository, "config", "user.email", "41898282+github-actions[bot]@users.noreply.github.com")
        paths = ["packages/x/xmake-rules/xmake.lua", "packages/x/xmake-rules/versions.txt"]
        git(repository, "add", "--", *paths)
        result = subprocess.run(["git", "diff", "--cached", "--quiet", "--", *paths], cwd=repository)
        if result.returncode == 1:
            git(repository, "commit", "-m", f"feat: update xmake-rules to {version}", "--", *paths)
            git(repository, "push")
        elif result.returncode != 0:
            result.check_returncode()
    print(f"Updated xmake-rules {version} to {revision}")


if __name__ == "__main__":
    main()
