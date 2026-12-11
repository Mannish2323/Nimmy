# Personal AI connections and learning (draft)

Settings > AI connections & learning accepts an owner-supplied restricted personal API key, explicit model ID and optional response preferences. Six adapters: OpenAI, Gemini, Claude, Groq, DeepSeek, Vercel AI Gateway. One active provider per owner; change or remove the connection at any time. Model availability and charges depend on provider account. No provider names imply live acceptance.

Personal keys are stored using the existing owner-scoped Android secure storage, never build defines or GitHub. Requests go directly to the selected fixed official HTTPS endpoint, not Nimmy Cloud. Do not use shared developer or service-role keys. A compromised phone can expose credentials; use restricted keys and budget caps, revoke when needed. Redirects and silent cross-provider fallback are disabled.

Teach Nimmy stores editable response preferences and shares them only by opt-in. Only the current prompt and optional preferences are transmitted; no automatic private memory sharing, multi-turn history, streaming, autonomous learning, retraining, or tool execution. Recognized local commands remain first and require review.

Validation: five mocked unit test cases were added, including all six providers, owner isolation, deletion, invalid models, opt-in, cancellation and sanitized errors. This editing environment lacks Flutter and direct Git access; tests are not claimed passing. Require full Android CI, UI/device lifecycle testing, key-storage/backup review, live provider acceptance and APK before release. This draft does not alter production or enable billing.

Provider API references: https://developers.openai.com/api/reference/typescript/resources/chat/subresources/completions/methods/create ; https://ai.google.dev/api/generate-content ; https://platform.claude.com/docs/en/api/typescript/messages/create ; https://console.groq.com/docs/api-reference ; https://api-docs.deepseek.com/api/create-chat-completion/ ; https://vercel.com/docs/ai-gateway/sdks-and-apis .
