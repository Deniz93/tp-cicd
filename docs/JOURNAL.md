# Journal de bord — TP CI/CD

Ce journal note, étape par étape, ce qui a été fait, avec les commandes exactes, les sorties
utiles, la façon de vérifier, et les erreurs rencontrées avec leur correction.

## Conventions

- **Anonymisation.** Le serveur est un vrai serveur. Tout ce qui permet de l'identifier est
  remplacé par un repère entre chevrons, dans le texte comme sur les captures :
  `<IP_VPS>`, `<port-ssh>`, `<nom-hote>`, `<domaine>`, `<utilisateur>` (compte
  d'administration du serveur), `<identifiant-github>`, `<empreinte>`, `<cle-publique>`,
  `<poste-local>`. C'est la seule retouche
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

---

## Étape 2 — La CI : tests, lint, cache

**But.** À chaque push, GitHub refait tout seul ce qu'on a fait à la main à l'étape 1 :
installer, vérifier le style, tester. Si quelque chose casse, on le sait dans la minute, et
la suite du pipeline (construire, déployer) ne se fera pas.

### 2.0 Publier le dépôt

```bash
# poste (Windows)
git push -u origin main     # premier envoi ; ensuite un simple "git push" suffit
```

### 2.1 Premier workflow : les tests seuls

Un *workflow* est un fichier YAML rangé dans `.github/workflows/`. Première version de
`.github/workflows/pipeline.yml` :

```yaml
name: pipeline

# Le workflow se lance à chaque push, sur n'importe quelle branche.
on:
  push:

# Par défaut, le jeton du workflow n'a aucun droit : chaque job demande ce qu'il lui faut.
permissions: {}

jobs:
  tests:
    runs-on: ubuntu-24.04
    permissions:
      contents: read # lire le dépôt, rien de plus
    steps:
      - name: Récupérer le code
        uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false # ne pas laisser le jeton dans le dossier de travail

      - name: Installer Python
        uses: actions/setup-python@6d4fd22b20465ccc0f7354476588e8df7c9ca0e0 # v7.1.0
        with:
          python-version: "3.13"

      - name: Installer les dépendances
        run: pip install -r requirements-dev.txt

      - name: Lancer les tests
        run: pytest -v
```

Ligne par ligne :

| Ligne | Explication |
|---|---|
| `name: pipeline` | Nom affiché dans l'onglet *Actions*. |
| `on:` / `push:` | Le déclencheur. Sans filtre : chaque push, sur toutes les branches. |
| `permissions: {}` | À chaque exécution, GitHub fournit au workflow un jeton temporaire (`GITHUB_TOKEN`). Cette ligne lui retire **tous** ses droits par défaut ; chaque job redemande ensuite le strict nécessaire. |
| `jobs:` / `tests:` | Un *job* est une suite d'étapes exécutées sur une machine neuve, détruite à la fin. Ici un seul job, nommé `tests`. |
| `runs-on: ubuntu-24.04` | La machine fournie par GitHub. On nomme une version précise plutôt que `ubuntu-latest`, qui change sans prévenir. |
| `permissions:` / `contents: read` | Ce job a le droit de lire le dépôt, et rien d'autre. |
| `steps:` | Les étapes, exécutées dans l'ordre ; la première qui échoue arrête le job. |
| `uses: actions/checkout@3d3c... # v7.0.1` | Une *action* est un programme réutilisable publié sur GitHub. Celle-ci copie le dépôt sur la machine. Elle est **épinglée par SHA** (voir plus bas) ; le commentaire rappelle la version. |
| `persist-credentials: false` | Par défaut, `checkout` laisse le jeton dans la configuration git du dossier. On le refuse : aucune étape n'a besoin de repousser du code. |
| `uses: actions/setup-python@6d4f... # v7.1.0` | Installe Python. |
| `python-version: "3.13"` | Entre guillemets : sans eux, YAML lirait un nombre (`3.10` deviendrait `3.1`). |
| `run: pip install -r requirements-dev.txt` | `run` exécute une commande shell : la même qu'à l'étape 1. |
| `run: pytest -v` | Les tests. Un code de sortie différent de 0 fait échouer l'étape, donc le job. |

**Pourquoi épingler une action par son SHA ?** `actions/checkout@v7` désigne une étiquette,
et une étiquette peut être déplacée vers un autre code, y compris malveillant, par
quiconque prend le contrôle du dépôt de l'action. Un SHA de commit, lui, désigne un contenu
qui ne peut pas changer. Pour l'obtenir, puis vérifier que c'est bien un commit
([`sorties/etape2-epinglage.txt`](sorties/etape2-epinglage.txt)) :

```bash
# poste (Windows)
git ls-remote --tags https://github.com/actions/checkout 'v7.0.1*'
gh api repos/actions/checkout/git/commits/3d3c42e5aac5ba805825da76410c181273ba90b1 --jq .sha
```

```
3d3c42e5aac5ba805825da76410c181273ba90b1	refs/tags/v7.0.1
3d3c42e5aac5ba805825da76410c181273ba90b1
```

Si `git ls-remote` affiche aussi une ligne finissant par `^{}`, c'est **celle-là** qu'il faut
prendre : l'autre est le SHA de l'étiquette elle-même, pas celui du commit.

Envoi et suivi :

```bash
# poste (Windows)
git add -A
git commit -m "Étape 2 (1/5) : CI, les tests seuls"
git push
gh run watch           # suit l'exécution en cours jusqu'à la fin
gh run list --limit 5  # les dernières exécutions
```

Résultat : exécution réussie en 28 secondes.

### 2.2 Ajout du lint

Une étape de plus, **avant** les tests (elle est plus rapide : autant échouer tôt) :

```yaml
      - name: Vérifier le style (lint)
        run: ruff check .
```

### 2.3 Ajout du cache

Deux lignes dans l'étape `Installer Python` :

```yaml
        with:
          python-version: "3.13"
          cache: pip # garde les paquets téléchargés d'une exécution à l'autre
          cache-dependency-path: requirements*.txt # le cache est refait si l'un de ces fichiers change
```

La machine étant neuve à chaque fois, `pip` retélécharge tout. Avec `cache: pip`, les
paquets téléchargés sont mis de côté à la fin d'une exécution et restaurés au début de la
suivante, tant que les fichiers `requirements*.txt` n'ont pas changé. On le voit dans les
logs ([`sorties/etape2-ci-corrige.txt`](sorties/etape2-ci-corrige.txt)) :

```
# première exécution avec le cache activé
pip cache is not found
Cache saved with the key: setup-python-Linux-x64-24.04-Ubuntu-python-3.13.18-pip-93db...
# exécution suivante
Cache hit for: setup-python-Linux-x64-24.04-Ubuntu-python-3.13.18-pip-93db...
Cache restored successfully
```

Durée mesurée de l'étape `Installer les dépendances` sur quatre exécutions : 11 s sans
cache, puis 5 s, 5 s et 4 s. Sur une application aussi petite le gain se compte en secondes, et la
deuxième mesure (5 s alors que le cache n'existait pas encore) montre qu'il se confond avec
les variations d'une exécution à l'autre. Le mécanisme prend tout son sens avec des
dépendances lourdes.

### 2.4 Un échec volontaire : la CI bloque

On introduit exprès un bug dans le calcul du TTC (oubli de la division par 100) :

```diff
-    return {"ht": ht, "taux": taux, "ttc": round(ht * (1 + taux / 100), 2)}
+    return {"ht": ht, "taux": taux, "ttc": round(ht * (1 + taux), 2)}
```

```bash
# poste (Windows)
git commit -am "Étape 2 (4/5) : bug volontaire dans le calcul du TTC"
git push
gh run watch --exit-status ; echo "code de sortie : $?"     # 1 : l'exécution a échoué
gh run view <numéro> --log-failed                           # seulement les logs de l'étape en échec
```

L'exécution passe au rouge (captures `07`, `08`, `09`,
[`sorties/etape2-ci-echec.txt`](sorties/etape2-ci-echec.txt)) :

```
✓ Vérifier le style (lint)
X Lancer les tests
...
E       assert 2100.0 == 120.0
FAILED tests/test_main.py::test_ttc_taux_normal - assert 2100.0 == 120.0
FAILED tests/test_main.py::test_ttc_taux_reduit - assert 650.0 == 105.5
========================= 2 failed, 4 passed in 0.32s ==========================
```

Le lint n'a rien vu (le code est bien écrit, il est seulement faux) : ce sont les tests qui
attrapent l'erreur. 100 € hors taxes à 20 % donnaient 2100 € TTC.

### 2.5 La correction, sans réécrire l'historique

```bash
# poste (Windows)
git revert --no-edit HEAD     # crée un NOUVEAU commit qui annule le précédent
git push
```

`git revert` ne supprime rien : le commit fautif reste dans l'historique, suivi de celui qui
le défait. C'est la bonne façon d'annuler un commit déjà poussé (au contraire de
`git reset` suivi d'un `git push --force`, qui réécrit l'historique des autres).
L'exécution suivante repasse au vert (capture `07`).

### Vérifier

| Vérification | Attendu |
|---|---|
| `gh run list --limit 5` | cinq exécutions : trois réussies, une en échec, une réussie |
| Onglet *Actions* du dépôt | la même chose, avec une croix rouge sur le commit du bug |
| Logs de l'exécution en échec | `assert 2100.0 == 120.0` |
| Logs de la dernière exécution | `Cache restored successfully`, puis `6 passed` |

### Erreurs rencontrées

Aucune erreur imprévue à cette étape : les cinq exécutions ont donné le résultat attendu
(l'échec de la quatrième est volontaire).

### Commits

| Commit | Message |
|---|---|
| `ab5cae9` | Étape 2 (1/5) : CI, les tests seuls |
| `66aead9` | Étape 2 (2/5) : CI, ajout du lint |
| `c5d0553` | Étape 2 (3/5) : CI, cache des dépendances |
| `2cdc9f4` | Étape 2 (4/5) : bug volontaire dans le calcul du TTC |
| `68a87e2` | Étape 2 (5/5) : correction du bug (git revert) |
| le suivant | Étape 2 : journal et captures |

---

## Étape 3 — Construire l'image dans le pipeline et la publier sur GHCR

**But.** Après les tests, le pipeline construit l'image, vérifie ce qu'elle contient, puis la
publie sur GHCR (le registre d'images de GitHub), étiquetée avec le SHA du commit. Une
image par commit : on saura toujours exactement quel code tourne, et on pourra revenir à
n'importe quelle version précédente.

### 3.1 Le job `image`

Ajouté à la suite du job `tests` dans `.github/workflows/pipeline.yml` :

```yaml
  image:
    needs: tests # ne démarre que si le job "tests" a réussi
    if: github.ref == 'refs/heads/main' # seulement sur la branche principale
    runs-on: ubuntu-24.04
    permissions:
      contents: read # lire le dépôt
      packages: write # publier l'image sur GHCR
    steps:
      - name: Récupérer le code
        uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false

      - name: Calculer le nom de l'image
        # ghcr.io/<propriétaire>/<dépôt>, en minuscules (GHCR refuse les majuscules)
        run: echo "IMAGE=ghcr.io/${GITHUB_REPOSITORY,,}" >> "$GITHUB_ENV"

      - name: Préparer Buildx
        uses: docker/setup-buildx-action@f87e5991a6d7451dcb8d9637bfbc97413f497069 # v4.4.1

      - name: Construire l'image
        uses: docker/build-push-action@c3c9e263c25d99ce0380d002d59b67737d91b0dc # v7.4.0
        with:
          context: .
          load: true # l'image reste sur la machine : on la contrôle avant de la publier
          tags: ${{ env.IMAGE }}:${{ github.sha }}
          build-args: GIT_SHA=${{ github.sha }}
          labels: |
            org.opencontainers.image.source=${{ github.server_url }}/${{ github.repository }}
            org.opencontainers.image.revision=${{ github.sha }}
          cache-from: type=gha
          cache-to: type=gha,mode=max

      - name: Contrôler le contenu de l'image
        run: |
          echo "--- fichiers de l'application"
          docker run --rm --user 0 --entrypoint find "$IMAGE:$GITHUB_SHA" /app -type f
          echo "--- variables d'environnement"
          docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$IMAGE:$GITHUB_SHA"
          echo "--- fichiers sensibles (hors bibliothèques et certificats publics du système)"
          trouves="$(docker run --rm --user 0 --entrypoint find "$IMAGE:$GITHUB_SHA" / -xdev \
            \( -name '.env*' -o -name '*.pem' -o -name '*.key' -o -name 'id_*' \) \
            -not -path '/usr/*' -not -path '/etc/ssl/*')"
          if [ -n "$trouves" ]; then echo "$trouves"; exit 1; fi
          echo "aucun"

      - name: Se connecter à GHCR
        uses: docker/login-action@8aa5831fb8d48d8f76594c7ddde61ae58019f550 # v4.8.0
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}

      - name: Publier l'image
        run: docker push "$IMAGE:$GITHUB_SHA"
```

Ligne par ligne (ce qui est nouveau par rapport au job `tests`) :

| Ligne | Explication |
|---|---|
| `needs: tests` | Enchaînement : ce job attend la réussite de `tests`. Si les tests échouent, aucune image n'est construite. |
| `if: github.ref == 'refs/heads/main'` | Le job ne tourne que pour la branche `main`. Sur une autre branche, seuls les tests sont lancés. |
| `packages: write` | Le seul droit supplémentaire : écrire dans le registre de paquets. |
| `echo "IMAGE=ghcr.io/${GITHUB_REPOSITORY,,}" >> "$GITHUB_ENV"` | `GITHUB_REPOSITORY` vaut `<propriétaire>/<dépôt>` ; `,,` le met en minuscules (obligatoire pour GHCR). Écrire dans le fichier `$GITHUB_ENV` crée une variable disponible dans les étapes suivantes. Le nom n'est écrit en dur nulle part : le workflow marche tel quel dans une copie du dépôt. |
| `docker/setup-buildx-action` | Active Buildx, le constructeur d'images moderne de Docker, nécessaire au cache ci-dessous. |
| `docker/build-push-action` | Lance le build. `context: .` : le dossier du dépôt. |
| `load: true` | L'image construite est chargée dans le Docker de la machine, **sans être publiée**. C'est ce qui permet de la contrôler d'abord. |
| `tags: ${{ env.IMAGE }}:${{ github.sha }}` | L'étiquette de l'image est le SHA complet du commit. Pas de `latest` : une étiquette qui bouge ne dit pas quel code elle contient. |
| `build-args: GIT_SHA=${{ github.sha }}` | La même valeur passée au `Dockerfile` : c'est ce que renverra `/version`. |
| `labels:` | Deux étiquettes standard : le dépôt d'origine (GitHub s'en sert pour rattacher le paquet au dépôt) et le commit. |
| `cache-from: type=gha` / `cache-to: type=gha,mode=max` | Les couches de l'image sont gardées dans le cache de GitHub Actions d'une exécution à l'autre, comme le cache local de l'étape 1. |
| `Contrôler le contenu de l'image` | Trois contrôles : la liste des fichiers de `/app`, les variables d'environnement de l'image, et la recherche de fichiers sensibles (`.env*`, `*.pem`, `*.key`, `id_*`) dans toute l'image. S'il y en a un, `exit 1` : le job échoue et **rien n'est publié**. `/usr` et `/etc/ssl` sont exclus de la recherche : ils contiennent les certificats **publics** du système (148 fichiers `.pem`). |
| `docker/login-action` | Connexion à `ghcr.io` avec le jeton temporaire de l'exécution. Aucun mot de passe à créer ni à stocker. |
| `docker push "$IMAGE:$GITHUB_SHA"` | La publication, en dernier. |

L'ordre des étapes est le point important : **construire, contrôler, puis seulement publier**.

### 3.2 Résultat

```bash
# poste (Windows)
git add -A
git commit -m "Étape 3 (1/2) : build de l'image, contrôle, publication sur GHCR"
git push
gh run watch
gh run view <numéro>
gh api user/packages/container/tp-cicd --jq '"paquet=\(.name) visibilite=\(.visibility)"'
```

Sortie : [`sorties/etape3-image-ci.txt`](sorties/etape3-image-ci.txt) (captures `10`, `11`, `12`).

```
✓ tests in 21s
✓ image in 1m16s

--- fichiers de l'application
/app/app/__init__.py
/app/app/main.py
/app/requirements.txt
...
--- fichiers sensibles (hors bibliothèques et certificats publics du système)
aucun

40791350154150cc44f574c9193d3038774f823d: digest: sha256:b29737c8... size: 2198
paquet=tp-cicd visibilite=public
```

**À savoir : le paquet est public dès sa création.** Il a été créé par le workflow d'un
dépôt public, et il en a pris la visibilité, sans aucune action de notre part. Tout ce qui
est dans l'image est donc lisible par tout le monde dès le premier `docker push`. C'est
pour cela que le contrôle est placé **avant** la publication, dans le même job, et non
après coup.

L'action `build-push-action` ajoute d'elle-même à l'exécution un résumé du build et une
archive `.dockerbuild` (rubrique *Artifacts*).

### 3.3 Vérifier l'image publiée

Depuis le poste, sans s'être connecté à GHCR : si le téléchargement réussit, c'est que
l'image est bien publique.

```bash
# poste
docker pull ghcr.io/<identifiant-github>/tp-cicd:40791350154150cc44f574c9193d3038774f823d
docker run --rm --user 0 --entrypoint find ghcr.io/<identifiant-github>/tp-cicd:4079... /app
docker history --no-trunc --format '{{.CreatedBy}}' ghcr.io/<identifiant-github>/tp-cicd:4079... | grep -iE 'ARG|ENV|COPY|useradd|pip install'
docker inspect --format '{{json .Config.Labels}}' ghcr.io/<identifiant-github>/tp-cicd:4079...
docker run --rm ghcr.io/<identifiant-github>/tp-cicd:4079... id
```

Sortie : [`sorties/etape3-verification-image-publiee.txt`](sorties/etape3-verification-image-publiee.txt).

- `find /app` : trois fichiers, ceux attendus.
- `docker history` montre chaque instruction qui a construit l'image, **valeurs des `ARG`
  comprises**. Ici le seul argument est `GIT_SHA`. C'est la raison pour laquelle on ne passe
  jamais un secret par `--build-arg` : il resterait lisible dans l'historique de l'image.
- `id` : `uid=10001(appuser)`.

### Vérifier

| Vérification | Attendu |
|---|---|
| `gh run view <numéro>` | deux jobs réussis, `tests` puis `image` |
| Logs de l'étape `Contrôler le contenu de l'image` | trois fichiers dans `/app`, « aucun » fichier sensible |
| Page du paquet sur GitHub | une version, étiquetée du SHA du commit |
| `docker pull` sans connexion | réussit (paquet public) |

### Erreurs rencontrées

Aucune erreur d'exécution : le job a réussi au premier essai. Une **idée fausse** en
revanche : on s'attendait à un paquet privé par défaut, à rendre public à la main après
vérification. Il est né public. Sans le contrôle placé avant le `docker push`, une image
contenant un fichier de secrets aurait été exposée immédiatement.

### Commits

| Commit | Message |
|---|---|
| `4079135` | Étape 3 (1/2) : build de l'image, contrôle, publication sur GHCR |
| le suivant | Étape 3 (2/2) : journal et captures |

---

## Étape 4 — Déployer à la main sur le serveur

**But.** Faire une première fois, soi-même, ce que le pipeline fera ensuite : poser un
fichier Compose sur le serveur, récupérer l'image publiée à l'étape 3, la démarrer, vérifier
qu'elle répond.

### 4.1 Préparer le serveur (une seule fois, en root)

Tout ce qui crée des comptes et des dossiers système tient dans ce bloc, exécuté une fois
par l'administrateur du serveur ; la suite n'a besoin de `sudo` que pour lancer `docker`. Il crée le dossier du TP **et** l'utilisateur de déploiement,
dont le groupe sert aux droits du dossier (sa clé SSH ne servira qu'à l'étape 5).

D'abord, sur le poste, une paire de clés **dédiée** au déploiement, générée hors du dépôt :

```bash
# poste
ssh-keygen -t ed25519 -N "" -C "tp-cicd-deploy" -f ~/.ssh/tp_cicd_deploy
cat ~/.ssh/tp_cicd_deploy.pub
```

`cat` affiche une ligne de trois mots : `ssh-ed25519 AAAA... tp-cicd-deploy`. Dans le bloc
suivant, `<cle-publique>` désigne **le mot du milieu seulement** (`AAAA...`) : les deux
autres y sont déjà. Coller la ligne entière donnerait une ligne invalide, que le serveur
ignorerait sans rien dire.

Puis, sur le serveur :

```bash
# serveur, avec un compte qui a sudo
sudo useradd --create-home --shell /bin/bash deploy
sudo usermod -aG docker deploy
sudo install -d -o <utilisateur> -g deploy -m 2750 /opt/tp-cicd
sudo install -d -o deploy -g deploy -m 0700 /home/deploy/.ssh
echo 'restrict,command="/opt/tp-cicd/deploy.sh" ssh-ed25519 <cle-publique> tp-cicd-deploy' | sudo tee /home/deploy/.ssh/authorized_keys > /dev/null
sudo chown deploy:deploy /home/deploy/.ssh/authorized_keys
sudo chmod 600 /home/deploy/.ssh/authorized_keys
id deploy; sudo passwd -S deploy
```

| Ligne | Explication |
|---|---|
| `useradd --create-home --shell /bin/bash deploy` | Un compte dédié au déploiement. Créé ainsi, il n'a **pas de mot de passe** (`passwd -S` affiche `L`, verrouillé) : on ne peut s'y connecter que par clé. |
| `usermod -aG docker deploy` | Le groupe `docker` permet de lancer Docker sans `sudo`. Voir l'encadré ci-dessous. |
| `install -d -o <utilisateur> -g deploy -m 2750 /opt/tp-cicd` | Le dossier du TP : il appartient au compte d'administration (qui y écrit), le groupe `deploy` peut seulement lire et entrer, les autres n'ont aucun accès. Le `2` (bit *setgid*) fait hériter le groupe `deploy` aux fichiers créés dedans. |
| `authorized_keys` | La clé publique autorisée à se connecter en tant que `deploy`, avec deux restrictions placées devant elle (étape 5). |

> **Le groupe `docker` équivaut à `root`.** Qui peut lancer Docker peut monter n'importe
> quel dossier du serveur dans un conteneur (`docker run -v /:/hote ...`) et donc tout lire
> et tout modifier. Le compte `deploy` a donc, en théorie, les pleins pouvoirs sur le
> serveur. Ce qui limite ce risque :
>
> 1. Le compte n'a pas de mot de passe : la seule porte d'entrée est sa clé SSH.
> 2. Cette clé est bridée dans `authorized_keys`. `command="/opt/tp-cicd/deploy.sh"` est une
>    **commande forcée** : quoi que demande celui qui se connecte, c'est ce script qui
>    s'exécute, et rien d'autre. `restrict` interdit en plus le terminal interactif, la
>    redirection de port, l'agent SSH et X11.
> 3. Le script appartient au compte d'administration ; `deploy` peut l'exécuter, pas le
>    modifier.
> 4. Le script n'accepte qu'une chose en entrée : un SHA de commit.
>
> Si la clé privée fuit, celui qui la détient peut donc faire une seule chose : redéployer
> une version déjà publiée de l'application. Une variante plus stricte existe (ne pas
> mettre `deploy` dans le groupe `docker`, et l'autoriser par `sudoers` à lancer ce seul
> script) ; elle est plus sûre mais plus longue à mettre en place.

### 4.2 Choisir un sous-réseau qui ne gêne personne

Compose crée un réseau Docker pour l'application. Sur un serveur qui héberge déjà autre
chose, on choisit sa plage d'adresses au lieu de laisser Docker décider, et on vérifie
qu'elle ne chevauche rien : ni les réseaux Docker existants, ni les adresses des interfaces
du serveur, ni les plages réservées par d'autres services (ici `10.42.0.0/16` et
`10.43.0.0/16`).

```bash
# serveur
RESEAUX="10.42.0.0/16 10.43.0.0/16 $(sudo docker network inspect $(sudo docker network ls -q) --format '{{range .IPAM.Config}}{{.Subnet}} {{end}}' | xargs) $(ip -4 -o addr show | awk '{print $4}' | xargs)"
echo "$RESEAUX" | wc -w
python3 -c "import ipaddress as ip, sys; n = ip.ip_network('172.28.0.0/24'); print([r for r in sys.argv[1:] if n.overlaps(ip.ip_network(r, strict=False))] or 'aucun chevauchement')" $RESEAUX
```

Sortie ([`sorties/etape4-sous-reseau.txt`](sorties/etape4-sous-reseau.txt)) : 23 plages
comparées, `aucun chevauchement`. On retient `172.28.0.0/24`.

### 4.3 Le fichier `deploy/compose.yml`

```yaml
services:
  api:
    image: ${IMAGE}:${TAG}
    container_name: tp-cicd-api
    restart: unless-stopped
    ports:
      - "127.0.0.1:8000:8000" # joignable uniquement depuis le serveur lui-même
    read_only: true # le conteneur ne peut rien écrire sur son système de fichiers
    cap_drop:
      - ALL # aucune capacité noyau
    security_opt:
      - no-new-privileges:true # pas d'élévation de privilèges possible

networks:
  default:
    name: tp-cicd
    ipam:
      config:
        - subnet: 172.28.0.0/24 # choisi pour ne chevaucher aucun réseau déjà présent sur le serveur
```

| Ligne | Explication |
|---|---|
| `services:` / `api:` | Un seul service, nommé `api`. |
| `image: ${IMAGE}:${TAG}` | L'image à lancer. Les deux variables viennent du fichier `.env` posé dans le même dossier, que Compose lit tout seul : le nom de l'image, et le SHA du commit à faire tourner. Changer de version, c'est changer `TAG`. |
| `container_name: tp-cicd-api` | Un nom fixe, pour le retrouver (`docker logs tp-cicd-api`). |
| `restart: unless-stopped` | Docker relance le conteneur s'il plante ou si le serveur redémarre, sauf si on l'a arrêté exprès. |
| `ports: "127.0.0.1:8000:8000"` | Comme à l'étape 1 : publié sur `127.0.0.1` seulement. L'application n'est pas joignable depuis Internet. |
| `read_only: true` | Le système de fichiers du conteneur est en lecture seule : un attaquant qui entrerait dans l'application ne pourrait rien y déposer. |
| `cap_drop: ALL` | Retire au conteneur toutes les *capacités* du noyau (les morceaux de pouvoir de `root`) ; une API web n'en a besoin d'aucune. |
| `no-new-privileges:true` | Un processus du conteneur ne peut pas obtenir plus de droits qu'à son lancement. |
| `networks:` / `default:` | Le réseau créé pour ce fichier : un nom fixe et la plage choisie en 4.2. |

Le dépôt contient aussi `deploy/.env.example`, le modèle du fichier `.env` du serveur. Le
vrai `.env` n'est pas dans Git : il n'a rien de secret, mais il dépend de chaque serveur.

### 4.4 Copier, lancer

```bash
# poste
scp -P <port-ssh> deploy/compose.yml <utilisateur>@<IP_VPS>:/opt/tp-cicd/compose.yml
```

```bash
# serveur
cd /opt/tp-cicd
printf 'IMAGE=ghcr.io/<identifiant-github>/tp-cicd\nTAG=4101def3c6a806e917c43ca93facf7f54151cb52\n' > .env
chmod 640 compose.yml      # le groupe deploy peut le lire, pas le modifier
chmod 660 .env             # le groupe deploy pourra y changer la version (étape 5)
ls -la
cat .env
sudo docker compose pull --quiet     # récupérer l'image
sudo docker compose up --detach      # créer le réseau et démarrer le conteneur
sleep 3
sudo docker compose ps --format 'table {{.Name}}\t{{.Status}}\t{{.Ports}}'
curl -s http://127.0.0.1:8000/health; echo
curl -s http://127.0.0.1:8000/version; echo
```

Sortie : [`sorties/13-cd-manuel.txt`](sorties/13-cd-manuel.txt) (capture `13`).

```
NAME          STATUS         PORTS
tp-cicd-api   Up 3 seconds   127.0.0.1:8000->8000/tcp
{"status":"ok"}
{"sha":"4101def3c6a806e917c43ca93facf7f54151cb52"}
```

Le SHA mis dans `.env` est celui du dernier commit de `main`, dont l'image venait d'être
publiée par le pipeline. `sudo` est nécessaire ici parce que le compte d'administration
n'est pas dans le groupe `docker`.

### 4.5 Vérifier

```bash
# serveur
sudo docker network inspect tp-cicd --format '{{range .IPAM.Config}}{{.Subnet}}{{end}}'
ss -tln | grep ':8000 '
sudo docker inspect tp-cicd-api --format 'lecture seule={{.HostConfig.ReadonlyRootfs}} capacités retirées={{.HostConfig.CapDrop}} sécurité={{.HostConfig.SecurityOpt}} utilisateur={{.Config.User}} redémarrage={{.HostConfig.RestartPolicy.Name}}'
```

```
172.28.0.0/24
LISTEN 0      4096      127.0.0.1:8000       0.0.0.0:*
lecture seule=true capacités retirées=[ALL] sécurité=[no-new-privileges:true] utilisateur=10001 redémarrage=unless-stopped
```

Depuis le poste : l'application ne doit **pas** répondre par l'adresse publique, et doit
répondre à travers un tunnel SSH, qui fait arriver le port 8000 du serveur sur le port 8000
du poste.

```bash
# poste
curl -s -m 5 -o /dev/null -w '%{http_code}\n' http://<IP_VPS>:8000/health; echo "code de sortie de curl : $?"
ssh -N -L 8000:127.0.0.1:8000 -p <port-ssh> <utilisateur>@<IP_VPS> &     # ouvrir le tunnel
sleep 4
curl -s http://127.0.0.1:8000/version; echo
kill $!                                                                  # fermer le tunnel
```

```
000
code de sortie de curl : 28
{"sha":"4101def3c6a806e917c43ca93facf7f54151cb52"}
```

Sorties : [`sorties/etape4-verifications.txt`](sorties/etape4-verifications.txt),
[`sorties/etape4-acces.txt`](sorties/etape4-acces.txt).

| Vérification | Attendu |
|---|---|
| Sous-réseau du réseau `tp-cicd` | `172.28.0.0/24` |
| `ss -tln \| grep ':8000 '` | écoute sur `127.0.0.1:8000`, pas sur `0.0.0.0` |
| `curl` par l'adresse publique | aucune réponse : code 28 (délai dépassé) si un pare-feu jette les paquets, comme ici ; code 7 (connexion refusée) sur un serveur sans pare-feu. Les deux sont bons. |
| `curl` à travers le tunnel SSH | le SHA déployé |
| Les autres services du serveur | toujours joignables comme avant : ports 80 et 443 testés depuis l'extérieur avant et après le déploiement (`timeout 6 bash -c "</dev/tcp/<IP_VPS>/80"`), ouverts les deux fois |

### Erreurs rencontrées

**1. `sudo` refuse de transmettre une variable à Docker**
([`sorties/etape4-sudo-variable.txt`](sorties/etape4-sudo-variable.txt)). La première idée
était de garder `IMAGE` dans `.env` et de donner la version sur la ligne de commande :

```
$ sudo TAG=essai docker compose config --images
sudo: sorry, you are not allowed to set the following environment variables: TAG
```

`sudo` n'accepte une variable sur sa ligne de commande que si la règle qui donne le droit
de lancer la commande l'autorise. Ici, le compte d'administration a le droit de lancer
`docker` et rien d'autre (règle restreinte, sans `SETENV`) : la variable est refusée. Avec
un `sudo` complet, comme celui du groupe `sudo` par défaut sous Ubuntu, la même commande
passerait. Plutôt que d'élargir les droits `sudo`, on a simplifié : `TAG` est écrit dans
`.env`, à côté de `IMAGE`. Ce fichier devient la référence unique de ce qui tourne sur le
serveur, et toutes les commandes Compose marchent sans rien préciser.

**2. Un dossier créé pour rien.** Le bloc root réellement lancé créait aussi un
sous-dossier `/opt/tp-cicd/state`, prévu pour y noter la version déployée. Avec `TAG` dans
`.env`, il ne servait plus : supprimé (`rmdir /opt/tp-cicd/state`), et retiré du bloc
ci-dessus.

### Commit

| Commit | Message |
|---|---|
| le suivant | Étape 4 : déploiement manuel avec Docker Compose |

---

## Étape 5 — Le déploiement automatique

**But.** Un push sur `main` enchaîne tout seul : tests, construction et publication de
l'image, puis déploiement sur le serveur par SSH, avec un health check final. Si
l'application ne répond pas avec la bonne version, le job échoue.

### 5.1 Le script de déploiement, côté serveur : `deploy/deploy.sh`

C'est la commande forcée de la clé de déploiement (étape 4.1) : le pipeline se connecte en
SSH et envoie seulement le SHA du commit ; le serveur exécute ce script, quoi qu'on lui
demande.

```bash
#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

SHA="${SSH_ORIGINAL_COMMAND:-}"
if [[ ! "$SHA" =~ ^[0-9a-f]{40}$ ]]; then
  echo "Refus : il faut un SHA de commit (40 caractères hexadécimaux)." >&2
  exit 2
fi

cd /opt/tp-cicd

exec 9< .env
if ! flock --wait 120 9; then
  echo "ÉCHEC : un autre déploiement est en cours depuis plus de 2 minutes." >&2
  exit 1
fi

IMAGE="$(grep '^IMAGE=' .env | cut -d= -f2- || true)"
ANCIEN="$(grep '^TAG=' .env | cut -d= -f2- || true)"
...
if ! TAG="$SHA" docker compose pull --quiet 2>&1 | logger --tag tp-cicd-deploy; then
  echo "ÉCHEC : image introuvable ou registre injoignable (...)" >&2
  exit 1
fi

printf 'IMAGE=%s\nTAG=%s\n' "$IMAGE" "$SHA" > .env
if ! docker compose up --detach 2>&1 | logger --tag tp-cicd-deploy; then ... fi

for essai in $(seq 1 15); do
  if curl --fail --silent --max-time 2 http://127.0.0.1:8000/health > /dev/null \
     && [ "$(curl --fail --silent --max-time 2 http://127.0.0.1:8000/version)" = "{\"sha\":\"$SHA\"}" ]; then
    echo "OK : /health répond et /version annonce $SHA (essai $essai)"
    exit 0
  fi
  sleep 2
done
echo "ÉCHEC : l'application ne répond pas avec le commit attendu (...)" >&2
exit 1
```

(Version complète, commentée : [`deploy/deploy.sh`](../deploy/deploy.sh).)

| Élément | Explication |
|---|---|
| `set -euo pipefail` | Le script s'arrête à la première commande qui échoue (`-e`), refuse une variable non définie (`-u`), et une suite de commandes reliées par `\|` échoue si l'une d'elles échoue (`pipefail`). |
| `export LC_ALL=C` | Le client SSH peut transmettre sa langue au serveur ; on impose des règles de caractères prévisibles pour le contrôle qui suit. |
| `SSH_ORIGINAL_COMMAND` | Avec une commande forcée, ce que le client a demandé n'est pas exécuté : SSH le range dans cette variable. |
| `[[ ! "$SHA" =~ ^[0-9a-f]{40}$ ]]` | On n'accepte que 40 caractères hexadécimaux, rien avant, rien après. Tout le reste (une commande, un point-virgule, un retour à la ligne) est refusé avec le code 2. |
| `exec 9< .env` puis `flock` | Un verrou : si deux déploiements arrivent en même temps, le second attend que le premier ait fini (2 minutes au plus). |
| `grep ... \|\| true` | Sans `\|\| true`, un `grep` qui ne trouve rien arrêterait le script sans message (à cause de `set -e`). Le cas « pas de ligne `IMAGE=` » est traité juste après, avec un message clair. |
| `TAG="$SHA" docker compose pull` | On télécharge l'image demandée **avant** de toucher à quoi que ce soit. Si elle n'existe pas, le script s'arrête et la version en place continue de tourner. `TAG="$SHA"` devant la commande prend le pas sur la valeur du fichier `.env`. |
| `2>&1 \| logger --tag tp-cicd-deploy` | Les messages de Docker partent dans le journal système du serveur, pas dans la sortie du script. Raison : la sortie du script s'affiche dans les logs du job GitHub, publics, et une erreur réseau de Docker peut contenir l'adresse du serveur. On les relit sur le serveur avec `sudo journalctl -t tp-cicd-deploy`. Grâce à `pipefail`, l'échec de Docker reste détecté. |
| `printf ... > .env` | On note la nouvelle version, puis `docker compose up` remplace le conteneur. |
| La boucle `for essai` | Le **health check** : jusqu'à 15 essais espacés de 2 secondes. Il faut que `/health` réponde **et** que `/version` annonce exactement le SHA demandé ; une réponse de l'ancienne version ne compte pas. |
| `exit 0` / `exit 1` | Le code de sortie du script est renvoyé par SSH au runner GitHub : `1` fait échouer le job. |

Le script est installé sur le serveur, lisible et exécutable par le groupe `deploy`, mais
modifiable seulement par le compte d'administration :

```bash
# poste
scp -P <port-ssh> deploy/deploy.sh <utilisateur>@<IP_VPS>:/opt/tp-cicd/deploy.sh
# serveur
chmod 750 /opt/tp-cicd/deploy.sh
```

### 5.2 Tester la clé bridée avant de la confier au pipeline

Depuis le poste, avec la clé de déploiement (capture `14`,
[`sorties/14-cle-bridee.txt`](sorties/14-cle-bridee.txt)) :

```bash
# poste
ssh -n -i ~/.ssh/tp_cicd_deploy -o IdentitiesOnly=yes -p <port-ssh> deploy@<IP_VPS> <sha>; echo "code de sortie : $?"
ssh -n -i ~/.ssh/tp_cicd_deploy -o IdentitiesOnly=yes -p <port-ssh> deploy@<IP_VPS> 'id; cat /etc/passwd'; echo "code de sortie : $?"
ssh -n -i ~/.ssh/tp_cicd_deploy -o IdentitiesOnly=yes -p <port-ssh> deploy@<IP_VPS> '<sha>; id'; echo "code de sortie : $?"
timeout 12 ssh -n -i ~/.ssh/tp_cicd_deploy -o IdentitiesOnly=yes -N -L 18001:127.0.0.1:8000 -p <port-ssh> deploy@<IP_VPS> &
sleep 6; curl -s -m 4 http://127.0.0.1:18001/version; echo "code de sortie de curl : $?"; wait
```

| Test | Résultat |
|---|---|
| SHA valide | `OK : /health répond et /version annonce ...`, code 0 |
| Commande arbitraire (`id; cat /etc/passwd`) | `Refus : il faut un SHA de commit`, code 2 |
| Injection après un SHA valide (`<sha>; id`) | refusée, code 2 |
| Redirection de port | `channel 2: open failed: administratively prohibited` |

`-n` empêche `ssh` de lire le clavier (indispensable dans un script) ; `IdentitiesOnly=yes`
force l'usage de cette clé-là. Ces tests réussissent tous l'authentification : ils ne
comptent pas comme des échecs pour l'anti-force-brute du serveur.

### 5.3 Les secrets du dépôt

Le job a besoin de quatre informations qui ne doivent pas apparaître dans le dépôt public.
Elles vont dans **Settings → Secrets and variables → Actions** (capture `17`) :

| Secret | Contenu | Comment l'obtenir |
|---|---|---|
| `DEPLOY_SSH_KEY` | la clé **privée** de déploiement | `gh secret set DEPLOY_SSH_KEY < ~/.ssh/tp_cicd_deploy` |
| `DEPLOY_HOST` | l'adresse du serveur | `gh secret set DEPLOY_HOST`, puis la coller |
| `DEPLOY_PORT` | le port SSH du serveur | idem |
| `DEPLOY_KNOWN_HOSTS` | la clé publique **du serveur**, pour que le runner sache qu'il parle au bon serveur | voir ci-dessous |

```bash
# poste
ssh-keyscan -p <port-ssh> -t ed25519 <IP_VPS> | grep -v '^#' > /tmp/known_hosts_serveur
ssh-keygen -F '[<IP_VPS>]:<port-ssh>'     # la même clé que celle déjà connue du poste ?
gh secret set DEPLOY_KNOWN_HOSTS < /tmp/known_hosts_serveur
gh secret list                            # les noms seulement, jamais les valeurs
```

**Pourquoi comparer avec `ssh-keygen -F` ?** `ssh-keyscan` récupère la clé que le serveur
annonce, sans rien vérifier : si quelqu'un s'intercalait sur le réseau à ce moment-là, on
enregistrerait **sa** clé. On compare donc avec la clé que le poste connaît déjà depuis ses
premières connexions. Ici : identiques.

GitHub masque la valeur exacte de chaque secret dans les logs (elle apparaît sous la forme
`***`). Ce masquage ne vaut que pour la valeur exacte : c'est pourquoi le script, lui,
n'envoie jamais dans la sortie les messages bruts de Docker.

### 5.4 Le job `deploy`

Ajouté à la suite du job `image` :

```yaml
  deploy:
    needs: image # ne démarre que si l'image a été publiée
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-24.04
    timeout-minutes: 10 # un déploiement bloqué ne retient pas la file indéfiniment
    permissions: {} # ce job n'a besoin d'aucun droit sur le dépôt
    concurrency:
      group: deploiement # un seul déploiement à la fois (partagé avec retour-arriere.yml)
      cancel-in-progress: false
    steps:
      - name: Préparer la clé SSH de déploiement
        env:
          DEPLOY_SSH_KEY: ${{ secrets.DEPLOY_SSH_KEY }}
          DEPLOY_KNOWN_HOSTS: ${{ secrets.DEPLOY_KNOWN_HOSTS }}
        run: |
          install -d -m 700 ~/.ssh
          printf '%s\n' "$DEPLOY_SSH_KEY" | tr -d '\r' > ~/.ssh/deploy_key
          chmod 600 ~/.ssh/deploy_key
          printf '%s\n' "$DEPLOY_KNOWN_HOSTS" | tr -d '\r' > ~/.ssh/known_hosts

      - name: Déployer et vérifier
        env:
          DEPLOY_HOST: ${{ secrets.DEPLOY_HOST }}
          DEPLOY_PORT: ${{ secrets.DEPLOY_PORT }}
        run: |
          ssh -i ~/.ssh/deploy_key -p "$DEPLOY_PORT" \
            -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o BatchMode=yes \
            -o ConnectTimeout=20 -o ServerAliveInterval=15 \
            "deploy@$DEPLOY_HOST" "$GITHUB_SHA"
```

| Ligne | Explication |
|---|---|
| `needs: image` | Le déploiement n'a lieu que si les tests **et** la publication de l'image ont réussi. |
| `timeout-minutes: 10` | Un job bloqué est arrêté au bout de 10 minutes (sinon 6 heures par défaut). |
| `permissions: {}` | Ce job ne lit même pas le dépôt : il n'en a pas besoin, le serveur a déjà tout. |
| `concurrency: group: deploiement` | Jamais deux déploiements en même temps ; le second attend la fin du premier. |
| `env:` puis `"$DEPLOY_SSH_KEY"` | Les secrets passent par des variables d'environnement, jamais écrits directement `${{ ... }}` dans un `run:` : un contenu inattendu serait alors interprété comme du code. |
| `printf ... \| tr -d '\r'` | Écrit la clé dans un fichier, en retirant les fins de ligne Windows qu'un copier-coller a pu introduire (SSH refuserait la clé). |
| `chmod 600` | SSH refuse une clé privée lisible par d'autres. |
| `StrictHostKeyChecking=yes` | Refuser la connexion si le serveur ne présente pas exactement la clé de `known_hosts`. |
| `BatchMode=yes` | Ne jamais rien demander au clavier : échouer plutôt que d'attendre. |
| `ServerAliveInterval=15` | Détecte une connexion coupée en cours de route. |
| `"deploy@$DEPLOY_HOST" "$GITHUB_SHA"` | La seule chose envoyée : le SHA du commit. Le code de sortie de `deploy.sh` devient celui de `ssh`, donc celui de l'étape. |

En tête du fichier, une règle de plus :

```yaml
concurrency:
  group: pipeline-${{ github.ref }}
  cancel-in-progress: false
```

Les exécutions d'une même branche passent l'une après l'autre, dans l'ordre des pushs. Sans
elle, deux pushs rapprochés pourraient se déployer dans le désordre et laisser l'ancien
commit en production.

> **À propos du bloc facultatif.** Le fichier du dépôt contient, au début du job `deploy`
> (et de `retour-arriere.yml`), un bloc délimité par des commentaires `BLOC FACULTATIF`.
> Il est propre à l'infrastructure de l'auteur et ne s'exécute que si une variable du dépôt
> le demande. Pour vous, ces étapes sont sautées ; vous pouvez aussi supprimer le bloc.
>
> **Ce chemin, sans le bloc, n'a pas été exécuté tel quel** : le serveur de l'auteur n'est
> pas joignable en SSH depuis Internet. Il a été vérifié autrement :
> `actionlint` (analyseur de workflows GitHub, qui lance aussi `shellcheck` sur chaque
> `run:`) passe sans erreur sur les workflows complets **et** sur une copie dont le bloc a
> été retiré ; les étapes qui restent sont exactement celles qui ont tourné ici, sans
> modification ([`sorties/etape5-lint-workflows.txt`](sorties/etape5-lint-workflows.txt)).
>
> ```bash
> # poste
> docker run --rm -v "$PWD:/repo" -w /repo rhysd/actionlint:1.7.7 -color=false; echo "code : $?"
> docker run --rm -v "$PWD:/mnt" -w /mnt koalaman/shellcheck:v0.10.0 deploy/deploy.sh; echo "code : $?"
> ```

### 5.5 Le retour arrière : `.github/workflows/retour-arriere.yml`

Un second workflow, lancé à la main, qui redéploie une image déjà publiée. Il réutilise les
mêmes étapes que le job `deploy`, avec deux différences :

```yaml
on:
  workflow_dispatch:
    inputs:
      sha:
        description: "SHA complet du commit à remettre en service"
        required: true
        type: string
```

- `workflow_dispatch` : pas de déclencheur automatique ; un bouton **Run workflow** apparaît
  dans l'onglet *Actions*, ou `gh workflow run retour-arriere.yml -f sha=<sha>`.
- Une première étape vérifie que le texte saisi est bien un SHA de 40 caractères, avant
  toute connexion. Le serveur le vérifie de nouveau de son côté.

Il partage le groupe `deploiement` avec le pipeline : un retour arrière ne peut pas se
croiser avec un déploiement. Il sert à l'étape 6.

### 5.6 Résultat

```bash
# poste (Windows)
git add -A
git commit -m "Étape 5 (1/2) : déploiement automatique par SSH"
git push
gh run watch
```

Captures `15` et `16`. Du push à la fin du déploiement : **93 secondes**.

```
✓ tests in 25s
✓ image in 35s
✓ deploy in 14s

Déploiement de 18986c862126f249554ff9d598e2526469fc76de (version en place : 4101def3c6a806e917c43ca93facf7f54151cb52)
OK : /health répond et /version annonce 18986c862126f249554ff9d598e2526469fc76de (essai 2)
```

`essai 2` : au premier essai, le nouveau conteneur démarrait encore.

### Vérifier

| Vérification | Attendu |
|---|---|
| `gh run view <numéro>` | trois jobs réussis : `tests`, `image`, `deploy` |
| Sur le serveur : `curl -s 127.0.0.1:8000/version` | le SHA du dernier commit de `main` |
| Sur le serveur : `grep TAG= /opt/tp-cicd/.env` | le même SHA |
| Log public du job | aucune adresse, aucun port, aucun nom de serveur |

Le log public a été vérifié en entier (`gh run view <numéro> --log`) : zéro occurrence de
l'adresse, du port ou du nom du serveur.

### Erreurs rencontrées

**1. Relecture de sécurité avant installation.** Le script et le workflow ont été relus
avant d'être posés sur le serveur. Corrections apportées :

- les messages bruts de Docker partaient dans les logs publics (une coupure réseau pendant
  le téléchargement peut faire apparaître l'adresse du serveur) : redirigés vers le journal
  du serveur (`logger`) ;
- pas de verrou côté serveur : ajout de `flock` ;
- pas de limite de durée au job : ajout de `timeout-minutes` ;
- deux pushs rapprochés pouvaient se déployer dans le désordre : ajout du `concurrency` en
  tête de fichier ;
- une clé copiée depuis Windows (fins de ligne `\r`) aurait été refusée : ajout de
  `tr -d '\r'`.

**2. Un test qui ne se termine pas.** Le premier essai du test de redirection de port
(5.2) est resté bloqué : `ssh -N` maintient la connexion ouverte indéfiniment, et le refus
n'intervient qu'au moment où quelque chose passe par le tunnel. Corrigé avec `timeout 12`
et une requête `curl` à travers le tunnel. Au passage, le tunnel bloqué occupait encore le
port local 8001 au test suivant (`bind ... Address already in use`) : le processus a été
arrêté, et le test refait sur un autre port.

### Commits

| Commit | Message |
|---|---|
| `18986c8` | Étape 5 (1/2) : déploiement automatique par SSH |
| le suivant | Étape 5 (2/2) : journal et captures |

---

## Étape 6 — Les preuves : une modification en production, puis un retour arrière

**But.** Montrer de bout en bout qu'une modification poussée arrive en production toute
seule, mesurer combien de temps cela prend, puis revenir à la version précédente.

### 6.1 La modification

Un changement visible : le message de `/hello` passe de « Bonjour » à « Bienvenue ». Le test
de cette route est mis à jour dans le même commit (sinon la CI bloquerait, comme à
l'étape 2).

```diff
-    return {"message": f"Bonjour, {name} !"}
+    return {"message": f"Bienvenue, {name} !"}
```

```bash
# poste
ruff check . && pytest -q                     # avant de pousser : 6 passed
# poste (Windows)
git commit -am "Étape 6 : modification visible (message de /hello)"
```

### 6.2 Mesurer la durée totale

Le chronomètre tourne **sur le serveur** : il démarre juste avant le push et s'arrête dès
que `/version` annonce le SHA du nouveau commit. On mesure ainsi tout le trajet (GitHub,
tests, image, déploiement), tel que le voit l'utilisateur.

```bash
# serveur (dans un terminal), avec <nouveau-sha> = git rev-parse HEAD sur le poste
t0=$(date +%s); for i in $(seq 1 240); do
  case "$(curl -s -m 2 127.0.0.1:8000/version)" in *<nouveau-sha>*)
    echo "nouveau SHA en service après $(( $(date +%s) - t0 )) s"; break;; esac
  sleep 1
done
```

```bash
# poste (Windows), dans un autre terminal, quelques secondes après
git push
```

Sorties : [`sorties/etape6-chrono-modification.txt`](sorties/etape6-chrono-modification.txt)
(capture `18`).

```
debut 21:00:25
fin 21:01:44 : /version annonce le nouveau SHA apres 79 s
{"message":"Bienvenue, Ada !"}
```

**79 secondes**, dont environ 4 avant le push. Le détail, vu par GitHub : 83 secondes
d'exécution pour les trois jobs (`tests` 16 s, `image` 35 s, `deploy` 23 s), attente de la
machine comprise.

### 6.3 Le retour arrière

On remet en service l'image du commit précédent (`aa9033e`), déjà publiée sur
GHCR : pas de nouveau build, seulement un redéploiement.

```bash
# poste (Windows)
git log --oneline -2                  # le SHA du commit précédent
gh workflow run retour-arriere.yml --ref main -f sha=aa9033e24c557f25ba9243ce97eb102d7794cb66
gh run watch
```

(Ou, dans l'onglet *Actions* : **retour-arriere** → **Run workflow**, coller le SHA.)

Même chronomètre côté serveur, arrêté quand `/version` annonce l'ancien SHA
([`sorties/etape6-chrono-retour.txt`](sorties/etape6-chrono-retour.txt), captures `18` et `19`) :

```
debut 21:02:00
fin 21:02:20 : /version annonce l'ancien SHA apres 20 s
{"message":"Bonjour, Ada !"}
```

Côté GitHub ([`sorties/18-modification-et-retour.txt`](sorties/18-modification-et-retour.txt)) :

```
Déploiement de aa9033e24c557f25ba9243ce97eb102d7794cb66 (version en place : 10a9d448bd315162bd9632482f153033e3a3a824)
OK : /health répond et /version annonce aa9033e24c557f25ba9243ce97eb102d7794cb66 (essai 2)
```

**20 secondes**, contre 79 pour un déploiement complet : l'image existe déjà, il n'y a ni
tests ni build. C'est l'intérêt d'étiqueter chaque image par son SHA et de les garder.

**Attention, ce n'est pas un `git revert`.** Le retour arrière change ce qui tourne, pas le
code : `main` contient toujours la modification. Le prochain push sur `main` la
redéploiera. Pour l'abandonner pour de bon, il faut aussi annuler le commit
(`git revert`, comme à l'étape 2). Ici, on la garde : le push du journal qui suit la remet
en production, ce qui est voulu.

### 6.4 Quand l'application ne répond pas : le job échoue

Le health check doit faire échouer le job si la nouvelle version ne répond pas. Pour le
montrer, on pousse une erreur que **ni les tests ni le build ne peuvent voir** : dans le
`Dockerfile`, l'application écoute sur le port 8080 au lieu de 8000.

```diff
-CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
+CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8080"]
```

Les tests passent (ils appellent l'API sans ouvrir de port), l'image se construit et se
publie. Le déploiement remplace le conteneur, puis le health check ne reçoit plus de
réponse sur le port 8000 : au bout de 15 essais, le script sort en erreur et le job
`deploy` passe au rouge (captures `20`, `21`).

```
Déploiement de 69ce2879ff071b2894d7366a01be72a54f71fa7a (version en place : 01ef4d3b08b206c4bec7a59d34d65f9599a02072)
ÉCHEC : l'application ne répond pas avec le commit attendu (logs sur le serveur : docker logs tp-cicd-api).
Error: Process completed with exit code 1.
```

Ce qu'on voit sur le serveur à ce moment-là
([`sorties/etape6b-serveur-pendant-panne.txt`](sorties/etape6b-serveur-pendant-panne.txt)) :

```bash
# serveur
curl -s -m 3 http://127.0.0.1:8000/health; echo "code de sortie de curl : $?"
sudo docker logs tp-cicd-api 2>&1 | tail -n 4
journalctl -t tp-cicd-deploy --since "15 min ago" --no-pager | tail -n 6
```

```
code de sortie de curl : 52
INFO:     Uvicorn running on http://0.0.0.0:8080 (Press CTRL+C to quit)
... tp-cicd-deploy[...]:  Container tp-cicd-api Recreate
... tp-cicd-deploy[...]:  Container tp-cicd-api Started
```

- `curl` sort avec le code 52 (« réponse vide ») : la connexion arrive bien au conteneur,
  mais personne n'y écoute sur le port 8000.
- `docker logs` donne la cause : l'application écoute sur 8080.
- `journalctl -t tp-cicd-deploy` montre les messages de Docker que le script a gardés sur
  le serveur au lieu de les publier.

**Ce que le job rouge ne fait pas : réparer.** Le script a déjà remplacé le conteneur
quand il constate l'échec ; l'application est donc **hors service** et le reste tant
qu'on n'agit pas. Le job rouge sert d'alarme. On remet la dernière version saine avec le
retour arrière (capture `22`, [`sorties/etape6b-chrono-retour.txt`](sorties/etape6b-chrono-retour.txt)) :

```bash
# poste (Windows)
gh workflow run retour-arriere.yml --ref main -f sha=01ef4d3b08b206c4bec7a59d34d65f9599a02072
```

```
fin 21:11:56 : /version annonce 01ef4d3b08b206c4bec7a59d34d65f9599a02072 apres 26 s
```

Puis on corrige `main` pour que le prochain push ne redéploie pas l'erreur :

```bash
# poste (Windows)
git revert --no-edit HEAD
git push                    # le pipeline repart et déploie la version corrigée
```

Durée de la coupure, d'après les horodatages du serveur : de 21:09:10 (conteneur remplacé)
à 21:11:56 (retour arrière terminé), soit **2 min 46 s**, dont une bonne partie à faire les
captures. Une piste d'amélioration, laissée volontairement de côté pour garder le script
simple : faire revenir automatiquement `deploy.sh` à la version précédente quand le health
check échoue.

### Vérifier

| Vérification | Attendu |
|---|---|
| Après le push : `curl .../hello/Ada` sur le serveur | `Bienvenue, Ada !` |
| Après le retour arrière : `curl .../version` | le SHA précédent |
| `cat /opt/tp-cicd/.env` | `TAG=` le SHA précédent |
| `gh run list` | une exécution `retour-arriere` réussie, déclenchée par `workflow_dispatch` |
| Exécution du commit de l'erreur volontaire | `tests` et `image` verts, `deploy` rouge |
| Après le second retour arrière puis le `git revert` | `/version` annonce le dernier commit de `main`, `/health` répond |

### Erreurs rencontrées

**Coupure réseau au premier essai.** Le premier `git push` a échoué
(`Could not resolve host: github.com`) et le chronomètre n'a pas pu joindre le serveur :
le poste avait perdu sa connexion. Rien n'avait été envoyé ; les deux ont été relancés une
fois la connexion revenue. Les durées ci-dessus sont celles du second essai.

### Commits

| Commit | Message |
|---|---|
| `10a9d44` | Étape 6 : modification visible (message de /hello) |
| `01ef4d3` | Étape 6 : journal et captures (redéploie la modification) |
| `69ce287` | Étape 6 (bis) : erreur volontaire, l'application écoute sur 8080 au lieu de 8000 |
| le suivant | Étape 6 (bis) : annulation de l'erreur volontaire (git revert), avec ce journal |

---

## Étape 7 — Annexe : élèves sur une VM sans adresse publique

**But.** Un élève qui déploie sur une machine virtuelle de l'école ou de son poste n'a pas
d'adresse publique : les runners de GitHub, qui viennent d'Internet, ne peuvent pas s'y
connecter. La solution est d'inverser le sens : un **runner auto-hébergé**, installé sur
une machine du même réseau que la cible, va chercher le travail chez GitHub (connexion
sortante) puis déploie en local. Cette étape le teste sur une branche à part,
`variante-vm`, puis remet tout en l'état. La procédure complète, rédigée pour l'élève, est
dans [`VARIANTE-VM.md`](VARIANTE-VM.md).

Ici, le runner a été installé dans la Debian du poste (WSL), qui joue la « VM de l'élève »,
et il a déployé sur le serveur habituel, avec la même clé bridée.

### 7.1 Préparer la machine du runner

```bash
# poste (Debian), en root
useradd --create-home --shell /bin/bash runner     # compte dédié, sans mot de passe
su - runner -c 'mkdir actions-runner && cd actions-runner \
  && curl -fsSL -o runner.tar.gz https://github.com/actions/runner/releases/download/v2.338.2/actions-runner-linux-x64-2.338.2.tar.gz \
  && echo "baebf204307bac6193480852732f0aba2ae97b6c5597c244f4d5558390147c40  runner.tar.gz" | sha256sum -c - \
  && tar xzf runner.tar.gz && rm runner.tar.gz'
/home/runner/actions-runner/bin/installdependencies.sh
```

Sortie : [`sorties/etape7-installation-runner.txt`](sorties/etape7-installation-runner.txt)
(`runner.tar.gz: OK`).

- Le compte `runner` n'a **ni mot de passe, ni `sudo`, ni groupe `docker`** : le job de
  déploiement ne fait qu'un `ssh`, il n'a besoin de rien d'autre.
- L'empreinte SHA-256 vient des notes de version officielles du runner ; on vérifie
  l'archive **avant** de l'ouvrir.

### 7.2 L'enregistrer sur le dépôt

```bash
# poste (Windows) : un jeton d'enregistrement, valable une heure
gh api -X POST repos/<identifiant-github>/tp-cicd/actions/runners/registration-token --jq .token
# poste (Debian), sous le compte runner
cd ~/actions-runner
./config.sh --unattended --url https://github.com/<identifiant-github>/tp-cicd --token <jeton> --name vm-eleve --labels tp-cicd-vm
./run.sh                # le runner se met en ligne et attend du travail
```

Sortie : [`sorties/etape7-enregistrement-et-retrait.txt`](sorties/etape7-enregistrement-et-retrait.txt).
Le runner apparaît dans **Settings → Actions → Runners** avec les étiquettes
`self-hosted, Linux, X64, tp-cicd-vm` (capture `25`). Le jeton n'a jamais été affiché :
il a été passé au script par un fichier temporaire, supprimé aussitôt.

### 7.3 Le job `deploy` de la variante (branche `variante-vm`)

Par rapport à `main`, seul le job `deploy` change :

```yaml
  deploy:
    needs: image
    if: github.event_name == 'push' && github.ref == 'refs/heads/main'
    runs-on: [self-hosted, tp-cicd-vm]
    ...
      - name: Effacer la clé de la machine
        if: always() # même si le déploiement a échoué
        run: rm -f ~/.ssh/deploy_key
```

| Ligne | Explication |
|---|---|
| `if: github.event_name == 'push' && ...main` | Le job ne tourne que pour un **push sur `main`** : jamais pour une pull request, une autre branche, une étiquette, une relance manuelle. C'est la protection principale du runner (voir [`VARIANTE-VM.md`](VARIANTE-VM.md)). |
| `runs-on: [self-hosted, tp-cicd-vm]` | Le job est confié à un runner qui porte **les deux** étiquettes, donc au nôtre, et à lui seul. |
| `Effacer la clé de la machine` | Contrairement à une machine GitHub, détruite après chaque job, le runner auto-hébergé **garde ses fichiers**. On efface la clé privée à la fin, même en cas d'échec (`if: always()`). |

Les deux autres jobs (`tests`, `image`) restent sur les machines de GitHub. Le workflow
`retour-arriere.yml` n'a pas été modifié sur la branche.

### 7.4 Le test

Trois pushs sur la branche ([`sorties/etape7-executions-branche.txt`](sorties/etape7-executions-branche.txt)) :

| Commit | Ce qu'il fait | Résultat |
|---|---|---|
| `1b01360` | la variante, telle quelle | `tests` réussi, `image` et `deploy` **sautés** : un push sur une autre branche ne déploie pas |
| `9a2e96b` | **temporaire** : autorise aussi la branche `variante-vm`, pour exécuter le job une fois | `deploy` exécuté **par `vm-eleve`**, réussi (captures `23`, `24`) |
| `da09f29` | retire l'autorisation temporaire (`git revert`) | de nouveau `image` et `deploy` sautés |

```
deploy -> runner vm-eleve
Déploiement de 9a2e96b4d5008c38e059812fa2008cadf7f04491 (version en place : d77db6c3edbc8229d4bf1ef890aec6799b706bd9)
OK : /health répond et /version annonce 9a2e96b4d5008c38e059812fa2008cadf7f04491 (essai 2)
```

Ce que le job a laissé sur la machine du runner : la clé privée a bien été effacée ; il
restait `~/.ssh/known_hosts` (la clé **publique** du serveur, non secrète) et le dossier
de travail `_work` (36 Ko), supprimés ensuite avec le compte.

### 7.5 Tout remettre en l'état

```bash
# poste (Debian) : arrêter run.sh (Ctrl+C), puis, sous le compte runner
./config.sh remove --token <jeton de retrait>      # gh api -X POST .../actions/runners/remove-token --jq .token
# en root
pkill -9 -u runner; userdel -r runner
id runner; ls -d /home/runner                      # « no such user », « No such file »
# poste (Windows)
gh api repos/<identifiant-github>/tp-cicd/actions/runners --jq .total_count    # 0
```

Le runner n'a été en ligne que pendant le test (une dizaine de minutes).

### Vérifier

| Vérification | Attendu |
|---|---|
| Push sur une branche autre que `main` | `deploy` sauté |
| Job `deploy` de l'exécution temporaire | `runner vm-eleve`, réussi |
| Après le retrait | 0 runner sur le dépôt, plus de compte `runner` sur la machine |

### Erreurs rencontrées

**1. Un workflow invalide poussé sans attendre le lint.** Le premier commit de la branche
(`10afdab`) contenait deux lignes mal écrites : en générant le fichier par un script, les
`\n` et `\r` de `printf '%s\n'` et `tr -d '\r'` ont été remplacés par de vrais caractères
de fin de ligne. `actionlint` l'avait signalé :

```
.github/workflows/pipeline.yml:120:0: could not parse as YAML: yaml: line 120: could not find expected ':' [syntax-check]
```

mais le commit et le push sont partis dans la même commande, sans attendre ce résultat :
l'exécution a échoué (fichier illisible par GitHub). Correction au commit suivant
(`1b01360`), en recopiant les lignes depuis `main`. Leçon : **le lint doit bloquer le
commit**, pas seulement s'afficher. Ici, une simple condition (`actionlint && git commit`)
aurait suffi.

**2. Le jeton d'enregistrement n'arrivait pas au script.** Passé par un tube (`|`) entre
Windows et la Debian, il arrivait vide (`Invalid configuration provided for token`). Il a
été passé par un fichier temporaire, supprimé juste après.

**3. `userdel` refusé au premier essai** : des processus du runner tournaient encore
(`user runner is currently used by process 463`). Arrêtés avec `pkill -9 -u runner`, puis
suppression réussie.

### Commits

Sur la branche `variante-vm` : `10afdab`, `1b01360`, `9a2e96b`, `da09f29` (voir 7.4). Sur
`main` : le commit suivant, « Étape 7 : journal, INFRA.md, VARIANTE-VM.md ».
