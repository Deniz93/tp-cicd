# Image officielle Python, variante "slim" : sans les outils de compilation, donc légère.
FROM python:3.13-slim

# Pas de fichiers .pyc, et des logs affichés tout de suite (sans tampon).
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

# Les dépendances d'abord : cette couche reste en cache tant que requirements.txt ne change pas.
# --root-user-action=ignore : dans une image, installer en root est normal (pas d'avertissement).
COPY requirements.txt .
RUN pip install --no-cache-dir --root-user-action=ignore -r requirements.txt

# Le code ensuite : c'est lui qui change le plus souvent.
COPY app/ app/

# Utilisateur sans privilèges : l'application ne tourne jamais en root.
RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin appuser
USER 10001

# SHA du commit, fourni au build (--build-arg GIT_SHA=...) et renvoyé par /version.
ARG GIT_SHA=dev
ENV GIT_SHA=${GIT_SHA}

EXPOSE 8000
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
