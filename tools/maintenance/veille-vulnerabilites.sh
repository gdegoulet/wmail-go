#!/bin/sh
# Veille quotidienne : govulncheck sur le dépôt tel qu'il est, sans rien modifier.
# Une faille peut être publiée des semaines après la dernière mise à jour des dépendances :
# ce contrôle-là doit tourner même les jours où rien ne bouge.
#
# Courriel envoyé selon NOTIFIER : always, changes, failures (défaut), never. « changes » vaut
# « failures » ici : une vulnérabilité atteignable est le seul changement que cette veille constate.
# Mêmes réglages que maj-dependances.sh (DEPOT, DESTINATAIRE, EXPEDITEUR, MAILER, NOTIFIER, JOURNAL).

set -eu

ICI=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
DEPOT=${DEPOT:-$(CDPATH= cd -- "$ICI/../.." && pwd)}
if [ -n "${WMAIL_MAJ_CONF:-}" ] && [ ! -f "$WMAIL_MAJ_CONF" ]; then
	# Silence coupable : sans cet avertissement, un chemin erroné faisait tourner le script avec les
	# valeurs par défaut, donc sans destinataire ni clé SSH, et rien ne le disait.
	echo "réglages introuvables : $WMAIL_MAJ_CONF — valeurs par défaut utilisées" >&2
fi
if [ -n "${WMAIL_MAJ_CONF:-}" ] && [ -f "$WMAIL_MAJ_CONF" ]; then
	# Lu par le shell : une valeur à espaces non protégée par des guillemets serait prise pour une commande.
	sh -n "$WMAIL_MAJ_CONF" || { echo "réglages invalides : $WMAIL_MAJ_CONF (guillemets manquants ?)" >&2; exit 2; }
	. "$WMAIL_MAJ_CONF"
fi
# Projet compose distinct : l'automate ne doit pas toucher aux conteneurs ni aux volumes du webmail en service.
export COMPOSE_PROJECT_NAME=${COMPOSE_PROJECT_NAME:-wmail-go-ci}
DESTINATAIRE=${DESTINATAIRE:-wmail-go@degoulet.net}
EXPEDITEUR=${EXPEDITEUR:-wmail-go@$(hostname -f 2>/dev/null || hostname)}
MAILER=${MAILER:-"sendmail -t"}
NOTIFIER=${NOTIFIER:-failures}
JOURNAL=${JOURNAL:-"$DEPOT/.maj-dependances.log"}

cd "$DEPOT"
mkdir -p "$(dirname "$JOURNAL")" 2>/dev/null || true   # le dossier des journaux peut ne pas exister encore
RAPPORT=$(mktemp)
# Le rapport part aussi sur la sortie standard : une ligne de crontab qui redirige vers un fichier doit y
# trouver quelque chose. Sans cela le fichier restait vide, et une exécution réussie ne se distinguait pas
# d'une exécution qui n'avait jamais eu lieu.
trap 'cat "$RAPPORT" 2>/dev/null || true; rm -f "$RAPPORT"' EXIT

{
	printf '%s veille govulncheck (%s)\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$(git rev-parse --short HEAD)"
} | tee -a "$JOURNAL" >"$RAPPORT"

# L'image de développement porte le compilateur avec lequel on mesure. Sans cette reconstruction, un
# changement de GO_VERSION dans le Dockerfile restait sans effet ici, et la veille signalait chaque matin
# des avis déjà corrigés — ou pire, en manquait de nouveaux.
if ! make build-dev >>"$RAPPORT" 2>&1; then
	echo "reconstruction de l'image de développement impossible : mesure faite avec l'image existante" >>"$RAPPORT"
fi

if make vuln >>"$RAPPORT" 2>&1; then
	echo "aucune vulnérabilité atteignable" >>"$RAPPORT"
	etat=0
	sujet="[wmail-go] veille : aucune vulnérabilité atteignable"
else
	etat=1
	sujet="[wmail-go] VEILLE : vulnérabilité atteignable détectée"
fi
cat "$RAPPORT" >>"$JOURNAL"

envoyer=0
# « changes » vient de maj-dependances.sh, dont le fichier de réglages est partagé : la valeur livrée par
# maj.env.exemple est justement celle-là. Elle n'était pas reconnue ici, et le cas sans branche laissait
# envoyer=0 : la veille a trouvé cinq vulnérabilités atteignables sans jamais prévenir personne. Toute
# valeur inconnue prévient désormais au lieu de se taire — un réglage mal orthographié doit faire du bruit,
# pas éteindre l'alerte.
case "$NOTIFIER" in
	always) envoyer=1 ;;
	changes|failures) if [ "$etat" -eq 1 ]; then envoyer=1; fi ;;
	never) envoyer=0 ;;
	*)
		echo "NOTIFIER inconnu : $NOTIFIER — courriel envoyé quand même si une faille est atteignable" >&2
		if [ "$etat" -eq 1 ]; then envoyer=1; fi
		;;
esac

if [ "$envoyer" -eq 1 ] && ! command -v "${MAILER%% *}" >/dev/null 2>&1; then
	# Sans cette ligne, l'absence du programme d'envoi était indiscernable d'une absence d'alerte.
	echo "pas de programme d'envoi ($MAILER) : rapport seulement dans $JOURNAL" | tee -a "$JOURNAL" >&2
fi

if [ "$envoyer" -eq 1 ] && command -v "${MAILER%% *}" >/dev/null 2>&1; then
	{
		printf 'From: %s\nTo: %s\nSubject: %s\nContent-Type: text/plain; charset=utf-8\n\n' \
			"$EXPEDITEUR" "$DESTINATAIRE" "$sujet"
		cat "$RAPPORT"
	} | $MAILER || echo "envoi du courriel impossible" >>"$JOURNAL"
fi

exit "$etat"
