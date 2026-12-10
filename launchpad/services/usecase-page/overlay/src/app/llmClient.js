/**
 * Launchpad overlay for carbon-ui/src/app/llmClient.js (copied over the original at image build time).
 * Same API, but posts to the SAME ORIGIN (/v1/chat/completions), which usecase-server.js forwards to the injected LLM component.
 * The original points at the llama.cpp proxy on port 3001.
 */
export function createLlmClient() {
  return {
    chat: {
      completions: {
        async create({ model = 'gpt-3.5-turbo', messages, stream = false, temperature = 0 }) {
          const res = await fetch('/v1/chat/completions', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ model, messages, stream, temperature }),
          });
          if (!res.ok) {
            const body = await res.text().catch(() => '');
            throw new Error(`LLM request failed: ${res.status} ${body}`);
          }
          return res.json();
        },
      },
    },
  };
}
