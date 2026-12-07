{{- define "test-platform.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "test-platform.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "test-platform.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/part-of: {{ include "test-platform.name" . }}
{{- end }}

{{- define "test-platform.selectorLabels" -}}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "test-platform.namespace" -}}
{{- default .Release.Namespace .Values.namespace.name -}}
{{- end }}

{{- define "test-platform.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (printf "%s-sa" (include "test-platform.fullname" .)) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "test-platform.secretName" -}}
{{- if .Values.secrets.existingSecret }}
{{- .Values.secrets.existingSecret }}
{{- else if .Values.secrets.secretName }}
{{- .Values.secrets.secretName }}
{{- else }}
{{- printf "%s-secrets" (include "test-platform.fullname" .) }}
{{- end }}
{{- end }}

{{- define "test-platform.secretStoreName" -}}
{{- default (printf "%s-store" (include "test-platform.fullname" .)) .Values.secrets.external.secretStore.name }}
{{- end }}


{{- define "test-platform.frontendServiceName" -}}
{{- default "frontend" .Values.frontend.service.name | trunc 63 | trimSuffix "-" -}}
{{- end }}

{{- define "test-platform.backendServiceName" -}}
{{- default "backend" .Values.backend.service.name | trunc 63 | trimSuffix "-" -}}
{{- end }}

{{- define "test-platform.mongodbServiceName" -}}
{{- default "mongodb" .Values.mongodb.service.name | trunc 63 | trimSuffix "-" -}}
{{- end }}
