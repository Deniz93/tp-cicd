# Captures d'écran

Toutes les captures sont dans [`screens/`](screens/), numérotées dans l'ordre du journal.
Les captures de terminal sont l'image de la sortie réelle des commandes, enregistrée telle
quelle dans [`sorties/`](sorties/) ; la seule retouche est l'anonymisation décrite dans le
journal.

| N° | Fichier | Étape | Ce qu'on y voit | Légende proposée |
|---|---|---|---|---|
| 01 | `01-etat-des-lieux.png` | 0 | Sur le serveur : système, mémoire, disque, versions de Docker et de Compose, aucun conteneur en cours, port 8000 libre (`ss` puis `curl` qui renvoie `000`). | État des lieux du serveur avant toute modification. |
| 02 | `02-tests-echec-dependance.png` | 1 | Première installation : `ruff` passe, mais les six tests échouent sur une `TypeError` dans FastAPI ; l'avertissement mentionne la version 1.46.0 d'`opentelemetry`. | Une dépendance indirecte non figée casse les tests sans qu'on ait touché au code. |
| 03 | `03-lint-tests-locaux.png` | 1 | Installation propre dans un environnement virtuel, `ruff check .` sans erreur, `pytest -v` : 6 tests réussis. | Lint et tests en local, après correction. |
| 04 | `04-build-image.png` | 1 | SHA du commit, `docker build` avec `--build-arg GIT_SHA`, taille de l'image, et `id` dans le conteneur : `uid=10001(appuser)`. | Construction de l'image ; elle ne tourne pas en root. |
| 05 | `05-run-local.png` | 1 | Conteneur lancé sur `127.0.0.1:8000`, réponses de `/health`, `/version` (le SHA du commit), `/hello`, `/ttc`, le refus `422`, puis les logs du serveur. | L'API répond en local, et `/version` annonce le bon commit. |
