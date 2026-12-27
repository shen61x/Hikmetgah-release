"""Isolated test fixtures: never execute any extracted installer."""
import io
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

helper = Path(__file__).with_name("extract-update.py")
root = "Hikmetgah-Linux-1.3.12/"
files = [
    (root + "install-linux.sh", b"fixture", tarfile.REGTYPE),
    (root + "linux/CMakeLists.txt", b"fixture", tarfile.REGTYPE),
    (root + "SOURCE-SHA256SUMS", b"a"*64+b"  ./install-linux.sh\n", tarfile.REGTYPE),
]
def check(entries, expected):
    with tempfile.TemporaryDirectory() as work:
        base = Path(work)
        archive = base / "fixture.tar.gz"
        with tarfile.open(archive, "w:gz") as tar:
            for name, body, kind in entries:
                member = tarfile.TarInfo(name)
                member.type = kind
                member.size = len(body) if kind == tarfile.REGTYPE else 0
                if kind in (tarfile.SYMTYPE, tarfile.LNKTYPE):
                    member.linkname = "/outside"
                tar.addfile(member, io.BytesIO(body) if member.size else None)
        code = subprocess.run([sys.executable, "-I", str(helper), str(archive), str(base/"source"), "1.3.12"]).returncode
        assert (code == 0) == expected
        assert not (base/"outside").exists()

check(files, True)
check(files + [files[0]], False)
check(files + [(root+"../../outside", b"x", tarfile.REGTYPE)], False)
check(files + [(root+"link", b"", tarfile.SYMTYPE)], False)
check(files + [(root+"hardlink", b"", tarfile.LNKTYPE)], False)
check(files + [(root+"fifo", b"", tarfile.FIFOTYPE)], False)
check(files + [("/outside", b"x", tarfile.REGTYPE)], False)
check(files[:-1] + [(root+"SOURCE-SHA256SUMS", b"a"*64+b"  ../outside\n", tarfile.REGTYPE)], False)
check(files[:1], False)
