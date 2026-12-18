# Author: silios <marios.tsalkidis@gmail.com>
# Date: 2026-12-18
# PlatformIO pre-script: copies the live page (../web/index.html, the only source) to
# src/index.html right before the build, which is the file `board_build.embed_txtfiles`
# links into the firmware. (A symlink does not work: the embed step rewrites the file in place.)
import shutil
Import("env")
root = env.subst("$PROJECT_DIR")
shutil.copyfile(root + "/../web/index.html", root + "/src/index.html")
