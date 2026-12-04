"""Tests de l'API : chaque route a au moins un test."""

from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)


def test_health():
    reponse = client.get("/health")
    assert reponse.status_code == 200
    assert reponse.json() == {"status": "ok"}


def test_version_renvoie_le_sha(monkeypatch):
    # On fixe la variable d'environnement, comme le fait le Dockerfile au build.
    monkeypatch.setenv("GIT_SHA", "abc123")
    reponse = client.get("/version")
    assert reponse.status_code == 200
    assert reponse.json() == {"sha": "abc123"}


def test_hello():
    assert client.get("/hello/Ada").json() == {"message": "Bienvenue, Ada !"}


def test_ttc_taux_normal():
    assert client.get("/ttc", params={"ht": 100}).json()["ttc"] == 120.0


def test_ttc_taux_reduit():
    assert client.get("/ttc", params={"ht": 100, "taux": 5.5}).json()["ttc"] == 105.5


def test_ttc_refuse_un_prix_negatif():
    assert client.get("/ttc", params={"ht": -1}).status_code == 422
