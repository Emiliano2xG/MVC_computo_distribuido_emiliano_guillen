package discovery

import (
	"context"
	"net"
	"os"
	"strings"
	"time"

	"go.opentelemetry.io/otel"
	"go.opentelemetry.io/otel/codes"
	"go.opentelemetry.io/otel/trace"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials/insecure"
	"google.golang.org/grpc/metadata"
)

// Dial abre un cliente gRPC. En Docker Compose (sin TLS_CERT_DIR) usa
// plaintext hacia el gateway nginx :9000. En Kubernetes (TLS_CERT_DIR
// montado desde un Secret) usa mTLS hacia el Service DNS.
func Dial(addr string) (*grpc.ClientConn, error) {
	opts := []grpc.DialOption{
		grpc.WithUnaryInterceptor(clientTraceInterceptor()),
	}
	if tlsEnabled() {
		creds, err := ClientTLSCredentials(serverNameOf(addr))
		if err != nil {
			return nil, err
		}
		opts = append(opts, grpc.WithTransportCredentials(creds))
	} else {
		opts = append(opts, grpc.WithTransportCredentials(insecure.NewCredentials()))
	}
	return grpc.NewClient(addr, opts...)
}

func serverNameOf(addr string) string {
	if v := os.Getenv("TLS_SERVER_NAME"); v != "" {
		return v
	}
	host := addr
	if h, _, err := net.SplitHostPort(addr); err == nil {
		host = h
	}
	return host
}

func clientTraceInterceptor() grpc.UnaryClientInterceptor {
	return func(ctx context.Context, method string, req, reply any, cc *grpc.ClientConn, invoker grpc.UnaryInvoker, opts ...grpc.CallOption) error {
		ctx, span := otel.Tracer("horarios").Start(ctx, method, trace.WithSpanKind(trace.SpanKindClient))
		defer span.End()
		md, ok := metadata.FromOutgoingContext(ctx)
		if !ok {
			md = metadata.MD{}
		}
		md = md.Copy()
		otel.GetTextMapPropagator().Inject(ctx, metadataOutgoing{md: md})
		ctx = metadata.NewOutgoingContext(ctx, md)
		err := invoker(ctx, method, req, reply, cc, opts...)
		if err != nil {
			span.RecordError(err)
			span.SetStatus(codes.Error, err.Error())
		}
		return err
	}
}

type metadataOutgoing struct{ md metadata.MD }

func (c metadataOutgoing) Get(key string) string {
	v := c.md.Get(strings.ToLower(key))
	if len(v) == 0 {
		return ""
	}
	return v[0]
}
func (c metadataOutgoing) Set(key, value string) {
	c.md.Set(strings.ToLower(key), value)
}
func (c metadataOutgoing) Keys() []string {
	out := make([]string, 0, len(c.md))
	for k := range c.md {
		out = append(out, k)
	}
	return out
}

// GatewayAddr es el destino por defecto en Docker Compose.
func GatewayAddr() string {
	if v := os.Getenv("GRPC_GATEWAY_ADDR"); v != "" {
		return v
	}
	return "load_balancer:9000"
}

// AddrOrGateway usa una variable de entorno (p. ej. GRPC_ALUMNOS_ADDR) o
// cae al gateway. En Kubernetes cada servicio tiene su propio DNS.
func AddrOrGateway(envName string) string {
	if v := os.Getenv(envName); v != "" {
		return v
	}
	return GatewayAddr()
}

// Timeout corta es el de las llamadas entre servicios (lab / compose: 3 s).
func TimeoutCorto(ctx context.Context) (context.Context, context.CancelFunc) {
	return context.WithTimeout(ctx, 3*time.Second)
}
