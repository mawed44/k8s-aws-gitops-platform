# Dépôt GitOps de la plateforme

Tout ce qui tourne dans le cluster est décrit ici. **Argo CD** lit ce dossier
et applique son contenu automatiquement : on ne modifie jamais le cluster à la
main, on modifie Git.

## Organisation : réutilisable d'un côté, environnement de l'autre

```
gitops/
├── apps/            Catalogue : une Application Argo CD par composant (app-of-apps)
├── components/      RÉUTILISABLE : aucune IP, aucun domaine, aucun secret
│   ├── keycloak/base/            manifestes kustomize (Keycloak + PostgreSQL + realm)
│   ├── platform-config/base/     ClusterIssuers, RBAC OIDC, politiques d'admission
│   └── <chart>/values.yaml       valeurs Helm génériques (traefik, dex, loki...)
└── envs/
    └── lab/         PROPRE À L'ENVIRONNEMENT "lab" (EIP 18.168.180.31)
        ├── keycloak/             overlay : base + Ingress + URLs + secret chiffré
        ├── platform-config/      overlay : base + Ingress d'Argo CD
        └── <chart>/              values.yaml (domaine, IP, EFS) + secrets chiffrés
```

| Type de composant | Outil | Mécanisme de réutilisation |
|---|---|---|
| Manifestes écrits pour le projet (Keycloak, RBAC, politiques…) | **kustomize** | `base` (générique) + `overlay` par environnement (patches, ressources en plus) |
| Logiciels tiers (Traefik, cert-manager, Prometheus…) | **Helm** (chart officiel) | Deux fichiers de valeurs superposés : `components/<x>/values.yaml` puis `envs/lab/<x>/values.yaml` |
| Secrets | **Sealed Secrets** | Toujours dans `envs/<env>/` : chiffrés avec la clé du cluster de cet environnement |

Toutes les données propres au lab (domaine `*.18-168-180-31.sslip.io`, IP
publique, identifiant EFS) se trouvent **uniquement** dans `envs/lab/`.
Vérification :

```bash
grep -rln "sslip\|18\.168\.180\.31\|fs-0bcc" gitops | grep -v envs/lab   # → aucun résultat
```

## Comment Argo CD assemble un composant

Exemple pour dex (`apps/45-dex.yaml`) :

```yaml
sources:
  - repoURL: <ce dépôt>
    ref: values                                # donne accès aux fichiers de valeurs
  - repoURL: <ce dépôt>
    path: gitops/envs/lab/dex                  # secret chiffré (kustomize)
  - repoURL: https://charts.dexidp.io          # chart officiel, version figée
    chart: dex
    helm:
      valueFiles:
        - $values/gitops/components/dex/values.yaml   # 1. générique
        - $values/gitops/envs/lab/dex/values.yaml     # 2. lab (prioritaire)
```

## Ajouter un environnement (ex. « prod »)

1. Copier `envs/lab/` vers `envs/prod/`.
2. Y remplacer le domaine, l'IP et l'identifiant EFS.
3. Rechiffrer les secrets pour le cluster de prod (`scripts/seal-*.sh`).
4. Faire pointer les Applications (ou une copie de `apps/`) sur `envs/prod/`.

`components/` ne change pas : c'est le code réutilisable.

## Ajouter un composant

1. Valeurs génériques dans `components/<nom>/values.yaml` (ou une `base` kustomize).
2. Valeurs propres au lab dans `envs/lab/<nom>/`.
3. Une Application `apps/<vague>-<nom>.yaml`, ajoutée à `apps/kustomization.yaml`.
4. Si le chart vient d'un nouveau dépôt Helm : l'ajouter aux `sourceRepos` du
   projet `platform` (`apps/00-project-platform.yaml`).

## Vérifier avant de pousser

```bash
kubectl kustomize gitops/apps                 # catalogue
kubectl kustomize gitops/envs/lab/keycloak    # un overlay
```
