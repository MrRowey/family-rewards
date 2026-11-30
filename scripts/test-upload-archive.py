import io
import tarfile
import tempfile
import unittest
import importlib.util
from pathlib import Path
spec = importlib.util.spec_from_file_location("archive_check", Path(__file__).with_name("check-upload-archive.py"))
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

class ArchiveTests(unittest.TestCase):
    def test_entries(self):
        for name, kind, valid in [("photo.png",tarfile.REGTYPE,True),("../escape",tarfile.REGTYPE,False),("/absolute",tarfile.REGTYPE,False),("link",tarfile.SYMTYPE,False),("hard",tarfile.LNKTYPE,False),("device",tarfile.CHRTYPE,False)]:
            with self.subTest(name=name), tempfile.TemporaryDirectory() as root:
                path = Path(root)/"uploads.tar"
                with tarfile.open(path,"w") as archive:
                    entry = tarfile.TarInfo(name)
                    entry.type = kind
                    archive.addfile(entry,io.BytesIO())
                if valid:
                    module.validate(path)
                else:
                    with self.assertRaises(ValueError):
                        module.validate(path)

if __name__ == "__main__":
    unittest.main()
