package web

import (
	"fmt"
	"os"
	"regexp"
	"slices"
	"sort"
	"strconv"
	"strings"
	"testing"
)

// docs/routes.md se tient à la main. Rien n'échouait quand une route était ajoutée sans l'y inscrire, et le
// document se serait écarté du code sans bruit — c'est ce qui arrive à toute documentation qu'aucun test ne
// garde. Ce fichier compare les deux listes, dans les deux sens.
//
// La source du côté code est le texte de server.go, et non le routeur construit : http.ServeMux n'expose pas
// ses motifs. Relire le fichier est grossier, mais c'est exactement ce que relit un humain.

var (
	// Le troisième groupe dit comment le gestionnaire est posé : « s.auth(… » marque une route sous
	// session. C'est la seule différence qui compte pour la colonne « Accès » du document.
	reEnregistrement = regexp.MustCompile(`mux\.Handle(?:Func)?\("(GET|POST|PUT|DELETE|HEAD) ([^"]+)",\s*(\S*)`)
	reLigneRecap     = regexp.MustCompile(`^\| (\d+) \| (GET|POST|PUT|DELETE|HEAD) \| ` + "`" + `([^` + "`" + `]+)` + "`" + ` \| (public|session) \|$`)
	reTotal          = regexp.MustCompile(`\*\*(\d+) routes\*\* : (\d+) publiques, (\d+) sous session`)
)

// routesDuCode lit les motifs enregistrés dans Server.Handler(), et pour chacun si le gestionnaire passe
// par s.auth.
func routesDuCode(t *testing.T) (routes []string, publique map[string]bool) {
	t.Helper()
	src, err := os.ReadFile("server.go")
	if err != nil {
		t.Fatal(err)
	}
	publique = map[string]bool{}
	for _, m := range reEnregistrement.FindAllStringSubmatch(string(src), -1) {
		// « /{$} » est le motif Go 1.22 de la racine exacte ; le document l'écrit « / », qui se lit.
		r := m[1] + " " + strings.Replace(m[2], "/{$}", "/", 1)
		routes = append(routes, r)
		publique[r] = !strings.HasPrefix(m[3], "s.auth(")
	}
	sort.Strings(routes)
	return routes, publique
}

// routesDuDocument lit le tableau récapitulatif de docs/routes.md, en vérifiant au passage que sa
// numérotation ne saute pas : c'est elle qui donne le compte annoncé en tête de fichier.
func routesDuDocument(t *testing.T) (routes []string, publique map[string]bool, publiques, sessions int) {
	t.Helper()
	doc, err := os.ReadFile("../../docs/routes.md")
	if err != nil {
		t.Fatal(err)
	}
	attendu := 1
	publique = map[string]bool{}
	for _, ligne := range strings.Split(string(doc), "\n") {
		m := reLigneRecap.FindStringSubmatch(strings.TrimRight(ligne, "\r"))
		if m == nil {
			continue
		}
		if n, _ := strconv.Atoi(m[1]); n != attendu {
			t.Errorf("récapitulatif : ligne numérotée %s, attendu %d", m[1], attendu)
		}
		attendu++
		r := m[2] + " " + m[3]
		routes = append(routes, r)
		publique[r] = m[4] == "public"
		if m[4] == "public" {
			publiques++
		} else {
			sessions++
		}
	}
	sort.Strings(routes)
	return routes, publique, publiques, sessions
}

func TestRoutesDocumenteesCorrespondentAuCode(t *testing.T) {
	code, publiqueCode := routesDuCode(t)
	doc, publiqueDoc, publiques, sessions := routesDuDocument(t)
	if len(code) == 0 || len(doc) == 0 {
		t.Fatalf("lecture vide : %d routes dans le code, %d dans le document", len(code), len(doc))
	}

	manquantes := diff(code, doc)
	surnumeraires := diff(doc, code)
	for _, r := range manquantes {
		t.Errorf("route %q servie par le code, absente du récapitulatif de docs/routes.md", r)
	}
	for _, r := range surnumeraires {
		t.Errorf("route %q listée dans docs/routes.md, plus servie par le code", r)
	}

	// La colonne « Accès » est la partie du document qui engage la sécurité : une route annoncée « session »
	// alors que le code ne l'enveloppe pas dans s.auth est une promesse fausse, et l'inverse trompe qui
	// cherche la surface publique.
	for _, r := range code {
		if slices.Contains(doc, r) && publiqueCode[r] != publiqueDoc[r] {
			t.Errorf("route %q : le code la sert %s, docs/routes.md l'annonce %s",
				r, acces(publiqueCode[r]), acces(publiqueDoc[r]))
		}
	}

	// Le compte annoncé en tête et en pied de document doit suivre le tableau, sans quoi la phrase
	// « référence exhaustive des N routes » devient fausse sans que rien ne le dise.
	doc_, err := os.ReadFile("../../docs/routes.md")
	if err != nil {
		t.Fatal(err)
	}
	texte := string(doc_)
	m := reTotal.FindStringSubmatch(texte)
	if m == nil {
		t.Fatal("phrase de total introuvable dans docs/routes.md (« **N routes** : P publiques, S sous session »)")
	}
	total, pub, sess := atoi(t, m[1]), atoi(t, m[2]), atoi(t, m[3])
	if total != len(doc) || pub != publiques || sess != sessions {
		t.Errorf("total annoncé %d (%d publiques, %d sous session), tableau %d (%d, %d)",
			total, pub, sess, len(doc), publiques, sessions)
	}
	if entete := fmt.Sprintf("**%d routes**", len(doc)); !strings.Contains(texte, entete) {
		t.Errorf("l'en-tête de docs/routes.md n'annonce pas %s", entete)
	}

	// La configuration Caddy ne laisse passer que ces chemins : elle doit suivre le même tableau.
	verifierCaddy(t, doc)
}

// verifierCaddy vérifie que deploy/caddy/wmail-go.caddy laisse passer chaque chemin du récapitulatif, et
// rien de plus. Un chemin oublié devient une page blanche derrière le relais, sans trace côté application :
// la requête ne lui parvient jamais. Un chemin de trop rouvre une surface que la liste prétend fermer.
//
// Seule la partie du fichier comprise entre les deux repères est lue : ce qui est écrit autour (ACME,
// robots.txt, favicon) relève du relais et non de l'application.
func verifierCaddy(t *testing.T, routes []string) {
	t.Helper()
	conf, err := os.ReadFile("../../deploy/caddy/wmail-go.caddy")
	if err != nil {
		t.Fatal(err)
	}
	const repereDebut, repereFin = "# >>> chemins servis par wmail-go", "# <<< chemins servis par wmail-go"
	i := strings.Index(string(conf), repereDebut)
	j := strings.Index(string(conf), repereFin)
	if i < 0 || j < i {
		t.Fatalf("repères %q et %q introuvables dans deploy/caddy/wmail-go.caddy", repereDebut, repereFin)
	}
	autorises := map[string]bool{}
	for _, ligne := range strings.Split(string(conf)[i:j], "\n") {
		ligne = strings.TrimSpace(ligne)
		if !strings.HasPrefix(ligne, "path ") {
			continue
		}
		for _, p := range strings.Fields(strings.TrimPrefix(ligne, "path ")) {
			autorises[p] = true
		}
	}
	if len(autorises) == 0 {
		t.Fatal("aucune directive « path » entre les repères de deploy/caddy/wmail-go.caddy")
	}

	// Un motif « /prefixe/* » couvre les routes à variable : /accounts/{id}/edit, /themes/{nom}/{fichier},
	// et l'arborescence sous /static/.
	couvre := func(motif, chemin string) bool {
		if motif == chemin {
			return true
		}
		return strings.HasSuffix(motif, "*") && strings.HasPrefix(chemin, strings.TrimSuffix(motif, "*"))
	}
	utilises := map[string]bool{}
	for _, r := range routes {
		chemin := strings.SplitN(r, " ", 2)[1]
		trouve := false
		for motif := range autorises {
			if couvre(motif, chemin) {
				utilises[motif], trouve = true, true
			}
		}
		if !trouve {
			t.Errorf("chemin %q servi par l'application, bloqué par deploy/caddy/wmail-go.caddy", chemin)
		}
	}
	for motif := range autorises {
		if !utilises[motif] {
			t.Errorf("motif %q autorisé par Caddy, mais plus servi par l'application", motif)
		}
	}
}

func acces(public bool) string {
	if public {
		return "publique"
	}
	return "sous session"
}

func diff(a, b []string) []string {
	var out []string
	for _, x := range a {
		if !slices.Contains(b, x) {
			out = append(out, x)
		}
	}
	return out
}

func atoi(t *testing.T, s string) int {
	t.Helper()
	n, err := strconv.Atoi(s)
	if err != nil {
		t.Fatal(err)
	}
	return n
}
