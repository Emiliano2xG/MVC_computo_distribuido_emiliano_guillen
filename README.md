# Horarios UP
Emiliano Guillén — 0250947  
Cómputo Distribuido — entrega final (Kubernetes) + entregas anteriores acumuladas

Página para armar el horario del semestre. Entras con el correo de la UP, ves las materias de tu carrera, te inscribes o te das de baja. El **cupo** y los **empalmes de horario** los decide el servidor, no la página.

Hay **tres servicios** en Go (`alumnos`, `materias`, `inscripciones`), cada uno con **3 réplicas**. El navegador no les habla directo: todo el REST pasa por un **gateway nginx**. Entre servicios se hablan por **gRPC** (síncrono: pregunto y espero). Los avisos van por **Kafka** (asíncrono: aviso y sigo).

## Cómo se corre (elige uno)

No corras los dos a la vez: pelean puertos y Docker.

| | **Kubernetes (esto se presenta)** | **Docker Compose (entregas 1–8)** |
|---|---|---|
| Para qué | Entrega final: 3×3 réplicas, mTLS, 3 pilares, Kafka | Consul, Kafka UI, lista de espera, auditoría, Swagger |
| Comando | `k8s\deploy.ps1` y luego `k8s\tunel.ps1` | `docker compose up --build -d` |
| Página | http://127.0.0.1:30000 | http://localhost:3000 |
| API | http://127.0.0.1:30080 | http://localhost:8000 |
| Descubrimiento | DNS del Service (`alumnos:9090`) | Consul + consul-template |
| gRPC | Pod a pod, **mTLS** (como K8_Lab) | Por nginx `:9000`, **sin TLS** |
| Kafka | Sí: un broker + `notificaciones` | Sí: broker + UI + espera + auditoría |
| Consul | Apagado (`CONSUL_HTTP_ADDR=off`) | Sí, UI en :8500 |

Documentación de entrega: [`docs/Docs_0250947_Emiliano_Guillen.pdf`](docs/Docs_0250947_Emiliano_Guillen.pdf) (también `.docx`). Detalle del cluster: [`k8s/README.md`](k8s/README.md).

## Evolucion del proyecto (se acumula hacia la entrega final)

| Entrega | Que se agrego | Donde esta |
|---|---|---|
| 1. Monolito -> microservicios | La app se separo en `alumnos`, `materias` e `inscripciones` (MVC, REST/JSON), con Postgres y docker compose. Cada servicio corre 3 replicas. | `servicios/*`, `database/schema.sql`, `docker-compose.yml` |
| 2. Load balancer | Middleware en Go (`mlb/`) con round robin y heartbeat activo. | `mlb/` (ya no se usa, queda de referencia) |
| 3. Gateway nginx | nginx reemplaza al MLB: reverse proxy + load balancer en su propio contenedor, CORS, `/heartbeat`, `/status`, health check pasivo. | `load_balancer/` |
| 4. Consul | Service discovery dinamico: registro y baja en el service registry, health check HTTP, Consul en su propio contenedor, nginx con upstreams dinamicos (consul-template). | `servicios/discovery`, `load_balancer/nginx.conf.ctmpl` |
| 5. gRPC + protobuf | Contratos `.proto`, servidor gRPC en cada backend (puerto 9090), comunicacion entre servicios por gRPC (`inscripciones` -> `alumnos` / `materias`), gateway gRPC en nginx (:9000) y pruebas con `grpcurl`. | `servicios/proto`, `servicios/pb`, `servicios/*/grpcserver`, `servicios/inscripciones/{clients,service}` |
| 6. Kafka | Cola de mensajeria asincrona con Apache Kafka (KRaft, contenedor propio). Un topico por servicio (`alumnos.eventos`, `materias.eventos`, `inscripciones.eventos`), productores en los backends, consumidores con grupo (`materias-cupos`, `notificaciones`), servicio nuevo `notificaciones` y Kafka UI. | `servicios/mensajeria`, `servicios/materias/cupos`, `servicios/notificaciones`, `docker-compose.yml` |
| 7. Extras de produccion | **Observabilidad** (Prometheus + Grafana, descubren las replicas por Consul), servicio **`auditoria`** (bitacora permanente de eventos en Postgres, 2 replicas en un grupo de Kafka), **Swagger UI** con la API documentada (OpenAPI) y un gateway mas robusto (**rate limiting**, `X-Request-Id`, gzip, cabeceras de seguridad). | `observabilidad/`, `servicios/auditoria`, `servicios/discovery/metrics.go`, `docs/openapi.yaml`, `load_balancer/` |
| 8. Experiencia del alumno | Pagina rediseñada y servicio nuevo **`espera`**. El alumno ve su semana en un **calendario** con resumen (materias, horas, proxima clase, avance de carrera), **busca y filtra** el catalogo, ve **cuantos lugares quedan**, y la pagina le avisa si una materia **empalma** con su horario (el servidor tambien lo rechaza con 409 / gRPC `Aborted`). Si una materia esta llena se puede **anotar en una lista de espera**: cuando alguien se da de baja, `espera` (que escucha `materia.cupo_liberado` en Kafka) lo inscribe solo por gRPC y le llega un **aviso en vivo** (campana + notificacion emergente). Tambien exporta el horario a **.ics** (Google/Outlook/Apple Calendar) y se imprime. | `frontend/`, `servicios/espera`, `servicios/inscripciones/service/horario.go`, `servicios/notificaciones` |
| 9. Entrega final Kubernetes | Cluster Minikube: **3 microservicios × 3 ReplicaSets**, **mTLS** en gRPC (OpenSSL + Secrets, lab `K8_Lab`), **Kafka** (KRaft + `notificaciones`) y los **3 pilares**: logs (Loki), métricas (Prometheus), trazas (Jaeger/OTLP). | `k8s/`, `servicios/discovery/{tls,otel,logs}.go` |

El REST sigue igual para el frontend (el navegador no habla gRPC). Tres canales:

1. **REST / JSON** — la página contra nginx. Síncrono.
2. **gRPC** — `inscripciones` pregunta a `alumnos` y `materias` antes de inscribir. Síncrono. En Compose eso pasa por nginx `:9000`. En Kubernetes va directo a `alumnos:9090` / `materias:9090` con **mTLS**.
3. **Kafka** — después de guardar el alta se publica `inscripcion.creada`. Quien escuche (notificaciones, materias/cupos, etc.) reacciona después. El `201` **no espera** a Kafka.

Un alta en corto: `POST /inscripciones` → nginx → inscripciones → gRPC GetAlumno / GetMateria / MateriaPerteneceACarrera → empalme → `SELECT FOR UPDATE` del cupo → INSERT → evento Kafka → `201`.

## Kubernetes (entrega final)

Esto es lo que se presenta. Sigue el lab [`K8_Lab`](https://github.com/Robinthatdoesnotsuck/DistributedSystemsPresentations2/tree/main/K8_Lab) y las [notas de Deployments / Services](https://robinthatdoesnotsuck.github.io/ClassesNotes/Distributed_Systems/First_steps.html).

### Qué hay en el cluster (`namespace horarios`)

| Recurso | Qué es |
|---|---|
| `alumnos`, `materias`, `inscripciones` | 3 microservicios × **3 réplicas**. El Deployment crea el ReplicaSet; no se escribe el RS a mano. |
| `postgres` | Una réplica. Schema y semilla en `database/schema.sql`. |
| `gateway` | nginx REST. NodePort **30080**. Prefijos `/alumnos`, `/materias`, `/inscripciones`, `/notificaciones`. |
| `frontend` | Página estática. NodePort **30000**. |
| `kafka` | Un broker KRaft (imagen `apache/kafka:4.0.0`, igual que Compose). Tópicos: `alumnos.eventos`, `materias.eventos`, `inscripciones.eventos`, `espera.eventos`. |
| `notificaciones` | 1 réplica. Consume Kafka. `GET /notificaciones`. |
| `prometheus` + `grafana` | Métricas (`GET /metrics`). Grafana **30300** (admin/admin). |
| `loki` + `promtail` | Logs JSON. |
| `jaeger` | Trazas OTLP. UI **30686**. |

Consul **no** va: el Service DNS es el catálogo (`CONSUL_HTTP_ADDR=off`). Lista de espera, auditoría y Kafka UI **no** van (memoria). El código sigue; se ven con Compose.

gRPC **no** pasa por nginx. `inscripciones` llama `alumnos:9090` y `materias:9090` con mTLS (TLS 1.3, `RequireAndVerifyClientCert`, Secret montado en `/etc/ssl/certs/grpc`), igual que el cliente/servidor del lab. No se usa Istio.

```
navegador
  -> frontend :30000
  -> gateway nginx :30080
        /alumnos         -> alumnos ×3      :8080
        /materias        -> materias ×3     :8080
        /inscripciones   -> inscripciones ×3 :8080
        /notificaciones  -> notificaciones  :8080

inscripciones --gRPC mTLS--> alumnos:9090
inscripciones --gRPC mTLS--> materias:9090
los tres --SQL--> postgres
los tres --eventos--> kafka:9092 --> notificaciones
```

### Cómo se levanta

Hace falta: Docker Desktop, Minikube, kubectl y OpenSSL (el de Git). Desde la **raíz** del repo:

```
powershell -ExecutionPolicy Bypass -File k8s\deploy.ps1
```

Eso genera certificados, construye las imágenes (`docker build` + `minikube image load`; `imagePullPolicy: Never`), crea Secrets/ConfigMaps y aplica los YAML. Espera a Kafka, a los tópicos (`job/kafka-init`) y a los rollouts.

En **Windows + Minikube con driver Docker** la IP `192.168.49.2` no se alcanza. Deja **este túnel abierto** mientras presentas:

```
powershell -ExecutionPolicy Bypass -File k8s\tunel.ps1
```

| Qué | URL |
|---|---|
| Página | http://127.0.0.1:30000 |
| API / heartbeat | http://127.0.0.1:30080/heartbeat |
| Notificaciones (Kafka) | http://127.0.0.1:30080/notificaciones |
| Grafana (métricas + logs) | http://127.0.0.1:30300  (admin / admin) |
| Jaeger (trazas) | http://127.0.0.1:30686 |

Cuenta: `0250947@up.edu.mx` / `emilianoguillen90`.

### Qué mirar en la revisión

```
kubectl -n horarios get deploy,rs,pods
```

Tiene que verse **3/3** en alumnos, materias e inscripciones, un ReplicaSet por Deployment con DESIRED=3, y los pods `kafka` y `notificaciones` en Running.

mTLS (igual que en clase):

```
kubectl -n horarios logs -l app=alumnos --tail=20
```

Debe salir `mtls: servidor gRPC con certificados de /etc/ssl/certs/grpc`. Después de un alta, alumnos registra `GetAlumno` y materias `GetMateria` / `MateriaPerteneceACarrera` con el **mismo** `trace_id`.

Kafka: al inscribir, en inscripciones sale `kafka: publicado inscripcion.creada`. Luego `GET /notificaciones` trae el aviso.

Balanceo REST: varias veces `GET /alumnos/1` y el header `X-Instance-Id` cambia entre los tres pods (el gateway va sin keepalive para que kube-proxy reparta).

Jaeger: servicio `inscripciones`, un POST con hijos GetAlumno, GetMateria, MateriaPerteneceACarrera.

### Apagar

```
kubectl delete namespace horarios
minikube stop
```

Más detalle: [`k8s/README.md`](k8s/README.md).

---

Lo que sigue es **Docker Compose** (Consul, gRPC por nginx :9000, Kafka UI, espera, auditoría) y las pruebas de esas entregas.

## Arquitectura (Compose)

Así está `docker-compose.yml` (entregas 1–8). El de Kubernetes está más abajo.

```
navegador -> frontend (nginx estatico, :3000)
navegador -> load_balancer :8000  (REST/JSON) --+
grpcurl   -> load_balancer :9000  (gRPC/HTTP2) --+--> upstreams armados con el catalogo de Consul
                                                 |
                  +------------------------------+
                  v
   materias x3 / alumnos x3 / inscripciones x3     (cada replica: REST :8080 + gRPC :9090)
                  |                    ^
                  v                    |
              Postgres      inscripciones -> load_balancer :9000 -> alumnos / materias   (gRPC, sincrono)

   cada replica --registra / da de baja (HTTP + gRPC) con health check--> Consul :8500

   Mensajeria asincrona (Kafka, kafka:9092 dentro de la red):

   alumnos x3 ---------- alumno.creado ---------> [alumnos.eventos]       --+
   inscripciones x3 ---- inscripcion.creada ----> [inscripciones.eventos] --+--> notificaciones (grupo "notificaciones")
                         inscripcion.cancelada -> [inscripciones.eventos]    |      GET /notificaciones (por el gateway :8000)
                              |                                              |
                              v (grupo "materias-cupos")                     |
                         materias x3 -- materia.cupo_agotado / cupo_liberado -> [materias.eventos] --+

   Lista de espera (servicio `espera`):
   frontend -> POST /espera -> espera --gRPC--> alumnos / materias / inscripciones (valida)
                               espera -- espera.registrada --> [espera.eventos] --> notificaciones, auditoria
   materia.cupo_liberado (de [materias.eventos]) -> espera --gRPC Inscribir--> inscripciones
                               espera -- espera.promovida --> [espera.eventos] --> aviso al alumno
```

| Puerto | Que es |
|---|---|
| 3000 | Frontend (pagina) |
| 8000 | Gateway nginx, REST/JSON |
| 9000 | Gateway nginx, gRPC (HTTP/2) |
| 8500 | Consul (API y UI) |
| 8090 | Kafka UI (ver topicos, mensajes y grupos de consumidores) |
| 3001 | Grafana (dashboard de metricas, se ve sin iniciar sesion; admin/admin para editar) |
| 9091 | Prometheus (consultas y lista de targets) |
| 8081 | Swagger UI (documentacion interactiva de la API REST) |
| 9092 | Kafka (solo dentro de la red de Docker, `kafka:9092`) |
| 8080 / 9090 | REST / gRPC de cada replica (solo dentro de la red de Docker) |

## Cómo está armado (carpetas)

- `frontend/` la pagina que ves (HTML + CSS + JS, sin frameworks). Esta en el puerto 3000 y le pide todo al gateway nginx (`http://localhost:8000`). Tiene tres apartados: **Mi horario** (calendario semanal y resumen), **Agregar materias** (busqueda, filtros y cupos) y **Lista de espera**. Revisa los avisos del alumno cada 6 segundos.
- `load_balancer/` el gateway nginx (contenedor propio). Es el unico punto de entrada, para REST (:8000) y para gRPC (:9000). Reparte con round robin entre las replicas **healthy** que Consul tiene en el catalogo. Ver "Gateway nginx".
- `servicios/proto/` los contratos protobuf (`materias.proto`, `alumnos.proto`, `inscripciones.proto`) y `generar.ps1` para regenerar el codigo.
- `servicios/pb/` el codigo Go generado a partir de los `.proto` (modulo `horarios/pb`). Lo usan los tres servicios.
- `servicios/discovery/` librería compartida: levanta REST + gRPC, Consul (si no está `off`), `/metrics`, logs JSON, OTLP y **mTLS** (`tls.go`).
- `servicios/mensajeria/` libreria compartida en Go para Kafka: el sobre de los eventos, los nombres de los topicos, el productor asincrono y el consumidor con grupo. Modulo `horarios/mensajeria`.
- `servicios/alumnos` login, crear alumno y la lista de carreras. Expone `AlumnosService`. **Publica `alumno.creado`** en Kafka.
- `servicios/materias` las materias. Solo te ensena las de tu carrera (y el tronco comun). Expone `MateriasService`. **Consume** `inscripciones.eventos` (paquete `cupos/`) y **publica** `materia.cupo_agotado` / `materia.cupo_liberado`.
- `servicios/inscripciones` dar de alta y de baja. Expone `InscripcionesService` y **le pregunta por gRPC a alumnos y a materias** antes de dar de alta. **Publica** `inscripcion.creada` / `inscripcion.cancelada`.
- `servicios/notificaciones` servicio nuevo, **solo consume**: lee los tres topicos y arma las notificaciones (correo/mensaje simulado en el log). Se consulta con `GET /notificaciones`.
- `servicios/espera` **lista de espera** (tabla `lista_espera`, que crea solo). `POST /espera` anota al alumno en una materia llena (validando por gRPC que exista, sea de su carrera y de verdad este llena), `GET /espera?alumno_id=` muestra su lugar y `DELETE /espera/{id}` lo saca. **Consume** `materia.cupo_liberado` y **publica** `espera.registrada` / `espera.promovida` / `espera.descartada` / `espera.cancelada` en `espera.eventos`.
- `servicios/auditoria` **bitacora permanente**: lee los tres topicos y guarda cada evento en Postgres (tabla `auditoria_eventos`, que crea solo). 2 replicas en el mismo grupo de Kafka. Se consulta con `GET /auditoria` y `GET /auditoria/resumen`.
- `observabilidad/` configuracion de **Prometheus** (descubre las replicas en Consul) y de **Grafana** (datasource y dashboard ya provisionados). Todos los servicios exponen `GET /metrics` (lo agrega la libreria `discovery`, sin tocar el codigo de cada servicio).
- `docs/` `openapi.yaml` (API REST, Swagger UI en Compose :8081), PDF/Word de la entrega (`Docs_0250947_Emiliano_Guillen.pdf`).
- `database/schema.sql` la base: tablas y los datos de prueba (alumnos, materias, horarios).
- `mlb/` el middleware en Go de una entrega anterior. No se usa en el compose; queda como referencia.
- `probar.ps1` el script de pruebas automaticas.
- `k8s/` manifiestos, Kafka, mTLS (`certs.ps1`), `deploy.ps1` y `tunel.ps1`. PDF/Word: `docs/Docs_0250947_Emiliano_Guillen.pdf`.

Cada servicio de negocio (`alumnos`, `materias`, `inscripciones`) corre 3 veces. En total son 9 backends + `auditoria` (2 replicas) + `notificaciones` (1 replica) + `espera` (1 replica) + Kafka (+ un contenedor efimero que crea los topicos) + Kafka UI + Consul + Prometheus + Grafana + el exporter de nginx + Swagger UI + el gateway nginx + Postgres + el frontend (24 contenedores).

## Qué necesitas (Compose)

- Windows 10/11 (yo lo probe aqui). Mac y Linux tambien sirven, el compose es el mismo.
- Docker Desktop con el motor prendido. Compose ya viene incluido.
- Puertos libres: **3000**, **3001**, **8000**, **8081**, **8090**, **8500**, **9000** y **9091**.
- RAM para Docker: con todo arriba (incluidos Prometheus y Grafana) los contenedores usan entre 1.5 y 2 GB; deja al menos 3 GB libres.
- Solo para probar gRPC desde tu maquina: [`grpcurl`](https://github.com/fullstorydev/grpcurl). Ver "Probar gRPC con grpcurl".

No hace falta instalar Go ni Node ni Postgres para correr el sistema. Docker baja las imagenes y construye todo.

## Cómo se instala y se corre (Compose)

Con `docker-compose.yml` basta. Ahi estan Consul, Postgres, Kafka (y la creacion de sus topicos), Kafka UI, las 9 replicas, `notificaciones`, el gateway nginx y el frontend. No hay que levantar nada a mano ni correr otro script.

1. Instala Docker Desktop y abrelo. Espera a que el motor este listo. Si lo dejas cerrado, el comando de abajo falla.
2. Descarga o clona el repo.
3. Abre una terminal dentro de la carpeta del proyecto, la misma donde esta `docker-compose.yml` (si corres el comando en otra ruta, Docker no encuentra el archivo).
4. Mira que 3000, 8000, 9000, 8500 y 8090 esten libres. Si ya tienes otra app ahi, cierrala.
5. Corre esto, tal cual:

```
docker compose up --build
```

`--build` es para que arme las imagenes. Sin eso, a veces usa una version vieja.

La primera vez tarda (baja Go, Postgres, nginx, Consul y compila). No cierres la ventana a la mitad. Cuando ya no este compilando y veas los contenedores arriba, abre:

- Pagina: http://localhost:3000
- Gateway: http://localhost:8000/heartbeat  (tiene que decir `gateway alive`)
- Consul UI: http://localhost:8500  (tienen que salir `materias`, `alumnos`, `inscripciones` y sus `*-grpc`, cada uno con 3 instancias, y `notificaciones`, `espera` con 1 cada uno, `auditoria` con 2)
- Kafka UI: http://localhost:8090  (cluster `horarios` online, con los topicos `alumnos.eventos`, `materias.eventos`, `inscripciones.eventos` y `espera.eventos`)
- Notificaciones: http://localhost:8000/notificaciones  (lista vacia `[]` hasta que pase algo)
- Grafana: http://localhost:3001  (dashboard "Horarios UP - Sistema distribuido", se actualiza cada 5 s)
- Prometheus: http://localhost:9091/targets  (14 targets en `UP`: 13 servicios + el gateway)
- Swagger UI: http://localhost:8081  (toda la API REST, con "Try it out")
- Auditoria: http://localhost:8000/auditoria/resumen  (total de eventos guardados en Postgres)

Si el heartbeat no responde, espera 10-20 segundos. Postgres y Kafka arrancan primero, luego se crean los topicos, luego los servicios y al final el gateway nginx.

Para ver que esten todos los contenedores (el unico que sale `Exited (0)` es `kafka_init`, que solo crea los topicos y termina):

```
docker compose ps
```

Tienen que salir `Up`. Si alguno esta en `Exit` o `Restarting`, mira el log:

```
docker compose logs
```

La terminal donde corriste `up` se queda ocupada. Para parar: `Ctrl+C` y luego:

```
docker compose down
```

Si quieres que no se quede pegada la terminal, usa esto desde el principio (es lo mismo, pero en segundo plano):

```
docker compose up --build -d
```

`down` no borra la base. Si el catalogo se ve viejo o le faltan materias, borra el volumen y vuelve a empezar:

```
docker compose down -v
docker compose up --build
```

## Cuentas de prueba

Correo institucional y contraseña. La carrera decide que materias ves.

| Correo | Contraseña | Carrera |
|---|---|---|
| 0250947@up.edu.mx | emilianoguillen90 | Inteligencia de Datos y Ciberseguridad |
| 0251001@up.edu.mx | marianalopez90 | Mecatronica |
| 0251002@up.edu.mx | diegoramirez90 | Ingenieria Industrial |
| 0251003@up.edu.mx | anatorres90 | Ingenieria Mecanica |

En la pagina hay dos apartados: Mi horario y Agregar materias (el plan, con Alta / Inscrita / Cursada / Sin cupo).

Tambien puedes crear un alumno nuevo desde "Crear cuenta". El correo tiene que ser @up.edu.mx.

## gRPC con protobuf

### Contratos

Estan en `servicios/proto/`. El paquete de cada uno lleva version (`horarios.<servicio>.v1`).

| Servicio gRPC | Metodo | Que hace |
|---|---|---|
| `horarios.materias.v1.MateriasService` | `ListarMaterias` | Lista las materias; con `carrera_id > 0` solo las de esa carrera |
| | `GetMateria` | Una materia por id (`NOT_FOUND` si no existe) |
| | `MateriaPerteneceACarrera` | Dice si la materia esta en el plan de la carrera (lo usa `inscripciones`) |
| `horarios.alumnos.v1.AlumnosService` | `GetAlumno` | Un alumno por id (`NOT_FOUND`) |
| | `Login` | Valida correo y contraseña (`UNAUTHENTICATED`) |
| | `ListarCarreras` | Lista las carreras |
| `horarios.inscripciones.v1.InscripcionesService` | `ListarPorAlumno` | Horario de un alumno |
| | `Inscribir` | Alta de una materia (valida contra alumnos y materias) |
| | `DarDeBaja` | Baja de una inscripcion (`NOT_FOUND`) |

Los errores usan codigos gRPC (los mismos casos que ya devolvia el REST):

| Situacion | REST | gRPC |
|---|---|---|
| Alumno, materia o inscripcion inexistente | 404 | `NOT_FOUND` |
| Login incorrecto | 401 | `UNAUTHENTICATED` |
| Materia de otra carrera | 403 | `PERMISSION_DENIED` |
| Ya inscrito | 409 | `ALREADY_EXISTS` |
| Horario empalmado con otra materia | 409 | `ABORTED` |
| Sin cupo o materia ya cursada | 409 | `FAILED_PRECONDITION` |
| No se pudo consultar a otro servicio | 503 | `UNAVAILABLE` |

### Implementacion en los backends

Cada backend arranca dos servidores en el mismo proceso (`servicios/discovery/run.go`):

- REST en `:8080` (el de siempre, para el frontend).
- gRPC en `:9090` con: el servicio del dominio, **health check estandar** (`grpc.health.v1`, su estado sigue a Postgres), **reflection** (para explorarlo con grpcurl sin los `.proto`) y un **interceptor** que escribe en el log cada llamada (`grpc /metodo code=OK dur=...`) y agrega el header de respuesta `x-instance-id` con la replica que atendio.

Los servidores gRPC (`servicios/*/grpcserver/server.go`) reutilizan los mismos modelos que el REST, asi que la logica y las reglas de negocio son una sola.

Cada replica se registra en Consul **dos veces**: `<nombre>` (REST, check `GET /health`) y `<nombre>-grpc` (gRPC, check `grpc.health.v1`). Al apagarse (SIGTERM) se da de baja de las dos antes de cerrar.

### Comunicacion entre servicios

`inscripciones` ya no revisa la carrera con un JOIN contra las tablas de otros servicios. Antes de guardar un alta (`servicios/inscripciones/service/inscripcion_service.go`) hace tres llamadas gRPC:

1. `AlumnosService.GetAlumno` -> el alumno existe y de que carrera es.
2. `MateriasService.GetMateria` -> la materia existe.
3. `MateriasService.MateriaPerteneceACarrera` -> la materia es de esa carrera (si no, `PERMISSION_DENIED` / 403).

Despues guarda en Postgres en una transaccion (duplicado y cupo con `SELECT ... FOR UPDATE`, igual que antes). Esta logica la comparten el REST (`POST /inscripciones`) y el gRPC (`Inscribir`).

Cada llamada lleva timeout de 3 s y el header `x-caller`. Si `alumnos` o `materias` no responden, el alta falla con `UNAVAILABLE` (gRPC) o 503 (REST): no se guarda nada a medias.

### Comunicacion entre el load balancer y los servicios

El gateway nginx escucha gRPC (HTTP/2) en `:9000` y enruta por el nombre del servicio gRPC (el primer segmento del path `/<paquete>.<Servicio>/<Metodo>`) con `grpc_pass`:

| Path | Upstream (replicas en Consul) |
|---|---|
| `/horarios.materias.v1.MateriasService/` | `materias-grpc` |
| `/horarios.alumnos.v1.AlumnosService/` | `alumnos-grpc` |
| `/horarios.inscripciones.v1.InscripcionesService/` | `inscripciones-grpc` |
| cualquier otro | responde `UNIMPLEMENTED` (12) |

Los upstreams los arma `consul-template` con los servicios `*-grpc` que estan `passing`, igual que con el REST. Hay round robin, reintento en otra replica si una no conecta (`grpc_next_upstream`) y `zone` de memoria compartida en los upstreams para que el round robin sea global entre los workers de nginx.

En **Compose**, las llamadas entre servicios también pasan por ahí: `inscripciones` conecta a `load_balancer:9000` (`GRPC_GATEWAY_ADDR`). En **Kubernetes** no: habla `alumnos:9090` y `materias:9090` con mTLS (`GRPC_ALUMNOS_ADDR` / `GRPC_MATERIAS_ADDR`). El DNS del Service reparte entre las 3 réplicas.

### Regenerar el codigo protobuf

Si cambias un `.proto`, desde la raiz del proyecto (usa Docker, no hay que instalar `protoc`):

```
.\servicios\proto\generar.ps1
```

Eso actualiza `servicios/pb/`. Luego `docker compose up --build`.

## Probar gRPC con grpcurl

### Instalar grpcurl

Con Go instalado:

```
go install github.com/fullstorydev/grpcurl/cmd/grpcurl@latest
```

Queda en `%USERPROFILE%\go\bin\grpcurl.exe` (agregalo al `PATH` o llamalo con la ruta completa). Si no tienes Go, tambien hay binarios en https://github.com/fullstorydev/grpcurl/releases o puedes usar la imagen `fullstorydev/grpcurl` (ver prueba 22).

### Como se invoca

El gateway (:9000) no expone reflection porque reparte entre tres servicios distintos, asi que se le pasan los `.proto` (`-import-path` y `-proto`). Todos los comandos se corren desde la raiz del proyecto y con el sistema arriba. El cuerpo JSON se manda por stdin con `-d @` (funciona igual en PowerShell, cmd y bash):

```
'{"id":1}' | grpcurl -plaintext -import-path servicios/proto -proto materias.proto -d @ localhost:9000 horarios.materias.v1.MateriasService/GetMateria
```

(En bash: `echo '{"id":1}' | grpcurl ...`). `grpcurl` imprime los campos en camelCase (`carreraId`). Con `-v` muestra tambien los headers de respuesta.

### Pruebas realizadas (21 de octubre de 2026)

Todas contra el gateway `localhost:9000`, salvo la 22 y la 23 que van directo a una replica.

**1. Materias.GetMateria** (materia existente)

```
'{"id":1}' | grpcurl -plaintext -import-path servicios/proto -proto materias.proto -d @ localhost:9000 horarios.materias.v1.MateriasService/GetMateria
```
```json
{
  "id": 1,
  "clave": "MAT31051",
  "nombre": "Calculo Diferencial",
  "profesor": "Perez",
  "cupo": 32,
  "horario": "07:00-08:30",
  "dias": "Lunes y Miercoles",
  "semestre": 1
}
```

**2. Materias.GetMateria** (id inexistente)

```
'{"id":99999}' | grpcurl -plaintext -import-path servicios/proto -proto materias.proto -d @ localhost:9000 horarios.materias.v1.MateriasService/GetMateria
```
```
ERROR:
  Code: NotFound
  Message: la materia 99999 no existe
```

**3. Materias.ListarMaterias** (solo carrera 2, Mecatronica): devuelve 43 materias, incluido el tronco comun.

```
'{"carrera_id":2}' | grpcurl -plaintext -import-path servicios/proto -proto materias.proto -d @ localhost:9000 horarios.materias.v1.MateriasService/ListarMaterias
```

**4. Materias.MateriaPerteneceACarrera**

```
'{"materia_id":1,"carrera_id":1}' | grpcurl -plaintext -import-path servicios/proto -proto materias.proto -d @ localhost:9000 horarios.materias.v1.MateriasService/MateriaPerteneceACarrera
```
```json
{
  "pertenece": true
}
```

**5. Alumnos.GetAlumno**

```
'{"id":1}' | grpcurl -plaintext -import-path servicios/proto -proto alumnos.proto -d @ localhost:9000 horarios.alumnos.v1.AlumnosService/GetAlumno
```
```json
{
  "id": 1,
  "nombre": "Emiliano Guillen",
  "matricula": "0250947",
  "correo": "0250947@up.edu.mx",
  "carreraId": 1,
  "carrera": "Inteligencia de Datos y Ciberseguridad"
}
```

**6. Alumnos.Login** (correcto): misma respuesta que la 5.

```
'{"correo":"0250947@up.edu.mx","password":"emilianoguillen90"}' | grpcurl -plaintext -import-path servicios/proto -proto alumnos.proto -d @ localhost:9000 horarios.alumnos.v1.AlumnosService/Login
```

**7. Alumnos.Login** (contraseña incorrecta)

```
'{"correo":"0250947@up.edu.mx","password":"mal"}' | grpcurl -plaintext -import-path servicios/proto -proto alumnos.proto -d @ localhost:9000 horarios.alumnos.v1.AlumnosService/Login
```
```
ERROR:
  Code: Unauthenticated
  Message: correo o contrasena incorrectos
```

**8. Alumnos.ListarCarreras**

```
'{}' | grpcurl -plaintext -import-path servicios/proto -proto alumnos.proto -d @ localhost:9000 horarios.alumnos.v1.AlumnosService/ListarCarreras
```
```json
{
  "carreras": [
    { "id": 1, "clave": "IDC", "nombre": "Inteligencia de Datos y Ciberseguridad" },
    { "id": 2, "clave": "MEC", "nombre": "Mecatronica" },
    { "id": 3, "clave": "IND", "nombre": "Ingenieria Industrial" },
    { "id": 4, "clave": "MCM", "nombre": "Ingenieria Mecanica" }
  ]
}
```
(grpcurl lo imprime en varias lineas; aqui se compacto.)

**9. Inscripciones.Inscribir** (alumno 5, materia `TLL-010`, id 101): el alta pasa por las tres llamadas gRPC a alumnos y materias.

```
'{"alumno_id":5,"materia_id":101}' | grpcurl -plaintext -import-path servicios/proto -proto inscripciones.proto -d @ localhost:9000 horarios.inscripciones.v1.InscripcionesService/Inscribir
```
```json
{
  "id": 117,
  "alumnoId": 5,
  "materiaId": 101,
  "estado": "inscrita"
}
```

**10. Inscribir otra vez la misma materia**: `Code: AlreadyExists`, `Message: el alumno ya esta inscrito en esa materia`.

**11. Inscribir una materia de otra carrera** (alumno 1, `MEC32070` Robotica, id 62): `Code: PermissionDenied`, `Message: esa materia no es de tu carrera`. La respuesta la dio `materias` por gRPC (`MateriaPerteneceACarrera` = false).

**12. Inscribir con alumno inexistente** (id 9999): `Code: NotFound`, `Message: el alumno no existe` (lo detecta `alumnos.GetAlumno`).

**13. Inscribir con materia inexistente** (id 99999): `Code: NotFound`, `Message: la materia no existe` (lo detecta `materias.GetMateria`).

**14. Inscripciones.ListarPorAlumno** (alumno 5): devolvio 6 inscripciones.

```
'{"alumno_id":5}' | grpcurl -plaintext -import-path servicios/proto -proto inscripciones.proto -d @ localhost:9000 horarios.inscripciones.v1.InscripcionesService/ListarPorAlumno
```

**15. Inscripciones.DarDeBaja** (id 117): responde `{}`.

```
'{"id":117}' | grpcurl -plaintext -import-path servicios/proto -proto inscripciones.proto -d @ localhost:9000 horarios.inscripciones.v1.InscripcionesService/DarDeBaja
```

**16. DarDeBaja del mismo id otra vez**: `Code: NotFound`, `Message: la inscripcion 117 no existe`.

**17. Servicio que el gateway no conoce** (`foo.Bar/Baz`): el gateway contesta `UNIMPLEMENTED`; grpcurl lo muestra como "server does not support the reflection API" porque primero intenta reflection. Lo mismo pasa con `grpcurl -plaintext localhost:9000 list`.

**18. Balanceo gRPC en el gateway.** 9 llamadas `GetMateria` seguidas, cada una con conexion nueva, mirando el header `x-instance-id` (con `-v`):

```
'{"id":1}' | grpcurl -plaintext -v -import-path servicios/proto -proto materias.proto -d @ localhost:9000 horarios.materias.v1.MateriasService/GetMateria
```
```
x-instance-id: materias-1  x3
x-instance-id: materias-2  x3
x-instance-id: materias-3  x3
```

(Antes de agregar `zone` a los upstreams, las 9 caian en `materias-1`: cada worker de nginx llevaba su propio contador.)

**19. Comunicacion entre servicios (logs).** Un `POST /inscripciones` por REST, y en el log de la replica de `inscripciones` que lo atendio (`docker compose logs servicio_inscripciones_1 ...`) se ve como pregunto por gRPC a otras replicas, pasando por el gateway:

```
inscripciones -> alumnos.GetAlumno(5) ok (atendio alumnos-1)
inscripciones -> materias.GetMateria(101) ok (atendio materias-1)
inscripciones -> materias.MateriaPerteneceACarrera(101,1)=true (atendio materias-2)
```

Las dos llamadas a `materias` las atendieron replicas distintas (`materias-1` y `materias-2`): el load balancer gRPC esta repartiendo, incluso el trafico entre servicios.

**20. Bitacora del gateway.** `docker compose logs load_balancer` registra cada llamada gRPC como un `POST /<paquete>.<Servicio>/<Metodo> HTTP/2.0` con el `upstream=` al que la mando.

**21. Failover.** `docker stop monolito_tarea_1-servicio_materias_2-1`:

```
Consul materias (http) healthy:  materias-1, materias-3
Consul materias-grpc healthy:    materias-1-grpc, materias-3-grpc
log de la replica:               consul: dado de baja materias-2
                                 consul: dado de baja materias-2-grpc
6 llamadas GetMateria:           materias-1 x3, materias-3 x3
```

La replica se da de baja sola en Consul (HTTP y gRPC) y el gateway deja de mandarle trafico. Con `docker start` de nuevo vuelve a registrarse y a recibir llamadas.

**22. Reflection directo a una replica.** Sin pasar por el gateway, con la imagen oficial de grpcurl dentro de la red de compose (no necesita los `.proto`):

```
docker run --rm --network monolito_tarea_1_horarios-net fullstorydev/grpcurl -plaintext servicio_materias_1:9090 list
```
```
grpc.health.v1.Health
grpc.reflection.v1.ServerReflection
grpc.reflection.v1alpha.ServerReflection
horarios.materias.v1.MateriasService
```

**23. Health check gRPC de una replica** (el mismo que usa Consul):

```
docker run --rm --network monolito_tarea_1_horarios-net fullstorydev/grpcurl -plaintext servicio_alumnos_1:9090 grpc.health.v1.Health/Check
```
```json
{
  "status": "SERVING"
}
```

**24. Dependencia caida.** Se apagaron las 3 replicas de `materias` y se pidio un alta:

```
gRPC:  Code: Unavailable   Message: no se pudo consultar otro servicio (alumnos/materias)
REST:  HTTP/1.1 503 Service Unavailable
```

`alumnos` siguio respondiendo normal. Al prender `materias` otra vez, Consul volvio a ver las 3 replicas y el alta funciono.

#### Resumen

| # | Prueba | Resultado esperado | Resultado |
|---|---|---|---|
| 1 | `GetMateria` existente | La materia | OK |
| 2 | `GetMateria` inexistente | `NotFound` | OK |
| 3 | `ListarMaterias` carrera 2 | 43 materias | OK |
| 4 | `MateriaPerteneceACarrera` | `pertenece: true` | OK |
| 5 | `GetAlumno` | El alumno | OK |
| 6 | `Login` correcto | El alumno | OK |
| 7 | `Login` incorrecto | `Unauthenticated` | OK |
| 8 | `ListarCarreras` | 4 carreras | OK |
| 9 | `Inscribir` valido | Inscripcion `inscrita` | OK |
| 10 | `Inscribir` duplicado | `AlreadyExists` | OK |
| 11 | `Inscribir` otra carrera | `PermissionDenied` | OK |
| 12 | `Inscribir` alumno inexistente | `NotFound` | OK |
| 13 | `Inscribir` materia inexistente | `NotFound` | OK |
| 14 | `ListarPorAlumno` | Horario del alumno | OK |
| 15 | `DarDeBaja` | `{}` | OK |
| 16 | `DarDeBaja` repetido | `NotFound` | OK |
| 17 | Servicio no registrado en el gateway | `UNIMPLEMENTED` | OK |
| 18 | Balanceo gRPC (9 llamadas) | 3 / 3 / 3 entre las replicas | OK |
| 19 | Logs de `inscripciones` | Llamadas gRPC a alumnos y materias, repartidas | OK |
| 20 | Bitacora de nginx | Llamadas gRPC con `upstream=` | OK |
| 21 | Failover de una replica | Baja en Consul y sin trafico a ella | OK |
| 22 | Reflection directo | Lista de servicios gRPC | OK |
| 23 | Health gRPC | `SERVING` | OK |
| 24 | `materias` caido | `Unavailable` / 503, sin guardar nada | OK |

## Kafka (cola de mensajería asíncrona)

En **Kubernetes** también hay Kafka: un pod `kafka`, tópicos creados por el Job `kafka-init`, `KAFKA_BROKERS=kafka:9092` en los backends y el consumidor `notificaciones` (`GET /notificaciones` por el gateway :30080). Lo de **Kafka UI (:8090), espera y auditoría** es solo Compose.

### Para qué sirve aquí

gRPC sirve cuando un servicio **necesita la respuesta** de otro para seguir (por ejemplo `inscripciones` necesita saber si la materia es de la carrera del alumno). Kafka sirve para lo contrario: un servicio **avisa que algo ya paso** y sigue con su vida; los que se interesen lo procesan despues, a su ritmo. Si quien escucha esta caido o lento, el servicio que publica no se entera ni se frena.

Un ejemplo concreto: dar de alta una materia ya no sabe nada de notificaciones. `inscripciones` guarda el alta, publica `inscripcion.creada` y responde 201. El servicio `notificaciones` y el monitor de cupos de `materias` reaccionan por su cuenta.

### Broker

- Imagen `apache/kafka:4.0.0` en **modo KRaft** (sin ZooKeeper), un solo nodo, en su propio contenedor (`kafka`, red interna `kafka:9092`). Sin volumen: los mensajes se pierden si haces `docker compose down` (es una practica, no produccion).
- `KAFKA_AUTO_CREATE_TOPICS_ENABLE=false`: los topicos no aparecen solos por un typo. Los crea el contenedor `kafka_init` (corre una vez y termina) y los backends esperan a que termine (`depends_on: service_completed_successfully`).
- Healthcheck del broker con `kafka-broker-api-versions.sh`. Kafka UI en http://localhost:8090.

### Topicos (uno por servicio)

Cada servicio es dueno de **su** topico: es el unico que escribe ahi. Los demas solo leen. Todos con 3 particiones (para que las 3 replicas de un consumidor se repartan el trabajo) y factor de replicacion 1 (solo hay un broker).

| Topico | Lo escribe | Eventos | Llave del mensaje | Lo leen (grupo) |
|---|---|---|---|---|
| `alumnos.eventos` | `alumnos` | `alumno.creado` | id del alumno | `notificaciones` |
| `inscripciones.eventos` | `inscripciones` | `inscripcion.creada`, `inscripcion.cancelada` | id de la materia | `materias` (`materias-cupos`), `notificaciones` |
| `materias.eventos` | `materias` | `materia.cupo_agotado`, `materia.cupo_liberado` | id de la materia | `notificaciones` |

Por que la llave: Kafka garantiza orden **dentro de una particion**, y la llave decide la particion. Con el id de la materia como llave, todas las altas y bajas de una misma materia caen en la misma particion y se procesan en el orden en que ocurrieron (importante para saber si el cupo se lleno o se libero). Ver prueba K5.

### Formato de los eventos

Todos usan el mismo sobre JSON (`servicios/mensajeria/eventos.go`), y ademas llevan el header `tipo`:

```json
{
  "id": "5095785123585535",
  "tipo": "inscripcion.creada",
  "version": 1,
  "fecha": "2026-10-23T21:20:26.076004814Z",
  "origen": "inscripciones-3",
  "datos": {
    "inscripcion_id": 122, "alumno_id": 2, "alumno_nombre": "Mariana Lopez",
    "alumno_correo": "0251001@up.edu.mx", "materia_id": 102,
    "materia_clave": "TLL-001", "materia_nombre": "Taller de Cupo Lleno"
  }
}
```

`id` es unico por evento (sirve para no procesar dos veces el mismo), `origen` es la replica que lo publico y `version` permite cambiar el formato sin romper a los consumidores viejos. Los eventos llevan el nombre y el correo del alumno y la clave de la materia ya dentro, asi `notificaciones` no necesita llamar a nadie para armar el mensaje.

### Que hace cada servicio

| Servicio | Rol | Que hace |
|---|---|---|
| `alumnos` | Productor | Al crear un alumno (`POST /alumnos`, 201) publica `alumno.creado`. |
| `inscripciones` | Productor | Despues de guardar un alta publica `inscripcion.creada`. En una baja (`DELETE /inscripciones/{id}` o gRPC `DarDeBaja`) publica `inscripcion.cancelada`. Es la misma logica para REST y gRPC. |
| `materias` | Consumidor **y** productor | Lee `inscripciones.eventos` (grupo `materias-cupos`) y revisa la ocupacion de la materia en su base. Cuando pasa de **no llena a llena** publica `materia.cupo_agotado`; cuando pasa de **llena a con lugar** publica `materia.cupo_liberado`. Si el evento no cambia el estado no publica nada. |
| `notificaciones` | Consumidor | Lee los tres topicos (grupo `notificaciones`) y por cada evento arma una notificacion: a los alumnos (bienvenida, alta, baja) y a `coordinacion@up.edu.mx` (cupo agotado / liberado). Las guarda en memoria (ultimas 200) y las imprime en el log (`NOTIFICACION [tipo] para ...`). Se consulta con `GET /notificaciones?limit=N`. Se registra en Consul y nginx lo expone en el gateway. |

Este flujo encadena eventos: `inscripcion.creada` -> (materias) -> `materia.cupo_agotado` -> (notificaciones). Ningun servicio llama a otro directamente.

### Garantias y decisiones de diseno

- **Publicar es asincrono.** `Publicar()` regresa de inmediato y manda el mensaje en una goroutine (timeout de 15 s). El REST/gRPC **no espera a Kafka**, asi que si Kafka se cae las altas siguen funcionando (prueba K7). El productor usa `acks=all` (`RequireAll`) y balanceo por hash de la llave.
- **Consumo al-menos-una-vez.** Los consumidores usan grupo, hacen `FetchMessage` y **solo confirman el offset (`CommitMessages`) despues de procesar**. Si el servicio muere a medias, el mensaje se vuelve a entregar al reiniciarse. Un handler que falla se reintenta 3 veces con espera creciente; si sigue fallando se descarta con un log `DESCARTADO` (no hay cola de errores).
- **Idempotencia.** Como un mensaje puede llegar dos veces, `notificaciones` ignora los eventos cuyo `id` ya vio. En `materias` el efecto es idempotente por construccion: lee la ocupacion actual de la base y solo publica si cambio el estado.
- **Grupos de consumidores.** Las 3 replicas de `materias` comparten el grupo `materias-cupos`, asi cada evento lo procesa **una sola replica** y las particiones se reparten (prueba K4). `notificaciones` es un grupo aparte, por eso recibe **todos** los eventos aunque `materias` tambien los lea.
- **Primer arranque.** Los consumidores empiezan desde el principio del topico (`FirstOffset`) si el grupo es nuevo, asi no se pierde lo publicado antes de que se unieran.
- **Reconexion.** Si Kafka no esta, productor y consumidores no tumban el servicio: los consumidores reintentan cada 2 s y se vuelven a unir al grupo solos (prueba K8).
- Si `KAFKA_BROKERS` está vacío o es `off`, el productor no hace nada. En el cluster **no** va en off: vale `kafka:9092`.

### Limitaciones (conocidas)

- **No hay outbox.** El alta se guarda en Postgres y el evento se publica despues, sin transaccion que cubra las dos cosas. Si Kafka esta caido en ese momento (o el servicio muere justo entre las dos), **el evento se pierde** y solo queda un log de error (prueba K7). La solucion seria una tabla outbox; no se hizo.
- **Estado de cupo en memoria.** El monitor de `materias` guarda en memoria cuales materias estaban llenas (lo carga de la base al arrancar). Si se reparten de nuevo las particiones, la replica nueva arranca con el estado leido de la base. Ademas, si una baja y un alta pasan casi juntas, el monitor lee la ocupacion actual de la base y puede ver el mismo estado dos veces y no publicar la transicion intermedia.
- **`notificaciones` tiene 1 replica y guarda en memoria.** Al reiniciarse vuelve a leer su topico desde donde quedo su grupo, pero su lista de las ultimas 200 se vacia. Las notificaciones son simuladas (log), no se manda correo real.
- **Un solo broker**, factor de replicacion 1 y sin volumen: es de laboratorio. No hay autenticacion ni TLS.
- Sin DLQ: un mensaje que falla 3 veces se descarta.

### Probar Kafka

Todo con el sistema arriba (`docker compose up --build -d`). Los comandos de Kafka se corren dentro del contenedor `kafka`. Resultados reales de la corrida del 23 de octubre de 2026.

**K1. Los topicos existen** (los creo `kafka_init`):

```
docker exec kafka /opt/kafka/bin/kafka-topics.sh --bootstrap-server kafka:9092 --describe
```
```
Topic: alumnos.eventos        PartitionCount: 3  ReplicationFactor: 1
Topic: materias.eventos       PartitionCount: 3  ReplicationFactor: 1
Topic: inscripciones.eventos  PartitionCount: 3  ReplicationFactor: 1
```

**K2. Alta de alumno -> `alumno.creado` -> notificacion.**

```
POST /alumnos   {"nombre":"Alumno Kafka 1792790424","matricula":"K1792790424","correo":"kafka1792790424@up.edu.mx",...}
-> 201 {"id":6,...}
```

Segundos despues, `GET http://localhost:8000/notificaciones`:

```
alumno.creado | alumnos.eventos | kafka1792790424@up.edu.mx | Bienvenido Alumno Kafka 1792790424: tu cuenta (matricula K1792790424) en Inteligencia de Datos y Ciberseguridad ya esta lista.
```

**K3. Baja y alta de una materia: cadena de eventos entre servicios.** `TLL-001` es un taller con cupo 1 que ya estaba lleno (alumno 2). Se dio de baja y se volvio a inscribir:

```
DELETE /inscripciones/120                      -> 204
POST   /inscripciones {"alumno_id":2,"materia_id":102}   -> 201
```

`GET /notificaciones` (las mas nuevas primero):

```
materia.cupo_agotado   | materias.eventos       | coordinacion@up.edu.mx | Cupo agotado en TLL-001 - Taller de Cupo Lleno (1/1).
inscripcion.creada     | inscripciones.eventos  | 0251001@up.edu.mx      | Te inscribiste a TLL-001 - Taller de Cupo Lleno.
materia.cupo_liberado  | materias.eventos       | coordinacion@up.edu.mx | Se libero un lugar en TLL-001 - Taller de Cupo Lleno (0/1).
inscripcion.cancelada  | inscripciones.eventos  | 0251001@up.edu.mx      | Diste de baja TLL-001 - Taller de Cupo Lleno.
```

Cada evento de `inscripciones` provoco uno de `materias` (`origen: materias-1`) y los dos terminaron en `notificaciones`. Se ve tambien en los logs: `docker compose logs servicio_notificaciones` y `servicio_materias_1`.

El mensaje crudo en el topico (`kafka-console-consumer.sh --topic inscripciones.eventos --from-beginning --property print.key=true --property print.headers=true --property print.partition=true`):

```
Partition:1  tipo:inscripcion.cancelada  102  {"id":"48732411f01968f0","tipo":"inscripcion.cancelada","version":1,"fecha":"2026-10-23T21:20:10.562122021Z","origen":"inscripciones-1","datos":{"inscripcion_id":120,"alumno_id":2,"alumno_nombre":"Mariana Lopez","alumno_correo":"0251001@up.edu.mx","materia_id":102,"materia_clave":"TLL-001","materia_nombre":"Taller de Cupo Lleno"}}
Partition:1  tipo:inscripcion.creada    102  {"id":"5095785123585535","tipo":"inscripcion.creada","version":1,"fecha":"2026-10-23T21:20:26.076004814Z","origen":"inscripciones-3",...}
```

**K4. Grupos de consumidores y lag.**

```
docker exec kafka /opt/kafka/bin/kafka-consumer-groups.sh --bootstrap-server kafka:9092 --describe --all-groups
```
```
GROUP           TOPIC                  PARTITION  CURRENT-OFFSET  LOG-END-OFFSET  LAG  CONSUMER
materias-cupos  inscripciones.eventos  0          -               0               -    main@materias-3
materias-cupos  inscripciones.eventos  1          2               2               0    main@materias-1
materias-cupos  inscripciones.eventos  2          -               0               -    main@materias-2
notificaciones  alumnos.eventos        2          1               1               0    main@notificaciones-1
notificaciones  inscripciones.eventos  1          2               2               0    main@notificaciones-1
notificaciones  materias.eventos       1          2               2               0    main@notificaciones-1
(las demas particiones: vacias)
```

Las 3 particiones de `inscripciones.eventos` estan repartidas entre `materias-1`, `materias-2` y `materias-3` (una cada una). `notificaciones` lee todas. **LAG 0**: no queda nada pendiente.

**K5. Orden por llave.** Los dos mensajes de `TLL-001` (llave `102`) cayeron en la **misma particion** (`Partition:1`, ver K3), por eso `cancelada` siempre se procesa antes que la `creada` posterior. Y por eso los eventos de esa materia siempre los atiende la misma replica de `materias` (`materias-1`).

**K6. Kafka UI.** http://localhost:8090 -> cluster `horarios` (online, 1 broker, 3 topicos de negocio mas `__consumer_offsets`) -> Topics -> ver mensajes, particiones y los grupos `materias-cupos` y `notificaciones`.

**K7. Kafka caido: la API no se cae.** `docker stop kafka` y se hizo un alta de inscripcion:

```
POST /inscripciones {"alumno_id":6,"materia_id":101}   -> 201 en 207 ms
log de inscripciones-2:  kafka: ERROR publicando inscripcion.creada en inscripciones.eventos (key=101): dial tcp: lookup kafka: i/o timeout
log de notificaciones:   kafka: group=notificaciones error leyendo: failed to dial ... (reintento en 2s)
```

La respuesta no espero a Kafka. El costo, que conviene tener claro: **ese evento se perdio** (no hay outbox), la notificacion de esa alta nunca existira. Ver "Limitaciones".

**K8. Recuperacion.** `docker start kafka`: el broker vuelve `healthy` con sus topicos (el contenedor conserva su disco mientras no lo borres). Los productores y consumidores se reconectan solos sin reiniciar nada. Se creo otro alumno y su `alumno.creado` llego a `notificaciones` (lo cubre `probar.ps1`).

#### Resumen

| # | Prueba | Resultado |
|---|---|---|
| K1 | Topicos creados por `kafka_init` (3 particiones) | OK |
| K2 | `POST /alumnos` -> `alumno.creado` -> `notificaciones` | OK |
| K3 | Baja/alta -> `inscripcion.*` -> `materia.cupo_*` -> `notificaciones` | OK |
| K4 | Grupos `materias-cupos` (repartido entre 3 replicas) y `notificaciones`, lag 0 | OK |
| K5 | Misma llave = misma particion (orden) | OK |
| K6 | Kafka UI en :8090 | OK |
| K7 | Kafka caido: el alta responde 201 en ms, el evento se pierde (documentado) | OK |
| K8 | Kafka vuelve y todo se reconecta solo | OK |

## Pruebas automaticas

Primero el sistema tiene que estar arriba (`docker compose up --build`). En otra terminal, desde la misma carpeta:

```
.\probar.ps1
```

Ese script corre los casos de negocio, el gateway nginx, Consul, gRPC y Kafka. Si algo falla, el mensaje dice cual. Las pruebas gRPC usan `grpcurl` (lo busca en el `PATH` y en `%USERPROFILE%\go\bin`); si no lo encuentra las salta y avisa. Las de Kafka usan `docker exec kafka ...`. Dura cerca de 1.5 minutos. Ultima corrida: **59 pasaron, 0 fallaron**.

Ojo: el script **apaga y vuelve a prender** una replica de `materias` y el contenedor `kafka` (al final, para probar la recuperacion). Si lo corres justo despues de reiniciar Kafka a mano, dale 30-60 segundos a los consumidores para volver a unirse al grupo o algun caso de eventos puede fallar por tiempo.

Que contiene:

1. El gateway nginx responde (`/heartbeat`).
2. El gateway expone sus metricas (`/status`, `stub_status` de nginx).
3. Consul responde y el registry tiene 9 instancias healthy (3 de cada servicio).
4. gRPC por el gateway `:9000`: `GetMateria`, materia inexistente (`NotFound`), `Login` correcto e incorrecto (`Unauthenticated`), `Inscribir` de otra carrera (`PermissionDenied`, pasando por la comunicacion entre servicios), alumno inexistente (`NotFound`).
5. Balanceo gRPC: 9 llamadas se reparten entre varias replicas.
6. Consul tiene los 9 servicios `*-grpc` healthy (check `grpc.health.v1`).
7. El frontend carga en http://localhost:3000.
8. El catalogo trae las materias, y el filtro por carrera funciona.
9. Login correcto (200) e incorrecto (401). Materia de otra carrera: 403.
10. El mismo alumno no puede inscribir dos veces la misma (409).
11. Dos piden a la vez `TLL-001` (cupo 1): uno entra, el otro no. Un tercero ya no entra.
12. Otro alumno si puede entrar si todavia hay lugar.
13. Se puede ver el horario de un alumno.
14. Dar de baja responde 204; baja de un id que ya no existe: 404.
15. Estan los 9 contenedores backend.
16. Varias peticiones al mismo tiempo: nginx las reparte entre las replicas y todas contestan.
17. Si se cae una replica, Consul la saca (HTTP y gRPC) y el GET sigue (nginx manda a otra).
18. Kafka: `notificaciones` esta healthy en Consul; existen los 3 topicos con 3 particiones.
19. Kafka: `POST /alumnos` publica `alumno.creado` y `notificaciones` lo consume (se espera hasta 20 s consultando `GET /notificaciones`).
20. Kafka: una baja de `TLL-001` produce `inscripcion.cancelada` y `materia.cupo_liberado`; el alta siguiente produce `inscripcion.creada` y `materia.cupo_agotado` (cadena entre `inscripciones`, `materias` y `notificaciones`).
21. Kafka: los grupos `materias-cupos` y `notificaciones` estan activos con lag 0.
22. Kafka caido (`docker stop kafka`): el alta de un alumno sigue respondiendo 201 en milisegundos.
23. Kafka vuelve: productores y consumidores se reconectan solos y un `alumno.creado` nuevo llega a `notificaciones` y a `auditoria`.
24. Auditoria: 2 replicas healthy en Consul, `alumno.creado` queda guardado en Postgres, el resumen cuenta eventos y no hay ids duplicados (consumidor idempotente). El grupo `auditoria` tiene lag 0.
25. Observabilidad: Prometheus descubre las 12 replicas por Consul y tiene metricas; Grafana tiene el dashboard provisionado; Swagger UI sirve el `openapi.yaml`.
26. Gateway: `X-Request-Id` distinto en cada peticion, cabeceras de seguridad, `/metrics` no se expone (404) y una rafaga de 400 peticiones paralelas recibe `429` y despues el gateway se recupera.
27. Empalme de horarios: un alumno nuevo se inscribe a una materia, la segunda con el mismo horario recibe `409` (el mensaje dice con cual choca; por gRPC es `Aborted`) y una de otro dia si entra.
28. Lista de espera: `espera` esta healthy en Consul; el alumno entra a la fila de `TLL-001` en el lugar 1, no puede anotarse dos veces ni en una materia que aun tiene lugares, y `GET /notificaciones?destinatario=` devuelve solo sus avisos.
29. Promocion automatica: alguien se da de baja de `TLL-001` y el primero de la fila queda inscrito solo (Kafka + gRPC) y recibe `espera.promovida`. Al terminar, el script deja todo como estaba.

Esto lo hace el script porque a mano es facil equivocarse con el id de `TLL-001` o dejar la replica apagada.

Si quieres probar el REST una por una (con el sistema arriba):

```
curl http://localhost:8000/heartbeat
curl http://localhost:8000/status   # metricas de nginx
curl http://localhost:8500/v1/health/service/materias?passing=true
curl http://localhost:3000
curl http://localhost:8000/materias
```

Alta (201 si no la tenia, 409 si ya):

```
curl -i -X POST http://localhost:8000/inscripciones -H "Content-Type: application/json" -d "{\"alumno_id\":1,\"materia_id\":2}"
```

Doble alta del mismo alumno, la segunda tiene que ser 409:

```
curl -i -X POST http://localhost:8000/inscripciones -H "Content-Type: application/json" -d "{\"alumno_id\":1,\"materia_id\":1}"
curl -i -X POST http://localhost:8000/inscripciones -H "Content-Type: application/json" -d "{\"alumno_id\":1,\"materia_id\":1}"
```

Ver horario y dar de baja (cambia `ID` por el de la inscripcion):

```
curl "http://localhost:8000/inscripciones?alumno_id=1"
curl -i -X DELETE http://localhost:8000/inscripciones/ID
```

Muchas peticiones a la vez (tienen que salir 200 y en `X-Instance-Id` ir cambiando la replica: materias-1, materias-2, materias-3):

```
curl -s -D - http://localhost:8000/materias -o NUL
curl -s -D - http://localhost:8000/materias -o NUL
curl -s -D - http://localhost:8000/materias -o NUL
```

O, para mandar varias juntas:

```
for ($i=1; $i -le 20; $i++) { Start-Job { (Invoke-WebRequest http://localhost:8000/materias).StatusCode } | Out-Null }
Get-Job | Wait-Job | Receive-Job
```

Todas tienen que ser 200. Eso es el load balancer: no pasa todo por un solo contenedor. Ademas el gateway agrega la cabecera `X-Upstream` con la IP de la replica que atendio.

Replica caida (el GET tiene que seguir en 200; al final la vuelves a prender):

```
docker stop monolito_tarea_1-servicio_materias_2-1
curl -i http://localhost:8000/materias
docker start monolito_tarea_1-servicio_materias_2-1
```

## Si algo sale mal

Kubernetes:

- La página en :30000 no carga o `Failed to fetch`: el túnel se cayó (pasa si se reinicia un pod). Vuelve a correr `k8s\tunel.ps1`. Tienen que estar **30000 y 30080**.
- `192.168.49.2` no abre: en Windows con driver Docker es normal. Usa el túnel, no el NodePort crudo.
- Kafka no arranca o el Job `kafka-init` no termina: `kubectl -n horarios logs deploy/kafka` y `kubectl -n horarios logs job/kafka-init`. Minikube necesita RAM; el heap del broker está en 256 MB.
- Alta 201 pero `GET /notificaciones` vacío: espera 2–3 s y recarga. Si en los logs de inscripciones no sale `kafka: publicado`, el productor no está hablando con `kafka:9092`.
- `minikube image build` no deja imagen: es el bug de containerd. `deploy.ps1` usa `docker build` + `minikube image load`.

Compose:

- Puerto 3000, 8000, 9000, 8500 u 8090 ocupado: cierra lo que lo esté usando (otro compose, otra app).
- Los servicios no arrancan y `docker compose ps` muestra `kafka_init` fallido o `kafka` sin `healthy`: Kafka tarda 20-40 s la primera vez. Mira `docker compose logs kafka kafka_init`. Los backends esperan a que `kafka_init` termine bien.
- `GET /notificaciones` devuelve `[]`: aun no ha pasado ningun evento desde que arranco `notificaciones` (la lista esta en memoria). Crea un alumno o da de alta/baja una materia y vuelve a consultar. Si se reinicia el servicio la lista empieza vacia.
- Hice una alta y no llego la notificacion: mira `docker compose logs servicio_inscripciones_1 servicio_inscripciones_2 servicio_inscripciones_3` por `kafka: ERROR publicando`. Si Kafka estaba caido en ese momento, el evento se perdio (no hay outbox).
- Despues de `docker compose down` los topicos y sus mensajes ya no existen (Kafka no tiene volumen); `up` los crea otra vez vacios.
- `docker compose up --build` falla bajando imagenes con `EOF` o `short read`: es Docker Hub, vuelve a correr el comando.
- Docker instalado pero no responde: abre Docker Desktop y espera. Luego otra vez `docker compose up --build`.
- Catalogo corto o sin materias cursadas: la base es de un seed viejo. `docker compose down -v` y de nuevo `up --build`.
- Cambiaste el frontend y no se ve: el contenedor sigue con la imagen anterior. `docker compose up --build frontend` y Ctrl+F5.
- El gateway responde 502/503: espera unos segundos. Postgres y Consul tienen healthcheck; los servicios se registran y consul-template recarga nginx. Si reiniciaste un backend a mano y sigue fallando, mira http://localhost:8500 a ver si ya aparece otra vez.
- `grpcurl` dice `server does not support the reflection API`: contra el gateway (:9000) hay que pasar `-import-path servicios/proto -proto <archivo>.proto`. Reflection solo existe directo en cada replica.
- `grpcurl` no se reconoce como comando: agrega `%USERPROFILE%\go\bin` al `PATH` o usa la ruta completa.
- `Unavailable` al inscribir: `inscripciones` no pudo hablar con `alumnos` o `materias` por el gateway. Mira que las 3 replicas esten en Consul (http://localhost:8500) y `docker compose logs servicio_inscripciones_1`.
- Cambiaste un `.proto`: corre `.\servicios\proto\generar.ps1` y luego `docker compose up --build`.

## Gateway nginx (reverse proxy + load balancer)

Vive en `load_balancer/` (`Dockerfile`, `entrypoint.sh` y `nginx.conf.ctmpl`), corre en su propio contenedor (`load_balancer`, puertos 8000 y 9000) y esta entre el frontend / los clientes y los servicios.

Que hace:

- **Reverse proxy / gateway REST (:8000)**: un solo punto de entrada. Rutas por prefijo: `/materias`, `/alumnos`, `/inscripciones`, `/notificaciones`. Cualquier otra ruta responde 404 en JSON. Manda `Host`, `X-Real-IP` y `X-Forwarded-*` a los backends.
- **Gateway gRPC (:9000)**: HTTP/2 con `grpc_pass`, enruta por el nombre del servicio gRPC. Ver "Comunicacion entre el load balancer y los servicios".
- **Load balancer**: un bloque `upstream` por servicio (REST y gRPC), armado desde Consul (solo replicas que pasan el health check), algoritmo round robin (se puede cambiar a `least_conn`), con `zone` compartida entre workers.
- **Tolerancia a fallas**: Consul hace health check activo cada 5 s. Si una replica se apaga, se da de baja del registry y consul-template recarga nginx. Ademas queda el health check pasivo de nginx (`max_fails=2 fail_timeout=10s`, `proxy_next_upstream` / `grpc_next_upstream`). nginx no reintenta POST/DELETE, asi que un alta no se duplica.
- **CORS**: el frontend (:3000) llama al gateway (:8000), por eso nginx responde el preflight `OPTIONS` (204) y agrega las cabeceras `Access-Control-*`.
- **Endpoints propios**: `/heartbeat` (`gateway alive`) y `/status` (`stub_status`: conexiones activas y peticiones).
- **Bitacora**: `docker compose logs load_balancer` muestra la replica que atendio cada peticion (`upstream=...`).

Cambio respecto a la entrega del MLB: el middleware en Go (`mlb/`) se reemplazo por nginx. El puerto (8000) y las rutas son las mismas, asi que el frontend no cambio. Consul cubre el hueco del health check activo.

Para modificar el balanceo basta editar `load_balancer/nginx.conf.ctmpl` y correr `docker compose up --build load_balancer`.

## Consul (service discovery dinamico)

Vive en su propio contenedor (`consul`, imagen `hashicorp/consul`, UI en el puerto 8500). Corre en modo `-dev` (un nodo, pensado para la practica).

Que hace cada backend al arrancar y al apagar (`servicios/discovery`):

- **Registro**: `PUT /v1/agent/service/register` con el nombre del servicio, el id de la replica (`materias-1`, etc.) y la direccion Docker. Se registran dos servicios por replica: `<nombre>` (REST) y `<nombre>-grpc` (gRPC).
- **Health check**: para REST, Consul llama `GET /health` cada 5 s (pega a Postgres). Para gRPC usa el protocolo estandar `grpc.health.v1` contra el puerto 9090. Si la base no responde, la instancia queda `critical` y nginx deja de mandarle trafico. Si se queda critica 30 s, Consul la borra solo (`DeregisterCriticalServiceAfter`).
- `notificaciones` tambien se registra en Consul, pero solo como `notificaciones` (REST): no tiene servidor gRPC ni base de datos, su health check solo confirma que el proceso responde.
- **Baja**: con SIGTERM (`docker stop` / `docker compose down`) el proceso se da de baja de los dos servicios con `PUT /v1/agent/service/deregister/:id` y recien entonces cierra REST y gRPC.

El gateway no tiene las replicas escritas a mano. `consul-template` (en el mismo contenedor que nginx) lee el catalogo, escribe los `upstream` y recarga nginx cuando alguien entra o sale.

Para verlo:

```
curl http://localhost:8500/v1/catalog/services
curl http://localhost:8500/v1/health/service/materias?passing=true
curl http://localhost:8500/v1/health/service/materias-grpc?passing=true
```

En la UI (http://localhost:8500): Services. Apaga una replica (`docker stop monolito_tarea_1-servicio_materias_2-1`) y esa instancia desaparece del catalogo (REST y gRPC). Prendela de nuevo y vuelve a aparecer.
