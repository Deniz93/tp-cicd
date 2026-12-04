#!/usr/bin/env bash
# Script de déploiement : la seule commande que la clé de déploiement a le droit de lancer.
# Appel :  ssh deploy@<serveur> <sha-du-commit>
#
# Tout ce qu'il écrit part dans les logs PUBLICS de GitHub Actions. Les sorties de Docker
# (qui peuvent contenir des adresses du serveur) vont donc dans le journal système du
# serveur, à lire avec :  sudo journalctl -t tp-cicd-deploy
set -euo pipefail
export LC_ALL=C # comparaisons de caractères prévisibles (le client SSH peut imposer sa langue)

# Ce que le client SSH a demandé. Cela vient de l'extérieur : on le contrôle avant tout.
SHA="${SSH_ORIGINAL_COMMAND:-}"
if [[ ! "$SHA" =~ ^[0-9a-f]{40}$ ]]; then
  echo "Refus : il faut un SHA de commit (40 caractères hexadécimaux)." >&2
  exit 2
fi

cd /opt/tp-cicd

# Un seul déploiement à la fois sur ce serveur : verrou posé sur le fichier .env.
exec 9< .env
if ! flock --wait 120 9; then
  echo "ÉCHEC : un autre déploiement est en cours depuis plus de 2 minutes." >&2
  exit 1
fi

# .env dit quelle image tourne : IMAGE (nom) et TAG (SHA du commit).
IMAGE="$(grep '^IMAGE=' .env | cut -d= -f2- || true)"
ANCIEN="$(grep '^TAG=' .env | cut -d= -f2- || true)"
if [ -z "$IMAGE" ]; then
  echo "ÉCHEC : /opt/tp-cicd/.env ne contient pas de ligne IMAGE=." >&2
  exit 1
fi
echo "Déploiement de $SHA (version en place : ${ANCIEN:-aucune})"

# Récupérer l'image AVANT de toucher à quoi que ce soit : si elle n'existe pas, on s'arrête là.
if ! TAG="$SHA" docker compose pull --quiet 2>&1 | logger --tag tp-cicd-deploy; then
  echo "ÉCHEC : image introuvable ou registre injoignable (détail sur le serveur : journalctl -t tp-cicd-deploy)." >&2
  exit 1
fi

# Noter la nouvelle version, puis remplacer le conteneur.
printf 'IMAGE=%s\nTAG=%s\n' "$IMAGE" "$SHA" > .env
if ! docker compose up --detach 2>&1 | logger --tag tp-cicd-deploy; then
  echo "ÉCHEC : le conteneur n'a pas pu démarrer (détail sur le serveur : journalctl -t tp-cicd-deploy)." >&2
  exit 1
fi

# Health check : l'application doit répondre ET annoncer le commit demandé.
for essai in $(seq 1 15); do
  if curl --fail --silent --max-time 2 http://127.0.0.1:8000/health > /dev/null \
     && [ "$(curl --fail --silent --max-time 2 http://127.0.0.1:8000/version)" = "{\"sha\":\"$SHA\"}" ]; then
    echo "OK : /health répond et /version annonce $SHA (essai $essai)"
    exit 0
  fi
  sleep 2
done

echo "ÉCHEC : l'application ne répond pas avec le commit attendu (logs sur le serveur : docker logs tp-cicd-api)." >&2
exit 1
