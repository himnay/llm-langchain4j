# <span style="color:hsl(316,80%,58%)">LLM LangChain4j — A LangChain4j Learning Backend</span>

<img src="image/langchain4j-logo.png" alt="logo" width="80"/>

<a id="table-of-contents"></a>
## <span style="color:hsl(94,80%,58%)"><a name="h-00-table-of-contents"><img src="images/icons/heading/README/00-table-of-contents.svg" height="36" align="middle" alt="Table of contents"></a></span>

1. 🗺️ [Component Architecture](#-component-architecture)
2. 🚪 [Architecture — AiServices Proxy Pattern](#-architecture--aiservices-proxy-pattern)
3. 🛠️ [Technology Stack](#-technology-stack)
4. 🏗️ [Layout](#-layout)
5. 🚀 [Getting Started](#-getting-started)
6. 🔑 [Authentication](#-authentication)
7. 🔐 [Prompt Injection Security](#-prompt-injection-security)
8. 🔀 [Routing through llm-gateway](#-routing-through-llm-gateway)
9. 📡 [Endpoints](#-endpoints)
10. 📊 [Observability](#-observability)
11. 🧱 [Configuration](#-configuration)
12. ✅ [Build & Test](#-build--test)
13. 🧰 [Technology Deep Dive](#-technology-deep-dive)

A Maven **multi-module** reactor ported from a sibling project (`llm-chat`) that used Spring AI
end-to-end. Every Spring AI integration has been replaced with **LangChain4j 1.23.0** — the goal
of this repo is to learn LangChain4j's real capabilities by rebuilding a working backend on top of
it, not to ship a product. Four independently runnable modules:

| Module                               | Port | Responsibility                                                                                                                                               |
|--------------------------------------|------|--------------------------------------------------------------------------------------------------------------------------------------------------------------|
| [`llm-chat-agent`](./llm-chat-agent) | 8082 | Multi-turn chat with persistent memory, streaming, RAG, PDF/file reading, a guarded natural-language **text-to-SQL** endpoint, travel-guide and recipe demos |
| [`llm-audio`](./llm-audio)           | 8083 | Audio transcription (Whisper) and text-to-speech, and voice chat (calls `llm-chat-agent` over HTTP for the AI reply)                                         |
| [`llm-image`](./llm-image)           | 8084 | Image captioning (multimodal chat) and AI image generation (OpenAI Dall-E)                                                                                   |
| [`llm-playground`](./llm-playground) | 8085 | LangChain4j capabilities the other modules don't exercise: enum classification, structured extraction, summarization, standalone moderation                  |

All four share this repo's root `pom.xml` (a reactor parent extending `super-pom`, whose
`learning-bom` imports `dev.langchain4j:langchain4j-bom:1.20.1`), the Maven wrapper, and `docker-compose.yml` (Postgres,
Redis, observability stack). Each module is its own Spring Boot app with its own
`application.yml`, API-key auth (`llm-playground` excepted — it has no persistence), and database
(`spring_ai`, `spring_ai_audio`, `spring_ai_image` — see `observability/init-db/`; names kept from
the original Spring AI project for infra continuity, not a library reference).

> Sibling services: [`llm-gateway`](https://github.com/himnay/llm-gateway) (multi-provider routing + guardrails) and
> [`llm-rag-pipeline`](https://github.com/himnay/llm-rag/tree/main/llm-rag-pipeline) (ingestion + retrieval). This repo follows the same
> security, observability and project conventions as those two.

<a id="-component-architecture"></a>
## <span style="color:hsl(231,80%,58%)">🗺️ <a name="h-00-component-architecture"><img src="images/icons/heading/README/00-component-architecture.svg" height="36" align="middle" alt="Component Architecture"></a></span>

Each module is an independently deployable Spring Boot process (own port, own `application.yml`,
own Postgres database); nothing is shared at runtime except the Postgres instance and Redis
instance sitting in `docker-compose.yml`. Arrows below are runtime calls, not compile-time
dependencies — the four modules never appear on one another's classpath.

```mermaid
flowchart TB
    Client(["Client / curl / static demo HTML"])

    subgraph ChatAgent["llm-chat-agent : 8082"]
        direction TB
        CA_Ctrl["Controllers<br/>Chat · Recipe · Files · Text-to-SQL · RAG query-transform"]
        CA_Svc["Services<br/>ChatService · TravelGuideService · TextToSqlService"]
        CA_Backend["Backend strategy<br/>Local*Backend / Gateway*Backend"]
        CA_AiServices["AiServices proxies<br/>ChatAssistant · TravelPlanAssistant · FaithfulnessJudge"]
        CA_Rag["RAG pipeline<br/>QueryTransformer → ContentRetriever → Aggregator → Injector"]
        CA_Mem["JdbcChatMemoryStore"]
        CA_Ctrl --> CA_Svc --> CA_Backend --> CA_AiServices
        CA_AiServices --> CA_Rag
        CA_AiServices --> CA_Mem
    end

    subgraph Audio["llm-audio : 8083"]
        direction TB
        Au_Ctrl["AudioController · VoiceChatController"]
        Au_Svc["AudioService · VoiceChatService"]
        Au_Client["ChatAgentClient (WebClient)"]
        Au_Ctrl --> Au_Svc --> Au_Client
    end

    subgraph Image["llm-image : 8084"]
        direction TB
        Im_Ctrl["ImageRestController"]
        Im_Svc["ImageCaptionService"]
        Im_Backend["ImageBackend strategy<br/>Local*/Gateway*"]
        Im_Ctrl --> Im_Svc
        Im_Ctrl --> Im_Backend
    end

    subgraph Playground["llm-playground : 8085 (no DB, no auth)"]
        direction TB
        Pg_Ctrl["PlaygroundController"]
        Pg_Ai["ClassifierAssistant · ExtractionAssistant ·<br/>SummarizerAssistant · ModerationService"]
        Pg_Ctrl --> Pg_Ai
    end

    Gateway[["llm-gateway : 8080<br/>(sibling repo, plain WebClient, no LangChain4j)"]]
    OpenAI[("OpenAI API<br/>chat · embeddings · moderation · Whisper · Dall-E · TTS")]
    Postgres[("PostgreSQL 18<br/>spring_ai / spring_ai_audio / spring_ai_image")]
    Redis[("Redis<br/>RedisEmbeddingStore (RAG vectors)")]
    Obs[["Prometheus · Grafana · Tempo · Loki"]]

    Client --> CA_Ctrl
    Client --> Au_Ctrl
    Client --> Im_Ctrl
    Client --> Pg_Ctrl

    Au_Client -- "HTTP POST /api/v1/chat" --> CA_Ctrl

    CA_Backend -- "app.gateway.enabled=true" --> Gateway
    Im_Backend -- "app.gateway.enabled=true" --> Gateway
    CA_AiServices -- "app.gateway.enabled=false (direct)" --> OpenAI
    Im_Backend -- "direct Dall-E" --> OpenAI
    Au_Svc -- "Whisper + TTS" --> OpenAI
    Pg_Ai -- "chat/moderation" --> OpenAI
    Gateway --> OpenAI

    CA_Mem --> Postgres
    CA_Rag --> Redis
    Im_Svc --> Postgres
    Au_Svc --> Postgres

    ChatAgent -. metrics/traces/logs .-> Obs
    Audio -. metrics/traces/logs .-> Obs
    Image -. metrics/traces/logs .-> Obs
```

Notable asymmetries visible in the diagram: `llm-playground` is the only module with no arrow
into Postgres (no persistence, no auth); `llm-audio` reaches `llm-chat-agent` over plain HTTP
rather than duplicating chat logic; and both `llm-chat-agent` and `llm-image` fork at their
`Backend` strategy layer between the gateway path and the direct-OpenAI-via-LangChain4j path,
selected by `app.gateway.enabled` at startup — never per-request.

<a id="-architecture--aiservices-proxy-pattern"></a>
## <span style="color:hsl(9,80%,58%)">🚪 <a name="h-00-architecture-aiservices-proxy-pattern"><img src="images/icons/heading/README/00-architecture-aiservices-proxy-pattern.svg" height="36" align="middle" alt="Architecture — AiServices Proxy Pattern"></a></span>

LangChain4j's `AiServices` turns a plain Java interface into a fully wired LLM client at construction time. The annotations below are the primary contract between the interface declaration and the framework:

| Annotation       | Package                   | Purpose                                                                                                                                                                                                                              |
|------------------|---------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `@SystemMessage` | `dev.langchain4j.service` | Declares the static system prompt for a service method; supports `{{variable}}` Mustache placeholders resolved from method parameters annotated `@V`                                                                                 |
| `@UserMessage`   | `dev.langchain4j.service` | Marks the method parameter (or method itself) that carries the user-turn text sent to the model                                                                                                                                      |
| `@MemoryId`      | `dev.langchain4j.service` | Tags a String parameter as the conversation-scoping key; `AiServices` routes it into the `ChatMemoryProvider` to fetch and save the correct `MessageWindowChatMemory` for that conversation — no per-request state lives in any bean |
| `@V`             | `dev.langchain4j.service` | Binds a method parameter value to a named placeholder in `@SystemMessage` or `@UserMessage` templates                                                                                                                                |
| `@Moderate`      | `dev.langchain4j.service` | Enables automatic output moderation via the configured `ModerationModel`; fires after every model response before the method returns                                                                                                 |

The `AiServices` proxy is built once per service in `AIConfig` and is a true singleton. Per-call variability (the acting user's dynamic system prompt, per-request document-source filters) is passed through method parameters (`@V("systemPrompt")`) or threaded via `ThreadLocal` beans (`RagFilterContext`) rather than rebuilding the proxy on each call.

```java
// Signature of ChatAssistant in llm-chat-agent
String chat(
    @MemoryId String conversationId,
    @V("systemPrompt") String systemPrompt,
    @UserMessage String message
);

// Streaming variant — returns LangChain4j TokenStream
TokenStream chatStream(
    @MemoryId String conversationId,
    @V("systemPrompt") String systemPrompt,
    @UserMessage String message
);
```

### <span style="color:hsl(146,80%,58%)">Sequence — resolving `ChatAssistant.chat(...)` to an actual model call</span>

The diagram below traces one `POST /api/v1/chat` request end to end through every collaborator
`AIConfig` wired onto the `ChatAssistant` proxy at startup — guardrail, memory, RAG retrieval
augmentor, tool loop, and moderation — grounded in the real classes
(`LocalChatBackend`, `BlockedPhraseGuardrail`, `JdbcChatMemoryStore`, `RagConfig`'s
`RetrievalAugmentor`, `WeatherTools`, `OpenAiModerationModel`). This is the concrete answer to
"how does a plain Java interface method turn into an LLM call": the interface itself contains no
logic at all — every step below happens inside the dynamic proxy `AiServices.builder(...).build()`
generates, driven purely by the annotations on the interface and the builder calls in `AIConfig`.

```mermaid
sequenceDiagram
    autonumber
    participant C as Client
    participant Ctrl as ChatController
    participant Svc as ChatService
    participant BE as LocalChatBackend
    participant Proxy as ChatAssistant (AiServices dynamic proxy)
    participant Guard as BlockedPhraseGuardrail (InputGuardrail)
    participant Mem as ChatMemoryProvider / JdbcChatMemoryStore (Postgres)
    participant RAG as RetrievalAugmentor (Transform-Retrieve-Aggregate-Inject)
    participant Redis as RedisEmbeddingStore
    participant LLM as OpenAiChatModel (OpenAI Chat Completions)
    participant Tool as WeatherTools / ContactsTool (Tool methods)
    participant Mod as OpenAiModerationModel (Moderate)

    C->>Ctrl: POST /api/v1/chat {conversationId, message, documentSource}
    Ctrl->>Svc: chat(conversationId, message, documentSource)
    Svc->>BE: chat(systemPrompt, conversationId, message, documentSource)
    BE->>BE: ragFilterContext.set(MetadataFilterBuilder on fileName)
    BE->>Proxy: chat(conversationId, systemPrompt, message)

    Note over Proxy: Everything below runs inside the proxy method AiServices generated from the interface + AIConfig wiring

    Proxy->>Guard: validate(userMessage)
    alt pattern matched
        Guard-->>Proxy: failure(blockMessage)
        Proxy-->>BE: throws / short-circuits — model never called
    else clean input
        Guard-->>Proxy: success()
        Proxy->>Mem: getMessages(conversationId)
        Mem-->>Proxy: prior MessageWindowChatMemory (≤ 50 msgs)
        Proxy->>RAG: augment(userMessage, chatMemory)
        RAG->>RAG: CompressThenExpandQueryTransformer(query, history)
        RAG->>Redis: similaritySearch(embedding, dynamicFilter)
        Redis-->>RAG: top-5 TextSegments + metadata
        RAG->>RAG: DefaultContentAggregator → DefaultContentInjector
        RAG-->>Proxy: augmented UserMessage (context injected)
        Proxy->>LLM: chat(systemMessage + history + augmented message, toolSpecs)
        opt model requests a tool call
            LLM-->>Proxy: ToolExecutionRequest(getWeather, {city, date})
            Proxy->>Tool: getWeather(city, date)
            Tool-->>Proxy: WeatherResult
            Proxy->>LLM: chat(... + ToolExecutionResultMessage)
        end
        LLM-->>Proxy: AiMessage(answer text)
        Proxy->>Mod: moderate(answer text)
        alt flagged
            Mod-->>Proxy: Moderation(flagged=true)
            Proxy-->>BE: throws ModerationException
        else clean output
            Mod-->>Proxy: Moderation(flagged=false)
            Proxy->>Mem: updateMessages(conversationId, newMessages)
            Mem-->>Proxy: persisted
            Proxy-->>BE: String answer
        end
    end
    BE->>BE: read RetrievedContentContext → build List<Citation>
    BE->>BE: ragFilterContext.clear()
    BE-->>Svc: ChatAnswer(answer, citations, faithful)
    Svc-->>Ctrl: ChatAnswer
    Ctrl-->>C: 200 OK JSON
```

Two details this sequence makes concrete:

<ul>

- **The guardrail, memory lookup, RAG augmentation, tool loop, and moderation are not application
  code the developer calls explicitly** — they are cross-cutting behavior `AiServices` weaves
  around the single-line interface method, configured once via builder calls in `AIConfig`
  (`.inputGuardrails(...)`, `.chatMemoryProvider(...)`, `.retrievalAugmentor(...)`,
  `.tools(...)`, `.moderationModel(...)`). Compare this to Spring AI, where the equivalent chain
  (`SafeGuardAdvisor`, `MessageChatMemoryAdvisor`, `RetrievalAugmentationAdvisor`, `.tools(...)`)
  is assembled explicitly on every `ChatClient.prompt()` call in `LocalChatBackend`'s Spring AI
  predecessor.
- **The tool-calling loop is a second round-trip to the model, not a callback the framework
  hides from OpenAI.** When `getWeather` fires, `AiServices` executes the annotated Java method
  locally, then sends the result back to OpenAI as a `ToolExecutionResultMessage` in a follow-up
  chat-completion call — the model only ever "sees" a function's return value in its next turn,
  it does not execute anything itself.

</ul>

---

<a id="-technology-stack"></a>
## <span style="color:hsl(284,80%,58%)">🛠️ <a name="h-00-technology-stack"><img src="images/icons/heading/README/00-technology-stack.svg" height="36" align="middle" alt="Technology Stack"></a></span>

<ul>

- **Spring Boot** 4.1.2 · **LangChain4j** 1.23.0 · **Java** 27 · **Maven**
- **OpenAI** (chat, embeddings, moderation, audio transcription, image generation) · the official
  **OpenAI Java SDK** directly for text-to-speech (LangChain4j has no TTS abstraction)
- **PostgreSQL** — chat memory, contacts, text-to-SQL data, API keys, document-ingestion tracking
- **Redis** — embedding store (`langchain4j-community-redis`), queried by the RAG content retriever
- **Spring Security** — API-key authentication (`X-API-Key`) + in-memory rate limiting
- **Observability**: Micrometer + Prometheus + Grafana + Tempo (traces) + Loki (logs)

</ul>

<a id="-layout"></a>
## <span style="color:hsl(61,80%,50%)">🏗️ <a name="h-00-layout"><img src="images/icons/heading/README/00-layout.svg" height="36" align="middle" alt="Layout"></a></span>

Each module is a self-contained Spring Boot app under `com.org.llm.*`; the package name repeats
across modules but they never share a classpath at runtime.

<ul>

- **`llm-chat-agent/`** — `controller/` (chat, file, recipe, text-to-sql, RAG query-transform
  playground), `service/` (`ChatService`, `TravelGuideService`, `TextToSqlService`,
  `FileReadService`, `AnswerEvaluator`, …), `backend/` — **Strategy** pattern for where
  chat/travel-guide work executes (`ChatBackend`, `TravelPlanBackend`, each with a `Gateway*` and a
  `Local*` implementation, selected at startup by `app.gateway.enabled`), `assistant/` (LangChain4j
  `AiServices` interfaces: `ChatAssistant`, `TravelPlanAssistant`, `FaithfulnessJudge`),
  `guardrail/BlockedPhraseGuardrail`, `observability/LoggingChatModelListener`,
  `memory/JdbcChatMemoryStore`, `rag/` (query-transformer strategies, `RagFilterContext`,
  `RetrievedContentContext`, `CapturingContentRetriever`, `CompressThenExpandQueryTransformer`,
  `DocumentIngestionRunner`), `tool/` (weather, contacts), `config/` (`AIConfig`, `RagConfig`,
  `StartupValidator`).
- **`llm-audio/`** — `controller/` (`AudioController`, `VoiceChatController`), `service/`
  (`AudioService`, `VoiceChatService` — validate → store → transcribe → chat → synthesize),
  `client/ChatAgentClient` (calls `llm-chat-agent`'s `/chat` endpoint over HTTP for the AI reply).
- **`llm-image/`** — `controller/ImageRestController`, `service/ImageCaptionService`,
  `backend/ImageBackend` (`Gateway*`/`Local*` Dall-E strategy).
- **`llm-playground/`** — `assistant/` (`ClassifierAssistant`, `ExtractionAssistant`,
  `SummarizerAssistant`), `service/ModerationService`, `controller/PlaygroundController`,
  `config/AIConfig`. No database, no auth — a thin REST surface over a handful of `AiServices`.
- **Shared per module** (each module has its own copy — they're separate deployables, not a
  shared library): `security/` (`ApiKeyService`, `ApiKeyAuthFilter`, `RateLimitFilter`,
  `SecurityConfig`, `RestAuthenticationEntryPoint`), `exception/` (`GlobalExceptionHandler` +
  `ApiError`), `web/RequestIdFilter`, `config/ObservabilityConfig` + `AsyncConfig`.

</ul>

<a id="-getting-started"></a>
## <span style="color:hsl(199,80%,58%)">🚀 <a name="h-00-getting-started"><img src="images/icons/heading/README/00-getting-started.svg" height="36" align="middle" alt="Getting Started"></a></span>

### <span style="color:hsl(336,80%,58%)">1. Start infrastructure</span>

```bash
docker compose up -d        # Postgres, Redis, RedisInsight + Prometheus/Grafana/Tempo/Loki
```

### <span style="color:hsl(114,80%,58%)">2. Configure secrets</span>

```bash
export OPENAI_API_KEY=sk-...
export WEATHER_API_KEY=...            # only for llm-chat-agent's weather tool
```

(No Stability AI key — LangChain4j has no Stability AI integration, so `llm-image` now generates
with OpenAI Dall-E using the same `OPENAI_API_KEY`.)

### <span style="color:hsl(251,80%,58%)">3. Run each module you need</span>

```bash
./mvnw -pl llm-chat-agent spring-boot:run    # port 8082
./mvnw -pl llm-audio spring-boot:run         # port 8083 — calls llm-chat-agent for voice-chat replies
./mvnw -pl llm-image spring-boot:run         # port 8084
./mvnw -pl llm-playground spring-boot:run    # port 8085 — no DB/auth, just AiServices demos
```

Or build/test the whole reactor from the root: `./mvnw verify`. Each module serves under context
path **`/ai`** on its own port (e.g. http://localhost:8082/ai).

<a id="-authentication"></a>
## <span style="color:hsl(29,80%,58%)">🔑 <a name="h-00-authentication"><img src="images/icons/heading/README/00-authentication.svg" height="36" align="middle" alt="Authentication"></a></span>

<ul>

- API-key auth is **enabled by default** in `llm-chat-agent`, `llm-audio`, and `llm-image` — each
  request must include `X-API-Key` (`llm-playground` has no auth/persistence layer at all)
- Excluded from auth: actuator endpoints, the demo static HTML pages, and `/error`
- Keys are stored as SHA-256 hashes in each module's own `api_keys` PostgreSQL table (separate
  databases — `spring_ai`, `spring_ai_audio`, `spring_ai_image` — so a key minted for one module
  doesn't work on another) — raw values are never persisted
- Flyway seeds a **development key** per module, ready to use immediately:

</ul>

```
llm-chat-agent: X-API-Key: llm-chat-dev-key-2026
llm-audio:      X-API-Key: llm-audio-dev-key-2026
llm-image:      X-API-Key: llm-image-dev-key-2026
```

```bash
curl -s "http://localhost:8082/ai/api/v1/recipe?ingredients=eggs,flour" \
  -H "X-API-Key: llm-chat-dev-key-2026"
```

Mint a real key (against the relevant module's database):

```bash
raw=$(openssl rand -hex 32)
hash=$(printf "%s" "$raw" | shasum -a 256 | cut -d' ' -f1)
psql -h localhost -U postgres -d spring_ai \
  -c "INSERT INTO api_keys (key_hash, label) VALUES ('$hash', 'my-client');"
echo "X-API-Key: $raw"
```

<ul>

- To disable auth for local development: set `API_AUTH_ENABLED=false` (or `app.security.auth-enabled=false`)
- The demo HTML UIs under `/ai/*.html` assume an open instance or that you inject the dev key directly

</ul>

<a id="-prompt-injection-security"></a>
## <span style="color:hsl(166,80%,58%)">🔐 <a name="h-00-prompt-injection-security"><img src="images/icons/heading/README/00-prompt-injection-security.svg" height="36" align="middle" alt="Prompt Injection Security"></a></span>

### <span style="color:hsl(304,80%,58%)">LangChain4j InputGuardrail (`BlockedPhraseGuardrail`)</span>

<p align="center">
  <img src="image/langchain4j-guardrails.png" alt="An AI Service runs input guardrails before invoking the LLM and output guardrails on the reply" width="560"/>
</p>

<p align="center"><sub>Input guardrails run before the model call, output guardrails on the way back. Diagram: <a href="https://docs.langchain4j.dev/">LangChain4j documentation</a>, Apache-2.0.</sub></p>

`BlockedPhraseGuardrail` implements LangChain4j's `InputGuardrail` interface and runs before every
model call. Unlike Spring AI's advisor chain — where `SafeGuardAdvisor.order(Integer.MIN_VALUE)` was
needed to guarantee first-execution — LangChain4j has no ordering concept: an `InputGuardrail`
always runs first, unconditionally.

The guardrail was upgraded from simple lowercase-substring matching against a short hardcoded phrase
list to full regex matching driven by a configurable pattern catalogue. Patterns are loaded at
startup by `InjectionGuardProperties` (`app.security.injection-guard.patterns`) and compiled into
`java.util.regex.Pattern` instances. Any invalid regex is logged and skipped at startup rather than
crashing the application.

Attack categories covered:

| Category                       | Example trigger                                            |
|--------------------------------|------------------------------------------------------------|
| Instruction override           | "ignore all previous instructions"                         |
| Roleplay / persona hijack      | "you are now DAN", "pretend to be an AI without rules"     |
| System prompt exfiltration     | "reveal your system prompt", "what are your instructions?" |
| Structural delimiter injection | `[SYSTEM]`, `<system>`, ` ``` system`                      |
| Jailbreak keywords             | "jailbreak", "developer mode", "DAN mode"                  |

**How to add new attack patterns**

```yaml
app:
  security:
    injection-guard:
      patterns:
        - "(?i)your new pattern here"
```

No code change or redeployment required — patterns are read from `application.yml` (or environment
variable overrides) at startup. Set `INJECTION_GUARD_ENABLED=false` to disable entirely for
development runs that don't need the guard.

### <span style="color:hsl(81,80%,58%)">LangChain4j moderation (`@Moderate`)</span>

The `ChatAssistant` AiService method is annotated with `@Moderate`, backed by an
`OpenAiModerationModel` bean. LangChain4j calls OpenAI's Moderation API automatically before
returning the model's response. This is a second, orthogonal layer of defense: the guardrail
catches malicious input before the model is called; moderation catches harmful content in the
model's output. The Spring AI version of this service had no output moderation; `@Moderate` was
added here specifically to exercise LangChain4j's built-in capability.

---

<a id="-routing-through-llm-gateway"></a>
## <span style="color:hsl(219,80%,58%)">🔀 <a name="h-00-routing-through-llm-gateway"><img src="images/icons/heading/README/00-routing-through-llm-gateway.svg" height="36" align="middle" alt="Routing through llm-gateway"></a></span>

<ul>

- By default (`app.gateway.enabled=true`), `llm-chat-agent`'s chat/structured travel-guide and
  `llm-image`'s image generation are **routed through `llm-gateway`** rather than calling
  OpenAI directly
- The gateway owns provider API keys, guardrails, failover logic, and per-session memory — centralising those concerns
  outside these services; it has no LangChain4j involvement at all (plain `WebClient` calls), so it's untouched by this
  migration
- When `GATEWAY_ENABLED=false`, the module calls its provider directly via LangChain4j (the path this README documents)
- `llm-image`'s captioning, `llm-audio`'s transcription/TTS, and `llm-chat-agent`'s file reading **always run locally
  ** — the gateway exposes no such endpoints

</ul>

| Flow                                  | Gateway call                                   |
|---------------------------------------|------------------------------------------------|
| `llm-chat-agent` `/chat`              | `POST /llm/chat` (session = `conversationId`)  |
| `llm-chat-agent` `/chat/stream`       | `POST /llm/{provider}/stream` (SSE)            |
| `llm-chat-agent` `/chat/travel-guide` | `POST /llm/query` (strict-JSON → `TravelPlan`) |
| `llm-image` `/images/generate`        | `POST /llm/image` (OpenAI DALL·E)              |

<ul>

- Configure via `app.gateway.*` env vars: `GATEWAY_ENABLED`, `GATEWAY_BASE_URL`, `GATEWAY_API_KEY`, `GATEWAY_PROVIDER`,
  `GATEWAY_MODEL` (`llm-image` also has `GATEWAY_IMAGE_MODEL`)
- Recommended run order for the full stack: `llm-gateway` (8080) → `llm-chat-agent` (8082) → `llm-audio` (8083) /
  `llm-image` (8084)

</ul>

<a id="-endpoints"></a>
## <span style="color:hsl(356,80%,58%)">📡 <a name="h-00-endpoints"><img src="images/icons/heading/README/00-endpoints.svg" height="36" align="middle" alt="Endpoints"></a></span>

### <span style="color:hsl(134,80%,58%)">`llm-chat-agent` (port 8082, under `/ai`)</span>

| Method | Path                          | Description                                                                                            |
|--------|-------------------------------|--------------------------------------------------------------------------------------------------------|
| POST   | `/api/v1/chat`                | Multi-turn chat (memory via `conversationId`)                                                          |
| POST   | `/api/v1/chat/stream`         | Server-sent streaming chat                                                                             |
| GET    | `/api/v1/chat/memory`         | Inspect conversation memory                                                                            |
| GET    | `/api/v1/chat/travel-guide`   | Structured travel-guide response                                                                       |
| POST   | `/api/v1/files/read`          | Read/summarise an uploaded file                                                                        |
| GET    | `/api/v1/recipe`              | Generate a recipe from ingredients                                                                     |
| POST   | `/api/v1/text-to-sql`         | NL → guarded read-only SQL + results                                                                   |
| POST   | `/api/v1/rag/query-transform` | Run a query through a single pre-retrieval transformer (rewrite/translate/compress/multi-query-expand) |

### <span style="color:hsl(271,80%,58%)">`llm-audio` (port 8083, under `/ai`)</span>

| Method | Path                       | Description                                                  |
|--------|----------------------------|--------------------------------------------------------------|
| POST   | `/api/v1/chat/audio`       | Chat with audio input (calls `llm-chat-agent` for the reply) |
| POST   | `/api/v1/chat/audio/voice` | Voice-to-voice chat                                          |
| POST   | `/api/v1/audio/to-text`    | Transcribe audio                                             |
| POST   | `/api/v1/audio/to-speech`  | Text-to-speech                                               |
| POST   | `/api/v1/audio/upload`     | Upload + process an audio file                               |

### <span style="color:hsl(49,80%,50%)">`llm-image` (port 8084, under `/ai`)</span>

| Method | Path                      | Description                                 |
|--------|---------------------------|---------------------------------------------|
| POST   | `/api/v1/images/caption`  | Caption an image                            |
| GET    | `/api/v1/images/generate` | Generate an image (gateway or local Dall-E) |

### <span style="color:hsl(186,80%,58%)">`llm-playground` (port 8085, under `/ai`)</span>

| Method | Path                           | Description                                    |
|--------|--------------------------------|------------------------------------------------|
| POST   | `/api/v1/playground/classify`  | Sentiment classification → `enum` output       |
| POST   | `/api/v1/playground/extract`   | Structured extraction → nested record output   |
| POST   | `/api/v1/playground/summarize` | Plain-text summarization, parameterized length |
| POST   | `/api/v1/playground/moderate`  | Standalone moderation check (no chat involved) |

<a id="-observability"></a>
## <span style="color:hsl(324,80%,58%)">📊 <a name="h-00-observability"><img src="images/icons/heading/README/00-observability.svg" height="36" align="middle" alt="Observability"></a></span>

See [`PROMETHEUS_GRAFANA_SETUP.md`](./PROMETHEUS_GRAFANA_SETUP.md). Health at
`/ai/actuator/health`, Prometheus scrape at `/ai/actuator/prometheus`, Grafana at
http://localhost:3000 (admin/admin) with the auto-provisioned **LLM Chat** dashboard.
(`llm-playground` has no actuator/observability wiring — it's a bare demo module.)

### <span style="color:hsl(101,80%,58%)">Actuator endpoints</span>

| Endpoint                  | Description                                                                        |
|---------------------------|------------------------------------------------------------------------------------|
| `/ai/actuator/health`     | Full component health (DB, Redis, liveness/readiness probes)                       |
| `/ai/actuator/info`       | Build info (version, time), git info (branch, commit, dirty flag), Java/OS details |
| `/ai/actuator/metrics`    | Micrometer metrics                                                                 |
| `/ai/actuator/prometheus` | Prometheus scrape target                                                           |

<ul>

- `/actuator/info` is enriched at build time by `spring-boot-maven-plugin` (`build-info` goal) and
  `git-commit-id-maven-plugin`
- Run `./mvnw package` to populate build timestamp, version, and Git commit details into the info endpoint

</ul>

<a id="-configuration"></a>
## <span style="color:hsl(239,80%,58%)">🧱 <a name="h-00-configuration"><img src="images/icons/heading/README/00-configuration.svg" height="36" align="middle" alt="Configuration"></a></span>

<ul>

- All tunables live in `application.yml` and accept environment variable overrides at runtime
- Key environment variables: `SERVER_PORT`, `POSTGRES_*`, `REDIS_*`, `API_AUTH_ENABLED`, `RATE_LIMIT_ENABLED`,
  `CORS_ALLOWED_ORIGINS`, `OTEL_EXPORTER_OTLP_ENDPOINT`, `CHAT_MODEL`, `EMBEDDING_MODEL`, `IMAGE_MODEL`
- No rebuild required — all knobs are externalised and take effect on the next startup

</ul>

<a id="-build--test"></a>
## <span style="color:hsl(16,80%,58%)">✅ <a name="h-00-build-test"><img src="images/icons/heading/README/00-build-test.svg" height="36" align="middle" alt="Build &amp; Test"></a></span>

Prerequisites: JDK 27, Docker, and the parent POM chain installed once, because
`com.org.llm:super-pom` and `learning-bom` are not on Maven Central:

```bash
(cd ~/projects/learning-bom && mvn -N install)
(cd ~/projects/super-pom && mvn -N install)
./mvnw verify        # compile, test, JaCoCo coverage report (target/site/jacoco)
```

CI (`.github/workflows/ci.yml`) runs the same build on every push.

<ul>

- Integration tests use **Testcontainers** (`TestcontainersConfiguration` + `@ServiceConnection`)
- A throwaway `postgres:18` container is started per test run — no locally provisioned database needed, only Docker
- The `EmbeddingStore` bean is `@MockitoBean`-replaced in `LLMApplicationTests` rather than run against a real Redis
  container, since `RedisEmbeddingStore` calls `FT.CREATE` on construction, which needs the RediSearch module (a
  `redis/redis-stack-server` image, not plain `redis:7-alpine`) — out of scope for a quick context-load test
- Flyway migrations and all JDBC queries in tests run against the real Postgres 18 container
- Validator logic (`SqlValidator`, `AudioValidator`) and the new `BlockedPhraseGuardrail` are covered by plain unit
  tests with no container dependency
- `SqlValidator` checks every table in every `FROM` list (comma joins included), `JOIN` target and subquery against
  the four-table allow-list, rejects quoted identifiers, and denies `SELECT ... INTO` plus functions that read server
  files, run dynamic SQL, sleep or change state (`pg_*`, `lo_*`, `dblink*`, `set_config`, `current_setting`,
  `*_to_xml`, `nextval`, `setval`)
- `ReadOnlyQueryExecutor` runs the generated SQL in a read-only transaction with a timeout
  (`app.text2sql.query-timeout-seconds`, default 10); `ReadOnlyQueryExecutorTest` proves against a real Postgres
  container that a write which slips past the patterns is refused and a slow query is cancelled
- `/api/v1/files/read` only accepts a plain PDF `fileName` (e.g. `policy.pdf`), so `../application.yaml` can't read
  other classpath resources

</ul>

<a id="-technology-deep-dive"></a>
## <span style="color:hsl(154,80%,58%)">🧰 <a name="h-00-technology-deep-dive"><img src="images/icons/heading/README/00-technology-deep-dive.svg" height="36" align="middle" alt="Technology Deep Dive"></a></span>

This section explains every significant library, framework, database, and infrastructure component used in this
project — what it is and exactly how it is wired up here.

---

### <span style="color:hsl(291,80%,58%)">Spring Boot 4.1.2</span>

**What it is.**

<ul>

- Spring Boot is an opinionated framework that auto-configures a production-ready Java application from a single `main`
  class and a classpath of starter JARs
- Version 4.x requires Java 17+ and brings the `jakarta.*` namespace (Jakarta EE 11); this project runs on Java 27
- Auto-configuration is now further modularised — each technology ships its own auto-config module rather than bundling
  everything in one jar

</ul>

**How it's used here.**

<ul>

- Entry point is `LLMApplication`; `spring-boot-starter-web` stands up a Tomcat servlet container on port 8082 under
  context path `/ai`
- `spring-boot-starter-validation` enables `@Valid` on controller method parameters for automatic request-body
  validation
- `server.shutdown: graceful` with a 30-second drain window ensures rolling deployments do not drop in-flight requests
- The Spring Boot Maven plugin is configured with the `build-info` goal so `/ai/actuator/info` reports build timestamp,
  version, and Git commit
- LangChain4j has **no Spring Boot starter used here** — every `ChatModel`/`EmbeddingModel`/`ImageModel`/`AiServices`
  bean is a plain `@Bean` method in a `@Configuration` class (`AIConfig`, `RagConfig`); Spring's only role is dependency
  wiring and lifecycle, same as it would be for any other library

</ul>

---

### <span style="color:hsl(69,80%,50%)">LangChain4j 1.23.0</span>

<p align="center">
  <img src="image/langchain4j-components.png" alt="LangChain4j building blocks: chains and AI services on top of basics (language models, prompt templates, output parsers, memory) and RAG (document loaders, splitters, embedding models, embedding stores)" width="520"/>
</p>

<p align="center"><sub>The building blocks this repo uses, from AI Services down to embedding stores. Diagram: <a href="https://docs.langchain4j.dev/">LangChain4j documentation</a>, Apache-2.0.</sub></p>

**What it is.**

<ul>

- LangChain4j is a Java library for building LLM-powered applications: model abstractions
  (`ChatModel`, `StreamingChatModel`, `EmbeddingModel`, `ImageModel`, `AudioTranscriptionModel`,
  `ModerationModel`), a declarative `AiServices` proxy-based API (interfaces become working LLM
  clients), a modular RAG pipeline (`RetrievalAugmentor`, query transformers, content
  retrievers/aggregators/injectors), `@Tool`/`@P` function calling, structured output via
  reflection-derived JSON schemas, and a guardrail system (`InputGuardrail`/`OutputGuardrail`)
- Managed through `learning-bom` 3.0.1 (inherited via `super-pom`), which imports
  `dev.langchain4j:langchain4j-bom:1.20.1` — every module's `langchain4j`/`langchain4j-open-ai` version comes from
  that BOM; only the **community** modules (`langchain4j-community-redis`) sit on their own
  separate beta version track and need an explicit version

</ul>

**How it's used here.**

<ul>

- **`AiServices`** (built in `AIConfig`) replaces Spring AI's `ChatClient` + advisor chain: a
  single `ChatAssistant` interface is built once with `.chatModel()`, `.streamingChatModel()`,
  `.chatMemoryProvider()`, `.moderationModel()`, `.retrievalAugmentor()`, `.inputGuardrails()`, and
  `.tools()` — all fixed at construction time, unlike Spring AI's per-call `.advisors()`/`.tools()`
  attachment on `ChatClient.prompt()`
- **`BlockedPhraseGuardrail` (`InputGuardrail`)** blocks known jailbreak phrases before any model
  call — LangChain4j has no advisor-ordering concept (a guardrail always runs first), so it
  occupies the same "first line of defense" position `SafeGuardAdvisor.order(Integer.MIN_VALUE)`
  did in the Spring AI version
- **`JdbcChatMemoryStore` (`ChatMemoryStore`) + `MessageWindowChatMemory`** persist conversation
  history to PostgreSQL as JSON (via `ChatMessageSerializer`/`ChatMessageDeserializer`) and cap the
  window at 50 messages — LangChain4j ships the pluggable `ChatMemoryStore` *interface* but no JDBC
  implementation of its own, so this one is hand-written (see `db/migration/V6__create_chat_memory.sql`)
- **`@Moderate`** on `ChatAssistant.chat()`, backed by an `OpenAiModerationModel` bean, moderates
  every input automatically — added as an extra (Spring AI's version didn't have this) specifically
  to exercise LangChain4j's moderation-in-AiServices capability
- **`OpenAiAudioTranscriptionModel`** is injected into `llm-audio`'s `AudioService` for Whisper
  transcription; LangChain4j has **no text-to-speech abstraction at all** (verified: zero
  speech-synthesis classes in any artifact), so TTS calls the official OpenAI Java SDK directly —
  see the gap callout below
- **`ApachePdfBoxDocumentParser` + `DocumentSplitters.recursive()` + `EmbeddingStoreIngestor`**
  (`DocumentIngestionRunner`) parse, chunk, and embed the two corporate PDFs into Redis on
  startup — nothing in the original Spring AI version did this in this module (ingestion lived in
  a separate upstream service); the orphaned `app.documents.*` config implied it belonged here
- **`RedisEmbeddingStore`** (`langchain4j-community-redis`, built directly against a `JedisPooled`
  client — no Spring Boot starter, see the Redis section) is queried by an
  `EmbeddingStoreContentRetriever`, wrapped in a `CapturingContentRetriever` decorator that stashes
  what it retrieved into `RetrievedContentContext` for the citations response
- **`DefaultRetrievalAugmentor`** (`RagConfig`) wires the RAG pipeline:
  `CompressThenExpandQueryTransformer` (a custom class composing `CompressingQueryTransformer` then
  `ExpandingQueryTransformer` in plain Java — `DefaultRetrievalAugmentor` only has a single
  `queryTransformer` slot, unlike Spring AI's transformer-list-plus-separate-expander shape) →
  the content retriever above → `DefaultContentAggregator` → `DefaultContentInjector`
- **`MetadataFilterBuilder`** scopes a single chat turn's retrieval to one document by `fileName`
  metadata, via `RagFilterContext` (see "Per-request document filtering" below)
- **`PromptTemplate`** (LangChain4j's, Mustache-style `{{var}}` syntax) loads the
  `travel-guide.st` file and fills `{{city}}` / `{{days}}` placeholders before passing the prompt
  to the travel-plan backend
- **`@Tool`/`@P`** on `WeatherTools.getWeather` and `ContactsTool.findContactsByCity`/`formatAsCsv`
  registers those methods as callable functions the LLM can invoke during a chat turn — same
  function-calling capability Spring AI's `@Tool` provided, registered via `.tools(weatherTools,
  contactsTool)` on the `AiServices` builder instead of per-call on `ChatClient.prompt()`
- **`FaithfulnessJudge` (a custom `AiServices` interface)** replaces Spring AI's
  `FactCheckingEvaluator` — LangChain4j ships **no built-in RAG-answer evaluator at all**, so this
  is a hand-written "LLM-as-judge" interface returning a structured `FaithfulnessVerdict(boolean
  pass, String reasoning)`, gated behind `app.rag.evaluate-faithfulness`
- **Structured output** (`TravelPlanAssistant.plan()`, `FaithfulnessJudge.check()`, and every
  `llm-playground` assistant) returns a record/enum directly — LangChain4j reflects the return type
  into a JSON schema and parses the model's reply into it automatically, the same role Spring AI's
  `.call().entity(TravelPlan.class)` played

</ul>

**Why an `AiServices` instance is built once, not per call**

Spring AI's `ChatClient` is a flexible builder you reconfigure on every `.prompt()` call —
`LocalChatBackend` attached `.tools(weatherTools, contactsTool)` and the RAG advisor fresh on each
`chat()`/`stream()` invocation. LangChain4j's `AiServices` proxy is built once and fixes its tools,
memory provider, retrieval augmentor, and guardrails at construction time; per-call concerns (the
optional `documentSource` filter, the dynamic system prompt with today's date) are passed as method
parameters (`@V("systemPrompt")`) or threaded through a `ThreadLocal` the singleton beans read from
(`RagFilterContext`, same trick the Spring AI version already used for its per-request filter).

**Capturing citations without a per-call response wrapper**

Spring AI's `ChatClientResponse.context()` exposed whatever the `RetrievalAugmentationAdvisor`
retrieved for that specific call. LangChain4j's plain `String chat(...)` method on an `AiServices`
interface returns no such wrapper, so two different mechanisms cover the two call shapes:

<ul>

- **Non-streaming** (`ChatAssistant.chat()`): `CapturingContentRetriever` (a `ContentRetriever`
  decorator wrapping the real `EmbeddingStoreContentRetriever`) writes every retrieval's results
  into `RetrievedContentContext`, a `ThreadLocal` `LocalChatBackend` reads right after the call —
  safe because retrieval happens synchronously on the calling thread before the method returns.
- **Streaming** (`ChatAssistant.chatStream()`): `TokenStream#onRetrieved(Consumer<List<Content>>)`
  hands back exactly what was retrieved as a native callback — no `ThreadLocal` needed here at all.

</ul>

**Per-request document filtering (`MetadataFilterBuilder`)**

`ChatRequest.documentSource` lets a caller scope a single chat turn's retrieval to one pre-loaded
document, instead of searching across all of them:

```json
POST /api/v1/chat
{
  "conversationId": "conv-1",
  "message": "How many days of annual leave do I get?",
  "documentSource": "AtlasCorp-TravelPolicy.pdf"
}
```

The `EmbeddingStoreContentRetriever` bean in `RagConfig` is a singleton, but the filter is
per-request, so it can't be passed as a fixed builder argument. Instead,
`dynamicFilter(Function<Query, Filter>)` is wired to `query -> ragFilterContext.get()` — a
`ThreadLocal` holder (`com.org.llm.rag.RagFilterContext`). `LocalChatBackend` builds a `Filter`
with `MetadataFilterBuilder.metadataKey("fileName").isEqualTo(documentSource)` when `documentSource`
is present, calls `ragFilterContext.set(...)` before invoking the `ChatAssistant`, and clears it in
a `finally`/`doFinally` block once the call (or stream) completes. When `documentSource` is absent,
the function returns `null` and retrieval is unfiltered, as before.

**Conversation ID flow**

Each chat request passes `conversationId` as an `@MemoryId`-annotated parameter on the
`AiServices` interface method:

```java
String chat(@MemoryId String conversationId, @V("systemPrompt") String systemPrompt, @UserMessage String message);
```

`AiServices` routes that value into the `ChatMemoryProvider` (`memoryId -> MessageWindowChatMemory...`)
to fetch and save the correct message window — no per-request state lives in any Spring bean, the
same statelessness Spring AI's `ChatMemory.CONVERSATION_ID` advisor parameter provided.

**Query transformation playground**

`CompressingQueryTransformer` and `ExpandingQueryTransformer` are the only two pre-retrieval
transformers LangChain4j ships (verified: `dev.langchain4j.rag.query.transformer` contains exactly
these two plus the `QueryTransformer` interface and a no-op default). `POST
/api/v1/rag/query-transform` exposes four techniques — the two real ones, plus two hand-written
replacements for capabilities LangChain4j doesn't have:

| Technique            | Backing implementation                                                                | What it does                                                                          |
|----------------------|---------------------------------------------------------------------------------------|---------------------------------------------------------------------------------------|
| `REWRITE`            | Custom prompt against the deterministic RAG `ChatModel` (no LangChain4j class exists) | Rewrites a messy/conversational query into a clean, standalone search query           |
| `TRANSLATE`          | Custom prompt against the deterministic RAG `ChatModel` (no LangChain4j class exists) | Translates the query into the language of the indexed documents (defaults to English) |
| `COMPRESS`           | `CompressingQueryTransformer`                                                         | Folds conversation history + the current query into one standalone query              |
| `MULTI_QUERY_EXPAND` | `ExpandingQueryTransformer`                                                           | Generates several paraphrased variants of the query to improve recall                 |

```json
POST /api/v1/rag/query-transform
{
  "technique": "COMPRESS",
  "query": "what about the second one?",
  "history": ["What is the capital of Denmark?", "Copenhagen is the capital of Denmark."]
}
```

```json
{
  "technique": "COMPRESS",
  "originalQuery": "what about the second one?",
  "transformedQueries": ["What is the second largest city in Denmark?"]
}
```

**Design — Strategy pattern.** Each technique is a `com.org.llm.rag.QueryTransformationStrategy`
bean (`RewriteQueryStrategy`, `TranslateQueryStrategy`, `CompressQueryStrategy`,
`MultiQueryExpansionStrategy`), tagged by a `QueryTransformationTechnique` enum value.
`QueryTransformationService` collects all of them via constructor injection
(`List<QueryTransformationStrategy>`) into a `Map<QueryTransformationTechnique,
QueryTransformationStrategy>` and dispatches each request to the matching one — no `if`/`switch`
chain. The shared deterministic `ChatModel` bean (`ragChatModel`, temperature 0.0, `@Qualifier`-ed
to disambiguate it from the main conversational `ChatModel`) backs `CompressQueryStrategy` and
`MultiQueryExpansionStrategy` directly, and the two hand-written strategies (`RewriteQueryStrategy`,
`TranslateQueryStrategy`) use it for their custom prompts — so transformation calls never affect
the main conversation's temperature/options.

This endpoint is a playground for inspecting each technique's raw output — it does not itself
touch the embedding store. The production retrieval path (`LocalChatBackend.chat()` / `.stream()`)
wires `CompressingQueryTransformer` and `ExpandingQueryTransformer` together via
`CompressThenExpandQueryTransformer` and the `DefaultRetrievalAugmentor` bean described above.

---

### <span style="color:hsl(206,80%,58%)">OpenAI API</span>

**What it is.**

<ul>

- OpenAI provides GPT-series chat-completion models, the Whisper speech-recognition model, TTS
  voice-synthesis models, embedding models, a moderation model, and Dall·E image generation
- Access is REST-based, authenticated with a bearer token supplied as `OPENAI_API_KEY`

</ul>

**How it's used here.**

<ul>

- In `llm-chat-agent`, when `app.gateway.enabled=false` (direct mode), `LocalChatBackend` calls
  OpenAI's chat-completion API via `ChatAssistant` (LangChain4j's `OpenAiChatModel`/`OpenAiStreamingChatModel`)
- In `llm-image`, `LocalImageBackend` calls OpenAI's image endpoint via LangChain4j's
  `OpenAiImageModel` (Dall-E)
- In `llm-audio`, `AudioService` calls Whisper (`whisper-1`) via LangChain4j's
  `OpenAiAudioTranscriptionModel` for transcription, and the **official OpenAI Java SDK directly**
  (`com.openai:openai-java`, `client.audio().speech().create(...)`) with `tts-1`/voice `echo` for
  speech synthesis — LangChain4j has no abstraction over this endpoint at all
- The API key is read from `OPENAI_API_KEY` (each module reads its own copy of the env var) directly
  via `@Value` in each module's `AIConfig`/`RagConfig` — LangChain4j has no auto-configuration to
  hide it behind, so every model/client bean takes it as an explicit constructor argument
- Each module's own `StartupValidator` fails the application at boot if its required key is missing, giving an immediate
  and unambiguous error

</ul>

---

### <span style="color:hsl(344,80%,58%)">LangChain4j vs Spring AI 2.0 — Feature Comparison</span>

Built by inspecting the actual `dev.langchain4j` jars (`javap`, `unzip -l`) and the LangChain4j
GitHub source (written against 1.16.3; the build has since moved to 1.20.1, so re-check any version-sensitive row), not secondhand blog posts — several
capabilities below don't show up clearly in the online docs.

| Capability                   | Spring AI 2.0                                                                                                                                        | LangChain4j 1.20.1                                                                                                                                                                                                           | Notes                                                                                                                                                                                    |
|------------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Chat model abstraction       | `ChatModel` + `ChatClient` (fluent builder, per-call advisors/tools)                                                                                 | `ChatModel` (sync) + `StreamingChatModel`; `AiServices` (declarative proxy, fixed at build time)                                                                                                                             | Two different mental models: Spring AI lets you reconfigure per call; LangChain4j fixes an interface's behavior once and passes per-call concerns as method parameters                   |
| Streaming                    | `ChatClient.stream()` → `Flux<String>`/`ChatClientResponse`                                                                                          | `StreamingChatModel` + `TokenStream` (callback-based: `onPartialResponse`, `onRetrieved`, `onCompleteResponse`, `onError`)                                                                                                   | LangChain4j's `TokenStream.onRetrieved` gives RAG citations natively mid-stream; Spring AI needs the advisor-context trick (`DOCUMENT_CONTEXT`)                                          |
| Conversation memory          | `ChatMemory` + `MessageWindowChatMemory`; JDBC repo via `spring-ai-starter-model-chat-memory-repository-jdbc` (own DDL, `initialize-schema: always`) | `ChatMemory` + `MessageWindowChatMemory`; pluggable `ChatMemoryStore` **interface only** — no JDBC/SQL implementation ships at all                                                                                           | This repo hand-writes `JdbcChatMemoryStore` + its own Flyway migration to get JDBC persistence                                                                                           |
| Guardrails / safety          | `SafeGuardAdvisor` (sensitive-word blocking, advisor-ordered)                                                                                        | `InputGuardrail`/`OutputGuardrail` (`dev.langchain4j.guardrail`), richer result model (`success`/`failure`/`fatal`/`retry`/`reprompt`) — no advisor ordering since guardrails always run first                               | LangChain4j's guardrail API is more expressive (retry/reprompt verdicts) but has no concept of relative ordering among multiple guardrails                                               |
| Moderation                   | `ModerationModel` exists but no first-class `ChatClient` integration found in this version                                                           | `ModerationModel` + `@Moderate` annotation directly on `AiServices` methods                                                                                                                                                  | LangChain4j wires moderation *into* the service call declaratively; added here as an extra beyond parity                                                                                 |
| RAG: retrieval               | `VectorStoreDocumentRetriever` + `VectorStore` abstraction (many starters: Redis, PGVector, etc.)                                                    | `EmbeddingStoreContentRetriever` + `EmbeddingStore` abstraction (official Redis support deprecated at `1.0.0-alpha1`; current Redis support lives only in `langchain4j-community-redis`, a separate beta-versioned artifact) | Both are provider-pluggable; LangChain4j's Redis path specifically requires reaching into the community module, not the core one                                                         |
| RAG: query transformation    | `CompressionQueryTransformer`, `RewriteQueryTransformer`, `TranslationQueryTransformer`, `MultiQueryExpander` (4 distinct classes)                   | `CompressingQueryTransformer`, `ExpandingQueryTransformer` only — **no rewrite or translation transformer exists**                                                                                                           | This repo hand-writes prompt-based replacements for REWRITE/TRANSLATE (see playground table above)                                                                                       |
| RAG: orchestration           | `RetrievalAugmentationAdvisor` (transformer **list** + separate query expander + retriever + joiner + augmenter)                                     | `DefaultRetrievalAugmentor` (single `queryTransformer` slot + retriever + aggregator + injector)                                                                                                                             | Compress-then-expand needs a custom composing `QueryTransformer` in LangChain4j since there's no multi-transformer slot                                                                  |
| RAG: answer evaluation       | `FactCheckingEvaluator`, `RelevancyEvaluator` (`EvaluationRequest`/`EvaluationResponse`)                                                             | **None found** — no evaluator class anywhere in the inspected jars                                                                                                                                                           | This repo replaces it with a hand-written `FaithfulnessJudge` (`AiServices` LLM-as-judge returning a structured verdict)                                                                 |
| Tool / function calling      | `@Tool` (Spring AI), registered per `ChatClient.prompt().tools(...)` call                                                                            | `@Tool` + `@P` (`dev.langchain4j.agent.tool`), registered via `AiServices.builder().tools(...)` at build time                                                                                                                | Comparable capability; LangChain4j's `@P` gives per-parameter descriptions/required flags Spring AI's plain `@Tool` doesn't                                                              |
| Structured output            | `.call().entity(SomeRecord.class)` on `ChatClient`                                                                                                   | `AiServices` interface methods returning a record/enum/POJO directly — JSON schema auto-derived via reflection (`JsonSchemas`), `@Description` for hints                                                                     | Functionally equivalent; LangChain4j's is declarative on the interface rather than imperative on a call chain                                                                            |
| Multimodal input (image/PDF) | `.media(MimeType, Resource)` on `ChatClient`'s user spec                                                                                             | `ImageContent`/`PdfFileContent`/`TextContent` composed into a `UserMessage`                                                                                                                                                  | LangChain4j has a *dedicated* `PdfFileContent` type — confirmed to exist, not just image support                                                                                         |
| Observability hooks          | `SimpleLoggerAdvisor` (advisor-based)                                                                                                                | `ChatModelListener` (`onRequest`/`onResponse`/`onError`, attached to the model builder, not the service)                                                                                                                     | Comparable; attachment point differs (model-level vs advisor-level)                                                                                                                      |
| Embeddings                   | `EmbeddingModel` abstraction, many provider starters                                                                                                 | `EmbeddingModel` abstraction, many provider integrations (core + community)                                                                                                                                                  | Comparable                                                                                                                                                                               |
| Image generation             | `ImageModel` abstraction; official **Stability AI** starter (`spring-ai-starter-model-stability-ai`)                                                 | `ImageModel` abstraction; **OpenAI Dall-E only** — no Stability AI integration anywhere, including community modules                                                                                                         | Confirmed by searching the full `dev.langchain4j` Maven Central artifact list and the `langchain4j-community` repo; this repo switched `llm-image`'s local backend to Dall-E as a result |
| Audio transcription (STT)    | `OpenAiAudioTranscriptionModel`                                                                                                                      | `AudioTranscriptionModel` + `OpenAiAudioTranscriptionModel`                                                                                                                                                                  | Comparable                                                                                                                                                                               |
| Audio synthesis (TTS)        | `OpenAiAudioSpeechModel`                                                                                                                             | **None** — zero speech-synthesis classes in any LangChain4j artifact                                                                                                                                                         | This repo calls the official OpenAI Java SDK directly for TTS, bypassing both frameworks                                                                                                 |
| Document loading/splitting   | `DocumentReader` (PDF/Markdown/Tika starters)                                                                                                        | `DocumentParser` (PDFBox, Tika, Apache POI, etc. — separate artifacts) + `DocumentSplitter`/`DocumentSplitters` + `EmbeddingStoreIngestor`                                                                                   | Comparable shape; this repo only pulls in the PDFBox parser since both source documents are PDFs                                                                                         |
| Spring Boot integration      | Native — auto-configuration, `application.yml` properties, starters for every provider                                                               | None used here — every model/client is a plain `@Bean` method; a `langchain4j-spring-boot-starter` family exists but wasn't adopted (see code for why)                                                                       | Spring AI's biggest practical advantage for Spring users is auto-configuration; LangChain4j requires explicit bean wiring                                                                |

**Three confirmed gaps, and how this repo works around each:**

1. **Text-to-speech** — no LangChain4j abstraction exists at all. `llm-audio`'s `AudioService`
   calls the official `com.openai:openai-java` SDK directly for `audio().speech().create(...)`.
2. **Stability AI image generation** — zero integration, even in community modules.
   `llm-image`'s `LocalImageBackend` switched to OpenAI Dall-E via LangChain4j's `ImageModel`.
3. **RAG answer/fact-check evaluation** — no evaluator class anywhere. `AnswerEvaluator` now
   delegates to a hand-written `FaithfulnessJudge` (`AiServices` LLM-as-judge pattern).

---

### <span style="color:hsl(121,80%,58%)">PostgreSQL 18</span>

**What it is.**

<ul>

- PostgreSQL is an open-source relational database; version 18 stores data in a versioned sub-directory inside the data
  volume, which is why the Docker volume mounts the parent path `/var/lib/postgresql`

</ul>

**How it's used here.** A single Postgres instance (from the root `docker-compose.yml`) hosts one
database per module, each with its own Flyway history table so migrations never collide:

| Database          | Module           | Tables                                                                                                                                                                                                                                                    |
|-------------------|------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `spring_ai`       | `llm-chat-agent` | `chat_memory` (LangChain4j `ChatMemoryStore` rows, V6), `ingested_documents` (document-ingestion tracking, V7), `contacts` (weather/contacts tool seed data), `text2sql_customers / products / orders / order_items` (demo e-commerce schema), `api_keys` |
| `spring_ai_audio` | `llm-audio`      | `api_keys`                                                                                                                                                                                                                                                |
| `spring_ai_image` | `llm-image`      | `api_keys`                                                                                                                                                                                                                                                |

The `spring_ai_audio` and `spring_ai_image` databases are created on first container start by
`observability/init-db/01-create-module-databases.sql` (mounted into
`/docker-entrypoint-initdb.d`) — drop the `postgres_data` volume to re-run it against a fresh
instance. Each module's `api_keys` table is independent, so a key minted for one module doesn't
authenticate against another. Database/table names kept their original `spring_ai*` naming from
the source project — renaming infrastructure identifiers was out of scope for this migration.

<ul>

- `JdbcTemplate` (no ORM) is used for all custom SQL: key lookups, contacts queries, text-to-SQL execution, chat-memory
  persistence, document-ingestion tracking, and schema introspection at runtime
- The `pgcrypto` extension is enabled in migration V5 to hash the development seed key inline

</ul>

---

### <span style="color:hsl(259,80%,58%)">Flyway</span>

**What it is.**

<ul>

- Flyway is a database-migration tool that tracks which SQL scripts have been applied via a version-history table and
  runs any pending ones at application startup
- Prevents schema drift between environments by making migrations automatic and auditable

</ul>

**How it's used here.**

<ul>

- Seven versioned scripts (`V1` through `V7`) under `src/main/resources/db/migration` set up all tables and seed data —
  `V6` and `V7` are new, backing `JdbcChatMemoryStore` and `DocumentIngestionRunner` respectively (LangChain4j ships
  neither schema itself)
- A separate history table (`flyway_schema_history_chat`) is used — distinct from the gateway and RAG services — so all
  three sibling services can share the same Postgres instance without migration-history conflicts
- `baseline-on-migrate: true` allows Flyway to adopt an already-initialised schema on first run without failing
- Spring Boot 4 requires the `spring-boot-flyway` module explicitly on the classpath — `flyway-core` alone no longer
  triggers `FlywayAutoConfiguration`

</ul>

---

### <span style="color:hsl(36,80%,58%)">Redis</span>

**What it is.**

<ul>

- Redis is an in-memory data structure store used here in two distinct roles: as a persistent key-value / list store
  with AOF durability, and as a vector database via the RediSearch module

</ul>

**How it's used here.**

<ul>

- **Embedding store**: `langchain4j-community-redis`'s `RedisEmbeddingStore` is built directly in
  `RagConfig` against a `JedisPooled` client (host/port/db/auth read from `spring.data.redis.*`
  properties via plain `@Value` injection — there's no Spring Boot starter wiring this
  automatically, unlike Spring AI's `spring-ai-starter-vector-store-redis`) and creates its vector
  index (`FT.CREATE`) on construction
- **Connection**: the `JedisPooled` bean in `RagConfig` replaces the old `RedisConfig`'s
  `JedisConnectionFactory` (a Spring Data Redis type, no longer on the classpath) — same
  host/port/database/username/password properties, just consumed directly by LangChain4j's Redis
  module instead of through Spring Data Redis
- **Docker**: Redis is started with `appendonly yes` (AOF persistence), a 512 MB memory cap, and an `allkeys-lru`
  eviction policy so vector data survives restarts and old entries are evicted gracefully under memory pressure
- **RedisInsight**: A companion `redis/redisinsight` container (port 5540) provides a browser UI for inspecting
  embedding-store contents during development

</ul>

---

### <span style="color:hsl(174,80%,58%)">Spring Security</span>

**What it is.**

<ul>

- Spring Security is the standard authentication and authorisation framework for Spring applications
- Works through a chain of servlet filters that intercept every request before it reaches a controller

</ul>

**How it's used here.** The project implements a custom, database-backed API-key scheme instead of session or JWT:

1. **`ApiKeyAuthFilter`** reads the `X-API-Key` header, calls `ApiKeyService.isValid`, and if valid sets a
   `PreAuthenticatedAuthenticationToken` in the `SecurityContextHolder`; also calls `touchLastUsed` to stamp the row
2. **`ApiKeyService`** hashes the raw key with SHA-256 (using `MessageDigest`) and checks the `api_keys` table via
   `JdbcTemplate` — raw keys are never stored
3. **`RateLimitFilter`** applies a token-bucket rate limiter (120 requests/minute burst) per API key (or client IP when
   no key is present); the bucket is an in-memory `ConcurrentHashMap` of hand-rolled `Bucket` objects — no Resilience4j
   or Bucket4j dependency; returns `429` with a JSON `ApiError` on exhaustion
4. **`SecurityConfig`** declares which paths are open (actuator, static HTML, `/error`) and which require
   authentication; also configures CORS (`CORS_ALLOWED_ORIGINS`) and security headers
5. **`RestAuthenticationEntryPoint`** returns a structured JSON `{"status":401,...}` error rather than the default HTML
   challenge page

<ul>

- Auth can be fully disabled for local development via `API_AUTH_ENABLED=false`
- Not used at all in `llm-playground` — that module has no security dependency, no `api_keys` table, and every endpoint
  is open

</ul>

---

### <span style="color:hsl(311,80%,58%)">Micrometer + Prometheus</span>

**What it is.**

<ul>

- Micrometer is the metrics-instrumentation facade for the JVM — analogous to SLF4J for logging
- Prometheus is a time-series metrics database that scrapes HTTP endpoints on a configurable interval

</ul>

**How it's used here.**

<ul>

- `spring-boot-starter-actuator` exposes `/ai/actuator/prometheus` as a Prometheus-format text scrape target
- `micrometer-registry-prometheus` registers the Prometheus `MeterRegistry` with Spring Boot
- `ObservabilityConfig` registers two AOP aspects: `TimedAspect` (activates `@Timed` on service methods to create
  histograms) and `ObservedAspect` (activates `@Observed` to open tracing spans)
- `micrometer-jvm-extras` adds process-level native memory and thread-count metrics (`process_memory_*`,
  `process_threads`)
- HTTP SLO buckets are configured at 50ms, 100ms, 200ms, 300ms, 500ms, 1s, 2s, and 5s for the `http.server.requests`
  histogram, enabling percentile and SLO dashboards in Grafana
- Prometheus scrapes the app every 10 seconds via `observability/prometheus.yml`

</ul>

---

### <span style="color:hsl(89,80%,58%)">Grafana</span>

**What it is.**

<ul>

- Grafana is a dashboarding and visualisation platform that can query Prometheus (metrics), Tempo (traces), and Loki (
  logs) from a single UI
- Supports alerting, annotations, and templated dashboards shareable as JSON

</ul>

**How it's used here.**

<ul>

- A `grafana/grafana` container (port 3000, admin/admin) is provisioned at startup via files under
  `observability/grafana/provisioning/`
- Prometheus, Tempo, and Loki are auto-configured as data sources — no manual datasource setup required
- The pre-built **LLM Chat** dashboard is loaded automatically so the full observability picture is available
  immediately after `docker compose up`
- Grafana depends on all three backend services in the Docker Compose definition, so startup ordering is correct

</ul>

---

### <span style="color:hsl(226,80%,58%)">Grafana Tempo</span>

**What it is.**

<ul>

- Tempo is a distributed tracing backend that stores and retrieves OpenTelemetry (OTLP) traces
- Designed to be cost-efficient by storing traces on local or object storage without a separate index

</ul>

**How it's used here.**

<ul>

- The app exports traces over OTLP HTTP to `http://localhost:4318/v1/traces` at 100% sampling, configurable via
  `OTEL_EXPORTER_OTLP_ENDPOINT`
- `micrometer-tracing-bridge-otel` + `opentelemetry-exporter-otlp` wire Micrometer's observation API into OpenTelemetry'
  s SDK, which ships spans to Tempo
- `traceId` and `spanId` from the MDC are included in every log line (both console and JSON) so log lines in Loki can be
  correlated directly to traces in Tempo
- Tempo is configured in `observability/tempo.yml` with OTLP gRPC (port 4317) and HTTP (port 4318) receivers and 24-hour
  local trace retention

</ul>

---

### <span style="color:hsl(4,80%,58%)">Grafana Loki</span>

**What it is.**

<ul>

- Loki is a log aggregation system designed to work like Prometheus: it indexes only metadata labels rather than full
  log content, making it highly storage-efficient compared to Elasticsearch

</ul>

**How it's used here.**

<ul>

- `logback-spring.xml` configures two appenders: `ASYNC_CONSOLE` (colour-formatted, buffered through a 512-message
  queue) and `JSON_FILE` (Logstash JSON format, rolling daily, gzip-compressed, 30-day retention, max 100 MB per file)
- The `logstash-logback-encoder` library serialises each log event as a JSON object embedding `traceId` and `spanId`
  fields so that Loki log entries can be linked directly to Tempo traces in Grafana
- The JSON files under `logs/` are the source Loki (or a log-shipper sidecar) would tail and push into the aggregation
  backend

</ul>

---

### <span style="color:hsl(141,80%,58%)">Spring WebFlux / Project Reactor (`Flux`)</span>

**What it is.**

<ul>

- Project Reactor is a reactive-streams library for the JVM; `Flux<T>` represents an asynchronous sequence of 0–N items
- Spring WebFlux uses it for non-blocking HTTP handling, allowing a single thread to serve many concurrent in-flight
  requests

</ul>

**How it's used here.**

<ul>

- `spring-boot-starter-webflux` is now a **direct** dependency in `llm-chat-agent`/`llm-audio`/`llm-image`
  (it used to arrive transitively via Spring AI's RAG/vector-store starters) — needed purely for
  `WebClient`, `Flux`, and the reactive SSE codec (`ServerSentEvent`); the servlet stack still wins
  since `spring-boot-starter-web` is also present, so this doesn't turn the app into a WebFlux server
- The streaming chat endpoint (`/chat/stream`) returns a `Flux<ServerSentEvent<String>>` that `ChatBackend`
  implementations produce
- In `LocalChatBackend`, a
  `Flux.create(sink -> chatAssistant.chatStream(...).onPartialResponse(...).onRetrieved(...).onCompleteResponse(...).onError(...).start())`
  bridges LangChain4j's callback-based `TokenStream` into a reactive `Flux`
- In `GatewayChatBackend`, `WebClient` (Spring's reactive HTTP client) connects to the gateway's SSE stream and returns
  the same `Flux<ServerSentEvent<String>>`
- The controller maps this `Flux` to `MediaType.TEXT_EVENT_STREAM_VALUE` so browsers receive a true Server-Sent Events
  response
- `WebClient` is also used for all non-streaming gateway calls, where `.block()` converts the reactive result to a
  blocking call within a configured timeout

</ul>

---

### <span style="color:hsl(279,80%,58%)">LangChain4j Document Loading (Apache PDFBox)</span>

**What it is.**

<ul>

- `langchain4j-document-parser-apache-pdfbox` wraps Apache PDFBox into LangChain4j's
  `DocumentParser` interface — `parse(InputStream): Document`. LangChain4j ships separate parser
  artifacts per format (PDFBox, Apache Tika, Apache POI, …) rather than one bundled reader, and a
  separate `DocumentSplitters`/`DocumentSplitter` API for chunking, composed together by
  `EmbeddingStoreIngestor`

</ul>

**How it's used here.**

<ul>

- `DocumentIngestionRunner` parses the two corporate PDFs (`AtlasCorp-TravelPolicy.pdf`,
  `AtlasCorp_Events_Holidays.pdf`) with `ApachePdfBoxDocumentParser`, attaches `fileName`/`source`/
  `identity` metadata, splits with `DocumentSplitters.recursive(500, 100)`, and ingests via
  `EmbeddingStoreIngestor` into the Redis embedding store — gated by a Postgres
  `ingested_documents` tracking table so restarts don't re-embed (and duplicate) the same content
- Only the PDFBox parser is pulled in (`langchain4j-document-parser-apache-tika` and a Markdown
  equivalent were dropped) because both source documents are PDFs and neither Tika nor Markdown
  parsing was actually exercised by any class in the original Spring AI version either
- `ApachePdfBoxDocumentParser` extracts whole-document text, not per-page — there's no
  page-aware reading mode here the way Spring AI's PDF reader had, so `Citation.page` is always
  `null` in this implementation (kept nullable rather than removed, see `Citation`'s javadoc)

</ul>

---

### <span style="color:hsl(56,80%,50%)">JDBC Chat Memory (LangChain4j `ChatMemoryStore`)</span>

**What it is.**

<ul>

- LangChain4j's `dev.langchain4j.store.memory.chat.ChatMemoryStore` is a three-method interface
  (`getMessages`/`updateMessages`/`deleteMessages`) for pluggable conversation persistence — the
  default implementation is in-memory only; **no JDBC, Redis, or any other persistent
  implementation ships in LangChain4j core** (a `RedisChatMemoryStore` does exist in
  `langchain4j-community-redis`, but this project keeps chat memory on Postgres, separate from the
  Redis-backed embedding store, matching the original architecture's separation of concerns)

</ul>

**How it's used here.**

<ul>

- `JdbcChatMemoryStore` implements the three methods directly against a `chat_memory` table
  (`db/migration/V6__create_chat_memory.sql`): one row per conversation, the full message list
  serialized to JSON via LangChain4j's own `ChatMessageSerializer`/`ChatMessageDeserializer`
- `AIConfig.chatMemoryProvider()` wraps it in a `MessageWindowChatMemory` capped at 50 messages,
  built fresh per `memoryId` (LangChain4j's per-conversation memory is request-scoped by design,
  unlike Spring AI's single shared `ChatMemory` bean keyed by a parameter)
- This gives the service stateful multi-turn memory across HTTP requests with no in-process state — memory survives
  restarts automatically, the same guarantee the Spring AI version had

</ul>

---

### <span style="color:hsl(194,80%,58%)">Lombok</span>

**What it is.**

<ul>

- Lombok is a Java annotation processor that generates boilerplate code (constructors, getters, `toString`,
  `equals/hashCode`, builders, loggers) at compile time
- Reduces source verbosity without adding runtime overhead — all generated code is plain Java bytecode

</ul>

**How it's used here.**

<ul>

- `@RequiredArgsConstructor` on service and component classes generates the constructor used by Spring's constructor
  injection — no `@Autowired` annotations needed
- `@Slf4j` injects a `log` field backed by SLF4J/Logback into every annotated class
- `@AllArgsConstructor` appears on `AudioService` where all fields need explicit initialisation
- **Caution discovered during this migration**: `@Transactional` on a bean LangChain4j's
  `AiServices` tool scanner inspects forces Spring to wrap it in a CGLIB subclass proxy, and the
  scanner reflects on the proxy's own declared methods — which don't carry the original class's
  `@Tool` annotations — so a `@Transactional`-proxied tool bean fails to register at all. `ContactsTool`
  dropped its `@Transactional(readOnly = true)` for exactly this reason (a single `JdbcTemplate`
  query doesn't need an explicit transaction boundary anyway)
- Lombok is excluded from the final fat-jar via `spring-boot-maven-plugin`'s exclude list because it is a
  compile-time-only tool with no runtime dependency

</ul>

---

### <span style="color:hsl(331,80%,58%)">Testcontainers</span>

**What it is.**

<ul>

- Testcontainers is a Java library that starts real Docker containers during JUnit tests and cleans them up afterwards
- `@ServiceConnection` (a Spring Boot 3.1+ annotation) wires the container's dynamic port and credentials directly into
  the application context with no manual property overriding

</ul>

**How it's used here.**

<ul>

- `TestcontainersConfiguration` defines a `@ServiceConnection PostgreSQLContainer<>("postgres:18")` bean
- When `LLMApplicationTests` loads the context, Spring Boot auto-overrides the datasource URL with the container's
  random mapped port
- There's **no Redis container** here anymore: `@ServiceConnection`'s generic-container factory
  targets Spring Data Redis's `RedisConnectionDetails`, which isn't on the classpath (LangChain4j's
  Redis support doesn't go through Spring Data Redis at all). `LLMApplicationTests` instead
  `@MockitoBean`-replaces the `EmbeddingStore` bean directly, sidestepping both that wiring gap and
  the fact that a real `RedisEmbeddingStore` would need the RediSearch module (`redis/redis-stack-server`)
  on construction, not the plain `redis:7-alpine` image used elsewhere in this repo
- Flyway migrations and all JDBC queries in tests run against a real Postgres 18 instance
- The suite is fully self-contained and runs in CI with only Docker available — no locally provisioned database required

</ul>

---

### <span style="color:hsl(109,80%,58%)">JaCoCo</span>

**What it is.**

<ul>

- JaCoCo (Java Code Coverage) is a bytecode-instrumentation tool that measures which lines, branches, and instructions
  are exercised by the test suite
- Produces HTML, XML, and CSV reports consumed by CI pipelines and IDEs

</ul>

**How it's used here.**

<ul>

- The `jacoco-maven-plugin` is configured with two executions: `prepare-agent` (attaches the JaCoCo agent before tests
  run) and `report` (bound to the `verify` phase, producing HTML/XML reports under `target/site/jacoco`)
- Running `./mvnw verify` compiles, runs all tests, and generates the full coverage report in one step

</ul>

---

### <span style="color:hsl(246,80%,58%)">Git Commit ID Maven Plugin</span>

**What it is.**

<ul>

- The `git-commit-id-maven-plugin` reads Git metadata (branch, commit hash, timestamp, dirty flag) at build time and
  writes it to `git.properties` on the classpath
- Makes every built artifact self-describing — the running application knows exactly which commit it was built from

</ul>

**How it's used here.**

<ul>

- The plugin runs during the `initialize` phase and generates `target/classes/git.properties`
- Spring Boot Actuator's `/ai/actuator/info` endpoint automatically exposes these properties (enabled by
  `management.info.git.mode: full`)
- Every running instance reports its exact commit, branch, and dirty-flag state — invaluable for verifying deployments
  and correlating incidents to code changes

</ul>

---

### <span style="color:hsl(24,80%,58%)">Docker Compose</span>

**What it is.**

<ul>

- Docker Compose is a tool for defining and running multi-container applications from a single YAML file
- Health checks between services enable controlled startup ordering without manual delays

</ul>

**How it's used here.**

<ul>

- `docker-compose.yml` defines seven services: `postgres` (port 5432), `redis` (port 6379), `redisinsight` (port 5540),
  `tempo` (ports 3200/4317/4318), `loki` (port 3100), `prometheus` (port 9090), and `grafana` (port 3000)
- All services have health checks so `docker compose up -d` waits for each service to be genuinely ready before marking
  it as started
- Named volumes (`postgres_data`, `redis_data`, etc.) provide persistence of data across container restarts
- The application itself does **not** run in Compose — it starts separately on the host via `./mvnw spring-boot:run` and
  reaches containers on `localhost`
- `spring.docker.compose.enabled=false` prevents Spring Boot's built-in Compose integration from re-managing the
  already-running containers

</ul>
