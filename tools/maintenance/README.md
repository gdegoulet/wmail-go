# Maintenance automatique (« CI maison »)

Deux tâches programmées, indépendantes :

| Tâche | Rythme conseillé | Script | Ce qu'elle fait |
|---|---|---|---|
| Veille de vulnérabilités | **tous les jours** | `veille-vulnerabilites.sh` | `govulncheck` sur le dépôt tel quel ; ne modifie rien ; courriel seulement si une faille **atteignable** apparaît |
| Mise à jour des dépendances | **le lundi** | `maj-dependances.sh` | met à jour, teste tout, commite, pousse, récapitulatif par courriel |

Une faille peut être publiée des semaines après la dernière mise à jour : la veille quotidienne est le filet
qui compte. La mise à jour, elle, n'a pas besoin d'être quotidienne — vos dépendances bougent peu, et chaque
exécution consomme plusieurs minutes de construction et de tests.


`maj-dependances.sh` met à jour les dépendances Go chaque nuit, **sans jamais publier quelque chose qui ne passe
pas toutes les barrières**.

## Ce que fait le script

1. Vérifie que l'arbre de travail est propre (sinon il ne touche à rien).
2. Vérifie l'accès SSH à chaque dépôt distant, puis `git pull --ff-only`.
3. `make vuln` (état de sécurité avant).
4. `make deps-update` : `go get -u ./...`, `go mod tidy`, construction, tests.
5. Barrières complètes : `make fmt vet`, `make test-race`, `make test-js`, `make build`, `make vuln`.
6. Complète `CHANGELOG.md` (liste des modules et des versions), commite, pousse sur chaque dépôt distant.
7. Envoie un récapitulatif par courriel.

À la moindre erreur : `go.mod` et `go.sum` sont remis en état, **rien n'est commité ni poussé**, et le courriel
contient la raison et les dernières lignes du journal.

## Installation avec crond, en root (le plus simple pour les conteneurs)

En root, le démon Docker (ou Podman en mode privilégié) est directement accessible : pas de
`XDG_RUNTIME_DIR` à poser, pas de session utilisateur à maintenir ouverte.

```bash
# 0. arborescence de travail
mkdir -p /data/Work/logs

# 1. dépôt, appartenant à root, en SSH
git clone git@github.com:gdegoulet/wmail-go.git /data/Work/wmail-go
cd /data/Work/wmail-go
git remote add gitea ssh://git@git.degoulet.net:2223/gdegoulet/wmail-go.git

# 2. clé de déploiement dédiée, sans phrase de passe
ssh-keygen -t ed25519 -N '' -C 'wmail-go maj auto' -f /root/.ssh/id_wmail_go_maj
#    GitHub : Settings → Deploy keys → « Allow write access »
#    Gitea  : Paramètres → Clés de déploiement, droit d'écriture

# 3. réglages
install -m 600 tools/maintenance/maj.env.exemple /data/Work/wmail-go/.maj.env
$EDITOR /data/Work/wmail-go/.maj.env     # adresses, relais SMTP, mot de passe

# Le fichier est lu par « . » (sh) : toute valeur contenant une espace doit être entre guillemets.
# « REMOTES=origin gitea » exécuterait la commande « gitea » ; écrivez REMOTES="origin gitea".
sh -n /data/Work/wmail-go/.maj.env && echo "fichier de réglages valide"

# 4. essais, avant d'activer quoi que ce soit
cd /data/Work/wmail-go
WMAIL_MAJ_CONF=/data/Work/wmail-go/.maj.env NOTIFIER=always ./tools/maintenance/veille-vulnerabilites.sh
WMAIL_MAJ_CONF=/data/Work/wmail-go/.maj.env SANS_PUSH=1 ./tools/maintenance/maj-dependances.sh

# 5. tâches programmées
install -m 0644 tools/maintenance/cron.d-wmail-go /etc/cron.d/wmail-go
# Aucun rechargement nécessaire : cron relit /etc/cron.d à chaque minute (il surveille la date de
# modification). « systemctl reload cron » échoue d'ailleurs sur Debian et Ubuntu, c'est sans conséquence.
```

Trois pièges propres à root :

- **Propriété du dépôt.** Si le dépôt appartient à un autre utilisateur, git refuse de l'ouvrir en root
  (« dubious ownership »). Soit le dépôt appartient à root (recommandé : il est fait pour lui seul), soit vous
  déclarez `git config --global --add safe.directory /data/Work/wmail-go`. Sans cela, le script s'arrête dès le
  `git pull`, et le courriel vous le dira.
- **Images de conteneur séparées.** Les images et le cache de compilation de root sont distincts de ceux de
  votre compte : la première exécution reconstruit tout (comptez quelques minutes et ~2 Gio).
- **Ce dépôt-là n'est pas celui que vous modifiez à la main.** Gardez votre copie de travail dans votre compte
  et laissez `/data/Work/wmail-go` à l'automate : il refuse de toute façon de travailler sur un arbre modifié.

## Installation (minuteur systemd, pour une exécution sans privilèges)

```bash
mkdir -p ~/.config/systemd/user
cp tools/maintenance/wmail-go-maj.{service,timer} ~/.config/systemd/user/
printf 'CLE_SSH=%s/.ssh/id_wmail_go_maj\nREMOTES=origin gitea\n' "$HOME" > ~/.config/wmail-go-maj.env
systemctl --user daemon-reload
systemctl --user enable --now wmail-go-maj.timer
loginctl enable-linger "$USER"      # le minuteur tourne même sans session ouverte
systemctl --user list-timers wmail-go-maj.timer
```

Le minuteur est préférable à cron avec Podman sans privilèges : la session utilisateur (et donc
`XDG_RUNTIME_DIR`) est correctement mise en place, ce qu'un cron classique ne garantit pas.

## Installation (cron)

`crontab -e` sous l'utilisateur qui possède le dépôt et les conteneurs :

```cron
# Environnement : cron ne charge ni votre profil ni votre session.
SHELL=/bin/sh
PATH=/usr/local/bin:/usr/bin:/bin
MAILTO=""
WMAIL=/data/Work/wmail-go
WMAIL_MAJ_CONF=/data/Work/wmail-go/.maj.env

# Veille de vulnérabilités, tous les jours à 6 h 20 (courriel seulement en cas de faille atteignable).
20 6 * * *   cd $WMAIL && XDG_RUNTIME_DIR=/run/user/$(id -u) ./tools/maintenance/veille-vulnerabilites.sh >> $WMAIL/.cron-veille.log 2>&1

# Mise à jour des dépendances, le lundi à 4 h 30.
30 4 * * 1   cd $WMAIL && XDG_RUNTIME_DIR=/run/user/$(id -u) ./tools/maintenance/maj-dependances.sh >> $WMAIL/.cron-maj.log 2>&1
```

`$(id -u)` n'est pas interprété par cron dans la ligne : remplacez-le par votre identifiant numérique
(`id -u` vous le donne), ou passez par le minuteur systemd ci-dessus qui s'en charge.

Variante minuteur systemd (recommandée avec Podman sans privilèges) : copiez aussi
`wmail-go-veille.{service,timer}` et activez-les de la même manière.

## Clé SSH dédiée

Un cron n'a pas d'agent ssh : il faut une clé **sans phrase de passe**, réservée à cet usage.

```bash
ssh-keygen -t ed25519 -N '' -C 'wmail-go maj auto' -f ~/.ssh/id_wmail_go_maj
```

- GitHub : dépôt → Settings → Deploy keys → ajouter la clé publique avec **Allow write access**.
- Gitea : dépôt → Paramètres → Clés de déploiement, avec droit d'écriture.

Une clé de déploiement ne donne accès qu'à **ce** dépôt : si elle fuit, le reste de vos comptes n'est pas exposé.

## Envoi du courriel sans sendmail

Si la machine n'a ni `sendmail` ni `msmtp`, utilisez l'envoi par curl fourni :

```sh
# dans .maj.env
MAILER=/data/Work/wmail-go/tools/maintenance/envoi-smtp.sh
SMTP_URL=smtp://mail.degoulet.net:587      # ou smtps://mail.degoulet.net:465
SMTP_USER=wmail-go@degoulet.net            # facultatif
SMTP_PASS="mot de passe"                   # entre guillemets : le fichier est lu par sh
```

Essai :

```sh
printf 'From: wmail-go@degoulet.net
To: wmail-go@degoulet.net
Subject: essai

bonjour
' \
  | WMAIL_MAJ_CONF=/data/Work/wmail-go/.maj.env ./tools/maintenance/envoi-smtp.sh
```

Autre possibilité : installer `msmtp` et mettre `MAILER=msmtp -t`.

## Podman et podman-compose

Les commandes passent par `$(COMPOSE)`, qui vaut `docker compose` par défaut. Sur une machine où seul
`podman-compose` existe, deux possibilités :

```sh
# dans .maj.env, ou dans l'environnement du cron
COMPOSE=podman-compose
```

…ou laisser le raccourci `docker` de Podman faire le travail (c'est ce que fait déjà une installation
Podman avec le greffon compose externe : `docker compose version` affiche alors « podman-compose »).

Vérifiez d'abord que les profils fonctionnent, car `make` s'en sert :

```sh
COMPOSE=podman-compose make deps-plan     # doit afficher un plan, ou « aucune mise à jour éligible »
```

## Réglages

| Variable | Défaut | Rôle |
|---|---|---|
| `BRANCHE` | `main` | branche mise à jour |
| `REMOTES` | `origin gitea` | dépôts distants où pousser |
| `DESTINATAIRE` | `wmail-go@degoulet.net` | récapitulatif |
| `MAILER` | `sendmail -t` | programme d'envoi (par exemple `msmtp -t`) |
| `NOTIFIER` | `changes` | `always`, `changes`, `failures`, `never`. Pour la veille, `changes` vaut `failures` : une faille atteignable est le seul changement qu'elle constate. Une valeur inconnue y déclenche l'alerte quand même, et le signale. |
| `CLE_SSH` | — | clé privée dédiée |
| `SANS_PUSH` | — | `1` : tout faire sauf pousser |
| `SANS_JS` | — | `1` : sauter `make test-js` (gagne plusieurs minutes) |
| `JOURNAL` | `.maj-dependances.log` | journal complet, cumulé d'une exécution à l'autre |

Les deux scripts reconstruisent l'image de développement (`make build-dev`) avant toute mesure : le numéro
de correctif de Go est épinglé dans le `Dockerfile`, et une image construite avant ce changement garderait
l'ancien compilateur. La veille mesurerait alors la bibliothèque standard d'une version que le projet
n'utilise plus.

Les deux scripts écrivent **aussi** leur récapitulatif sur la sortie standard : la redirection d'une ligne
de crontab y trouve donc le déroulé de l'exécution. Le journal `JOURNAL` reste le fichier cumulatif, le
seul qui garde l'historique.
| `COMPOSE_PROJECT_NAME` | `wmail-go-ci` | projet compose de l'automate, distinct du webmail en service |
| `COMPOSE` | `docker compose` | commande compose (`podman-compose` si nécessaire) |
| `SMTP_URL`, `SMTP_USER`, `SMTP_PASS` | — | envoi par curl (`envoi-smtp.sh`) quand sendmail manque |

## Essai à blanc

```bash
SANS_PUSH=1 NOTIFIER=never ./tools/maintenance/maj-dependances.sh
```

Le dépôt est mis à jour et commité **en local** ; `git reset --hard HEAD~1` annule l'essai.
