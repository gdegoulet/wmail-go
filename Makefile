# wmail-go – toutes les commandes passent par des conteneurs (jamais de `go` sur l'hôte).
.DEFAULT_GOAL := help
COMPOSE ?= docker compose
DEV     := $(COMPOSE) --profile dev run --rm dev
# Port d'écoute côté poste de travail : « make up PORT=8090 » quand 8080 est déjà pris. La variable est
# exportée parce que docker-compose.yaml et tools/jstest/run.sh la lisent dans l'environnement.
PORT ?= 8080
export WMAIL_PORT := $(PORT)

.PHONY: build-dev image-publish image-publish-essai sieve-up sieve-down test-sieve test-e2e theme-new theme-register theme-check theme-background help build up down logs ps test test-race vet fmt shell mail-up mail-down mail-seed user-add user-list user-passwd user-recover user-delete clean

help:
	@echo "make build     construit l'image wmail-go"
	@echo "make up        démarre wmail-go (http://127.0.0.1:$(PORT)) ; PORT=8090 pour en changer"
	@echo "make down      arrête les conteneurs"
	@echo "make logs      suit les journaux de wmail-go"
	@echo "make test      go test ./... dans le conteneur dev"
	@echo "make test-race go test -race ./... dans le conteneur dev"
	@echo "make test-js    contrôles JavaScript (jsdom) sur les pages réelles"
	@echo "make vet       go vet ./... dans le conteneur dev"
	@echo "make vuln      vulnérabilités connues (govulncheck) des dépendances et de Go"
	@echo "make build-dev reconstruit l'image dev (après un changement de GO_VERSION)"
	@echo "make deps-outdated|deps-plan|deps-update   dépendances en retard, plan de mise à jour, mise à jour"
	@echo "make fmt       gofmt -l -w dans le conteneur dev"
	@echo "make shell     shell dans le conteneur dev"
	@echo "make mail-up   démarre GreenMail (IMAP 3143, SMTP 3025)"
	@echo "make test-sieve  vérifie les scripts de filtres avec Pigeonhole (image Dovecot)"
	@echo "make test-e2e   scénario de composition dans Chromium (serveur et GreenMail démarrés)"
	@echo "make mail-seed  dépose des messages de démonstration dans GreenMail (test@localhost et second@localhost)"
	@echo "make sieve-up   démarre un Dovecot de test (ManageSieve) pour les tests d'intégration des filtres ; make sieve-down l'arrête"
	@echo "make mail-down arrête GreenMail"
	@echo "make user-add|user-list|user-passwd|user-recover|user-delete LOGIN=nom   gestion des comptes"
	@echo "make theme-new IMAGE=img.jpg NAME=nom  déduit un thème d'une image (palette, contrastes, aperçu)"
	@echo "make theme-register                    inscrit les thèmes copiés dans static/themes (vignette, libellés)"
	@echo "make theme-check                       mesure la lisibilité des fonds dans Chromium (exige make up)"
	@echo "make theme-background FILE=image.jpg   pose votre fond d'écran pour le thème rainloop"
	@echo "make clean     supprime conteneurs et volumes (efface les données !)"
	@echo ""
	@echo "Déploiement HTTPS (nginx) et exploitation :"
	@echo "make tls-cert [TLS_HOST=domaine]   certificat auto-signé dans deploy/certs/"
	@echo "make tls-up    démarre nginx + wmail-go (https://localhost:8443) ; tls-up-dev partage les données de make up"
	@echo "make tls-user-add LOGIN=nom        crée un compte dans le volume du déploiement"
	@echo "make tls-logs|tls-ps|tls-down      journaux, état, arrêt"
	@echo "make image-publish   construit et publie l'image sur Docker Hub"
	@echo "make backup [BACKUP_DIR=rep]       archive datée du volume de données"
	@echo "make restore FILE=archive.tar.gz   restauration (serveur arrêté)"

build:
	$(COMPOSE) build webmail

up:
	$(COMPOSE) up -d --build webmail

down:
	$(COMPOSE) --profile dev --profile test --profile cli down

logs:
	$(COMPOSE) logs -f webmail

ps:
	$(COMPOSE) ps

test:
	$(DEV) go test ./...

test-race:
	$(DEV) env CGO_ENABLED=1 go test -race -count=1 ./...

test-js:
	./tools/jstest/run.sh

vet:
	$(DEV) go vet ./...

fmt:
	$(DEV) gofmt -l -w .

shell:
	$(DEV) sh

mail-up:
	$(COMPOSE) --profile test up -d greenmail

# Compile et exécute les scripts Sieve générés avec le vrai interpréteur Pigeonhole (image Dovecot, aucune boîte touchée).
test-sieve:
	tools/sievecheck/run.sh

# Scénario de composition dans Chromium (voir tools/e2e/compose.js) : exige make up, make mail-up, make mail-seed et make sieve-up (filtres).
test-e2e:
	docker run --rm --user 0 --network host -e WMAIL_PORT=$(PORT) -e NODE_PATH=/usr/src/app/node_modules -v $(CURDIR)/tools/e2e:/e2e:Z zenika/alpine-chrome:with-puppeteer node /e2e/compose.js /tmp
	docker run --rm --user 0 --network host -e WMAIL_PORT=$(PORT) -e NODE_PATH=/usr/src/app/node_modules -v $(CURDIR)/tools/e2e:/e2e:Z zenika/alpine-chrome:with-puppeteer node /e2e/filters.js /tmp
	docker run --rm --user 0 --network host -e WMAIL_PORT=$(PORT) -e NODE_PATH=/usr/src/app/node_modules -v $(CURDIR)/tools/e2e:/e2e:Z zenika/alpine-chrome:with-puppeteer node /e2e/folders.js /tmp
	docker run --rm --user 0 --network host -e WMAIL_PORT=$(PORT) -e NODE_PATH=/usr/src/app/node_modules -v $(CURDIR)/tools/e2e:/e2e:Z zenika/alpine-chrome:with-puppeteer node /e2e/contacts.js /tmp
	docker run --rm --user 0 --network host -e WMAIL_PORT=$(PORT) -e NODE_PATH=/usr/src/app/node_modules -v $(CURDIR)/tools/e2e:/e2e:Z zenika/alpine-chrome:with-puppeteer node /e2e/liste.js /tmp

mail-seed:
	$(DEV) go run ./tools/seedmail -addr greenmail:3025 -to test@localhost -n 40
	$(DEV) go run ./tools/seedmail -addr greenmail:3025 -to second@localhost -n 6

sieve-up:
	docker compose --profile test up -d dovecot

sieve-down:
	docker compose --profile test rm -sf dovecot

mail-down:
	$(COMPOSE) --profile test stop greenmail

# Gestion des comptes (mêmes données que le serveur). Exemple : make user-add LOGIN=alice
CLI := $(COMPOSE) --profile cli run --rm cli

user-add:
	$(CLI) user add $(LOGIN)

user-list:
	$(CLI) user list

user-passwd:
	$(CLI) user passwd $(LOGIN)

user-recover:
	$(CLI) user recover $(LOGIN)

user-delete:
	$(CLI) user delete $(LOGIN)

# Retire l'image de fond personnelle : le thème revient à l'image livrée (background.svg).
theme-background-reset:
	podman run --rm -v wmail-go_wmail-go-data:/data --user 0 docker.io/library/alpine:3 sh -c 'rm -f /data/themes/rainloop/background.jpg /data/themes/rainloop/background.png'

# Change le chemin du module Go (à faire une fois, avant la première publication) :
#   make module-path NEW=github.com/gdegoulet/wmail-go
# Réécrit go.mod et tous les imports internes, puis vérifie que tout compile.
module-path:
	@test -n "$(NEW)" || { echo "usage : make module-path NEW=github.com/compte/depot"; exit 1; }
	@OLD=$$(awk '/^module /{print $$2}' go.mod); 	echo "$$OLD -> $(NEW)"; 	grep -rl "$$OLD/internal" --include='*.go' . | xargs sed -i "s|$$OLD/internal|$(NEW)/internal|g"; 	sed -i "s|^module .*|module $(NEW)|" go.mod
	$(DEV) sh -c "go mod tidy && go build ./... && go test ./internal/config/ -count=1"
	@echo "chemin de module changé : relisez le diff avant de commiter"

# Vulnérabilités connues dans les dépendances ET dans la version de Go utilisée.
# govulncheck ne signale que ce qui est réellement atteignable depuis notre code : peu de bruit.
vuln:
	$(DEV) sh -c "go run golang.org/x/vuln/cmd/govulncheck@latest ./..."

# Image de développement reconstruite d'après le Dockerfile. Le numéro de correctif de Go y est épinglé :
# une image construite avant un changement de GO_VERSION garde l'ancien compilateur, et « make vuln »
# mesurerait alors la bibliothèque standard d'une version qui n'est plus celle du projet. Les scripts de
# maintenance appellent cette cible avant toute mesure. En local, la reconstruction est quasi instantanée
# tant que le Dockerfile ne bouge pas.
build-dev:
	$(COMPOSE) --profile dev build dev

# Dépendances en retard (sans rien modifier) : à regarder avant de lancer « make deps-update ».
deps-outdated:
	$(DEV) sh -c "go list -m -u -f '{{if and .Update (not .Indirect)}}{{.Path}} {{.Version}} -> {{.Update.Version}}{{end}}' all"

# Met à jour les dépendances, range go.mod/go.sum, puis vérifie que tout compile et passe les tests.
# QUARANTAINE (en jours, 5 par défaut) écarte les versions publiées trop récemment : une version compromise
# est le plus souvent repérée et retirée dans les premiers jours. QUARANTAINE=0 prend tout.
QUARANTAINE ?= 5
# Par défaut, seules les dépendances directes sont mises à jour : les indirectes suivent leurs propres
# modules, et govulncheck surveille leurs failles. PORTEE= (vide) prend aussi les indirectes.
PORTEE ?= --directes-seulement

deps-update:
	@$(DEV) sh -c "go list -m -u -json all" > .deps.json
	@python3 -I tools/maintenance/quarantaine.py $(QUARANTAINE) $(PORTEE) < .deps.json > .deps.plan
	@rm -f .deps.json
	@if [ -s .deps.plan ]; then 		echo "mises à jour retenues :"; sed 's/^/  /' .deps.plan; 		$(DEV) sh -c "go get $$(tr '\n' ' ' < .deps.plan) && go mod tidy && go build ./... && go test ./... -count=1"; 	else 		echo "aucune mise à jour éligible (voir la quarantaine ci-dessus)"; 	fi
	@rm -f .deps.plan
	@echo "relisez le diff de go.mod et go.sum, puis relancez make test-race et make test-js"

# Affiche ce qui serait mis à jour et ce qui reste en quarantaine, sans rien modifier.
deps-plan:
	@$(DEV) sh -c "go list -m -u -json all" | python3 -I tools/maintenance/quarantaine.py $(QUARANTAINE) $(PORTEE)

# Mise à jour automatique des dépendances (voir tools/maintenance/README.md).
deps-cron:
	./tools/maintenance/maj-dependances.sh

# --- sauvegarde et restauration du volume de données ---
BACKUP_DIR ?= .
VOLUME ?= wmail-go_wmail-go-data

# Archive datée du volume (comptes chiffrés, carnets, thèmes). Serveur arrêté ou non : les fichiers sont
# écrits de façon atomique, mais une sauvegarde à l'arrêt reste la plus sûre.
backup:
	docker run --rm -v $(VOLUME):/data:ro -v "$(abspath $(BACKUP_DIR))":/sauvegarde --user 0 docker.io/library/alpine:3 		sh -c 'tar czf /sauvegarde/wmail-go-$$(date +%Y%m%d-%H%M%S).tar.gz -C /data .'
	@ls -1t $(BACKUP_DIR)/wmail-go-*.tar.gz | head -1

# Publication de l'image sur Docker Hub : étiquettes « AAAAMMJJ-commit » et « latest ».
# Réglages (identifiant et jeton) dans tools/release/publier.env, copié de publier.env.exemple.
ENV_PUBLI ?= tools/release/publier.env
image-publish:
	./tools/release/publier-image.sh $(if $(wildcard $(ENV_PUBLI)),--env=$(ENV_PUBLI),)

image-publish-essai:
	./tools/release/publier-image.sh --essai $(if $(wildcard $(ENV_PUBLI)),--env=$(ENV_PUBLI),)

# Restauration : make restore FILE=wmail-go-20261024-220000.tar.gz (le serveur doit être arrêté).
restore:
	@test -f "$(FILE)" || { echo "usage : make restore FILE=archive.tar.gz"; exit 1; }
	docker run --rm -v $(VOLUME):/data -v "$(abspath $(FILE))":/archive.tar.gz:ro --user 0 docker.io/library/alpine:3 		sh -c 'rm -rf /data/* && tar xzf /archive.tar.gz -C /data && chown -R 65532:65532 /data'
	@echo "volume $(VOLUME) restauré depuis $(FILE)"

# --- déploiement derrière nginx (terminaison TLS, certificat auto-signé) ---
TLS := docker compose -f deploy/docker-compose.yaml
TLS_DEV := docker compose -f deploy/docker-compose.yaml -f deploy/docker-compose.partage.yaml
TLS_HOST ?= localhost

# Certificat auto-signé (825 jours) : deploy/certs/wmail-go.crt et .key. CN et SAN = $(TLS_HOST).
tls-cert:
	mkdir -p deploy/certs
	docker run --rm -v "$(CURDIR)/deploy/certs":/certs:Z docker.io/library/alpine:3 sh -c '		apk add --no-cache openssl >/dev/null && 		openssl req -x509 -newkey rsa:2048 -nodes -days 825 -sha256 			-keyout /certs/wmail-go.key -out /certs/wmail-go.crt 			-subj "/CN=$(TLS_HOST)" -addext "subjectAltName=DNS:$(TLS_HOST),DNS:localhost,IP:127.0.0.1" && 		chmod 644 /certs/wmail-go.crt && chmod 640 /certs/wmail-go.key && \
		chown 101:101 /certs/wmail-go.key /certs/wmail-go.crt'
	@echo "certificat engendré pour $(TLS_HOST) : deploy/certs/wmail-go.crt"

tls-up: deploy/certs/wmail-go.crt
	$(TLS) up -d --build

# Même pile, mais sur les données de « make up » (poste de développement seulement).
tls-up-dev: deploy/certs/wmail-go.crt
	$(TLS_DEV) up -d --build

# Crée un compte dans le volume du déploiement : make tls-user-add LOGIN=alice
tls-user-add:
	$(TLS) run --rm --no-deps webmail user add $(LOGIN)

tls-user-list:
	$(TLS) run --rm --no-deps webmail user list

tls-down:
	$(TLS_DEV) down

tls-logs:
	$(TLS) logs -f --tail=100

tls-ps:
	$(TLS) ps

deploy/certs/wmail-go.crt:
	$(MAKE) tls-cert

# Pose une image de fond pour le thème « rainloop » dans le volume de données (dossier externe des thèmes).
# Déduit un thème d'une image : palette, 65 variables, contrastes garantis, page d'aperçu modifiable.
#   make theme-new IMAGE=~/Images/foret.jpg NAME=foret
# DEST=data écrit dans data/themes/ (effet immédiat, sans recompiler) ; PANNEAUX=clair|sombre force le parti.
# L'image doit être accessible depuis le conteneur : elle est copiée dans .themegen-in avant l'appel.
DEST     ?= static
PANNEAUX ?= auto
theme-new:
	@test -n "$(NAME)" || { echo "usage : make theme-new IMAGE=chemin/image.jpg NAME=nom-du-theme"; exit 1; }
	@test -f "$(IMAGE)" || { echo "image introuvable : $(IMAGE)"; exit 1; }
	@mkdir -p .themegen-in && cp "$(IMAGE)" ".themegen-in/$(notdir $(IMAGE))"
	@$(DEV) go run ./tools/themegen -image ".themegen-in/$(notdir $(IMAGE))" -nom "$(NAME)" -dest "$(DEST)" -panneaux "$(PANNEAUX)" $(if $(FORCE),-force,); 		code=$$?; rm -rf .themegen-in; exit $$code

# Inscrit dans l'application les thèmes copiés à la main dans internal/web/static/themes/ : vignette des
# réglages, libellés fr/en, et retrait de l'apercu.html que le serveur ne sert jamais.
#   make theme-register              dit ce qui manque
#   make theme-register ECRIRE=1     applique
theme-register:
	@$(DEV) go run ./tools/themereg $(if $(ECRIRE),-ecrire,)

# Mesure, dans Chromium, le contraste réel du texte posé à même le fond d'écran : noms de dossiers et barre
# du haut. Aucune feuille de style ne peut le vérifier — il faut peindre l'image. Exige « make up ».
#   make theme-check            tous les thèmes embarqués
#   make theme-check THEMES=a,b  ceux-là seulement
theme-check:
	docker run --rm --user 0 --network host -e WMAIL_PORT=$(PORT) \
	  -e THEMES="$(if $(THEMES),$(THEMES),$(shell ls internal/web/static/themes | tr '\n' ',' | sed 's/,$$//'))" \
	  -e NODE_PATH=/usr/src/app/node_modules -v $(CURDIR)/tools/themecheck:/tc:Z \
	  zenika/alpine-chrome:with-puppeteer node /tc/check.js

theme-background:
	@test -f "$(FILE)" || { echo "usage : make theme-background FILE=chemin/image.jpg"; exit 1; }
	podman run --rm -v wmail-go_wmail-go-data:/data -v "$(abspath $(FILE))":/in:ro,Z --user 0 docker.io/library/alpine:3 sh -c 'mkdir -p /data/themes/rainloop && cp /in /data/themes/rainloop/background.jpg && chown -R 65532:65532 /data/themes && chmod -R u=rwX,go=rX /data/themes'

clean:
	$(COMPOSE) --profile dev --profile test --profile cli down -v
