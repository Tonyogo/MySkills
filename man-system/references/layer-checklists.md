# Cross-Layer Tracing & Failure Checklists

Use this reference during **Phase 2 (Contract & Wrapper Tracing)** and **Phase 3 (Cross-Layer Inspection)** of `man-system`, reading only the sections matching layers active in the current call chain.

---

## 1. Frontend & Micro-Frontends

### Contract & Wrapper Tracing
- **Wrapped HTTP Clients**: Real-world projects rarely call raw `axios.get` or `fetch`. Search URL path segments (e.g. `/orders/cancel`) inside `api/` or `services/` modules first to locate the wrapper function (`request.post`, `http.get`, `defHttp`, `useRequest`, `useMutation`, generated SDKs), then find component/store call-sites.
- **i18n & Dynamic Paths**: If a UI label misses in code, resolve its translation key in `locales/` or `i18n/*.json|yaml` first, then search the key; for template-built URLs, search trailing verb segments or request DTO field names.
- **BaseURL & Proxy Rewrites**: Check `vite.config.*`, `webpack.config.*`, `vue.config.js`, or Nginx dev proxy definitions (`proxy: { '/api': { target, rewrite } }`) to determine actual destination host and path prefix.
- **Micro-Frontend Boundaries**: Trace cross-app state and events via Qiankun (`initGlobalState`, `onGlobalStateChange`, micro-app `props`), Wujie (`$wujie.bus.$emit`/`$on`), or Module Federation shared scopes.

### Failure Checklist
- [ ] **Form Validation Block**: UI action fails silently because a hidden form field or disabled rule blocks dispatch before sending the HTTP request.
- [ ] **Payload Contract Mismatch**: Casing drift (`camelCase` vs `snake_case`) or enum type drift (numeric `0/1` vs string `"INACTIVE"`).
- [ ] **Interceptor Token/Header Drop**: Request interceptor fails to inject or refresh `Authorization` or `X-Tenant-Id` header.
- [ ] **Swallowed Promise Rejection**: A `.catch()` handler logs or suppresses an error without toast or rethrow, leaving buttons/spinners permanently stuck in loading state.
- [ ] **Micro-Frontend Route/Sandbox Collision**: Child route prefix missing in master router or CSS/JS isolation sandbox preventing event propagation.

---

## 2. API Gateways & BFF

### Contract & Routing Tracing
- **Spring Cloud Gateway**: Trace `routes:` in YAML configs for `Path=/api/v1/orders/**`, `StripPrefix=1`, and `RewritePath=/api/(?<segment>.*), /$\{segment}`.
- **Nginx / Ingress**: Match `location /api/` directives, inspecting `proxy_pass http://upstream_be;` and URL trailing-slash semantics.
- **BFF / Proxy Forwarders**: Trace catch-all forwarding handlers in Node.js/Python BFF (e.g., Express `http-proxy-middleware`, Fastify proxy, Dapr `invoke_method` / `gw_proxy`).

### Failure Checklist
- [ ] **Path Strip / Rewrite 404**: `StripPrefix` or `RewritePath` misconfigured, forwarding `/api/orders` to backend as `/api/orders` instead of `/orders` (or vice versa).
- [ ] **Header Stripping**: Upstream auth/tenant headers (`Authorization`, `X-User-Id`, `X-Tenant-Id`) dropped by gateway forwarding filters.
- [ ] **Filter Ordering & Whitelist Mismatch**: Custom `GlobalFilter`s execute in the wrong relative order (e.g., auth runs before tenant context injection, or `StripPrefix` mutates the path before whitelist matching) or fail to run before `NettyRoutingFilter`.
- [ ] **Timeout Misalignment**: Gateway read/connect timeout (e.g., 3s) is shorter than downstream RPC or DB query execution time (e.g., 5s), returning 504 while backend still succeeds.
- [ ] **Auth / Rate-Limit Pre-Rejection**: JWT expiration, IP whitelist, or rate-limiting filter rejecting the request before routing.

---

## 3. Backend Microservices, RPC & Database

### Contract & Service Tracing
- **REST / Web Controllers**: Match routing annotations across Spring MVC (`@PostMapping`, `@RequestMapping`), FastAPI/Flask (`@router.post`), Gin/Chi/Huma (`r.POST`, `huma.Register`), NestJS (`@Post`), Axum/Actix (`post(handler)`).
- **RPC Boundaries**: Trace caller declarations to provider implementations:
  - Spring Cloud OpenFeign: `@FeignClient(name = "order-svc")` -> controller implementations.
  - Apache Dubbo: `@DubboReference` / `@Reference` -> `@DubboService` / `@Service`.
  - gRPC / Protobuf: `.proto` service definition -> client stub invocations (`*Client` / `*Stub`) -> server implementation (Java `*ImplBase`, Go `Unimplemented*Server` / `Register*Server`, Python `*Servicer`).
  - Dapr Service Invocation: `client.invoke_method(app_id="order-svc", method_name="cancel", ...)`.

### Failure Checklist
- [ ] **State-Machine Guard Early Return**: Business method checks entity status (e.g., `if (status != Status.PENDING) return;`) and exits silently without throwing an exception or returning an error code.
- [ ] **Silent Exception Swallowing**: Catch block catches broad `Exception` / `Throwable` / `recover()` without rethrowing or logging.
- [ ] **Transaction Boundary & Stale Read Hazard**:
  - Spring `@Transactional` on `private` method, called via `this.method()` (bypassing AOP proxy), or throwing a checked exception without `rollbackFor = Exception.class`.
  - Spawning async work (`@Async`, `CompletableFuture`, `goroutine`) inside a transaction, losing transaction context or reading uncommitted rows.
  - Publishing MQ event or invoking RPC *before* transaction commit; downstream reads stale or missing DB state.
- [ ] **Distributed Lock Timeout or Leak**: Redis/Redisson lock lease expires before business logic completes, or unlock omitted in `finally` causing deadlocks.
- [ ] **Protobuf / Schema Drift**: Mismatched field numbers/types between client `.proto` and server `.proto` causing silent deserialization to zero values.

---

## 4. Async MQ, Pub/Sub & Event Mesh

### Contract & Consumer Tracing
- **Topic & Channel Pairing**: Match topic string constants, config keys, or exchange/routing keys across:
  - Kafka: `@KafkaListener(topics = "...")`, `kafka-go`, `IBM/sarama` (`Shopify/sarama`), `confluent-kafka-go`.
  - RabbitMQ: `@RabbitListener(queues = "...")`, `@QueueBinding`, `exchange` + `routingKey` bindings.
  - RocketMQ: `@RocketMQMessageListener(topic = "...", consumerGroup = "...")`.
  - NATS / JetStream: `nc.Subscribe("orders.canceled")` / `js.Publish(...)`.
  - Dapr Pub/Sub: `client.publish_event(pubsub_name, topic_name, ...)` + `@app.subscribe(pubsub_name, topic)` paired via `components/*.yaml`.
  - Redis Streams: `XADD` / `XREADGROUP`.

### Failure Checklist
- [ ] **Topic / Env Prefix Mismatch**: Producer publishes to `dev.orders.cancel` while consumer listens on `orders.cancel` or `prod.orders.cancel`.
- [ ] **Silent Routing Drop (RabbitMQ)**: Message published to an Exchange with an unmatched `routingKey` and `mandatory=false`, silently discarded by the broker without entering any queue or DLQ.
- [ ] **Payload Deserialization Failure & DLQ Eviction**: Consumer fails to parse payload (date/timestamp format mismatch, missing non-null field) and routes message to Dead Letter Queue (DLQ) or drops it after retries.
- [ ] **Idempotency Collision**: Deduplication key (e.g. `order_id` instead of `order_id + event_type`) collides, discarding valid distinct events.
- [ ] **Premature or Missing ACK**: Manual ACK sent before business logic completes (lost on crash), or missing ACK / unhandled exception causing infinite redelivery loops.
- [ ] **Missing Partition / Sharding Key**: Order-sensitive events published without a partition key (e.g., `orderId`), causing out-of-order execution across consumer partitions.

---

## 5. Realtime Push (WebSocket / SSE), Webhooks & Scheduled Jobs

### Contract & Entry Tracing
- **WebSocket / SSE**: Trace upgrade endpoints (`/ws`, `/socket.io`, `/events`), event/message type constants, room/tenant subscription keys, and frontend reconnect handlers.
- **Webhooks & Schedulers**: Trace external callback routes (`/webhook/`, `/callback/`), signature verification middleware, and job registrations (`@Scheduled`, `@XxlJob`, Quartz, K8s `CronJob`).

### Failure Checklist
- [ ] **Gateway Upgrade / Idle Timeout Drop**: Reverse proxy/gateway strips `Upgrade`/`Connection` headers or closes idle WebSocket/SSE connections before client heartbeat arrives.
- [ ] **Room / Tenant Push Filter Drift**: Server broadcasts to a room/channel key format (e.g. `site:{id}`) that differs from what the frontend subscribed to, causing silent UI staleness.
- [ ] **Webhook Signature Body Mutation**: Framework JSON middleware parses/re-serializes the request body before HMAC verification, causing signature mismatch against the raw payload.
- [ ] **Scheduler Lock / Sharding Miss**: Distributed job fails to acquire scheduler lock, runs under wrong timezone/cron expression, or skips records due to pagination/sharding boundary drift.
