# studio chart

Runs [Lineage Studio](https://github.com/line-age/studio): the frontend and the backend,
from the public images `ghcr.io/line-age/studio-frontend` and `ghcr.io/line-age/studio-backend`.

The backend is the only way in. The Ingress and the chart's main Service point at it; it
signs a person in with GitHub, serves the frontend's pages from the frontend's Service, and
passes `/store/*` to store with that person's token. Store decides who may sign in (its own
`github.teams`), so this chart has no list of people.

It doesn't include store or the Agent. Store is the [store chart](../store). The Agent spends
on a paid model and has no sign-in of its own; point `agentUrl` at one only if you run it.

## The chats database

With `agentUrl` set, the backend keeps each person's chats in a PostgreSQL database of its
own (16 or later), so one of `database.existingSecret` and `database.cnpgSecret` is required
then, and neither is used otherwise. The backend makes and updates its tables when it starts:

```sh
kubectl create secret generic studio-db \
  --from-literal=DATABASE_CONNECTION_STRING='Host=<host>;Port=5432;Database=<name>;Username=<user>;Password=<password>'
```

For a CloudNativePG cluster, make no Secret: set `database.cnpgSecret` to the `<cluster>-app` one
it writes.

It holds what people typed and answers read from store: back it up and guard it as store's
database is.

Upgrading from 0.1 with `agentUrl` set: make the Secret first, or the upgrade is refused.

## Install

A GitHub OAuth App, one per place Studio runs, owned by the organisation: Homepage URL
`publicUrl`, callback `publicUrl` plus `/auth/callback`. Put its id and secret in a Secret,
then install:

```sh
kubectl create secret generic studio-github \
  --from-literal=GITHUB_CLIENT_ID=<id> --from-literal=GITHUB_CLIENT_SECRET=<secret>

helm install studio oci://ghcr.io/line-age/charts/studio \
  --set publicUrl=https://studio.example.org \
  --set storeUrl=http://store.store.svc \
  --set github.existingSecret=studio-github \
  --set image.tag=sha-<studio commit> \
  --set frontend.mapbox.token=pk.<public token>
```

## The key ring

The backend encrypts every session cookie with ASP.NET Core Data Protection keys kept in
`/keys`. They must outlive a restart, or everyone is signed out, so by default the chart
makes a small PersistentVolumeClaim for them, kept on uninstall (`helm.sh/resource-policy:
keep`). With a ReadWriteOnce claim the backend runs one replica and is replaced with the
`Recreate` strategy; more replicas need the key ring kept and ReadWriteMany, and the chart
refuses otherwise, persistence off included, since each replica would then make its own keys
and sign-in would fail whenever a request reached another pod. With `existingClaim`, set
`accessModes` to that claim's modes: the chart cannot see the claim, and reads `accessModes`
to choose the strategy and the replica limit.

The keys are written unencrypted, readable by the backend's user and, through `fsGroup`, its
group. Treat the volume and any backup of it as credentials: with the keys, a session cookie
can be decrypted, and the cookie holds the person's GitHub token. Deleting them signs everyone
out at once.

## Values

| Value | Default | What it is |
| --- | --- | --- |
| `publicUrl` | (required) | Studio's address as a browser sees it, origin only, `https` |
| `storeUrl` | (required) | store from inside the cluster |
| `agentUrl` | `""` | the Agent; empty means `/agent/*` is 404 |
| `database.existingSecret`, `.connectionStringKey` | `""`, `DATABASE_CONNECTION_STRING` | Secret with the chats database's connection string; this or the next is required with `agentUrl` |
| `database.cnpgSecret` | `""` | the `<cluster>-app` Secret CloudNativePG writes, instead |
| `github.existingSecret` | (required) | Secret with the OAuth App's id and secret |
| `github.clientIdKey`, `.clientSecretKey` | `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET` | its keys |
| `github.revokeTimeoutSeconds` | `""` | how long Sign out waits for GitHub; the backend's default is 3 |
| `image.tag` | the chart's `appVersion` (`main`) | one tag for both images; pin `sha-<commit>` |
| `backend.image.repository`, `frontend.image.repository` | `ghcr.io/line-age/studio-backend`, `-frontend` | |
| `backend.keyRing.persistence.*` | on, `64Mi`, `ReadWriteOnce` | `existingClaim`, `storageClass`, `accessModes` (with `existingClaim`, that claim's modes), `size` |
| `frontend.mapbox.token` | `""` | the public (`pk.`) Mapbox token, or `frontend.mapbox.existingSecret` and `.tokenKey` |
| `frontend.storeNetwork` | `""` | the network Studio opens on; empty is Studio's default |
| `service.type`, `.port` | `ClusterIP`, `80` | |
| `ingress.*` | off | standard Ingress to the backend: `className`, `annotations`, `hosts`, `tls` |
| `backend.replicaCount`, `frontend.replicaCount`, `*.resources`, `nodeSelector`, `tolerations`, `affinity` | | as usual |

The backend runs as uid 1654 (the .NET image's `APP_UID`) and the frontend as 101 (nginx),
both with a read-only root filesystem and no capabilities.

## Testing it

`ci/github.yaml` is a stand-in Secret with made-up values and `ci/database.yaml` a throwaway
PostgreSQL; CI installs the chart against them with `ci/values.yaml` and `ci/everything-on.yaml`, with no store behind it. Not for real use.
