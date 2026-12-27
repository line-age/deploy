{{- define "studio-agent.name" -}}
{{- .Chart.Name | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "studio-agent.fullname" -}}
{{- if contains .Chart.Name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name .Chart.Name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{- define "studio-agent.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
{{ include "studio-agent.selectorLabels" . }}
app.kubernetes.io/version: {{ .Values.image.tag | default .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: lineage
{{- end }}

{{- define "studio-agent.selectorLabels" -}}
app.kubernetes.io/name: {{ include "studio-agent.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "studio-agent.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "studio-agent.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "studio-agent.claim" -}}
{{- .Values.persistence.existingClaim | default (printf "%s-state" (include "studio-agent.fullname" .)) }}
{{- end }}

{{- define "studio-agent.secret" -}}
{{- required "existingSecret is required: a Secret holding ANTHROPIC_API_KEY and the Agent's other keys" .Values.existingSecret }}
{{- end }}
