package discovery

import (
	"encoding/json"
	"log"
	"os"
	"strings"
	"time"
)

type jsonLogWriter struct {
	service string
}

func (w jsonLogWriter) Write(p []byte) (int, error) {
	msg := strings.TrimRight(string(p), "\n")
	rec := map[string]string{
		"ts":      time.Now().UTC().Format(time.RFC3339Nano),
		"service": w.service,
		"msg":     msg,
	}
	b, err := json.Marshal(rec)
	if err != nil {
		return os.Stdout.Write(p)
	}
	return os.Stdout.Write(append(b, '\n'))
}

// usarLogsJSON pone log.Printf en JSON cuando LOG_FORMAT=json o cuando
// el proceso corre dentro de Kubernetes (para Loki/Promtail).
func usarLogsJSON(serviceName string) {
	if os.Getenv("LOG_FORMAT") == "plain" {
		return
	}
	if os.Getenv("LOG_FORMAT") != "json" && os.Getenv("KUBERNETES_SERVICE_HOST") == "" {
		return
	}
	log.SetFlags(0)
	log.SetOutput(jsonLogWriter{service: InstanceID(serviceName)})
}
