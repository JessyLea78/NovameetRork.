#!/usr/bin/env python3
"""Publie une mise à jour NovaMeet avec la chaîne du Build 40, sans étape manuelle.

Une seule commande :
    python3 ci/release.py --version 1.0.8 --build 41   # nouvelle version
    python3 ci/release.py --keep --build 40            # réédition de la version courante
    python3 ci/release.py --check                      # état des lieux, sans rien lancer

Le script : met à jour les numéros de version du projet, passe le préflight, pousse,
déclenche le workflow iOS (compilation, tests, signature, archive, export IPA), attend
la fin, extrait les preuves du journal et écrit un compte rendu dans ci-reports/.

Rien n'est jamais soumis à Apple : l'envoi TestFlight reste désactivé.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

RACINE = Path(__file__).resolve().parent.parent
PBX = RACINE / "ios-novameet/NovaMeet.xcodeproj/project.pbxproj"
RAPPORTS = RACINE / "ci-reports"
BRANCHE = os.environ.get("RELEASE_BRANCH", "")
DEPOT = os.environ.get("RELEASE_REPO", "JessyLea78/NovameetRork.")
WORKFLOW = "ios-build.yml"
BUNDLE = "app.rork.vfshalqd7dzrrfyc7qzi1"


# --------------------------------------------------------------------------- outils
def log(msg: str) -> None:
    print(msg, flush=True)


def jeton() -> str:
    for candidat in (os.environ.get("GH_TOKEN"), os.environ.get("GITHUB_TOKEN")):
        if candidat:
            return candidat.strip()
    for chemin in (Path.home() / ".gh_token", Path("/home/user/.gh_token")):
        if chemin.exists():
            return chemin.read_text().strip()
    raise SystemExit("jeton GitHub introuvable (GH_TOKEN ou ~/.gh_token)")


def gh(methode: str, chemin: str, corps: dict | None = None, brut: bool = False):
    url = chemin if chemin.startswith("https://") else f"https://api.github.com{chemin}"
    data = json.dumps(corps).encode() if corps is not None else None
    req = urllib.request.Request(url, data=data, method=methode)
    req.add_header("Authorization", f"Bearer {jeton()}")
    req.add_header("Accept", "application/vnd.github+json")
    if data:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            contenu = r.read()
            return contenu if brut else (json.loads(contenu) if contenu else {})
    except urllib.error.HTTPError as exc:
        raise RuntimeError(f"{methode} {chemin} -> {exc.code} : {exc.read()[:300].decode(errors='replace')}")


def git(*args: str, check: bool = True, capture: bool = True) -> subprocess.CompletedProcess:
    return subprocess.run(["git", *args], cwd=RACINE, check=check,
                          capture_output=capture, text=True)


# --------------------------------------------------------------------- versions
def _bloc_app() -> str:
    texte = PBX.read_text()
    for bloc in re.findall(r"isa = XCBuildConfiguration;.*?\n\t\t\};", texte, re.S):
        if f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE};" in bloc:
            return bloc
    raise SystemExit(f"configuration de {BUNDLE} introuvable dans le projet")


def version_courante() -> tuple[str, str]:
    bloc = _bloc_app()
    v = re.search(r"MARKETING_VERSION = ([^;]+);", bloc)
    b = re.search(r"CURRENT_PROJECT_VERSION = ([^;]+);", bloc)
    if not v or not b:
        raise SystemExit("versions absentes du projet")
    return v.group(1).strip(), b.group(1).strip()


def ecrire_version(version: str, build: str) -> None:
    texte = PBX.read_text()
    ancienne, ancien_build = version_courante()
    if ancienne != version:
        texte = texte.replace(f"MARKETING_VERSION = {ancienne};", f"MARKETING_VERSION = {version};")
    if ancien_build != build:
        texte = texte.replace(f"CURRENT_PROJECT_VERSION = {ancien_build};",
                              f"CURRENT_PROJECT_VERSION = {build};")
    PBX.write_text(texte)
    RAPPORTS.mkdir(exist_ok=True)
    (RAPPORTS / "version.json").write_text(json.dumps({
        "version": version, "build": build, "bundle": BUNDLE,
        "mis_a_jour": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}, indent=2) + "\n")
    log(f"versions : {ancienne} ({ancien_build}) -> {version} ({build})")


# -------------------------------------------------------------------- workflow
def preflight() -> None:
    r = subprocess.run(["bash", "ci/preflight.sh"], cwd=RACINE, capture_output=True, text=True)
    resume = [l for l in r.stdout.splitlines() if l.startswith("Résultat") or "ECHEC" in l.upper()]
    log("préflight : " + (" | ".join(resume[-3:]) or "aucune sortie"))
    if r.returncode != 0:
        raise SystemExit("préflight en échec : arrêt avant toute compilation")


def pousser(message: str) -> str:
    git("add", "-A")
    if git("diff", "--cached", "--quiet", check=False).returncode == 0:
        log("git : rien de nouveau à pousser")
    else:
        git("-c", "user.name=Arena Agent", "-c", "user.email=agent@arena.ai", "commit", "-q", "-m", message)
    distant = git("ls-remote", "origin", f"refs/heads/{BRANCHE}").stdout.split()
    if distant:
        git("fetch", "-q", "origin", distant[0])
        git("-c", "user.name=Arena Agent", "-c", "user.email=agent@arena.ai", "rebase", "-q", distant[0], check=False)
    git("push", "-q", "origin", f"HEAD:refs/heads/{BRANCHE}")
    return git("rev-parse", "--short", "HEAD").stdout.strip()


def declencher(envoyer: bool = False) -> int:
    gh("POST", f"/repos/{DEPOT}/actions/workflows/{WORKFLOW}/dispatches",
       {"ref": BRANCHE, "inputs": {"submit_testflight": bool(envoyer)}})
    log(f"workflow déclenché sur {BRANCHE} — envoi TestFlight : {'oui' if envoyer else 'non'}")
    return 0


def attendre(sha: str, minutes: int = 60) -> dict:
    fin = time.time() + minutes * 60
    run = None
    while time.time() < fin:
        runs = gh("GET", f"/repos/{DEPOT}/actions/runs?per_page=10")["workflow_runs"]
        for r in runs:
            if r["head_sha"].startswith(sha) and r["head_branch"] == BRANCHE:
                run = r
                break
        if run and run["status"] == "completed":
            return run
        time.sleep(30)
    raise SystemExit("délai dépassé : le workflow n'a pas terminé")


def journal(run_id: int) -> str:
    """Journal complet du run. Téléchargé par curl : l'API redirige vers un stockage
    signé, et le client HTTP de la bibliothèque standard renvoie alors 401."""
    import subprocess as sp
    jobs = gh("GET", f"/repos/{DEPOT}/actions/runs/{run_id}/jobs")["jobs"]
    texte = ""
    for job in jobs:
        url = f"https://api.github.com/repos/{DEPOT}/actions/jobs/{job['id']}/logs"
        r = sp.run(["curl", "-sL", "--max-time", "90", "-H", f"Authorization: Bearer {jeton()}", url],
                   capture_output=True)
        if r.returncode == 0 and r.stdout:
            texte += r.stdout.decode(errors="replace")
        else:
            log(f"journal du travail {job['id']} indisponible")
    return re.sub(r"\x1b\[[0-9;]*m", "", texte)


def _envoi_effectue(lignes: list[str]) -> str:
    """Un envoi TestFlight ne compte que s'il est constaté hors des lignes de script
    recopiées par GitHub (le workflow contient lui-même les mots « UPLOAD SUCCEEDED »)."""
    for ligne in lignes:
        if "UPLOAD SUCCEEDED" in ligne or "No errors uploading" in ligne:
            if "grep" in ligne or "echo \"" in ligne or "envoi_testflight" in ligne:
                continue
            return "effectué"
    return "aucun envoi"


def extraire(log_brut: str) -> dict:
    lignes = [re.sub(r"^\d{4}-\d\d-\d\dT[\d:.]+Z ", "", l) for l in log_brut.splitlines()]
    texte = "\n".join(lignes)
    preuve = re.search(r"== PREUVE IPA ==(.*?)== /PREUVE IPA ==", texte, re.S)
    tests = re.search(r"Test run with (\d+) tests? in \d+ suite[s]? (passed|failed)", texte)
    return {
        "compilation": "BUILD SUCCEEDED" in texte,
        "tests": tests.group(0) if tests else "résumé de tests absent",
        "archive": "ARCHIVE SUCCEEDED" in texte,
        "export": "EXPORT SUCCEEDED" in texte,
        "preflight": next((l for l in lignes if l.startswith("Résultat")), "préflight absent"),
        "preuve_ipa": preuve.group(1).strip() if preuve else "preuve IPA absente",
        "certificat": next((l for l in lignes if re.match(r"\s*0bis\)|^\s*2\) certificat créé", l)), ""),
        "profil": next((l for l in lignes if re.search(r"\b5\) profil", l)), ""),
        "coffre": next((l for l in lignes if "coffre" in l and "enregistré" in l), ""),
        "relais": next((l for l in lignes if "[relais]" in l), ""),
        "testflight": _envoi_effectue(lignes),
    }


def rapport(version: str, build: str, run: dict, info: dict) -> Path:
    RAPPORTS.mkdir(exist_ok=True)
    chemin = RAPPORTS / f"BUILD-{build}-{version}.md"
    lignes = [
        f"# Build {build} — version {version}",
        "",
        f"- Run : #{run['id']} — <{run['html_url']}>",
        f"- Commit : `{run['head_sha'][:7]}` — branche `{BRANCHE}`",
        f"- Bundle : `{BUNDLE}`",
        "",
        "| Contrôle | État |",
        "|---|---|",
        f"| Préflight | {info['preflight']} |",
        f"| Compilation | {'OK' if info['compilation'] else 'ÉCHEC'} |",
        f"| Tests | {info['tests']} |",
        f"| Archivage | {'OK' if info['archive'] else 'ÉCHEC'} |",
        f"| Export IPA | {'OK' if info['export'] else 'ÉCHEC'} |",
        f"| TestFlight | {info['testflight']} |",
        "",
        f"- Signature : {info['certificat'] or 'n/a'}",
        f"- Profil : {info['profil'] or 'n/a'}",
        f"- Coffre : {info['coffre'] or 'non écrit'}",
        f"- Relais d'export : {info['relais'] or 'sans objet'}",
        "",
        "## Preuve de l'IPA",
        "",
        "```",
        info["preuve_ipa"],
        "```",
        "",
    ]
    chemin.write_text("\n".join(lignes))
    return chemin


# ------------------------------------------------------------------------- main
def main() -> int:
    ap = argparse.ArgumentParser(description="Publier une mise à jour NovaMeet (chaîne Build 40).")
    ap.add_argument("--version", help="nouvelle version marketing, ex. 1.0.8")
    ap.add_argument("--build", help="nouveau numéro de build, ex. 41")
    ap.add_argument("--keep", action="store_true", help="rééditer la version courante sans la changer")
    ap.add_argument("--check", action="store_true", help="afficher l'état, ne rien lancer")
    ap.add_argument("--minutes", type=int, default=60, help="attente maximale du workflow")
    ap.add_argument("--rapport-de", type=int, help="réécrire le compte rendu d'un run déjà terminé")
    ap.add_argument("--testflight", action="store_true",
                    help="autoriser l'envoi TestFlight de l'IPA produit (sinon aucun envoi)")
    args = ap.parse_args()

    global BRANCHE
    version, build = version_courante()
    if not BRANCHE:
        BRANCHE = (git("rev-parse", "--abbrev-ref", "HEAD").stdout.strip() if (args.keep or args.check or args.rapport_de)
                   else f"release/{args.version or version}-build-{args.build or int(build) + 1}")
    log(f"état : {version} (build {build}) — bundle {BUNDLE} — branche {BRANCHE}")
    if args.rapport_de:
        run = gh("GET", f"/repos/{DEPOT}/actions/runs/{args.rapport_de}")
        info = extraire(journal(args.rapport_de))
        chemin = rapport(version, build, run, info)
        log(f"compte rendu : {chemin}")
        print(info["preuve_ipa"])
        return 0 if run.get("conclusion") == "success" else 1

    if args.check:
        preflight()
        log("prêt : relancer avec --version X.Y.Z --build N (ou --keep --build N)")
        return 0

    if args.keep:
        nouveau_version, nouveau_build = version, args.build or build
    else:
        if not args.version:
            raise SystemExit("--version est requis (ou --keep)")
        nouveau_version, nouveau_build = args.version, args.build or str(int(build) + 1)

    if not args.keep:
        existe = git("rev-parse", "--verify", "--quiet", f"refs/heads/{BRANCHE}", check=False).returncode == 0
        if not existe:
            git("checkout", "-q", "-b", BRANCHE)
            log(f"branche de version créée : {BRANCHE}")
        else:
            git("checkout", "-q", BRANCHE)
    ecrire_version(nouveau_version, nouveau_build)
    preflight()
    sha = pousser(f"build {nouveau_build} : version {nouveau_version}")
    log(f"poussé : {sha} — déclenchement du workflow")
    declencher(args.testflight)
    run = attendre(sha, args.minutes)
    log(f"run #{run['id']} : {run['conclusion']} — <{run['html_url']}>")
    info = extraire(journal(run["id"]))
    chemin = rapport(nouveau_version, nouveau_build, run, info)
    log(f"compte rendu : {chemin}")
    print(json.dumps({k: v for k, v in info.items() if k != "preuve_ipa"}, indent=2, ensure_ascii=False))
    if run["conclusion"] != "success" or not all((info["compilation"], info["archive"], info["export"])):
        log("la chaîne n'est pas allée au bout : voir le compte rendu")
        return 1
    git("add", str(chemin.relative_to(RACINE)))
    git("-c", "user.name=Arena Agent", "-c", "user.email=agent@arena.ai",
        "commit", "-q", "-m", f"compte rendu du build {nouveau_build} [{run['head_sha'][:7]}]", check=False)
    distant = git("ls-remote", "origin", f"refs/heads/{BRANCHE}").stdout.split()
    if distant:
        git("fetch", "-q", "origin", distant[0], check=False)
        git("-c", "user.name=Arena Agent", "-c", "user.email=agent@arena.ai", "rebase", "-q", distant[0], check=False)
    git("push", "-q", "origin", f"HEAD:refs/heads/{BRANCHE}", check=False)
    return 0


if __name__ == "__main__":
    sys.exit(main())
