"""Petite API de démonstration pour le TP CI/CD."""

import os
from typing import Annotated

from fastapi import FastAPI, Query

app = FastAPI(title="tp-cicd", version="1.0.0")


@app.get("/health")
def health() -> dict[str, str]:
    """Sonde de vie : répond tant que le processus tourne."""
    return {"status": "ok"}


@app.get("/version")
def version() -> dict[str, str]:
    """Indique quel commit est réellement déployé."""
    # GIT_SHA est écrit dans l'image au moment du build (voir Dockerfile) ; "dev" hors conteneur.
    return {"sha": os.getenv("GIT_SHA", "dev")}


@app.get("/hello/{name}")
def hello(name: str) -> dict[str, str]:
    """Route métier 1 : un message de bienvenue."""
    return {"message": f"Bienvenue, {name} !"}


@app.get("/ttc")
def ttc(
    ht: Annotated[float, Query(ge=0, description="Prix hors taxes")],
    taux: Annotated[float, Query(ge=0, le=100, description="Taux de TVA en %")] = 20,
) -> dict[str, float]:
    """Route métier 2 : calcule un prix TTC à partir d'un prix HT."""
    return {"ht": ht, "taux": taux, "ttc": round(ht * (1 + taux / 100), 2)}
