# Journal de bord — TP CI/CD

Ce journal note, étape par étape, ce qui a été fait, avec les commandes exactes, les sorties
utiles, la façon de vérifier, et les erreurs rencontrées avec leur correction.

## Conventions

- **Anonymisation.** Le serveur est un vrai serveur. Tout ce qui permet de l'identifier est
  remplacé par un repère entre chevrons, dans le texte comme sur les captures :
  `<IP_VPS>`, `<port-ssh>`, `<nom-hote>`, `<domaine>`, `<utilisateur>` (compte
  d'administration du serveur), `<identifiant-github>`, `<empreinte>`, `<cle-publique>`,
  `<IP_TAILNET>` et `<tailnet>` (réseau privé), `<poste-local>`. C'est la seule retouche
  faite aux sorties.
- **Où tapent les commandes.** Chaque bloc commence par `# serveur` ou `# poste`.
  Le poste utilisé ici est un Windows 11 avec une Debian 13 dans WSL2. Le dépôt est un
  dossier Windows, vu depuis la Debian sous `/mnt/<lettre>/tp-cicd`. **Les blocs « poste »
  sont tapés dans la Debian, à la racine du dépôt.** Deux exceptions, signalées par
  `# poste (Windows)` : `gh`, installé côté Windows, et les `git commit` / `git push`,
  faits côté Windows où `gh` fournit l'authentification. Sur une machine Linux, tout se
  fait au même endroit.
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
curl -s -o /dev/null -m 3 -w '%{http_code}\n' http://127.0.0.1:8000/; echo "code de sortie de curl : $?"
```

Sortie complète : [`sorties/01-etat-des-lieux.txt`](sorties/01-etat-des-lieux.txt)
(capture `01`).

| Point | Constat |
|---|---|
| Système | Ubuntu 24.04, 6 processeurs |
| Mémoire | 8,2 Go disponibles sur 11 |
| Disque | 67 Go libres sur 96 |
| Docker | 29.9.2, Compose v5.6.1, aucun conteneur en cours d'exécution |
| Port 8000 | libre : absent de `ss`, et `curl` échoue avec le code 7 (connexion refusée) |

**Pourquoi deux vérifications pour le port ?** `ss -tln` liste les ports qu'un programme
écoute. Mais sur certains serveurs (pare-feu, répartiteur de charge, orchestrateur de
conteneurs), des ports sont redirigés directement dans le noyau et n'apparaissent pas dans
`ss`. Le `curl` lève le doute. Il affiche `000` quand il n'a reçu aucune réponse HTTP ;
c'est son **code de sortie** qui dit pourquoi : `7` signifie « connexion refusée », donc
rien n'écoute sur `127.0.0.1:8000`. (Un code `28` aurait signifié « délai dépassé » : là,
on n'aurait rien pu conclure.)

Autres constats, relevés en lisant la configuration (`/etc/ssh/sshd_config` et
`/etc/ssh/sshd_config.d/`, `/etc/fail2ban/`), qui fixent les règles du TP :

- Le serveur héberge déjà d'autres services en production. On ne modifie rien d'existant :
  tout le TP vit dans `/opt/tp-cicd`, et l'application n'écoute que sur `127.0.0.1`.
- SSH n'accepte que les clés, pas les mots de passe, et `root` ne peut pas se connecter.
- Un anti-force-brute (`fail2ban`) bannit temporairement une adresse après quelques échecs
  de connexion : on teste ses connexions SSH avec soin, pas en boucle.

### 0.2 Outils du poste

```bash
# poste
git --version
python3 --version
docker --version
docker compose version
```

Sortie : [`sorties/etape0-outils-poste.txt`](sorties/etape0-outils-poste.txt).

| Outil | Version | Rôle |
|---|---|---|
| git | 2.47.3 | versionner |
| Python | 3.13.5 | faire tourner l'API et ses tests |
| Docker Engine / Compose | 29.10.1 / v5.8.1 | construire et lancer l'image |
| GitHub CLI (`gh`), côté Windows | 2.106.1 | créer le dépôt, lire les exécutions, poser les secrets |

`git`, `python3` (avec le module `venv`) et `curl` étaient déjà présents dans la Debian.
S'ils manquent : `apt-get install -y git python3 python3-venv curl`.

Installation de Docker dans la Debian, depuis le dépôt officiel de Docker. Ces commandes
ont été lancées dans un **shell root** (`sudo -i` pour en ouvrir un) :

```bash
# poste, dans un shell root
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

Sous WSL, `systemctl` suppose que systemd est activé (`[boot] systemd=true` dans
`/etc/wsl.conf`) ; c'était le cas ici.

Installation et connexion de `gh` (ici sous Windows ; pour un autre système, voir
<https://cli.github.com>) :

```powershell
# poste (Windows)
winget install --id GitHub.cli
gh auth login --hostname github.com --git-protocol https --web --scopes workflow,read:packages
```

`gh auth login` affiche un code à usage unique et ouvre le navigateur : on s'y connecte
soi-même, le mot de passe ne passe jamais par le terminal. La portée `workflow` est
nécessaire pour pousser des fichiers dans `.github/workflows/`.

### 0.3 Création du dépôt

```bash
# poste (Windows)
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

| Élément | Ce qu'il fait |
|---|---|
| `app = FastAPI(...)` | crée l'application |
| `/health` | renvoie `{"status": "ok"}` : sert à savoir si l'application répond |
| `/version` | renvoie le contenu de la variable d'environnement `GIT_SHA` (ou `dev` si elle n'existe pas) : sert à savoir **quel commit** tourne réellement |
| `/hello/{name}` | route métier simple, avec un paramètre dans le chemin |
| `/ttc` | route métier avec calcul et validation : `ht` doit être positif, `taux` entre 0 et 100, sinon FastAPI répond `422` tout seul |

**`tests/test_main.py`** — six tests, au moins un par route. `TestClient` appelle l'API
sans ouvrir de port : les tests n'ont besoin ni de réseau ni de Docker. Le test de
`/version` fixe lui-même `GIT_SHA` (`monkeypatch.setenv`) puis vérifie que la route renvoie
cette valeur.

**`requirements.txt` / `requirements-dev.txt`** — deux fichiers pour que l'image ne
contienne que le nécessaire : `pytest`, `httpx2` (utilisé par `TestClient`) et `ruff` ne
servent qu'au développement. Toutes les versions sont figées (`==`). À cette étape, seules
les dépendances directes l'étaient, et les tests utilisaient `httpx` : l'étape 1 montre
pourquoi cela ne suffisait pas.

**`pyproject.toml`** — `ruff` vérifie les erreurs courantes (`E`, `F`), l'ordre des imports
(`I`), les bugs probables (`B`) et la syntaxe moderne (`UP`) ; `pytest` sait où sont les
tests et où trouver le paquet `app`.

**`.gitignore`** — l'environnement virtuel et les caches restent hors de Git. La seconde
partie est un filet de sécurité contre un secret commité par mégarde (`.env`, `*.pem`,
`*.key`, clés SSH `id_*`, `known_hosts`). Un filet ne remplace pas la règle : une clé se
génère et se garde hors du dépôt.

**`.gitattributes`** — force les fins de ligne Unix. Un script shell enregistré avec des
fins de ligne Windows ne s'exécute pas sous Linux.

**`.dockerignore`** — ce qui ne doit pas être envoyé à Docker au moment du build. Sa
syntaxe n'est pas celle de `.gitignore` : voir l'erreur n° 4 de l'étape 1.

### Commit

```bash
# poste (Windows)
git add -A
git status --short     # relire ce qui va partir : pas de .venv, pas de fichier .env
git commit -m "Étape 0 : dépôt, application FastAPI et état des lieux"
```

### Vérifier

```bash
# poste
git log --oneline      # le commit de l'étape 0
git status             # « nothing to commit, working tree clean »
git remote -v          # origin pointe vers le dépôt GitHub
```

### Erreurs rencontrées

Aucune à cette étape.

---

## Étape 1 — À la main, en local

**But.** Faire soi-même, sur son poste, tout ce que le pipeline fera ensuite tout seul :
installer, vérifier le style, tester, construire l'image, la lancer, l'interroger. Ce qui ne
marche pas à la main ne marchera pas dans la CI.

### 1.1 Installer, vérifier, tester

```bash
# poste
python3 -m venv .venv                         # environnement virtuel, dans le dossier du dépôt
. .venv/bin/activate                          # l'activer pour ce terminal
pip install --quiet -r requirements-dev.txt   # installer les dépendances (API + outils)
ruff check .                                  # lint
pytest -v                                     # tests
```

Sortie : [`sorties/03-lint-tests-locaux.txt`](sorties/03-lint-tests-locaux.txt) (capture `03`).

```
$ ruff check .
All checks passed!
$ pytest -v
...
============================== 6 passed in 2.48s ===============================
```

### 1.2 Construire l'image

Le `Dockerfile`, instruction par instruction :

| Instruction | Explication |
|---|---|
| `FROM python:3.13-slim@sha256:168d...` | Image de départ : Python 3.13 officiel, variante *slim* (sans compilateurs ni outils inutiles à l'exécution). L'étiquette `3.13-slim` est mobile : elle désigne une image différente à chaque mise à jour. Le condensat `@sha256:...` désigne **une** image précise, toujours la même. On l'obtient avec `docker buildx imagetools inspect python:3.13-slim`. Contrepartie : il faut le mettre à jour soi-même pour recevoir les correctifs de sécurité. |
| `ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1` | Python n'écrit pas de fichiers `.pyc` à l'exécution, et les logs sortent immédiatement au lieu d'attendre dans un tampon. |
| `WORKDIR /app` | Dossier de travail dans l'image ; créé s'il n'existe pas. |
| `RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin appuser` | Crée un utilisateur sans privilèges, sans dossier personnel et sans shell. Placé tôt, car cette couche ne change jamais. |
| `COPY requirements.txt .` puis `RUN pip install ...` | On copie **seulement** la liste des dépendances, puis on les installe. `--no-cache-dir` évite de garder les archives téléchargées dans l'image ; `--root-user-action=ignore` retire un avertissement sans objet dans une image. |
| `COPY app/ app/` | Le code, copié **après** les dépendances : modifier le code ne relance pas `pip install`. |
| `USER 10001` | Le conteneur tourne sous l'utilisateur sans privilèges : l'application n'est jamais `root`. Placé après `pip install`, qui a besoin d'être `root`. |
| `ARG GIT_SHA=dev` puis `ENV GIT_SHA=${GIT_SHA}` | `ARG` reçoit une valeur au moment du build (`--build-arg`), `ENV` la rend visible de l'application. C'est ce que renvoie `/version`. Placé à la fin : un nouveau SHA ne refait que cette dernière couche. |
| `EXPOSE 8000` | Documente le port écouté (ne publie rien à lui seul). |
| `CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]` | Commande lancée au démarrage. `0.0.0.0` : écouter sur toutes les interfaces **du conteneur**, sinon le port publié ne répond pas. |

**Le cache, et pourquoi l'ordre compte.** Docker garde le résultat de chaque instruction
(une *couche*) et le réutilise tant que rien n'a changé : ni le texte de l'instruction, ni
les fichiers qu'elle copie, ni aucune des couches précédentes. Dès qu'une couche est
refaite, toutes les suivantes le sont aussi. D'où l'ordre : ce qui change le moins en
premier (l'utilisateur, les dépendances), ce qui change le plus en dernier (le code, le SHA).

```bash
# poste
git rev-parse HEAD                                                           # SHA du commit courant
docker build --build-arg GIT_SHA=$(git rev-parse HEAD) -t tp-cicd:local .   # construire
docker image ls tp-cicd                                                      # taille de l'image
docker run --rm tp-cicd:local id                                             # sous quel utilisateur tourne-t-elle ?
docker run --rm tp-cicd:local ls -a app                                      # qu'y a-t-il dans /app/app ?
```

`git rev-parse HEAD` suppose qu'il existe au moins un commit, et que tout est commité :
sinon le SHA ne décrit pas vraiment ce que contient l'image.

Sortie : [`sorties/04-build-image.txt`](sorties/04-build-image.txt) (capture `04`, faite
avec `--quiet` pour tenir sur une image). Le déroulé complet d'un build sans cache
(`docker build --no-cache --progress=plain ...`) est dans
[`sorties/etape1-build-complet.txt`](sorties/etape1-build-complet.txt).

```
$ docker image ls tp-cicd
IMAGE           ID             DISK USAGE   CONTENT SIZE   EXTRA
tp-cicd:local   4df390b9ccf0        201MB         48.7MB
$ docker run --rm tp-cicd:local id
uid=10001(appuser) gid=10001(appuser) groups=10001(appuser)
$ docker run --rm tp-cicd:local ls -a app
.
..
__init__.py
main.py
```

Deux tailles : `CONTENT SIZE` (48,7 Mo) est celle des couches compressées, c'est-à-dire ce
qui transite quand on pousse ou récupère l'image ; `DISK USAGE` (201 Mo) est la place
occupée sur le disque une fois l'image décompressée.

### 1.3 Lancer et interroger

```bash
# poste
docker run -d --name tp-cicd-local -p 127.0.0.1:8000:8000 tp-cicd:local
sleep 2
curl -s http://127.0.0.1:8000/health; echo
curl -s http://127.0.0.1:8000/version; echo
curl -s http://127.0.0.1:8000/hello/Ada; echo
curl -s "http://127.0.0.1:8000/ttc?ht=100&taux=20"; echo
curl -s -o /dev/null -w '%{http_code}\n' "http://127.0.0.1:8000/ttc?ht=-1"
docker logs tp-cicd-local
docker rm -f tp-cicd-local       # arrêter et supprimer le conteneur d'essai
```

- `-d` : en arrière-plan ; `--name` : un nom pour le retrouver.
- `-p 127.0.0.1:8000:8000` : le port 8000 du conteneur est publié sur le port 8000 de la
  machine, **uniquement sur `127.0.0.1`**. Sans `127.0.0.1:`, Docker l'ouvrirait sur toutes
  les interfaces, donc potentiellement sur Internet.

Sortie : [`sorties/05-run-local.txt`](sorties/05-run-local.txt) (capture `05`).

```
{"status":"ok"}
{"sha":"d1745bf55c69b948893e9e03d183b9a282300820"}
{"message":"Bonjour, Ada !"}
{"ht":100.0,"taux":20.0,"ttc":120.0}
422
```

### Vérifier

| Vérification | Attendu |
|---|---|
| `ruff check .` | `All checks passed!` |
| `pytest -v` | `6 passed` |
| `docker run --rm tp-cicd:local id` | `uid=10001(appuser)` : pas `root` |
| `docker run --rm tp-cicd:local ls -a app` | seulement `__init__.py` et `main.py` |
| `curl .../health` | `{"status":"ok"}` |
| `curl .../version` | le même SHA que `git rev-parse HEAD` |
| `curl .../ttc?ht=-1` | `422` : la validation refuse un prix négatif |

### Erreurs rencontrées

Cette étape en a produit cinq. Elles sont dans l'ordre où elles sont apparues.

**1. Les six tests échouent à la toute première installation** (capture `02`,
[`sorties/02-tests-echec-dependance.txt`](sorties/02-tests-echec-dependance.txt)).

```
TypeError: get_logger() takes 1 positional argument but 3 positional arguments
(and 1 keyword-only argument) were given
.../site-packages/fastapi/telemetry/_asgi.py:332
```

Le code de l'API n'y est pour rien : l'erreur est **dans** FastAPI. Diagnostic
([`sorties/etape1-diagnostic-dependances.txt`](sorties/etape1-diagnostic-dependances.txt)) :

```bash
# poste
pip list | grep -iE '^(fastapi|starlette|opentelemetry)'
grep '^Requires-Dist: opentelemetry-api' .venv/lib/python3.13/site-packages/fastapi-0.165.1.dist-info/METADATA
```

```
opentelemetry-api 1.46.0
Requires-Dist: opentelemetry-api>=1.44.0
```

FastAPI dépend d'`opentelemetry-api` en version « 1.44.0 ou plus ». `pip` a donc pris la
plus récente, la 1.46.0, dans laquelle une fonction appelée par FastAPI a changé de
signature. Le fichier `requirements.txt` ne figeait que les dépendances **directes**
(`fastapi`, `uvicorn`) : les dépendances **indirectes** restaient libres.

Correction : revenir à la version précédente et vérifier.

```bash
# poste
pip install --quiet opentelemetry-api==1.45.3
pytest -q          # 6 passed, 1 warning
```

**2. Un avertissement de dépréciation dans les tests** (même sortie).

```
StarletteDeprecationWarning: Using `httpx` with `starlette.testclient` is deprecated;
install `httpx2` instead.
```

`TestClient` s'appuyait sur `httpx` ; la bibliothèque recommande maintenant son successeur
`httpx2`. Correction :

```bash
# poste
pip uninstall --quiet --yes httpx httpcore certifi   # httpx et ce qu'il avait installé avec lui
pip install --quiet httpx2==2.18.0
pytest -q          # 6 passed, sans avertissement
```

**La leçon des erreurs 1 et 2 : tout figer.** Une fois l'environnement réparé, `pip freeze`
donne la liste exacte de ce qui est installé, versions comprises. C'est cette liste qu'on
recopie dans les deux fichiers. Pour savoir ce qui va dans `requirements.txt` (ce que l'API
utilise) et ce qui va dans `requirements-dev.txt` (le reste), on installe l'API seule dans
un environnement jetable ([`sorties/etape1-gel-dependances.txt`](sorties/etape1-gel-dependances.txt)) :

```bash
# poste
pip freeze                          # tout : API + outils
python3 -m venv /tmp/api-seule
/tmp/api-seule/bin/pip install --quiet fastapi==0.165.1 uvicorn==0.55.0 opentelemetry-api==1.45.3
/tmp/api-seule/bin/pip freeze       # seulement ce que l'API utilise -> requirements.txt
rm -rf /tmp/api-seule
```

Ce qui est dans la première liste et pas dans la seconde va dans `requirements-dev.txt`.
On vérifie ensuite que les fichiers suffisent, en repartant de zéro :

```bash
# poste
rm -rf .venv
python3 -m venv .venv && . .venv/bin/activate
pip install --quiet -r requirements-dev.txt
ruff check . && pytest -v
```

Une CI n'est reproductible que si les versions sont figées, dépendances indirectes
comprises. Sinon un build peut casser du jour au lendemain sans qu'une seule ligne du
dépôt ait changé.

**3. Deux avertissements pendant le build**
([`sorties/etape1-build-avertissements.txt`](sorties/etape1-build-avertissements.txt) :
sortie obtenue en reconstruisant avec le `Dockerfile` d'origine, repris du premier commit).

```
WARNING: Running pip as the 'root' user can result in broken permissions ...
useradd warning: appuser's uid 10001 is greater than SYS_UID_MAX 999
```

Ils ne se voient qu'avec `--progress=plain` ; l'affichage par défaut replie la sortie des
instructions `RUN`.

- Le premier est sans objet dans une image (on y installe forcément en `root`) : ajout de
  `--root-user-action=ignore`.
- Le second vient de l'option `--system`, réservée aux numéros d'utilisateur inférieurs à
  1000 : option retirée, remplacée par `--shell /usr/sbin/nologin`.

**4. Le `.dockerignore` n'ignorait rien dans les sous-dossiers** (capture `06`,
[`sorties/06-dockerignore-avant.txt`](sorties/06-dockerignore-avant.txt)). Trouvé lors
d'une relecture du dépôt avant sa première publication.

Le fichier contenait `__pycache__`, `*.pyc`, `.env`, `.env.*`, écrits comme dans un
`.gitignore`. Or, dans un `.dockerignore`, un motif ne vaut **qu'à la racine** du dépôt.
Démonstration avec un faux fichier de secrets :

```bash
# poste
docker run --rm tp-cicd:local ls -a app     # __pycache__ est dans l'image
echo "MOT_DE_PASSE=exemple" > app/.env
docker build --quiet -t tp-cicd:essai .
docker run --rm tp-cicd:essai ls -a app     # .env est dans l'image !
```

Le seul dossier copié dans l'image est `app/`, c'est-à-dire précisément celui que ces motifs
ne couvraient pas. Correction : le préfixe `**/`, qui veut dire « dans n'importe quel
dossier » (`**/.env`, `**/.env.*`, `**/__pycache__`, `**/*.pyc`, `**/*.pem`, `**/*.key`,
`**/id_*`). Vérification avec le même fichier
([`sorties/etape1-dockerignore-apres.txt`](sorties/etape1-dockerignore-apres.txt)) :

```bash
# poste
docker build --quiet -t tp-cicd:essai .
docker run --rm tp-cicd:essai ls -a app     # plus que __init__.py et main.py
rm app/.env
docker image rm tp-cicd:essai
```

À retenir : `.dockerignore` et `.gitignore` se ressemblent mais ne se lisent pas de la même
façon, et on vérifie le contenu d'une image en la regardant (`ls`), pas en relisant le
fichier d'exclusion.

**5. Trois défauts relevés par la même relecture**, corrigés dans le même commit :

- Le test de `/version` comparait la route à la constante qu'elle renvoyait : il ne pouvait
  pas échouer. La route lit maintenant la variable d'environnement à chaque appel, et le
  test fixe lui-même la valeur attendue.
- L'image de base n'était pas figée (`python:3.13-slim`), en contradiction avec la leçon
  « tout figer » : ajout du condensat.
- `useradd` était placé après la copie du code, donc refait à chaque modification, à
  rebours de la règle du cache : remonté avant les dépendances.

### Commits

L'étape a donné lieu à plusieurs commits, pour que l'image soit toujours construite depuis
un état commité du dépôt (`git log --oneline` les liste) :

| Commit | Message |
|---|---|
| `cc32f69` | Étape 1 (correctif) : toutes les dépendances figées |
| `d06b482` | Étape 1 (correctif) : Dockerfile sans avertissements au build |
| `26b21b2` | Étape 1 : lint, tests, build et exécution en local |
| `d1745bf` | Étape 1 (correctif) : corrections issues de la relecture |
| le suivant | Étape 1 : journal revu après relecture |

Les captures `04` et `05` ont été refaites après le commit `d1745bf` : c'est son SHA que
renvoie `/version`.
