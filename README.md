# kube-infra

Dépôt **infrastructure** du projet Kube : environnement AWS (Terraform), provisionnement
du cluster Kubernetes (Ansible) et composants de plateforme (GitOps / Argo CD).

> L'application est gérée dans des dépôts séparés : `sample-app` (code + CI) et
> `kube-app-gitops` (chart Helm + overlays kustomize).

## Structure

| Dossier | Rôle |
|---|---|
| `bootstrap/` | Crée le bucket S3 du state Terraform (exécuté une seule fois, state local) |
| `terraform/modules/` | Modules réutilisables : `network`, `security`, `efs`, `compute`, `scheduler` |
| `terraform/envs/lab/` | Environnement « lab » qui assemble les modules |
| `ansible/` | Installation du cluster kubeadm (connexion via AWS SSM, sans SSH) |
| `gitops/` | Manifests kustomize de la plateforme, réconciliés par Argo CD |
| `docs/` | Documentation : architecture, runbooks, choix techniques |

## Prérequis

- AWS CLI v2 + plugin Session Manager
- Terraform >= 1.10, Ansible (via WSL), kubectl, Helm
- Profil AWS `kube` : `aws login --profile kube --region eu-west-2`

## 1. Bootstrap du state Terraform (une seule fois)

```powershell
cd bootstrap
terraform init
terraform plan
terraform apply
```

Le bucket créé (`kube-tfstate-<account_id>-eu-west-2`) est versionné, chiffré,
privé et protégé contre la suppression (`prevent_destroy`).
