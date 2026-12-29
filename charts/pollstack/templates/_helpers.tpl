{{/* Labels shared by every object. */}}
{{- define "pollstack.labels" -}}
app.kubernetes.io/name: pollstack
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
{{- end }}

{{/* Selector labels for one component. Call with (list . "vote"). */}}
{{- define "pollstack.selector" -}}
{{- $root := index . 0 -}}
app.kubernetes.io/name: pollstack
app.kubernetes.io/instance: {{ $root.Release.Name }}
app.kubernetes.io/component: {{ index . 1 }}
{{- end }}

{{/* Image reference for an app service. Call with (list . .Values.vote). */}}
{{- define "pollstack.image" -}}
{{- $root := index . 0 -}}
{{- $svc := index . 1 -}}
{{ $svc.image.repository }}:{{ $svc.image.tag | default $root.Values.image.tag }}
{{- end }}

{{/* Name of the Secret that holds POSTGRES_PASSWORD. */}}
{{- define "pollstack.secretName" -}}
{{- .Values.postgres.existingSecret | default (printf "%s-db" .Release.Name) -}}
{{- end }}

{{/* Postgres connection settings, shared by result, worker and postgres. */}}
{{- define "pollstack.dbEnv" -}}
- name: POSTGRES_DB
  value: {{ .Values.postgres.database | quote }}
- name: POSTGRES_USER
  value: {{ .Values.postgres.user | quote }}
- name: POSTGRES_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ include "pollstack.secretName" . }}
      key: POSTGRES_PASSWORD
{{- end }}

{{/* Pod security context for the app images, which run as uid 10001. */}}
{{- define "pollstack.podSecurity" -}}
runAsNonRoot: true
runAsUser: 10001
runAsGroup: 10001
seccompProfile:
  type: RuntimeDefault
{{- end }}

{{/* Container security context used by every container. */}}
{{- define "pollstack.containerSecurity" -}}
allowPrivilegeEscalation: false
capabilities:
  drop: ["ALL"]
{{- end }}
