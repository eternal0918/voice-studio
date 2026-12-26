"""One loopback session, owned by the desktop process."""

import os

for k in [
    "OMP_NUM_THREADS",
    "OPENBLAS_NUM_THREADS",
    "MKL_NUM_THREADS",
    "NUMEXPR_NUM_THREADS",
]:
    os.environ[k] = "2"
import base64
import secrets
import socket
import sys
import threading
from pathlib import Path

import uvicorn
from fastapi import Depends, FastAPI, Header, HTTPException
from fastapi.responses import JSONResponse
from studio import Studio


def create(studio, token):
    def authorize(authorization: str = Header("")):
        if not secrets.compare_digest(authorization, "Bearer " + token):
            raise HTTPException(403)

    app = FastAPI(
        docs_url=None,
        redoc_url=None,
        openapi_url=None,
        dependencies=[Depends(authorize)],
    )

    @app.get("/status")
    def status():
        return studio.status()

    @app.post("/action")
    def action(data: dict):
        try:
            return studio.command(data)
        except Exception as e:
            return JSONResponse({"error": str(e) or type(e).__name__}, status_code=400)

    return app


if __name__ == "__main__":
    token = sys.stdin.readline().strip()
    if len(token) < 32:
        raise SystemExit(2)
    base = Path(
        os.environ.get("VS_HOME", Path(os.environ["LOCALAPPDATA"]) / "VoiceStudio")
    )
    studio = Studio(base)
    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    srv = uvicorn.Server(
        uvicorn.Config(
            create(studio, token),
            access_log=False,
            log_level="error",
            proxy_headers=False,
            ws="none",
            timeout_keep_alive=8,
        )
    )

    def monitor():
        for line in sys.stdin:
            if line.startswith("files:"):
                with studio.lock:
                    studio.dropped = (
                        base64.b64decode(line[6:]).decode("utf8").splitlines()
                    )
        studio.cancel.set()
        srv.should_exit = True

    threading.Thread(target=monitor, daemon=True).start()
    print(sock.getsockname()[1], flush=True)
    try:
        srv.run(sockets=[sock])
    finally:
        studio.cancel.set()
        if studio.thread:
            studio.thread.join(3)
        studio.player.stop()
        studio.db.close()
