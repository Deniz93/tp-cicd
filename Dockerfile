# Image officielle Python, variante "slim" : sans les outils de compilation, donc légère.
# Le condensat (@sha256:...) fige l'image exacte ; l'étiquette 3.13-slim, elle, bouge avec le temps.
FROM python:3.13-slim@sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7

# Pas de fichiers .pyc écrits à l'exécution, et des logs affichés tout de suite (sans tampon).
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

# Utilisateur sans privilèges, créé tôt : cette couche ne change jamais.
RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin appuser

# Les dépendances ensuite : cette couche reste en cache tant que requirements.txt ne change pas.
# --root-user-action=ignore : dans une image, installer en root est normal (pas d'avertissement).
COPY requirements.txt .
RUN pip install --no-cache-dir --root-user-action=ignore -r requirements.txt

# Le code en dernier : c'est lui qui change le plus souvent.
COPY app/ app/

# À partir d'ici, tout tourne sous l'utilisateur sans privilèges : jamais en root.
USER 10001

# SHA du commit, fourni au build (--build-arg GIT_SHA=...) et renvoyé par /version.
ARG GIT_SHA=dev
ENV GIT_SHA=${GIT_SHA}

EXPOSE 8000
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
