# Cross-Layer Tracing & Failure Checklists

Use this reference during Phase 3 of `man-system` to trace contracts across architectural boundaries and evaluate high-frequency failure modes for active layers.

---

## 1. Frontend & Micro-Frontends

### Contract & Wrapper Tracing
- **Wrapped HTTP Clients**: Real-world projects rarely call raw `axios.get` or `fetch`. Search URL path segments (e.g. `/orders/cancel`) inside `api/` or `services/` modules first to locate the wrapper function (`request.post`, `http.get`, `defHttp`, `useRequest`, `useMutation`), then find component/store call-sites.
- **BaseURL & Proxy Rewrites**: Check `vite.config.*`, `webpack.config.*`, `vue.config.js`, or Nginx dev proxy definitions (`proxy: { '/api': { target, rewrite } }`) to determine actual destination host and path prefix.
- **Micro-Frontend Boundaries**: Trace cross-app state and events via Qiankun (`initGlobalState`, `onGlobalStateChange`, micro-app `props`), Wujie (`$wujie.bus.$emit`/`$on`), or Module Federation shared scopes.

### Failure Checklist
- [ ] **Form Validation Block**: UI action fails silently because a hidden form field or disabled rule blocks dispatch before sending the HTTP request.
- [ ] **Payload Contract Mismatch**: Casing drift (`camelCase` vs `snake_case`) or enum type drift (numeric `0/1` vs string `"INACTIVE"`).
- [ ] **Interceptor Token/Header Drop**: Request interceptor fails to inject or refresh `Authorization` or `X-Tenant-Id` header.
- [ ] **Swallowed Promise Rejection**: A `.catch()` handler logs or suppresses an error without toast or rethrow, leaving button/spinners permanently stuck in loading state.
- [ ] **Micro-Frontend Route/Sandbox Collision**: Child route prefix missing in master router or CSS/JS isolation sandbox preventing event propagation.

### Quick Verification Tips
- Search for the wrapper function import in the target `.vue` or `.tsx` view component.
- Check request interceptors (`axios.interceptors.request.use`) for header mutation and condition checks.

---

## 2. API Gateways & BFF

### Contract & Routing Tracing
- **Spring Cloud Gateway**: Trace `routes:` in YAML configs for `Path=/api/v1/orders/**`, `StripPrefix=1`, and `RewritePath=/api/(?<segment>.*), /$\{segment}`.
- **Nginx / Ingress**: Match `location /api/` directives, inspecting `proxy_pass http://upstream_be;` and URL trailing-slash semantics.
- **BFF / Proxy Forwarders**: Trace catch-all forwarding handlers in Node.js/Python BFF (e.g., Express `http-proxy-middleware`, Fastify proxy, Dapr `invoke_method` / `gw_proxy`).

### Failure Checklist
- [ ] **Path Strip / Rewrite 404**: `StripPrefix` or `RewritePath` misconfigured, forwarding `/api/orders` to backend as `/api/orders` instead of `/orders` (or vice versa).
- [ ] **Header Stripping**: Upstream auth/tenant headers (`Authorization`, `X-User-Id`, `X-Tenant-Id`) dropped by gateway forwarding filters.
- [ ] **Timeout Misalignment**: Gateway read/connect timeout (e.g., 3s) is shorter than downstream RPC or DB query execution time (e.g., 5s), returning 504 Gateway Timeout while backend still succeeds.
- [ ] **Auth / Rate-Limit Pre-Rejection**: JWT expiration, IP whitelist, or rate-limiting filter rejecting request before reaching routing handlers.

### Quick Verification Tips
- Trace gateway routing rules in reverse from backend controller path to find matching gateway prefix.
- Review filter order (`Ordered.HIGHEST_PRECEDENCE`) to ensure auth filters run before routing.

---

## 3. Backend Microservices, RPC & Database

### Contract & Service Tracing
- **REST / Web Controllers**: Match routing annotations across Spring MVC (`@PostMapping`, `@RequestMapping`), FastAPI/Flask (`@router.post`), Gin/Chi/Huma (`r.POST`, `huma.Register`), NestJS (`@Post`), Axum/Actix (`post(handler)`).
- **RPC Boundaries**: Trace caller declarations to provider implementations:
  - Spring Cloud OpenFeign: `@FeignClient(name = "order-svc")` -> controller implementations.
  - Apache Dubbo: `@DubboReference` / `@Reference` -> `@DubboService` / `@Service`.
  - gRPC / Protobuf: `.proto` service definition -> client stub invocations (`OrderServiceClient`) -> server base implementation (`OrderServiceBase`).
  - Dapr Service Invocation: `client.invoke_method(app_id="order-svc", method_name="cancel", ...)`.

### Failure Checklist
- [ ] **State-Machine Guard Early Return**: Business method checks entity status (e.g., `if (status != Status.PENDING) return;`) and exits silently without throwing an exception or returning an error status code.
- [ ] **Silent Exception Swallowing**: Catch block catches broad `Exception` / `Throwable` without rethrowing or with empty handler.
- [ ] **Transaction Boundary & Stale Read Hazard**:
  - `@Transactional` on `private` method or called via `this.method()` bypassing Spring AOP proxy.
  - Publishing MQ event or invoking RPC *inside* uncommitted transaction; downstream reads uncommitted database row causing not-found errors.
- [ ] **Distributed Lock Timeout or Leak**: Redis/Redisson lock lease expires before business logic completes, or lock release omitted in `finally` block causing deadlocks.
- [ ] **Protobuf / Schema Drift**: Mismatched field numbers/types between client `.proto` and server `.proto` causing silent deserialization to zero values.

### Quick Verification Tips
- Search for the business method in services and inspect early returns, validation checks, and `@Transactional` annotations.
- Trace database updates and verify entity state transitions before downstream RPC/event dispatch.

---

## 4. Async MQ, Pub/Sub & Event Mesh

### Contract & Consumer Tracing
- **Topic & Channel Pairing**: Match topic name constants, environment config keys, or exchange/routing keys across:
  - Kafka: `@KafkaListener(topics = "...")`, `kafka-go`, `sarama`.
  - RabbitMQ: `@RabbitListener(queues = "...")`, `@QueueBinding`.
  - RocketMQ: `@RocketMQMessageListener(topic = "...", consumerGroup = "...")`.
  - NATS / JetStream: `nc.Subscribe("orders.canceled")` / `js.Publish(...)`.
  - Dapr Pub/Sub: `client.publish_event(pubsub_name, topic_name, ...)` + `@app.subscribe(pubsub_name, topic)` paired via `components/*.yaml`.
  - Redis Streams: `XADD` / `XREADGROUP`.

### Failure Checklist
- [ ] **Topic / Env Prefix Mismatch**: Producer publishes to `dev.orders.cancel` while consumer listens on `orders.cancel` or `prod.orders.cancel`.
- [ ] **Payload Deserialization Failure & DLQ Eviction**: Consumer fails to parse payload (date/timestamp format mismatch, missing non-null field) and silently routes message to Dead Letter Queue (DLQ) or drops it after retries.
- [ ] **Idempotency Collision**: Deduplication key (e.g. `order_id` vs `order_id + event_type`) collides, discarding valid distinct events.
- [ ] **Premature or Missing ACK**:
  - Manual ACK sent before business execution completes: pod restarts and message is lost.
  - Missing ACK or unhandled exception preventing ACK: message redelivered in an infinite loop.
- [ ] **Missing Partition / Sharding Key**: Order-sensitive events published without a partition key (e.g., `orderId`), causing out-of-order execution across different consumer partitions.

### Quick Verification Tips
- Search for topic string constants or config keys in both producer and consumer repositories.
- Inspect consumer message handler wrapper for automatic error handling, dead-letter routing, or ACK calls.
