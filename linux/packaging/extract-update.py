"""Extract a digest-verified native release into a new private directory."""
import gzip
import shutil
import sys
import tarfile
from pathlib import Path

MAX_EXPANDED = 128 * 1024 * 1024
MAX_ENTRIES = 4096

def extract(archive, destination, version):
    destination = Path(destination)
    expected_root = "Hikmetgah-Linux-" + version
    # Bound decompression before tarfile sees metadata/extended headers.
    expanded = destination.parent / "expanded.tar"
    with gzip.open(archive, "rb") as src, expanded.open("xb") as dst:
        size = 0
        while block := src.read(65536):
            size += len(block)
            if size > MAX_EXPANDED:
                raise ValueError("archive too large")
            dst.write(block)
    destination.mkdir(mode=0o700)
    seen = set()
    with tarfile.open(expanded, "r:") as tar:
        for member in tar:
            name = member.name.rstrip("/")
            parts = name.split("/")
            if (not name or len(name) > 1024 or len(parts) > 32 or
                parts[0] != expected_root or any(
                    not p or p in (".", "..") or "\\" in p or
                    any(ord(c) < 32 or ord(c) == 127 for c in p) for p in parts)
                    or name in seen or len(seen) >= MAX_ENTRIES):
                raise ValueError("invalid or duplicate archive path")
            if not (member.isdir() or member.isreg()) or member.issparse() or member.size > MAX_EXPANDED:
                raise ValueError("unsafe archive entry")
            seen.add(name)
            target = destination.joinpath(*parts[1:])
            if member.isdir():
                if member.size != 0:
                    raise ValueError("invalid directory")
                target.mkdir(parents=True, exist_ok=True)
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                with tar.extractfile(member) as src, target.open("xb") as dst:
                    shutil.copyfileobj(src, dst, 65536)
    expanded.unlink()
    for path in ("install-linux.sh", "linux/CMakeLists.txt", "SOURCE-SHA256SUMS"):
        if not (destination / path).is_file():
            raise ValueError("incomplete native release")
    # Manifest verification is performed by install-linux.sh. Restrict its file
    # paths as well so the checksum step cannot read outside the staged source.
    for line in (destination / "SOURCE-SHA256SUMS").read_text(encoding="utf-8").splitlines():
        if len(line) < 67 or any(c not in "0123456789abcdef" for c in line[:64]) or line[64:66] not in ("  ", " *"):
            raise ValueError("invalid checksum manifest")
        name = line[66:]
        if name.startswith("./"):
            name = name[2:]
        parts = name.split("/")
        if not all(p and p not in (".", "..") and "\\" not in p for p in parts) or not (destination / name).is_file():
            raise ValueError("unsafe checksum path")

if __name__ == "__main__":
    try:
        if len(sys.argv) != 4:
            raise ValueError("invalid arguments")
        extract(*sys.argv[1:])
    except (OSError, EOFError, ValueError, tarfile.TarError):
        sys.exit(1)
