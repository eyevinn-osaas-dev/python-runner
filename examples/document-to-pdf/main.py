"""Convert Word and Excel files to PDF with LibreOffice (installed by setup.sh)."""

import logging
import os
import signal
import subprocess
import tempfile
import threading
from pathlib import Path

from fastapi import FastAPI, File, HTTPException, UploadFile
from fastapi.responses import Response

# The first bytes of each format. LibreOffice reads an unrecognised file as plain
# text and returns a PDF of the raw bytes, so anything else is refused up front.
ZIP_MAGIC = b"PK\x03\x04"
OLE_MAGIC = bytes.fromhex("d0cf11e0a1b11ae1")
FILE_MAGIC = {
    ".doc": OLE_MAGIC,
    ".docx": ZIP_MAGIC,
    ".xls": OLE_MAGIC,
    ".xlsx": ZIP_MAGIC,
}
MAX_UPLOAD_BYTES = 10 * 1024 * 1024
CONVERT_TIMEOUT_SECONDS = 120

logger = logging.getLogger("uvicorn.error")
# One conversion at a time keeps memory use predictable.
conversion_lock = threading.Lock()

app = FastAPI()


@app.get("/healthz")
def healthz():
    return {"status": "ok"}


def convert_to_pdf(source: Path, workdir: Path) -> bytes:
    command = [
        "soffice",
        # A profile per conversion: runs that share a profile fail.
        f"-env:UserInstallation={(workdir / 'profile').as_uri()}",
        "--headless",
        "--convert-to",
        "pdf",
        "--outdir",
        str(workdir),
        str(source),
    ]
    # soffice starts child processes, so it gets its own process group
    # that can be killed as a whole on timeout.
    process = subprocess.Popen(
        command,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        start_new_session=True,
    )
    try:
        output, _ = process.communicate(timeout=CONVERT_TIMEOUT_SECONDS)
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGKILL)
        process.communicate()
        raise HTTPException(504, "The conversion timed out")

    # soffice can exit with status 0 without writing a PDF.
    target = source.with_suffix(".pdf")
    if process.returncode != 0 or not target.is_file():
        logger.error("soffice exit %s: %s", process.returncode, output)
        raise HTTPException(422, "The file could not be converted")
    return target.read_bytes()


# A plain def: FastAPI runs it in a thread, so /healthz answers meanwhile.
@app.post("/convert")
def convert(file: UploadFile = File(...)):
    suffix = Path(file.filename or "").suffix.lower()
    if suffix not in FILE_MAGIC:
        raise HTTPException(415, "Send a .doc, .docx, .xls or .xlsx file")
    content = file.file.read(MAX_UPLOAD_BYTES + 1)
    if len(content) > MAX_UPLOAD_BYTES:
        raise HTTPException(413, "The file is larger than 10 MB")
    if not content.startswith(FILE_MAGIC[suffix]):
        raise HTTPException(415, f"The content is not a {suffix} file")

    with conversion_lock, tempfile.TemporaryDirectory() as tmp:
        workdir = Path(tmp)
        # The uploaded name is never used as a path.
        source = workdir / f"input{suffix}"
        source.write_bytes(content)
        pdf = convert_to_pdf(source, workdir)

    return Response(pdf, media_type="application/pdf")
