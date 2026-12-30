# allmaps

Runs Lineage's self-hosted [Allmaps](https://github.com/line-age/allmaps): the Editor people
georeference maps in, the Live, REST and Annotations APIs behind it, the Viewer, and the Tile
Server and Preview, which draw warped maps for QGIS and for thumbnails. A Job migrates the
database before each install and upgrade.

It does not run a database or an image server. Scans come from any IIIF image server the
browser and the Tile Server can both reach; the Tile Server and Preview need it to serve JPEG.

## Before you install

- **Seven addresses**, one for each of `urls`, all of them resolving **from inside the cluster
  as well**: the Tile Server and Preview read annotations over them, and REST passes writes to
  Live over them.
- **A domain of their own.** The session cookie is set on `auth.cookieDomain`, which the
  editor, REST and Live must share, and the browser sends it to everything else under that
  domain too. Use `editor.allmaps.example.org` and `allmaps.example.org`, not
  `allmaps-editor.example.org` and `example.org`.
- **PostgreSQL with PostGIS**, and a Secret with its URL. The first migration creates the
  extension if the user may; otherwise create it yourself first.
- **A GitHub OAuth App** whose callback is `urls.rest` plus `/auth/callback/github`.
- **A Secret** with `BETTER_AUTH_SECRET` (`openssl rand -base64 32`), `LIVE_INTERNAL_TOKEN`
  (`openssl rand -hex 32`), `GITHUB_CLIENT_ID` and `GITHUB_CLIENT_SECRET`.

## Install

```yaml
# values.yaml
image:
  tag: deploy-0123abc
urls:
  editor: https://editor.allmaps.example.org
  viewer: https://viewer.allmaps.example.org
  rest: https://api.allmaps.example.org
  annotations: https://annotations.allmaps.example.org
  live: https://live.allmaps.example.org
  tileserver: https://tiles.allmaps.example.org
  preview: https://preview.allmaps.example.org
database:
  existingSecret: allmaps-db
auth:
  existingSecret: allmaps-auth
  cookieDomain: allmaps.example.org
ingress:
  enabled: true
```

```sh
helm install allmaps oci://ghcr.io/line-age/charts/allmaps -f values.yaml
```

[values.yaml](values.yaml) describes every setting.

## Good to know

- **Who may edit.** Anyone can look. Anyone with a GitHub account can edit: Allmaps checks no
  organization or team. Until it does, limit who can reach it.
- **Choose addresses for keeps.** Annotations carry `urls.annotations` in their ids, and other
  people link to them.
- **Live runs one replica**, and is replaced by stopping the old pod first, so an upgrade
  interrupts editing for a few seconds. The Editor reconnects by itself.
- **The Ingress must pass websockets** to Live.
- **Fonts still come from allmaps.org**, and the modern map from whichever provider `basemap`
  names, so the browser needs the internet.
- **Nothing is cached** by the Tile Server or Preview beyond the browser. Put a caching proxy
  in front if they are busy.
