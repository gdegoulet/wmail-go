// Package maintenance ne contient que ce test : les outils de maintenance sont des scripts shell, mais
// leur logique de notification a déjà été muette une fois en production, et un test vaut mieux qu'une
// relecture. Le script est lancé pour de vrai, avec « make » et le programme d'envoi remplacés par des
// leurres : rien ne sort de la machine, et aucun conteneur n'est démarré.
package maintenance

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// preparer installe un dépôt jetable, les leurres, et retourne le dossier de base.
func preparer(t *testing.T) (base string) {
	t.Helper()
	base = t.TempDir()
	depot := filepath.Join(base, "depot")
	binaires := filepath.Join(base, "bin")
	for _, d := range []string{filepath.Join(depot, "tools", "maintenance"), binaires, filepath.Join(base, "boite")} {
		if err := os.MkdirAll(d, 0o755); err != nil {
			t.Fatal(err)
		}
	}

	// Le script lit « git rev-parse » pour dater son rapport : il lui faut un dépôt, même vide.
	for _, args := range [][]string{
		{"init", "-q", "."},
		{"-c", "user.email=essai@local", "-c", "user.name=essai", "commit", "-q", "--allow-empty", "-m", "essai"},
	} {
		cmd := exec.Command("git", args...)
		cmd.Dir = depot
		if sortie, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("git %v : %v\n%s", args, err, sortie)
		}
	}

	source, err := os.ReadFile("veille-vulnerabilites.sh")
	if err != nil {
		t.Fatal(err)
	}
	cible := filepath.Join(depot, "tools", "maintenance", "veille-vulnerabilites.sh")
	if err := os.WriteFile(cible, source, 0o755); err != nil {
		t.Fatal(err)
	}

	// Le leurre de make note la cible appelée et ne rend le code demandé que pour « vuln » : une
	// reconstruction d'image n'a pas à échouer parce que govulncheck trouve quelque chose.
	ecrire(t, filepath.Join(binaires, "make"), `#!/bin/sh
echo "$1" >>"$BOITE/cibles"
if [ "$1" = vuln ]; then
	echo "sortie simulée de govulncheck"
	exit "${FAUX_MAKE_ETAT:-0}"
fi
exit 0
`)
	// Le programme d'envoi dépose le message dans un fichier au lieu de le remettre à un serveur.
	ecrire(t, filepath.Join(binaires, "sendmail"), "#!/bin/sh\ncat >>\"$BOITE/recus\"\n")
	return base
}

func ecrire(t *testing.T, chemin, contenu string) {
	t.Helper()
	if err := os.WriteFile(chemin, []byte(contenu), 0o755); err != nil {
		t.Fatal(err)
	}
}

// lancer exécute la veille et dit si un courriel est parti.
func lancer(t *testing.T, base, notifier string, vulnerable bool, mailer string) (courriel bool, sortie string) {
	t.Helper()
	boite := filepath.Join(base, "boite")
	recus := filepath.Join(boite, "recus")
	_ = os.Remove(recus)
	_ = os.Remove(filepath.Join(boite, "cibles"))

	etatMake := "0"
	if vulnerable {
		etatMake = "1"
	}
	depot := filepath.Join(base, "depot")
	cmd := exec.Command("sh", filepath.Join(depot, "tools", "maintenance", "veille-vulnerabilites.sh"))
	cmd.Env = append(os.Environ(),
		"PATH="+filepath.Join(base, "bin")+string(os.PathListSeparator)+os.Getenv("PATH"),
		"FAUX_MAKE_ETAT="+etatMake,
		"NOTIFIER="+notifier,
		"DEPOT="+depot,
		"JOURNAL="+filepath.Join(base, "journal.log"),
		"BOITE="+boite,
		"MAILER="+mailer,
	)
	brut, _ := cmd.CombinedOutput() // un code de sortie non nul est attendu quand make échoue
	if _, err := os.Stat(recus); err == nil {
		courriel = true
	}
	return courriel, string(brut)
}

// TestVeilleEnvoieSelonNotifier fige la table de vérité de l'alerte. Le cas « changes » est celui qui a
// manqué : c'est la valeur livrée par maj.env.exemple, elle n'avait pas de branche, et cinq
// vulnérabilités atteignables sont passées sans un seul courriel.
func TestVeilleEnvoieSelonNotifier(t *testing.T) {
	base := preparer(t)
	cas := []struct {
		notifier   string
		vulnerable bool
		attendu    bool
	}{
		{"changes", true, true},
		{"changes", false, false},
		{"failures", true, true},
		{"failures", false, false},
		{"always", true, true},
		{"always", false, true},
		{"never", true, false},
		{"never", false, false},
		// Une valeur inconnue ne doit pas éteindre l'alerte en silence.
		{"coquiile", true, true},
		{"coquiile", false, false},
	}
	for _, c := range cas {
		courriel, sortie := lancer(t, base, c.notifier, c.vulnerable, "sendmail -t")
		if courriel != c.attendu {
			t.Errorf("NOTIFIER=%s, vulnérable=%v : courriel=%v, attendu %v\n%s",
				c.notifier, c.vulnerable, courriel, c.attendu, sortie)
		}
	}
}

// TestVeilleSignaleLAbsenceDeProgrammeDEnvoi : sans sendmail, le silence ressemblait à « rien à signaler ».
func TestVeilleSignaleLAbsenceDeProgrammeDEnvoi(t *testing.T) {
	base := preparer(t)
	// Un nom absent du PATH plutôt que le retrait du leurre : l'image de développement embarque le
	// sendmail de busybox, qui tenterait une vraie connexion SMTP.
	courriel, sortie := lancer(t, base, "changes", true, "programme-d-envoi-absent -t")
	if courriel {
		t.Fatal("un courriel est parti sans programme d'envoi")
	}
	// Le message part sur la sortie d'erreur et dans le journal.
	journal, err := os.ReadFile(filepath.Join(base, "journal.log"))
	if err != nil {
		t.Fatal(err)
	}
	const attendu = "pas de programme d'envoi"
	if !strings.Contains(string(journal), attendu) {
		t.Errorf("le journal ne dit pas que l'envoi est impossible :\n%s\nsortie du script :\n%s", journal, sortie)
	}
}

// TestVeilleReconstruitLImageAvantDeMesurer : le compilateur est dans l'image de développement, et son
// numéro de correctif est épinglé dans le Dockerfile. Mesurer avec une image périmée revient à surveiller
// une version de Go que le projet n'utilise plus.
func TestVeilleReconstruitLImageAvantDeMesurer(t *testing.T) {
	base := preparer(t)
	if _, sortie := lancer(t, base, "never", false, "sendmail -t"); sortie == "" {
		t.Log("script muet")
	}
	cibles, err := os.ReadFile(filepath.Join(base, "boite", "cibles"))
	if err != nil {
		t.Fatal(err)
	}
	const attendu = "build-dev\nvuln\n"
	if string(cibles) != attendu {
		t.Errorf("cibles make appelées : %q, attendu %q", cibles, attendu)
	}
}
