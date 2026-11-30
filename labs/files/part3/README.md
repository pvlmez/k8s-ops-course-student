# Part 3 lab files

One folder per lab, one namespace per lab (`lab11` ... `lab16`), so every
lab cleans up with a single `kubectl delete namespace labNN`.

The manifests carry no `namespace:` field on purpose - you choose it:

    kubectl create namespace lab12
    kubens lab12                      # or: kubectl config set-context --current --namespace lab12
    kubectl apply -f lab12-deployments/deployment.yaml

Images are pinned to the versions in versions.env (and pre-pulled in Lab 0).
