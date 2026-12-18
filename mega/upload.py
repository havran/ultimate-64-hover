"""Store a PRG on the Ultimate's USB stick by FTP, read it back, and run it from there.

    python mega/upload.py [file.prg]        default: mega/land.prg

The PRG goes to /USB1/_ultimate_64_games_/c64hover.prg. The network password is read like in
run.py (ULTIMATE_PASSWORD, or the .env file) and never printed.
"""
import ftplib
import hashlib
import io
import os
import sys
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import run as R  # noqa: E402

PATH = "/USB1/_ultimate_64_games_/c64hover.prg"


def main():
    prg = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "land.prg")
    data = open(prg, "rb").read()
    ftp = ftplib.FTP(R.IP, timeout=30)
    for user in ("anonymous", "user"):
        try:
            ftp.login(user, R.PW or "")
            break
        except ftplib.error_perm:
            ftp = ftplib.FTP(R.IP, timeout=30)
    else:
        raise SystemExit("FTP login failed")
    ftp.storbinary("STOR " + PATH, io.BytesIO(data))
    back = io.BytesIO()
    ftp.retrbinary("RETR " + PATH, back.write)
    ftp.quit()
    print("stored %d bytes, read back identical: %s, sha256 %s"
          % (len(data), back.getvalue() == data, hashlib.sha256(data).hexdigest()[:16]))
    R.call("runners:run_prg?file=" + urllib.parse.quote(PATH), "PUT")
    print("started")


if __name__ == "__main__":
    main()
