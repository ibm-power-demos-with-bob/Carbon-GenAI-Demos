Day N:

{{- if ne .UI_URL "" }}
{{- if eq .UI_STATUS "running" }}

- {{ .SERVICE_NAME }} is available to use at {{ .UI_URL }}.
{{- else }}

- {{ .SERVICE_NAME }} is unavailable to use. Please make sure the '@ID@' pod is running.
{{- end }}
{{- end }}
