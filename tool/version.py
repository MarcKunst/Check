"""Schrijft version.json voor een APK, zodat de app kan zien of die nieuwer is."""
import glob
import hashlib
import json
import os
import re
import subprocess
import sys

apk = sys.argv[1]
aapt = sorted(glob.glob(os.environ["ANDROID_HOME"] + "/build-tools/*/aapt2"))[-1]
badging = subprocess.run([aapt, "dump", "badging", apk], capture_output=True, text=True, check=True).stdout
code, name = re.search(r"versionCode='(\d+)' versionName='([^']+)'", badging).groups()
with open(apk, "rb") as f:
    sha256 = hashlib.sha256(f.read()).hexdigest()
print(json.dumps({"code": int(code), "name": name, "sha256": sha256}))
