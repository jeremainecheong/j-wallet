# Kubernetes

Kustomize manifests, added in phase 6: `base/` holds one Deployment per service plus the infrastructure,
`overlays/kind/` runs it on a local kind cluster, and `overlays/k3s-aws/` on a single EC2 instance running k3s.
