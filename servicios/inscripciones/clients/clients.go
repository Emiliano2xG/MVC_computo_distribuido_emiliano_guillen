// Package clients tiene los clientes gRPC con los que inscripciones habla con
// los otros servicios.
//
// En Docker Compose todas las llamadas salen hacia el load balancer
// (nginx :9000). En Kubernetes cada destino es un Service DNS con mTLS
// (GRPC_ALUMNOS_ADDR / GRPC_MATERIAS_ADDR + TLS_CERT_DIR).
package clients

import (
	"horarios/discovery"

	alumnospb "horarios/pb/alumnos"
	materiaspb "horarios/pb/materias"

	"google.golang.org/grpc"
)

type Clients struct {
	Alumnos  alumnospb.AlumnosServiceClient
	Materias materiaspb.MateriasServiceClient
	conns    []*grpc.ClientConn
}

func New() (*Clients, error) {
	alumnosAddr := discovery.AddrOrGateway("GRPC_ALUMNOS_ADDR")
	materiasAddr := discovery.AddrOrGateway("GRPC_MATERIAS_ADDR")

	alumnosConn, err := discovery.Dial(alumnosAddr)
	if err != nil {
		return nil, err
	}
	c := &Clients{
		Alumnos: alumnospb.NewAlumnosServiceClient(alumnosConn),
		conns:   []*grpc.ClientConn{alumnosConn},
	}
	if materiasAddr == alumnosAddr {
		c.Materias = materiaspb.NewMateriasServiceClient(alumnosConn)
		return c, nil
	}
	materiasConn, err := discovery.Dial(materiasAddr)
	if err != nil {
		alumnosConn.Close()
		return nil, err
	}
	c.Materias = materiaspb.NewMateriasServiceClient(materiasConn)
	c.conns = append(c.conns, materiasConn)
	return c, nil
}

func (c *Clients) Close() error {
	var err error
	for _, conn := range c.conns {
		if e := conn.Close(); e != nil {
			err = e
		}
	}
	return err
}
