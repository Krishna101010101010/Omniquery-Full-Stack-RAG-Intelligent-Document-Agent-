# Omniquery AI Agent Developer Guide

## Project Overview
Omniquery is a full-stack application enabling users to chat with documents using configurable LLM and vector database providers. Three core services work together:
- **Server** (Node.js): REST API, chat streaming, document indexing, and workspace management
- **Frontend** (React + Vite): Chat UI, workspace configuration, and multi-user management
- **Collector** (Node.js): Document processing and text extraction pipeline

## Architecture Essentials

### Three-Service Model
Services are independently deployable and communicate via HTTP APIs:
- Server runs on port 3001 (or `SERVER_PORT`) with `/api` routes
- Frontend runs on port 5173 (Vite dev) or port 3000 (production)
- Collector runs on separate port (default 3001, configured via `COLLECTOR_PORT`)

Server uses HTTP to call Collector for document processing (`/process` endpoint) and Collector verifies payloads with `verifyPayloadIntegrity` middleware.

### Data Model (Prisma SQLite)
Core entities in `/server/prisma/schema.prisma`:
- **Users** (multi-user mode only): Role-based (`admin`, `manager`, `default`), suspension flags, daily message limits
- **Workspaces**: Container for documents and chat history, each with slug, chat provider/model, vector DB namespace
- **workspace_documents**: Maps docs to workspaces, tracks sync status and watched status
- **workspace_chats**: Stores chat messages with metrics (tokens, duration), associates with threads and users
- **workspace_threads**: Organization unit for conversations within workspaces
- **vector_stores**: Namespace tracking (workspace slugs map 1:1 to vector DB namespaces)

Default storage is SQLite at `/server/storage/omniquery.db`. Can switch to PostgreSQL via `DATABASE_URL` env var.

### Chat Flow Architecture
1. Frontend posts message to `/api/workspace/:slug/stream-chat` 
2. Server calls `streamChatWithWorkspace()` which:
   - Validates chat mode (`chat` vs `query`—query requires embeddings)
   - Retrieves relevant docs from vector DB using `VectorDb.similarityResponse()`
   - Passes context to LLM provider (OpenAI, Claude, Ollama, etc.)
   - Streams response chunks via Server-Sent Events (SSE)
   - Saves chat record to database via `WorkspaceChats.new()`
3. Frontend displays streamed chunks and source citations

## Authentication & Authorization

### Two Modes
- **Single-user mode** (default): Password protected via `AUTH_TOKEN` env var, JWT with encrypted password `p` property
- **Multi-user mode**: Persistent users with role-based access, JWT with `id` and `username`

### Token Flow
- Middleware `validatedRequest` checks request auth, sets `response.locals.user` in multi-user mode
- Frontend stores `AUTH_TOKEN` and `AUTH_USER` (multi-user only) in localStorage
- Temporary auth tokens (`TemporaryAuthToken`) enable SSO via `/request-token/sso/simple?token=XXX`
- All authenticated requests use `Authorization: Bearer <token>` header

### Key Utilities
- `makeJWT(info, expiry)`: Create signed JWT (default 30 days, configurable via `JWT_EXPIRY` env var)
- `userFromSession(request, response)`: Extract user from JWT in multi-user mode
- `baseHeaders()`: Frontend utility adding auth header to fetch requests
- Encryption: Passwords use bcryptjs; sensitive JWT data encrypted with `EncryptionManager` PEM keys

## Vector Database Integration

### Provider Pattern
All vector DBs implement interface in `/server/utils/helpers/index.js` with methods:
- `connect()`, `namespaceCount(namespace)`, `deleteVectorsInNamespace(namespace)`
- `similarityResponse(namespace, embedding, topK)`: Core search method
- `addDocumentToNamespace(namespace, documents, vectors)`: Bulk insert for embedding batches
- `rerankedSimilarityResponse()`: Optional reranking (if provider supports)

### Supported Providers
- **LanceDB** (default): In-process columnar DB, no external setup
- **Pinecone**, **Qdrant**, **Weaviate**, **Milvus**, **Zilliz**: Cloud/self-hosted
- **Chroma**, **ChromaCloud**: In-memory or cloud
- **Astra DB**: DataStax managed vector service

Select via `VECTOR_DB` env var. Each workspace maps to one namespace (e.g., workspace slug).

### Embedding Workflow
1. Documents are split in `/server/utils/TextSplitter` using recursive character splitting
2. Chunks sent to embedding engine (OpenAI, Ollama, native local model, etc.) via `embedChunks()`
3. Vectors stored in vector DB with metadata (filename, document ID, workspace)
4. Query uses same embedding engine, then `similarityResponse()` to retrieve top-K similar chunks

## LLM Provider Integration

### Architecture
All LLM providers inherit from base class methods:
- `getChatCompletion(messages, options)`: Blocking completion
- `streamGetChatCompletion(messages, options)`: Returns `MonitoredStream` with token tracking
- `promptWindowLimit(model)`: Max context window for model
- `compressMessages(messages, limit)`: Fit messages within token limit

Providers stored in `/server/utils/AiProviders` (OpenAI, Claude, Ollama, etc.).

### Stream Response Pattern
See `/server/utils/helpers/chat/responses.js`:
- Response SSE chunks are JSON objects with fields: `id`, `type` (textResponse/sources/error), `textResponse`, `sources`, `close`
- `writeResponseChunk(response, chunk)` writes `data: {json}\n\n` format
- Frontend accumulates chunks and updates UI in real-time

## Development Workflows

### Setup & Running
```bash
yarn setup          # Install deps, copy .env files, run prisma migrations
yarn dev:all        # Run all 3 services concurrently (server, frontend, collector)
yarn dev:server     # Run server alone on :3001
yarn dev:collector  # Run collector alone
yarn dev:frontend   # Run Vite dev server on :5173
```

### Database
```bash
yarn prisma:generate   # Regenerate Prisma client
yarn prisma:migrate    # Create and apply migrations
yarn prisma:seed       # Run seed.js (populates initial data)
yarn prisma:reset      # Wipe and migrate fresh
```

### Testing & Linting
```bash
yarn test           # Jest for all packages
yarn lint           # Prettier format check + fix for all packages
```

Tests located in `__tests__/` folders in `server/` and `collector/`. Multi-user endpoints require `[validatedRequest, flexUserRoleValid([ROLES])]` middleware in test setup.

## Project-Specific Conventions

### Endpoint Structure
Routes defined as functions exported from `/server/endpoints/*.js` files. Pattern:
```javascript
function workspaceEndpoints(app) {
  app.get("/workspace/:slug", [validatedRequest, validWorkspaceSlug], async (req, res) => {
    // workspace available in res.locals.workspace from middleware
  });
}
module.exports = { workspaceEndpoints };
```

Mounted in `/server/index.js` by calling each endpoint function with `apiRouter`.

### Middleware Composition
`validatedRequest` → `flexUserRoleValid([roles])` → `validWorkspaceSlug`
- `validatedRequest`: Auth check, loads user if multi-user mode
- `flexUserRoleValid`: Role-based access (admin/manager/default)
- `validWorkspaceSlug`: Validates workspace exists, loads into `res.locals.workspace`

### Models Pattern
Each entity has a model file at `/server/models/{Entity}.js` with static methods:
- `new()`, `get()`, `update()`, `delete()`
- Uses Prisma client: `const prisma = require("../utils/prisma");`
- No inheritance; each model is singleton-like object with methods

Example: `WorkspaceChats.new({ workspaceId, prompt, response, threadId, user })` saves chat record.

### Frontend Model Files
Located at `/src/models/*.js`, each is singleton object with async methods:
- Uniform fetch-based API calls using `baseHeaders()` for auth
- Return parsed JSON or throw errors
- Example: `System.keys()`, `Workspace.create(body)`, `WorkspaceChats.send(workspaceId, message)`

### Common Middleware Patterns
- `validatedRequest`: Multi-user JWT or single-user password validation
- `validApiKey`: API key in Authorization header (for `/v1/*` OpenAI-compatible routes)
- `verifyPayloadIntegrity`: HMAC signature verification (Collector payloads)
- `validWorkspaceSlug`: Workspace ownership/permission checks

## Critical Integration Points

### Document Processing
1. Frontend uploads file via `/api/document/upload` → Server receives file
2. Server calls `/process` endpoint on Collector with file + metadata
3. Collector returns extracted text + structured document chunks
4. Server embeds chunks and indexes to vector DB
5. Chunks stored in database linking workspace to document

### Workspace Chat Context
`streamChatWithWorkspace()` orchestrates context retrieval:
1. Checks if workspace has vector embeddings for "query" mode
2. Queries vector DB with user message embedding: `VectorDb.similarityResponse(workspace.slug, embedding, topK)`
3. Retrieves sources (filenames) and adds to prompt context
4. LLM provider concatenates system prompt + context + messages, streams response
5. Response and sources saved to `WorkspaceChats` table

### Multi-User Workspace Access
Each `workspace_users` record defines role (`owner`, `editor`, `viewer`) for user + workspace. Middleware `validWorkspaceSlug` checks permissions before allowing endpoint access.

## Common Gotchas & Patterns

1. **Namespace naming**: Workspace namespace in vector DB = workspace slug (lowercase, URL-safe)
2. **Streaming headers**: SSE requires `Content-Type: text/event-stream`, `Cache-Control: no-cache`, `Connection: keep-alive`
3. **Prisma updates**: Use `prisma.{model}.update({ where: { id }, data: { ... } })`, not Prisma save patterns
4. **Token limits**: Always check `LLMProvider.promptWindowLimit()` before constructing prompts; use `compressMessages()` to fit
5. **Vector search metadata**: Store document filename in vector metadata to show sources in chat response
6. **JWT expiry**: Default 30 days; single-user mode encrypts password in JWT, multi-user uses user ID
7. **Frontend auth state**: Both `AUTH_USER` and `AUTH_TOKEN` must exist in localStorage for multi-user mode to work

## Key Files Reference
- **Architecture**: `server/index.js`, `server/endpoints/`, `frontend/src/main.jsx`
- **Data model**: `server/prisma/schema.prisma`
- **Chat core**: `server/utils/chats/stream.js`, `server/utils/helpers/chat/`
- **Vector DB**: `server/utils/vectorDbProviders/`, `server/utils/helpers/index.js`
- **LLM providers**: `server/utils/AiProviders/`, `server/utils/helpers/chat/`
- **Auth**: `server/utils/middleware/validatedRequest.js`, `server/models/user.js`
- **Frontend API**: `frontend/src/models/system.js`, `frontend/src/models/workspace.js`
