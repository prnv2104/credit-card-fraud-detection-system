"""Local synthetic fraud review demo. Start with uvicorn app.main:app."""

import logging
from decimal import Decimal
from pathlib import Path
from typing import Annotated, Literal

import pymysql
from fastapi import FastAPI, Request
from fastapi import Path as PathParam
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, ConfigDict, Field, StrictBool
from starlette.middleware.trustedhost import TrustedHostMiddleware

from . import db

logger = logging.getLogger(__name__)
STATIC = Path(__file__).parent / "static"
app = FastAPI(title="CardWatch · Fraud review demo", version="2.0.0")
app.add_middleware(
    TrustedHostMiddleware, allowed_hosts=["localhost", "127.0.0.1", "testserver"]
)
app.mount("/static", StaticFiles(directory=STATIC), name="static")


class Input(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


class Payment(Input):
    request_id: str = Field(pattern=r"^[A-Za-z0-9_-]{8,64}$")
    card_id: int = Field(gt=0, le=2147483647, strict=True)
    merchant_id: int = Field(gt=0, le=2147483647, strict=True)
    amount: Decimal = Field(gt=0, max_digits=12, decimal_places=2)
    city: str = Field(min_length=1, max_length=50)
    payment_mode: Literal["SWIPE", "ONLINE", "CONTACTLESS", "CHIP"]
    simulate_failure: StrictBool = False


class Decision(Input):
    outcome: Literal["FRAUD", "CLEARED"]
    note: str = Field(min_length=3, max_length=240)


@app.middleware("http")
async def local_only(request: Request, call_next):
    if request.method == "POST":
        origin = request.headers.get("origin")
        if origin and origin != f"{request.url.scheme}://{request.headers['host']}":
            return JSONResponse(
                {"detail": "Use the local demo origin"}, status_code=403
            )
        if request.headers.get("content-type", "").split(";")[0] != "application/json":
            return JSONResponse({"detail": "Expected JSON"}, status_code=415)
    response = await call_next(request)
    response.headers["X-Frame-Options"] = "DENY"
    response.headers["Cache-Control"] = "no-store"
    return response


@app.exception_handler(pymysql.MySQLError)
def database_error(request: Request, error):
    code = error.args[0] if error.args else 0
    if code == 1644:
        message = error.args[1]
        status = 404 if message.startswith("Unknown") else 409
        return JSONResponse({"detail": message}, status_code=status)
    logger.error("Database error %s during %s", code, request.method)
    return JSONResponse(
        {"detail": "Database unavailable. Check the demo setup."}, status_code=503
    )


@app.get("/", include_in_schema=False)
def home():
    return FileResponse(STATIC / "index.html")


@app.get("/api/dashboard")
def dashboard():
    return db.snapshot()


@app.post("/api/transactions")
def simulate(body: Payment):
    return db.submit(body)


@app.post("/api/alerts/{alert_id}/review")
def review(
    alert_id: Annotated[int, PathParam(gt=0, le=9223372036854775807)], body: Decision
):
    return db.review(alert_id, body)
