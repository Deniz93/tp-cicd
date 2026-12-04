# tp-cicd

Support d'un TP DevOps : une petite API (Python, FastAPI) que l'on amène pas à pas
des tests locaux jusqu'au déploiement automatique sur un serveur.

| Route | Rôle |
|---|---|
| `GET /health` | sonde de vie |
| `GET /version` | SHA du commit réellement déployé |
| `GET /hello/{name}` | message de bienvenue |
| `GET /ttc?ht=100&taux=20` | calcul d'un prix TTC |

Tout le déroulé (commandes, sorties, erreurs rencontrées) est dans
[`docs/JOURNAL.md`](docs/JOURNAL.md).
