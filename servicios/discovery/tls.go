package discovery

import (
	"crypto/tls"
	"crypto/x509"
	"fmt"
	"log"
	"os"
	"path/filepath"

	"google.golang.org/grpc/credentials"
)

// CertDir es el directorio donde Kubernetes monta el Secret de mTLS.
// Misma ruta que el lab de clase (K8_Lab): /etc/ssl/certs/grpc
// con tls.crt, tls.key y ca.crt.
func CertDir() string {
	if d := os.Getenv("TLS_CERT_DIR"); d != "" {
		return d
	}
	return ""
}

func tlsEnabled() bool {
	return CertDir() != ""
}

func loadKeyPair(dir string) (tls.Certificate, *x509.CertPool, error) {
	caPEM, err := os.ReadFile(filepath.Join(dir, "ca.crt"))
	if err != nil {
		return tls.Certificate{}, nil, fmt.Errorf("ca.crt: %w", err)
	}
	pool := x509.NewCertPool()
	if !pool.AppendCertsFromPEM(caPEM) {
		return tls.Certificate{}, nil, fmt.Errorf("ca.crt no es un PEM valido")
	}
	cert, err := tls.LoadX509KeyPair(filepath.Join(dir, "tls.crt"), filepath.Join(dir, "tls.key"))
	if err != nil {
		return tls.Certificate{}, nil, fmt.Errorf("tls.crt/tls.key: %w", err)
	}
	return cert, pool, nil
}

// ServerTLSCredentials exige certificado de cliente (mTLS), igual que el
// lab de clase: tls.RequireAndVerifyClientCert + TLS 1.3.
func ServerTLSCredentials() (credentials.TransportCredentials, error) {
	dir := CertDir()
	cert, pool, err := loadKeyPair(dir)
	if err != nil {
		return nil, err
	}
	cfg := &tls.Config{
		Certificates: []tls.Certificate{cert},
		ClientAuth:   tls.RequireAndVerifyClientCert,
		ClientCAs:    pool,
		MinVersion:   tls.VersionTLS13,
	}
	log.Printf("mtls: servidor gRPC con certificados de %s", dir)
	return credentials.NewTLS(cfg), nil
}

// ClientTLSCredentials presenta el certificado de este servicio y verifica
// el del servidor contra la CA. serverName debe coincidir con el SAN del
// certificado del destino (el DNS del Service de Kubernetes).
func ClientTLSCredentials(serverName string) (credentials.TransportCredentials, error) {
	dir := CertDir()
	cert, pool, err := loadKeyPair(dir)
	if err != nil {
		return nil, err
	}
	cfg := &tls.Config{
		Certificates: []tls.Certificate{cert},
		RootCAs:      pool,
		ServerName:   serverName,
		MinVersion:   tls.VersionTLS13,
	}
	return credentials.NewTLS(cfg), nil
}
