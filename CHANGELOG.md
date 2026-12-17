# Journal des changements

Le projet n'a pas encore de version publiée : cette page résume l'état et les étapes marquantes.
Format inspiré de « Keep a Changelog » ; les dates sont celles du dépôt.

## Non publié

### Ajouté
- Webmail complet : liste (tri, recherche à la RainLoop, conversations, pagination, glisser-déposer, raccourcis
  clavier, actualisation automatique), lecture (HTML assaini, texte brut, pièces jointes, invitations iCalendar,
  images distantes bloquées ou mandatées, photo du correspondant), composition (texte et HTML, pastilles
  d'adresses, brouillons automatiques, modèles, signatures, accusés de lecture, transfert groupé).
- Comptes chiffrés sans mot de passe stocké, clé de récupération, authentification en deux étapes (TOTP) avec
  codes de secours.
- Plusieurs boîtes IMAP/SMTP par compte, identités multiples, dossiers système, filtres Sieve (ManageSieve).
- Carnet d'adresses chiffré : vCard, CSV, photos, autocomplétion, synchronisation CardDAV.
- Thèmes (« DarkShine » reprenant RainLoop, « Ciel crépusculaire » — le défaut —, « Mer de nuages au
  crépuscule », « Shamrock », « Coquillage », « Méduse », « Méduse 2 », « Guada », « Automne », « Citron », clair, sombre), français et anglais, fuseau horaire par utilisateur,
  dispositions 3 volets / aperçu en bas / liste seule, réglages enregistrés à la volée.
- `deploy/caddy/wmail-go.caddy` : liste blanche des chemins servis, à coller dans un bloc `route` de
  Caddy. Le relais refuse tout le reste, et les requêtes de balayage n'atteignent plus le conteneur.
- `internal/web/routes_test.go` : le récapitulatif de `docs/routes.md`, la colonne « Accès » et la
  liste blanche de Caddy sont comparés aux routes du code, dans les deux sens.
- `default_theme: "random"` : la page de connexion tire un thème au sort à chaque chargement.
- En-tête du lecteur : les copies (Cc) et copies cachées (Cci) s'affichent sous le destinataire, trois
  adresses au plus, la liste entière restant dans le bloc « i ».
- Déploiement derrière nginx avec terminaison TLS, sauvegarde et restauration du volume de données.
- Publication de l'image sur un registre (`make image-publish`) : étiquettes « AAAAMMJJ-commit » et « latest »,
  version injectée dans le binaire et dans les étiquettes OCI, contrôles avant publication.
- **Bandeau d'anomalies structurelles** dans le lecteur : relève les incohérences entre ce qu'un message
  prétend être et sa fabrication (traçage des lecteurs sans lien de désabonnement, corps sans version texte,
  image sur un domaine nu, lien dont le texte annonce un autre domaine, punycode, nom d'expéditeur contenant
  une adresse étrangère, signature non validée). Aucun contrôle ne lit le contenu : ni marque, ni langue, ni
  mot-clé. Bandeau informatif seulement, avec un bouton « déplacer vers les indésirables » ; rien n'est classé
  ni déplacé automatiquement. Voir `SECURITY.md` § 9 ter, limites comprises.
- **Journal d'activité du compte**, chiffré pour le seul utilisateur (Réglages → Activité) : connexions réussies
  et **échouées**, refus de la limitation de débit, second facteur refusé, déconnexions, changement de mot de passe,
  usage de la clé de récupération, (dés)activation du TOTP, ajout/retrait d'une boîte mail, filtres modifiés — avec
  date, adresse IP et navigateur, conservés 30 jours. Un rappel à la connexion annonce la précédente et les échecs
  survenus depuis. Les échecs sont écrits compte fermé grâce à une paire de clés X25519 par compte (clé publique en
  clair, privée dans le fichier chiffré). Le journal **ne peut pas être effacé depuis l'interface** : un intrus
  qui détient le mot de passe effacerait ses propres traces. Seule la rotation à 30 jours retire des entrées.
  Voir `SECURITY.md` §9 bis, limites comprises.
- `user list` affiche en deuxième colonne le chemin du fichier chiffré du compte (sauvegarde ciblée, diagnostic).
- Documentation : `README.md`, `SECURITY.md`, `CONTRIBUTING.md`, cahier des charges, matrice de test (172 points),
  analyse fonction par fonction de RainLoop 1.17 dans `docs/audit-rainloop/`.
- `AGENTS.md` : règles de travail d'un agent ou d'un outil d'IA (aucune action sur de vraies boîtes, tout en
  conteneur, sources de RainLoop en lecture seule et non fiables, particularités de podman et de l'image distroless).
- `docs/architecture.md` : carte des paquets, chemin d'une requête, **invariants** que rien ne signale à la
  compilation (liste des gabarits, `session.Mu` non réentrant, `safeNext`/`safeBack`), chaîne de chiffrement de
  bout en bout, inventaire du répertoire de données.
- `docs/routes.md` : les 96 routes HTTP, avec paramètres, filtres de validation et codes de retour.

### Retiré
- Bouton « haut de page » du volet de lecture. Il ne pouvait pas fonctionner : le corps d'un message est
  servi dans un iframe dont le bac à sable n'accorde ni `allow-scripts` ni `allow-same-origin`, donc le
  défilement a lieu dans ce document et la page parente ne peut ni le lire ni le déplacer. Un bouton placé
  dans le corps échoue aussi, le bac à sable bloquant la navigation vers un fragment. `Home` ramène en
  haut. Conserver l'isolement l'a emporté sur l'agrément.

### Ajouté
- **Générateur de thème** (`make theme-new IMAGE=… NAME=…`) : déduit les 65 variables d'une image, garantit
  les contrastes WCAG par ajustement de luminosité, assombrit au besoin les bandes où se posent la colonne
  des dossiers et la barre du haut, et écrit une **page d'aperçu modifiable** — maquette de l'interface,
  un réglage par variable, contrastes recalculés en direct, `theme.css` final à copier. `docs/themes.md`
  documente les 65 variables, ce que chacune peint, et les deux emplacements possibles d'un thème.

### Modifié
- Le port d'écoute sur le poste de travail est réglable : `make up PORT=8090`, et de même pour `test-js`
  et `test-e2e`. Il était en dur dans quatre fichiers, ce qui rendait les contrôles JavaScript impossibles
  dès qu'un autre service occupait 8080.

### Corrigé
- `docs/routes.md` annonçait « 6 publiques, 90 sous session » là où son tableau en marque 13 et 83.
  Le nouveau test l'a relevé ; la répartition du tableau, elle, correspond bien au code.
- Mise à jour automatique des dépendances : elle échouait en silence depuis des semaines. `go-webdav`
  0.8 ajoute un paramètre d'options à `PutAddressObject` et à `RemoveAll` ; la compilation cassait, le
  script s'arrêtait comme prévu, et son compte rendu n'allait nulle part (voir ci-dessus). Les appels
  passent `nil` : aucune requête conditionnelle, donc le comportement d'avant.
- CI maison : les deux scripts de maintenance n'écrivaient rien sur la sortie standard, tout partant
  dans leur propre journal. Le fichier visé par la ligne de crontab restait donc vide, et une exécution
  réussie ne se distinguait pas d'une exécution qui n'avait jamais eu lieu. Ils y écrivent maintenant
  leur récapitulatif, et préviennent quand `WMAIL_MAJ_CONF` désigne un fichier absent.
- Photo d'un contact : la fiche affichait `<img src="#ZgotmplZ">` au lieu de l'image. `html/template` ne
  reconnaît pas le schéma `data:` dans un attribut `src` et remplace l'URL. Et sur une fiche sans photo,
  choisir un fichier ne montrait aucun aperçu, la zone n'étant rendue que s'il y avait déjà une image.
- Thèmes : dix variables déclarées par les cinq thèmes n'étaient câblées nulle part — la feuille de style
  gardait la couleur de `rainloop` en dur. Le thème sombre affichait donc une liste de messages sur fond
  blanc, des bandeaux gris clair sous du texte clair, et des séparateurs de dossiers vifs. Cinq autres
  couleurs étaient lues avec une valeur de repli sans qu'aucun thème ne les déclare, et `light` comme
  `dark` ignoraient les sept variables de la page de connexion. Deux tests ferment les deux sens.
- `dropMissingWallpaper` effaçait la couche d'image d'un thème **livré avec la sienne** : il ne cherchait
  l'image que dans `data_dir`, jamais dans le thème embarqué.
- Menu d'un message : « Ajouter aux contacts » était décalé de 7 px vers la droite. C'est la seule entrée
  qui soit un `<button>` dans un `<form>` — elle POSTe — et la règle de retrait ne visait que les liens.
- `make deps-update` ne mettait jamais rien à jour : le plan était calculé sur une entrée standard vide
  (`.deps.json` écrit, jamais lu), ce qui se lisait « aucune mise à jour éligible ». Le cron hebdomadaire
  annonçait donc un succès sans rien examiner. `quarantaine.py` refuse désormais une entrée vide.
- **Mot de passe ManageSieve perdu par le bouton « Test ».** Le champ du formulaire ne reportait pas la valeur
  saisie, contrairement à ceux d'IMAP et de SMTP : après un test, il revenait vide, et l'enregistrement suivant
  écrivait un mot de passe vide. Les filtres cessaient alors de fonctionner sans aucun message. Le champ reporte
  désormais sa valeur, le rappel « laissez vide pour conserver » réapparaît au réaffichage, et un identifiant
  ManageSieve sans mot de passe est refusé au lieu d'être enregistré (`accounts.err.sieve_password`).
- Liste : après une suppression, le volet rouvrait le voisin du message du dernier rendu complet, et non celui
  du message réellement affiché (`open_next` n'était pas mis à jour quand le volet se charge sans recharger la
  page). Le curseur clavier, perdu au rechargement, se repose désormais sur le message qui prend la place.
- Fichiers de `/static` servis avec l'empreinte de leur contenu dans l'adresse : une mise à jour arrive sans
  rechargement forcé du navigateur, et les adresses marquées sont gardées un an.
- Intégration continue : `govulncheck` utilise le dernier correctif de Go 1.26, et les contrôles jsdom ne
  terminent plus en échec sur le ménage de `node_modules` avec un moteur de conteneurs non rootless.

### Sécurité
- Chiffrement au repos (argon2id + XChaCha20-Poly1305), identifiants de connexion masqués par HMAC.
- Assainissement HTML, corps de message isolé (CSP sans script + bac à sable), pixels espions retirés.
- Jeton CSRF, cookie `__Host-` `SameSite=Strict`, en-têtes CSP/HSTS/Permissions-Policy, garde anti-SSRF,
  limitation de débit par IP et par identifiant.
- Tests de sécurité automatiques (message piégé, CSRF, SSRF, gestionnaires en ligne).
- `make build-dev`, appelé par les deux scripts de maintenance avant toute mesure : l'image de
  développement porte le compilateur, dont le correctif est épinglé dans le `Dockerfile`. Une image
  construite avant un changement de `GO_VERSION` faisait mesurer `govulncheck` sur un Go que le projet
  n'utilise plus — constaté le jour du passage en 1.26.12.
- La veille quotidienne de vulnérabilités n'envoyait aucun courriel avec `NOTIFIER=changes`, qui est la
  valeur livrée par `maj.env.exemple` : son `case` n'avait pas de branche pour ce nom, ni de branche par
  défaut. Cinq vulnérabilités atteignables ont ainsi été relevées chaque matin sans que personne en soit
  averti. `changes` vaut désormais `failures`, une valeur inconnue alerte quand même, l'absence de
  programme d'envoi se dit dans le journal, et `tools/maintenance/veille_test.go` fige cette table de
  vérité en lançant le script avec un `make` et un programme d'envoi factices.
- Go 1.26.12 et `golang.org/x/net` v0.64.0 : cinq avis, dont GO-2026-7052, GO-2026-7051, GO-2026-7039 et
  GO-2026-7037, étaient atteignables depuis l'analyse des formulaires, l'envoi CardDAV et la mise en forme
  des adresses internationales. Le correctif de la série 1.26 se prend à la main depuis que le `Dockerfile`
  épingle un numéro complet ; `make vuln` et la CI l'ont signalé le jour de sa parution.
- `golang.org/x/net` porté en v0.62.0 : GO-2026-6860 (complexité quadratique en fusionnant les nœuds de
  texte, `html.ParseFragment`) et GO-2026-6866 (transitions d'espace de noms au rendu du texte brut,
  `html.Render`). Les deux sont atteignables depuis `mailview.CollapseQuotes`, qui traite le HTML de
  chaque message reçu : la quarantaine de 5 jours a été levée pour ce cas (`make deps-update QUARANTAINE=0`).
