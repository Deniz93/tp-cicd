# Infrastructure du TP

Où se trouve chaque élément, qui s'en sert, et comment ils s'enchaînent. Les valeurs propres
au serveur de l'auteur sont remplacées par des repères (`<IP_VPS>`, `<port-ssh>`,
`<utilisateur>`, `<identifiant-github>`).

## Le pipeline

```mermaid
flowchart LR
    dev["Poste du développeur<br/>git push sur main"] --> gh["GitHub<br/>dépôt tp-cicd"]
    gh --> tests["Job tests<br/>ruff + pytest"]
    tests -->|réussi| image["Job image<br/>build, contrôle du contenu"]
    image -->|docker push| ghcr[("GHCR<br/>ghcr.io/&lt;identifiant-github&gt;/tp-cicd:&lt;sha&gt;")]
    image -->|réussi| deploy["Job deploy<br/>ssh deploy@serveur &lt;sha&gt;"]
    deploy -->|SSH, clé bridée| script["Serveur<br/>/opt/tp-cicd/deploy.sh"]
    script -->|docker compose pull| ghcr
    script -->|docker compose up| app["Conteneur tp-cicd-api<br/>127.0.0.1:8000"]
    script -->|health check<br/>/health et /version| app
    rollback["Workflow retour-arriere<br/>lancé à la main"] -->|SSH, même clé| script
```

Si le health check échoue, `deploy.sh` sort en erreur, `ssh` renvoie ce code au runner et
le job `deploy` échoue. Le retour arrière redéploie une image déjà publiée, sans build.

## Le dépôt

| Chemin | Rôle |
|---|---|
| `app/main.py` | l'API (`/health`, `/version`, `/hello/{name}`, `/ttc`) |
| `tests/test_main.py` | les tests (pytest) |
| `requirements.txt` / `requirements-dev.txt` | dépendances, toutes figées |
| `pyproject.toml` | réglages de ruff et de pytest |
| `Dockerfile`, `.dockerignore` | l'image (base figée par condensat, utilisateur `10001`) |
| `.github/workflows/pipeline.yml` | tests → image → déploiement, à chaque push |
| `.github/workflows/retour-arriere.yml` | redéploiement manuel d'un SHA déjà publié |
| `deploy/compose.yml` | le service sur le serveur |
| `deploy/deploy.sh` | le script lancé par la clé de déploiement |
| `deploy/.env.example` | modèle du fichier `.env` du serveur |
| `docs/` | journal, captures (`screens/`), sorties brutes (`sorties/`) |
| branche `variante-vm` | le job `deploy` sur un runner auto-hébergé (annexe) |

## Le serveur

| Élément | Valeur | Détail |
|---|---|---|
| Dossier | `/opt/tp-cicd` | propriétaire `<utilisateur>`, groupe `deploy`, mode `2750` |
| `compose.yml` | `/opt/tp-cicd/compose.yml` | mode `640` : le groupe `deploy` lit, ne modifie pas |
| `.env` | `/opt/tp-cicd/.env` | mode `660` : `IMAGE=` et `TAG=` (le SHA en service) ; réécrit par `deploy.sh` |
| `deploy.sh` | `/opt/tp-cicd/deploy.sh` | mode `750` : le groupe `deploy` exécute, ne modifie pas |
| Utilisateur | `deploy` | sans mot de passe, groupe `docker` |
| Clé autorisée | `/home/deploy/.ssh/authorized_keys` | `restrict,command="/opt/tp-cicd/deploy.sh" ssh-ed25519 <cle-publique> tp-cicd-deploy` |
| Conteneur | `tp-cicd-api` | image `ghcr.io/<identifiant-github>/tp-cicd:<sha>`, lecture seule, sans capacités, `no-new-privileges`, redémarrage automatique |
| Port | `127.0.0.1:8000` | pas joignable depuis Internet ; consultation par `curl` sur le serveur ou par tunnel SSH |
| Réseau Docker | `tp-cicd`, `172.28.0.0/24` | plage vérifiée sans chevauchement avec les réseaux existants |
| Journal du déploiement | `journalctl -t tp-cicd-deploy` | les sorties de Docker, gardées hors des logs publics |
| Accès SSH | `<IP_VPS>`, port `<port-ssh>` | clés seulement, `root` interdit |

## Le poste

| Élément | Emplacement | Détail |
|---|---|---|
| Clé de déploiement | `~/.ssh/tp_cicd_deploy` (+ `.pub`) | ed25519, dédiée, hors du dépôt ; sa copie privée est dans le secret `DEPLOY_SSH_KEY` |
| Dépôt local | `tp-cicd/` | identité git : `<identifiant-github>` avec l'adresse `noreply` de GitHub |
| Outils | `git`, `gh`, Python 3.13, Docker Engine + Compose | Docker dans la Debian (WSL) |

## GitHub

| Élément | Nom | Contenu |
|---|---|---|
| Secret | `DEPLOY_SSH_KEY` | clé privée de déploiement |
| Secret | `DEPLOY_HOST` | adresse du serveur |
| Secret | `DEPLOY_PORT` | port SSH du serveur |
| Secret | `DEPLOY_KNOWN_HOSTS` | clé publique du serveur (ligne `known_hosts`) |
| Paquet | `ghcr.io/<identifiant-github>/tp-cicd` | public, une étiquette par SHA de commit |
| Workflows | `pipeline`, `retour-arriere` | permissions minimales par job, actions épinglées par SHA |
| Réglage | approbation des workflows venant de forks | « tous les contributeurs externes » |

Le dépôt de l'auteur contient en plus deux secrets et une variable propres à son
infrastructure, utilisés seulement par le bloc facultatif des workflows.

## Les actions utilisées (épinglées)

| Action | Version | SHA |
|---|---|---|
| `actions/checkout` | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| `actions/setup-python` | v7.1.0 | `6d4fd22b20465ccc0f7354476588e8df7c9ca0e0` |
| `docker/setup-buildx-action` | v4.4.1 | `f87e5991a6d7451dcb8d9637bfbc97413f497069` |
| `docker/build-push-action` | v7.4.0 | `c3c9e263c25d99ce0380d002d59b67737d91b0dc` |
| `docker/login-action` | v4.8.0 | `8aa5831fb8d48d8f76594c7ddde61ae58019f550` |
