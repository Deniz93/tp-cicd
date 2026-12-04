# Journal de bord — TP CI/CD

Ce journal note, étape par étape, ce qui a été fait, avec les commandes exactes, les sorties
utiles, la façon de vérifier, et les erreurs rencontrées avec leur correction.

## Conventions

- **Anonymisation.** Le serveur est un vrai serveur. Tout ce qui permet de l'identifier est
  remplacé par un repère entre chevrons, dans le texte comme sur les captures :
  `<IP_VPS>`, `<port-ssh>`, `<nom-hote>`, `<utilisateur>` (compte d'administration du
  serveur), `<identifiant-github>`, `<empreinte>`. C'est la seule retouche faite aux sorties.
- **Où tapent les commandes.** Chaque bloc précise *poste* ou *serveur*.
  Le poste utilisé ici est un Windows 11 avec une Debian 13 dans WSL2 : `git` et `gh`
  tournent côté Windows, tout le reste (Python, Docker) dans la Debian. Sur une machine
  Linux, tout se fait au même endroit, avec les mêmes commandes.
- **Sorties.** Les sorties complètes sont dans [`sorties/`](sorties/), les captures dans
  [`screens/`](screens/) et décrites dans [`SCREENS.md`](SCREENS.md).

---

## Étape 0 — État des lieux, dépôt, application

**But.** Savoir sur quoi on déploie avant de toucher à quoi que ce soit, puis créer le dépôt
et l'application qui servira de fil rouge.

### 0.1 État des lieux du serveur (lecture seule)

Aucune de ces commandes ne modifie le serveur.

```bash
# serveur
lsb_release -ds                 # distribution
nproc                           # nombre de processeurs
free -h                         # mémoire
df -h /                         # disque
docker --version
docker compose version
sudo docker ps                  # conteneurs en cours d'exécution
ss -tln | grep ':8000 ' || echo "port 8000 : libre"
curl -s -o /dev/null -m 3 -w '%{http_code}\n' http://127.0.0.1:8000/ || true
```

Sortie complète : [`sorties/01-etat-des-lieux.txt`](sorties/01-etat-des-lieux.txt)
(capture `01`).

Ce qu'on en retient :

| Point | Constat |
|---|---|
| Système | Ubuntu 24.04, 6 processeurs |
| Mémoire | 8,3 Go disponibles sur 11 |
| Disque | 67 Go libres sur 96 |
| Docker | 29.9.2, Compose v5.6.1, aucun conteneur en cours d'exécution |
| Port 8000 | libre : absent de `ss`, et `curl` renvoie `000` (personne ne répond) |

**Pourquoi deux vérifications pour le port ?** `ss -tln` liste les ports qu'un programme
écoute. Mais sur un serveur qui fait tourner Kubernetes, certains ports sont redirigés
directement dans le noyau et n'apparaissent pas dans `ss`. Le `curl` lève le doute :
`000` signifie que la connexion n'a abouti nulle part.

Autres constats, qui fixent les règles du TP :

- Le serveur héberge déjà d'autres services en production (dont un cluster Kubernetes).
  On ne modifie rien d'existant : tout le TP vit dans `/opt/tp-cicd`, et l'application
  n'écoute que sur `127.0.0.1`.
- SSH n'accepte que les clés, pas les mots de passe, et `root` ne peut pas se connecter.
- `fail2ban` bannit une adresse pendant une heure après 3 échecs de connexion en
  10 minutes : on teste ses connexions SSH avec soin, pas en boucle.

### 0.2 Outils du poste

| Outil | Version | Rôle |
|---|---|---|
| git | 2.54 | versionner |
| Python | 3.13 | faire tourner l'API et ses tests |
| Docker Engine / Compose | 29.10.1 / v5.8.1 | construire et lancer l'image |
| GitHub CLI (`gh`) | 2.106.1 | créer le dépôt, lire les exécutions, poser les secrets |

Installation de Docker dans la Debian (dépôt officiel de Docker). Commandes lancées en
`root` ; avec un compte normal, les faire précéder de `sudo`.

```bash
# poste (Debian)
apt-get update
apt-get install -y ca-certificates curl
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
. /etc/os-release
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian $VERSION_CODENAME stable" > /etc/apt/sources.list.d/docker.list
apt-get update
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
systemctl enable --now docker
usermod -aG docker <votre-compte>     # pour lancer docker sans sudo (se reconnecter ensuite)
```

Installation et connexion de `gh` (ici sous Windows ; pour un autre système, voir
<https://cli.github.com>) :

```powershell
# poste (PowerShell)
winget install --id GitHub.cli
gh auth login --hostname github.com --git-protocol https --web --scopes workflow,read:packages
```

`gh auth login` affiche un code à usage unique et ouvre le navigateur : on s'y connecte
soi-même, le mot de passe ne passe jamais par le terminal. La portée `workflow` est
nécessaire pour pousser des fichiers dans `.github/workflows/`.

### 0.3 Création du dépôt

```bash
# poste
mkdir tp-cicd && cd tp-cicd
git init -b main
git config user.name  "<identifiant-github>"
git config user.email "<numéro>+<identifiant-github>@users.noreply.github.com"
gh repo create tp-cicd --public --description "TP CI/CD : une petite API FastAPI, des tests au deploiement automatique"
git remote add origin https://github.com/<identifiant-github>/tp-cicd.git
```

**Pourquoi une adresse `noreply` ?** Le dépôt est public : l'adresse de chaque commit est
lisible par tout le monde. GitHub fournit une adresse de remplacement (Settings → Emails)
qui rattache quand même les commits au compte. `gh api user --jq .id` donne le numéro.

### 0.4 L'application

```
tp-cicd/
├── app/
│   ├── __init__.py          (vide : fait de "app" un paquet Python)
│   └── main.py              l'API
├── tests/
│   └── test_main.py         les tests
├── requirements.txt         dépendances de l'API
├── requirements-dev.txt     dépendances pour tester et vérifier le code
├── pyproject.toml           réglages de ruff et de pytest
├── Dockerfile               recette de l'image (expliqué à l'étape 1)
├── .dockerignore            ce qui ne doit pas entrer dans l'image
├── .gitignore               ce qui ne doit pas entrer dans Git
└── .gitattributes           fins de ligne
```

**`app/main.py`** — quatre routes :

| Lignes | Ce qu'elles font |
|---|---|
| `GIT_SHA = os.getenv("GIT_SHA", "dev")` | lit le SHA du commit dans une variable d'environnement ; vaut `dev` quand on lance l'API hors conteneur |
| `app = FastAPI(...)` | crée l'application |
| `/health` | renvoie `{"status": "ok"}` : sert à savoir si l'application répond |
| `/version` | renvoie le SHA : sert à savoir **quel commit** tourne réellement |
| `/hello/{name}` | route métier simple, avec un paramètre dans le chemin |
| `/ttc` | route métier avec calcul et validation : `ht` doit être positif, `taux` entre 0 et 100, sinon FastAPI répond `422` tout seul |

**`tests/test_main.py`** — six tests, au moins un par route. `TestClient` appelle l'API
sans ouvrir de port : les tests n'ont besoin ni de réseau ni de Docker.

**`requirements.txt` / `requirements-dev.txt`** — deux fichiers pour que l'image ne
contienne que le nécessaire : `pytest`, `httpx` (utilisé par `TestClient`) et `ruff` ne
servent qu'au développement. Les versions sont figées (`==`) pour que tout le monde
installe exactement la même chose.

**`pyproject.toml`** — `ruff` vérifie les erreurs courantes (`E`, `F`), l'ordre des imports
(`I`), les bugs probables (`B`) et la syntaxe moderne (`UP`) ; `pytest` sait où sont les
tests et où trouver le paquet `app`.

**`.gitignore`** — l'environnement virtuel et les caches restent hors de Git, ainsi que
tout fichier `.env`, `*.pem` ou `*.key` : aucun secret ne doit pouvoir être commité par
mégarde.

**`.gitattributes`** — force les fins de ligne Unix. Un script shell enregistré avec des
fins de ligne Windows ne s'exécute pas sous Linux.

**`.dockerignore`** — même idée que `.gitignore`, pour l'image : ni `.git`, ni tests, ni
documentation, ni fichier `.env`.

### Vérifier

```bash
# poste
git status --short     # la liste des fichiers ci-dessus, et pas de .venv
git remote -v          # origin pointe vers le dépôt GitHub
```

### Erreurs rencontrées

Aucune à cette étape.
