import sys
import tarfile
from pathlib import PurePosixPath

def validate(path):
    seen = set()
    with tarfile.open(path, "r:") as archive:
        for member in archive:
            name = PurePosixPath(member.name)
            if name.is_absolute() or ".." in name.parts or not (member.isfile() or member.isdir()):
                raise ValueError("Unsafe archive entry")
            if name in seen:
                raise ValueError("Duplicate archive entry")
            seen.add(name)

if __name__ == "__main__":
    validate(sys.argv[1])
