{{- define "allmaps.name" -}}
{{- .Chart.Name | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "allmaps.fullname" -}}
{{- if contains .Chart.Name .Release.Name }}
{{- .Release.Name | trunc 50 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name .Chart.Name | trunc 50 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{- define "allmaps.tag" -}}
{{- required "image.tag is required: a deploy-<commit> tag published by line-age/allmaps" .Values.image.tag }}
{{- end }}

{{- define "allmaps.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
{{ include "allmaps.selectorLabels" . }}
app.kubernetes.io/version: {{ include "allmaps.tag" . | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: lineage
{{- end }}

{{- define "allmaps.selectorLabels" -}}
app.kubernetes.io/name: {{ include "allmaps.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "allmaps.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "allmaps.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/* The seven services: what each runs, what it needs, and how to tell it is up. The two
     workerd images carry their own entrypoint. */}}
{{- define "allmaps.services" -}}
editor: {command: [node, build], origin: true, probe: {httpGet: {path: /favicon.png, port: http}}}
viewer: {command: [node, build], origin: true, probe: {httpGet: {path: /triangle.svg, port: http}}}
rest: {command: [node, dist/node.js], api: true, probe: {httpGet: {path: /, port: http}}}
annotations: {command: [node, dist/node.js], api: true, probe: {httpGet: {path: /, port: http}}}
live: {command: [node, dist/index.js], api: true, probe: {httpGet: {path: /, port: http}}}
tileserver: {worker: true, probe: {httpGet: {path: /, port: http}}}
# Preview has no page that costs nothing to make.
preview: {worker: true, probe: {tcpSocket: {port: http}}}
{{- end }}

{{- define "allmaps.url" -}}
{{- $url := required (printf "urls.%s is required: its address as a browser sees it, origin only" .service) (index .root.Values.urls .service) }}
{{- if not (regexMatch "^https?://[^/]+$" $url) }}
{{- fail (printf "urls.%s must be an origin, such as https://%s.example.org, with no path or trailing slash; it is %s" .service .service $url) }}
{{- end }}
{{- $url }}
{{- end }}

{{- define "allmaps.host" -}}
{{- (urlParse (include "allmaps.url" .)).host | splitList ":" | first }}
{{- end }}

{{- define "allmaps.cookieDomain" -}}
{{- $domain := required "auth.cookieDomain is required: the domain the editor, REST and Live share" .Values.auth.cookieDomain }}
{{- range $s := list "editor" "rest" "live" }}
{{- $host := include "allmaps.host" (dict "root" $ "service" $s) }}
{{- if not (or (eq $host $domain) (hasSuffix (printf ".%s" $domain) $host)) }}
{{- fail (printf "urls.%s is not under auth.cookieDomain (%s), so signing in would not reach it" $s $domain) }}
{{- end }}
{{- end }}
{{- $domain }}
{{- end }}

{{- define "allmaps.databaseEnv" -}}
- name: DATABASE_URL
  valueFrom:
    secretKeyRef:
      name: {{ required "database.existingSecret is required: a Secret holding the PostGIS connection URL" .Values.database.existingSecret }}
      key: {{ .Values.database.urlKey }}
{{- end }}

{{/* Every service insists on every address, whether or not it uses it. */}}
{{- define "allmaps.commonEnv" -}}
- {name: PORT, value: "8080"}
# Required by the settings check, and read by nothing.
- {name: NODE_VERSION, value: "24"}
{{- range $env, $service := dict "VIEWER" "viewer" "REST" "rest" "ANNOTATIONS" "annotations" "LIVE" "live" "TILE_SERVER" "tileserver" "TILE_VIEWER" "tileserver" "PREVIEW" "preview" }}
- name: PUBLIC_{{ $env }}_BASE_URL
  value: {{ include "allmaps.url" (dict "root" $ "service" $service) | quote }}
{{- end }}
{{- end }}

{{/* REST, Annotations and Live all read sessions; only REST signs people in. */}}
{{- define "allmaps.apiEnv" -}}
{{- $auth := .root.Values.auth }}
{{- $secret := required "auth.existingSecret is required: a Secret holding the session secret, the Live token and the GitHub OAuth App" $auth.existingSecret }}
{{- $origins := list (include "allmaps.url" (dict "root" .root "service" "editor")) (include "allmaps.url" (dict "root" .root "service" "viewer")) }}
{{- include "allmaps.databaseEnv" .root }}
- name: BETTER_AUTH_URL
  value: {{ include "allmaps.url" (dict "root" .root "service" "rest") | quote }}
- name: BETTER_AUTH_SECRET
  valueFrom:
    secretKeyRef: {name: {{ $secret }}, key: {{ $auth.sessionSecretKey }}}
- name: BETTER_AUTH_COOKIE_PREFIX
  value: {{ $auth.cookiePrefix | quote }}
- name: BETTER_AUTH_COOKIE_DOMAIN
  value: {{ include "allmaps.cookieDomain" .root | quote }}
- name: BETTER_AUTH_TRUSTED_ORIGINS
  value: {{ concat $origins $auth.extraTrustedOrigins | uniq | join "," | quote }}
{{- if ne .service "annotations" }}
- name: LIVE_INTERNAL_TOKEN
  valueFrom:
    secretKeyRef: {name: {{ $secret }}, key: {{ $auth.liveTokenKey }}}
{{- end }}
{{- if and (eq .service "rest") $auth.github.enabled }}
- name: GITHUB_CLIENT_ID
  valueFrom:
    secretKeyRef: {name: {{ $secret }}, key: {{ $auth.github.clientIdKey }}}
- name: GITHUB_CLIENT_SECRET
  valueFrom:
    secretKeyRef: {name: {{ $secret }}, key: {{ $auth.github.clientSecretKey }}}
{{- end }}
{{- end }}

{{/* Pod settings shared by the Deployments and the migration Job. */}}
{{- define "allmaps.podCommon" -}}
automountServiceAccountToken: false
{{- with .Values.imagePullSecrets }}
imagePullSecrets:
  {{- toYaml . | nindent 2 }}
{{- end }}
securityContext:
  {{- toYaml .Values.podSecurityContext | nindent 2 }}
{{- with .Values.nodeSelector }}
nodeSelector:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with .Values.affinity }}
affinity:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with .Values.tolerations }}
tolerations:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- end }}
