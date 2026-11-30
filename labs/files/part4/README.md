# Part 4 lab files

As in Part 3: one namespace per lab (`lab17`, `lab18`, `lab20`), no
`namespace:` in the manifests - except where an object must live in a
specific namespace (Traefik, monitoring).

Lab 19's tickets each get their own namespace (`ticket-1` ... `ticket-8`) and
are started with `lab19-troubleshooting/tickets.sh`.

Lab 17 needs the Gateway API CRDs and Traefik. If an attendee fell behind:
    ~/course/scripts/install-gateway.sh
