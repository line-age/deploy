# studio-agent

The Agent that answers [Lineage Studio](https://github.com/line-age/studio)'s chat: one pod
of `ghcr.io/line-age/studio-agent`, a Service inside the cluster and a volume for its chats.

It has no sign-in of its own, so this chart has no Ingress and gives it no address outside
the cluster. People reach it only through Studio's backend, which checks who is signed in:
point the [studio chart](../studio)'s `agentUrl` at this Service, and run both at the same
commit (the same `deploy-<commit>` tag), because Studio's frontend and the Agent share
contract files.

**It spends on a paid model.** Every question calls the model whose key is in the Secret, and
a search calls it many times. Put a spending limit on that key.

## Before installing

A Secret, its keys named as the Agent reads them:

```sh
kubectl create secret generic studio-agent \
  --from-literal=ANTHROPIC_API_KEY=<key> \
  --from-literal=STORE_TOKEN=<token> \
  --from-literal=STORE_CITE_TOKEN=<token>
```

| Key | What it is |
| --- | --- |
| `ANTHROPIC_API_KEY` | the model. Required |
| `STORE_TOKEN` | sent with every read of store; leave out for a store that takes none |
| `STORE_CITE_TOKEN` | a pipeline token of store's, for the one write: a finding a person pressed Propose on, kept by store as a candidate claim. Left out, Propose is off |
| `AGENT_OPENAI_API_KEY` | the early check whether a message is about the app. Left out, it is not asked |
| `LANGSMITH_API_KEY` | required with `tracing.enabled` |
| `LANGSMITH_AGENT_ID` | the agent traces are addressed to. Required with `tracing.enabled` when `tracing.agentId` is empty |

## Install

```sh
helm install studio-agent oci://ghcr.io/line-age/charts/studio-agent \
  --set storeUrl=http://store.<namespace>.svc \
  --set existingSecret=studio-agent \
  --set image.tag=deploy-<commit>
```

| Value | Default | What it is |
| --- | --- | --- |
| `storeUrl` | (required) | store: `https`, or `http://<service>.<namespace>.svc` inside the cluster. The Agent refuses to send its token in the clear anywhere else, and does not start |
| `existingSecret` | (required) | the Secret above |
| `image.tag` | the chart's `appVersion` | pin a `deploy-<commit>`, the same as Studio's |
| `search.corpusUrl` | `""` | Search reads the journals through corpus; with no address none is offered |
| `tracing.enabled`, `.agentId`, `.environment`, `.endpoint` | `false`, `""`, `""`, `""` | traces to LangSmith, addressed to an agent in an environment. With no `agentId` it is read from the Secret |
| `extraEnv` | `[]` | other settings of the Agent by name; one this chart sets itself, or any `LANGSMITH_` or `LANGCHAIN_` name, fails the render |
| `persistence.enabled`, `.size`, `.storageClass` | `true`, `1Gi`, `""` | the volume the chats are kept on |
| `networkPolicy.enabled`, `.from` | `true`, `[]` | who may call the Agent; empty admits nobody |
| `resources` | `{}` | idle it holds about 180 Mi |

## Who can call it

`networkPolicy.from` lists the pods that may: Studio's backend, and nothing else.

```yaml
networkPolicy:
  from:
    - podSelector:
        matchLabels:
          app.kubernetes.io/name: studio
          app.kubernetes.io/component: backend
```

That selector matches pods in the Agent's own namespace; add a `namespaceSelector` for a
backend in another, and the backend's `app.kubernetes.io/instance` where several run.

**This policy is the only thing between the Agent and a caller.** It does not keep out:

- anyone who may create a pod with those labels in that namespace, or port-forward to the
  Agent's pod: they can ask it, spend on the model and have it propose to store;
- anything at all, on a cluster network that does not enforce NetworkPolicy.

So give the namespace only to people who may do that. The policy limits who calls the Agent,
not what the Agent calls.

## Tracing

A trace holds what the Agent read from store, so it is off unless `tracing.enabled`, and
the LangSmith workspace must be private. The Agent's search runs untraced either way. The
one switch sets every tracing variable.

## What it keeps

`/app/.langgraph_api` holds every chat's state and a file of flags (ids of sections the
Agent struggled with). It holds what people asked and what was read from store: guard and
back up the volume as store's database is. The claim is kept on uninstall, and from Argo
CD's pruning.

The server is LangGraph's development server. So:

- **One pod, always.** `replicas` is fixed at 1 and a new version replaces the old pod
  (`Recreate`): two copies would each keep their own chats.
- **A new version cuts off answers in flight.** The person asks again.

The pod runs as user 10001 with a read-only root filesystem and no capabilities.

## Testing it

`ci/secret.yaml` is a stand-in Secret with made-up keys. CI installs the chart in kind with
`ci/values.yaml` and `ci/everything-on.yaml`, with no store behind it, and asks it nothing,
so no model is called. Not for real use.
