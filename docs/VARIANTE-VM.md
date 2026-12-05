# Variante : déployer sur une VM sans adresse publique

Pour l'élève qui déploie sur une machine virtuelle (de l'école, ou sur son poste) qui n'a
pas d'adresse publique. Tout le reste du TP est identique ; seul le job `deploy` change.
Testé par l'auteur à l'étape 7 du [journal](JOURNAL.md#étape-7--annexe--élèves-sur-une-vm-sans-adresse-publique),
sur la branche `variante-vm`.

## Ce qui change, et pourquoi

Les jobs GitHub tournent sur des machines de GitHub, sur Internet. Pour déployer, le job
`deploy` se connecte en SSH **vers** le serveur : impossible si la VM n'a pas d'adresse
publique.

On inverse le sens : un **runner auto-hébergé** est installé **sur la VM** (ou sur une
machine du même réseau). Il ouvre lui-même une connexion **sortante** vers GitHub, attend
qu'on lui confie un job, et l'exécute sur place. Il n'y a aucun port à ouvrir.

| | VPS avec adresse publique (TP principal) | VM sans adresse publique (variante) |
|---|---|---|
| Où tourne `deploy` | machine de GitHub | runner sur la VM |
| `runs-on` du job `deploy` | `ubuntu-24.04` | `[self-hosted, tp-cicd-vm]` |
| Connexion | GitHub → serveur (SSH entrant) | runner → GitHub (sortant), puis SSH en local |
| `DEPLOY_HOST` | adresse publique du serveur | `127.0.0.1` si le runner est sur la VM elle-même |
| Fichiers après le job | machine détruite | **restent sur la VM** : il faut effacer la clé |
| Jobs `tests` et `image` | machines de GitHub | inchangés (machines de GitHub) |

## ⚠️ Le risque principal : un runner auto-hébergé sur un dépôt public

**À retenir avant tout.** Un runner auto-hébergé exécute le code que le workflow lui
demande d'exécuter, sur **votre** machine. Or, sur un dépôt public, n'importe qui peut
proposer une modification (une *pull request* depuis un *fork*), et **cette modification
peut contenir ses propres fichiers de workflow**. Un workflow ainsi proposé peut demander
`runs-on: [self-hosted, tp-cicd-vm]` et lancer n'importe quelle commande sur la VM : lire
la clé de déploiement, installer un programme, se servir de la machine pour attaquer
ailleurs.

Les conditions placées dans **votre** fichier de workflow ne protègent pas de ce cas : le
code proposé apporte **son propre** fichier. Ce qui protège :

1. **L'approbation des workflows venant de forks.** Dans *Settings → Actions → General →
   Approval for running fork pull request workflows from contributors*, choisir **« Require
   approval for all external contributors »**. Aucun workflow d'une pull request extérieure
   ne s'exécute tant que vous ne l'avez pas relu et approuvé. (Le réglage par défaut ne vise
   que les *premiers* contributeurs : quelqu'un dont une contribution a déjà été acceptée
   passerait sans approbation.) En ligne de commande :

   ```bash
   gh api -X PUT repos/<identifiant-github>/tp-cicd/actions/permissions/fork-pr-contributor-approval \
     -f approval_policy=all_external_contributors
   ```

2. **Ne jamais approuver** une pull request extérieure qui touche à `.github/workflows/`
   sans l'avoir lue ligne par ligne.
3. **Aucun déclencheur `pull_request` ni `pull_request_target`** dans les workflows du
   dépôt, et un job `deploy` limité aux push sur `main` :
   `if: github.event_name == 'push' && github.ref == 'refs/heads/main'`.
4. **Un compte dédié et sans privilèges** pour le runner : pas de `sudo`, pas de groupe
   `docker` s'il n'en a pas besoin.
5. **Le runner en ligne seulement quand il le faut**, et sa clé effacée après chaque job.
6. Le plus sûr : **un dépôt privé**. GitHub déconseille les runners auto-hébergés sur les
   dépôts publics précisément pour cette raison.

## Procédure

### 1. Le compte et le runner (sur la VM, en root)

```bash
useradd --create-home --shell /bin/bash runner
su - runner -c 'mkdir actions-runner && cd actions-runner \
  && curl -fsSL -o runner.tar.gz https://github.com/actions/runner/releases/download/v2.338.2/actions-runner-linux-x64-2.338.2.tar.gz \
  && echo "baebf204307bac6193480852732f0aba2ae97b6c5597c244f4d5558390147c40  runner.tar.gz" | sha256sum -c - \
  && tar xzf runner.tar.gz && rm runner.tar.gz'
/home/runner/actions-runner/bin/installdependencies.sh
```

Pour une autre version, prendre l'empreinte dans les notes de version
(<https://github.com/actions/runner/releases>) et vérifier avant d'extraire.

### 2. L'enregistrer sur le dépôt

```bash
# poste : un jeton d'enregistrement (valable une heure)
gh api -X POST repos/<identifiant-github>/tp-cicd/actions/runners/registration-token --jq .token
# VM, sous le compte runner
cd ~/actions-runner
./config.sh --unattended --url https://github.com/<identifiant-github>/tp-cicd \
  --token <jeton> --name vm-eleve --labels tp-cicd-vm
./run.sh
```

(Pour qu'il démarre tout seul avec la VM : `sudo ./svc.sh install runner && sudo ./svc.sh start`
depuis le dossier du runner. À n'utiliser que si le runner doit rester en ligne.)

### 3. Le job `deploy`

Dans `.github/workflows/pipeline.yml`, remplacer le job `deploy` par :

```yaml
  deploy:
    needs: image
    if: github.event_name == 'push' && github.ref == 'refs/heads/main'
    runs-on: [self-hosted, tp-cicd-vm]
    timeout-minutes: 10
    permissions: {}
    concurrency:
      group: deploiement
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

      - name: Effacer la clé de la machine
        if: always()
        run: rm -f ~/.ssh/deploy_key
```

Et déclarer l'étiquette pour `actionlint`, dans `.github/actionlint.yaml` :

```yaml
self-hosted-runner:
  labels:
    - tp-cicd-vm
```

Tout le reste ne change pas : préparation du serveur (étape 4 : compte `deploy`, clé bridée,
`/opt/tp-cicd`), `deploy.sh`, `compose.yml`, secrets (étape 5). Si le runner est sur la VM
cible elle-même, `DEPLOY_HOST` vaut `127.0.0.1` et `DEPLOY_KNOWN_HOSTS` se relève avec
`ssh-keyscan -p <port-ssh> 127.0.0.1`.

### 4. Vérifier

- Un push sur une autre branche que `main` : `deploy` est **sauté**.
- Un push sur `main` : `deploy` réussit, et la page du job indique le runner `vm-eleve`.
- Sur la VM, après le job : `ls ~runner/.ssh/` ne contient plus `deploy_key`.

### 5. Retirer le runner

```bash
# VM : arrêter run.sh (Ctrl+C) ou le service (sudo ./svc.sh stop && sudo ./svc.sh uninstall)
# poste : jeton de retrait
gh api -X POST repos/<identifiant-github>/tp-cicd/actions/runners/remove-token --jq .token
# VM, sous le compte runner
cd ~/actions-runner && ./config.sh remove --token <jeton>
# VM, en root
pkill -u runner; userdel -r runner
# poste : plus aucun runner
gh api repos/<identifiant-github>/tp-cicd/actions/runners --jq .total_count
```

## Ce qui a été testé, et ce qui ne l'a pas été

- **Testé** (étape 7) : runner dans une Debian (WSL) sur le poste de l'auteur, compte dédié
  sans privilèges, déploiement par SSH vers le serveur habituel, health check réussi,
  effacement de la clé, retrait complet.
- **Pas testé tel quel** : runner installé sur la machine cible elle-même avec
  `DEPLOY_HOST=127.0.0.1`. Le job est identique ; seules les valeurs des secrets changent.
- **Pas testé** : l'installation en service (`svc.sh`) ; le test a utilisé `run.sh`, lancé
  à la main le temps de l'essai.
