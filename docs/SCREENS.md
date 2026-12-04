# Captures d'écran

Toutes les captures sont dans [`screens/`](screens/), numérotées dans l'ordre du journal.
Les captures de terminal sont l'image de la sortie réelle des commandes, enregistrée telle
quelle dans [`sorties/`](sorties/) ; la seule retouche est l'anonymisation décrite dans le
journal.

| N° | Fichier | Étape | Ce qu'on y voit | Légende proposée |
|---|---|---|---|---|
| 01 | `01-etat-des-lieux.png` | 0 | Sur le serveur : système, mémoire, disque, versions de Docker et de Compose, aucun conteneur en cours, port 8000 libre (`ss`, puis `curl` qui affiche `000` et sort avec le code 7). | État des lieux du serveur avant toute modification. |
| 02 | `02-tests-echec-dependance.png` | 1 | Première installation : `ruff` passe, mais les six tests échouent sur une `TypeError` dans FastAPI ; l'avertissement mentionne la version 1.46.0 d'`opentelemetry`. | Une dépendance indirecte non figée casse les tests sans qu'on ait touché au code. |
| 03 | `03-lint-tests-locaux.png` | 1 | Installation propre dans un environnement virtuel, `ruff check .` sans erreur, `pytest -v` : 6 tests réussis. | Lint et tests en local, après correction. |
| 04 | `04-build-image.png` | 1 | SHA du commit, `docker build` avec `--build-arg GIT_SHA`, taille de l'image, `id` dans le conteneur (`uid=10001(appuser)`) et contenu de `app/`. | Construction de l'image ; elle ne tourne pas en root et ne contient que le code. |
| 05 | `05-run-local.png` | 1 | Conteneur lancé sur `127.0.0.1:8000`, réponses de `/health`, `/version` (le SHA du commit), `/hello`, `/ttc`, le refus `422`, puis les logs du serveur. | L'API répond en local, et `/version` annonce le bon commit. |
| 06 | `06-dockerignore-avant.png` | 1 | Le `.dockerignore` d'origine, puis la preuve de son défaut : `__pycache__` est dans l'image, et un faux fichier `app/.env` y entre aussi. | Un `.dockerignore` écrit comme un `.gitignore` laisse passer un fichier de secrets. |
| 07 | `07-ci-executions.png` | 2 | Onglet *Actions* du dépôt : les cinq exécutions de l'étape 2, dont celle du bug volontaire en rouge, suivie de la correction en vert. | La CI au fil des commits : un échec, puis sa correction. |
| 08 | `08-ci-echec-resume.png` | 2 | Résumé de l'exécution en échec : statut *Failure*, job `tests` en rouge, annotation « Process completed with exit code 1 ». | L'exécution déclenchée par le commit du bug a échoué. |
| 09 | `09-ci-echec-detail.png` | 2 | Journal du job : le lint passe, deux tests échouent, avec `assert 2100.0 == 120.0`. | Les tests désignent précisément ce qui est faux. |
| 10 | `10-pipeline-tests-image.png` | 3 | Résumé d'une exécution réussie : le graphe des deux jobs, `tests` puis `image`, et le début du résumé du build Docker. | Le pipeline enchaîne les tests puis la construction de l'image. |
| 11 | `11-controle-image.png` | 3 | Journal du job `image`, étape « Contrôler le contenu de l'image » dépliée : les trois fichiers de `/app`, les variables d'environnement, « aucun » fichier sensible. | L'image est contrôlée avant d'être publiée. |
| 12 | `12-ghcr-paquet.png` | 3 | Page du paquet sur GitHub : marqué *Public*, une version étiquetée du SHA du commit, et la commande `docker pull`. | L'image publiée sur GHCR, étiquetée par le SHA du commit. |
| 13 | `13-cd-manuel.png` | 4 | Sur le serveur : le dossier `/opt/tp-cicd` et ses droits, le fichier `.env` (image et SHA), `docker compose pull` puis `up`, le conteneur publié sur `127.0.0.1:8000`, et les réponses de `/health` et `/version`. | Premier déploiement, fait à la main. |
