# Horarios UP en Kubernetes

Sigue el lab de clase ([`K8_Lab`](https://github.com/Robinthatdoesnotsuck/DistributedSystemsPresentations2/tree/main/K8_Lab) y las notas de [Deployments / Services](https://robinthatdoesnotsuck.github.io/ClassesNotes/Distributed_Systems/First_steps.html)):

- **Minikube** (o Docker Desktop Kubernetes)
- **Deployment** con `replicas: 3` → Kubernetes crea el **ReplicaSet**
- **Service ClusterIP** para el DNS interno (`alumnos:9090`)
- **mTLS** con OpenSSL + Secret montado en `/etc/ssl/certs/grpc`
- **imagePullPolicy: Never**; las imágenes se construyen con Docker y se cargan con `minikube image load`

## Que hay en el cluster

| Recurso | Qué es |
|---|---|
| `alumnos`, `materias`, `inscripciones` | 3 microservicios, **3 réplicas cada uno** |
| `postgres` | Base compartida |
| `gateway` | nginx REST (NodePort **30080**) |
| `frontend` | Página (NodePort **30000**) |
| `prometheus` + `grafana` | **Métricas** |
| `loki` + `promtail` | **Logs** JSON |
| `jaeger` | **Trazas** (OTLP :4318, UI NodePort **30686**) |
| `kafka` | Cola asíncrona (KRaft, un nodo). Tópicos: `alumnos.eventos`, `materias.eventos`, `inscripciones.eventos`, `espera.eventos` |
| `notificaciones` | Consume esos tópicos. `GET /notificaciones` por el gateway |

En Kubernetes **no hace falta Consul**: el Service DNS es el service discovery. `CONSUL_HTTP_ADDR=off`.

gRPC entre servicios **no pasa por nginx**. `inscripciones` llama a `alumnos:9090` y `materias:9090` con mTLS (TLS 1.3, `RequireAndVerifyClientCert`), igual que el cliente/servidor del lab.

## Levantar

Hace falta: Docker Desktop, `kubectl`, `openssl` (viene con Git) y **Minikube** (como en clase) o Kubernetes activado en Docker Desktop.

Desde la raíz del repo:

```
powershell -ExecutionPolicy Bypass -File k8s\deploy.ps1
```

Eso genera certificados, construye las imágenes, crea Secrets/ConfigMaps y aplica los YAML.

## URLs

En **Windows + Minikube con driver Docker** la IP `192.168.49.2` no se alcanza.
Deja este tunel abierto mientras presentas:

```
powershell -ExecutionPolicy Bypass -File k8s\tunel.ps1
```

- Página: `http://127.0.0.1:30000`
- API: `http://127.0.0.1:30080/heartbeat`
- Notificaciones (Kafka): `http://127.0.0.1:30080/notificaciones`
- Grafana (métricas + logs): `http://127.0.0.1:30300`  (admin/admin)
- Jaeger (trazas): `http://127.0.0.1:30686`

Si Minikube sí te da una IP alcanzable: `minikube ip` y usa esos NodePorts (30000, 30080, 30300, 30686).

## Comprobar los requisitos

```
kubectl -n horarios get deploy,rs,pods
# Deben salir 3/3 en alumnos, materias e inscripciones
# y un ReplicaSet por Deployment con DESIRED=3

kubectl -n horarios logs -l app=inscripciones --tail=20
# lineas JSON y, al inscribir, grpc ... trace_id=...
```

Alta de prueba (cambia la IP):

```
curl http://<ip>:30080/alumnos/1
curl -i -X POST http://<ip>:30080/inscripciones -H "Content-Type: application/json" -d "{\"alumno_id\":1,\"materia_id\":50}"
```

Luego `GET /notificaciones`: tiene que aparecer `inscripcion.creada`. En Jaeger, servicio `inscripciones`: el span REST y los gRPC hacia `alumnos` y `materias`.

## Apagar

```
kubectl delete namespace horarios
```

No borra Minikube. Para apagar el cluster: `minikube stop`.
