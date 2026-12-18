import hashlib
import os
import sys
import tarfile


def main():
    pkgdir, out_tar, epoch = sys.argv[1], sys.argv[2], int(sys.argv[3])
    with tarfile.open(out_tar, "w", format=tarfile.PAX_FORMAT) as tf:
        for root, dirs, files in os.walk(pkgdir):
            dirs.sort()
            files.sort()
            rel_root = os.path.relpath(root, pkgdir)
            if rel_root != ".":
                tf.addfile(normalize(tf.gettarinfo(root, arcname=rel_root), epoch))
            for name in files:
                full = os.path.join(root, name)
                rel = name if rel_root == "." else os.path.join(rel_root, name)
                ti = normalize(tf.gettarinfo(full, arcname=rel), epoch)
                if ti.issym():
                    digest = hashlib.sha1(os.readlink(full).encode("utf-8", "surrogateescape"))
                    ti.pax_headers = {"APK-TOOLS.checksum.SHA1": digest.hexdigest()}
                    tf.addfile(ti)
                elif ti.isreg():
                    h = hashlib.sha1()
                    with open(full, "rb") as f:
                        for chunk in iter(lambda: f.read(65536), b""):
                            h.update(chunk)
                    ti.pax_headers = {"APK-TOOLS.checksum.SHA1": h.hexdigest()}
                    with open(full, "rb") as f:
                        tf.addfile(ti, f)
                else:
                    tf.addfile(ti)


def normalize(ti, epoch):
    ti.mtime = epoch
    ti.uid = ti.gid = 0
    ti.uname = ti.gname = "root"
    return ti


if __name__ == "__main__":
    main()
