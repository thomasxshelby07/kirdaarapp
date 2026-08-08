import { Injectable, Logger } from '@nestjs/common';

// Pure infrastructure — talks to whichever LLM provider is configured and
// streams text back. Deliberately knows nothing about Story Engine or
// Challenge Engine response formats (STATE markers, score_delta schemas,
// etc.) — that parsing stays in each engine, since that's game logic, not
// infrastructure. This is the one piece of code both engines are meant to
// share: duplicating an HTTP client wrapper across two "independent"
// engines wouldn't make them any more independent, it'd just double the
// maintenance for a fetch-and-retry loop that behaves identically either
// way. Extracted from orchestrator.service.ts's former private
// streamLLMResponse/callOpenRouterStreaming/callOpenAIStreaming methods —
// behavior is unchanged, just now callable from more than one engine.
@Injectable()
export class LlmClientService {
  private readonly logger = new Logger(LlmClientService.name);

  /**
   * Streams a completion from whichever provider is configured (OpenRouter
   * first, then OpenAI). Throws NO_LLM_PROVIDER_AVAILABLE if neither key is
   * set or both calls fail — callers are responsible for any offline/mock
   * fallback behavior specific to their own response schema.
   *
   * `externalSignal`, when provided, lets the CALLER (chat.gateway.ts's
   * per-turn watchdog) actually cancel an in-flight generation rather than
   * merely giving up on waiting for it — see the callOpenRouter/callOpenAI
   * comments for why that distinction matters.
   */
  async streamCompletion(prompt: string, onChunk: (chunk: string) => void, externalSignal?: AbortSignal): Promise<string> {
    const openRouterKey = process.env.OPENROUTER_API_KEY;
    const openAiKey = process.env.OPENAI_API_KEY;

    if (openRouterKey) {
      try {
        return await this.callOpenRouter(prompt, onChunk, externalSignal);
      } catch (e) {
        this.logger.warn('OpenRouter API call failed: ' + e);
      }
    }

    if (openAiKey) {
      try {
        return await this.callOpenAI(prompt, onChunk, externalSignal);
      } catch (e) {
        this.logger.warn('OpenAI API call failed: ' + e);
      }
    }

    throw new Error('NO_LLM_PROVIDER_AVAILABLE');
  }

  private async callOpenRouter(prompt: string, onChunk: (chunk: string) => void, externalSignal?: AbortSignal): Promise<string> {
    const model = process.env.OPENROUTER_MODEL || 'nousresearch/hermes-4-70b';

    // Idle timeout, not a single fixed deadline: the timer resets every time
    // a chunk actually arrives, so a genuinely long response can keep
    // streaming indefinitely as long as it's making progress, but a stream
    // that stalls mid-generation (provider hiccup, dropped connection that
    // never sends a proper close) gets aborted instead of hanging forever.
    // The previous version only guarded the initial fetch() — once headers
    // came back, the read loop below had no timeout at all, which is
    // exactly the failure mode behind a turn "generating forever" and
    // permanently stuck the per-conversation lock in chat.gateway.ts.
    const controller = new AbortController();
    const IDLE_TIMEOUT_MS = 25_000;
    let idleTimer: ReturnType<typeof setTimeout> = setTimeout(() => {}, 0);
    const resetIdleTimer = () => {
      clearTimeout(idleTimer);
      idleTimer = setTimeout(() => controller.abort(), IDLE_TIMEOUT_MS);
    };
    resetIdleTimer();

    // Real cancellation, not just "stop waiting" — see chat.gateway.ts's
    // triggerAITurn watchdog. Without this, a turn the gateway had already
    // given up on (and told the client to retry) kept running to
    // completion in the background here, and orchestrator.service.ts saved
    // its result to the database regardless of whether anyone was still
    // listening — which is exactly how a second, orphaned AI reply could
    // silently show up later (on the next reopen/history load) even though
    // the player had already moved on, reported as "duplicate responses
    // appearing after a delay." Forwarding the external abort into the same
    // controller that already drives the idle timeout means one code path
    // handles both reasons a stream needs to stop.
    const onExternalAbort = () => controller.abort();
    if (externalSignal) {
      if (externalSignal.aborted) controller.abort();
      else externalSignal.addEventListener('abort', onExternalAbort);
    }

    try {
      let response: Response;
      try {
        response = await fetch('https://openrouter.ai/api/v1/chat/completions', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${process.env.OPENROUTER_API_KEY}`,
            'HTTP-Referer': 'https://kchat.app',
            'X-Title': 'Kirdar Engine',
          },
          body: JSON.stringify({
            model,
            messages: [{ role: 'user', content: prompt }],
            stream: true,
            temperature: 0.65,
          }),
          signal: controller.signal,
        });
      } catch (e: any) {
        clearTimeout(idleTimer);
        if (e?.name === 'AbortError') {
          throw new Error('The engine took too long to respond. Please retry.');
        }
        throw e;
      }

      if (!response.ok || !response.body) {
        clearTimeout(idleTimer);
        throw new Error(`OpenRouter status ${response.status}`);
      }

      let fullText = '';
      const reader = response.body.getReader();
      const decoder = new TextDecoder();
      let buffer = '';

      try {
        while (true) {
          const { done, value } = await reader.read();
          if (done) break;
          resetIdleTimer();

          buffer += decoder.decode(value, { stream: true });
          const lines = buffer.split('\n');
          buffer = lines.pop() || '';

          for (const line of lines) {
            const trimmed = line.trim();
            if (trimmed.startsWith('data: ') && trimmed !== 'data: [DONE]') {
              try {
                const data = JSON.parse(trimmed.slice(6));
                const content = data.choices[0]?.delta?.content || '';
                if (content) {
                  fullText += content;
                  onChunk(content);
                }
              } catch {}
            }
          }
        }
      } catch (e: any) {
        if (e?.name === 'AbortError') {
          throw new Error('The engine stalled mid-response. Please retry.');
        }
        throw e;
      } finally {
        clearTimeout(idleTimer);
      }

      return fullText;
    } finally {
      if (externalSignal) externalSignal.removeEventListener('abort', onExternalAbort);
    }
  }

  private async callOpenAI(prompt: string, onChunk: (chunk: string) => void, externalSignal?: AbortSignal): Promise<string> {
    // Same idle-timeout reasoning as callOpenRouter above — resets on every
    // chunk received rather than being a single fixed deadline, so it only
    // fires when the stream has genuinely stalled.
    const controller = new AbortController();
    const IDLE_TIMEOUT_MS = 25_000;
    let idleTimer: ReturnType<typeof setTimeout> = setTimeout(() => {}, 0);
    const resetIdleTimer = () => {
      clearTimeout(idleTimer);
      idleTimer = setTimeout(() => controller.abort(), IDLE_TIMEOUT_MS);
    };
    resetIdleTimer();

    // Same real-cancellation reasoning as callOpenRouter above.
    const onExternalAbort = () => controller.abort();
    if (externalSignal) {
      if (externalSignal.aborted) controller.abort();
      else externalSignal.addEventListener('abort', onExternalAbort);
    }

    try {
      let response: Response;
      try {
        response = await fetch('https://api.openai.com/v1/chat/completions', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${process.env.OPENAI_API_KEY}`,
          },
          body: JSON.stringify({
            model: 'gpt-4o-mini',
            messages: [{ role: 'user', content: prompt }],
            stream: true,
          }),
          signal: controller.signal,
        });
      } catch (e: any) {
        clearTimeout(idleTimer);
        if (e?.name === 'AbortError') {
          throw new Error('The engine took too long to respond. Please retry.');
        }
        throw e;
      }

      if (!response.ok || !response.body) {
        clearTimeout(idleTimer);
        throw new Error(`OpenAI status ${response.status}`);
      }

      let fullText = '';
      const reader = response.body.getReader();
      const decoder = new TextDecoder();

      try {
        while (true) {
          const { done, value } = await reader.read();
          if (done) break;
          resetIdleTimer();
          const chunk = decoder.decode(value);
          const lines = chunk.split('\n');
          for (const line of lines) {
            if (line.startsWith('data: ') && line !== 'data: [DONE]') {
              try {
                const data = JSON.parse(line.slice(6));
                const content = data.choices[0]?.delta?.content || '';
                if (content) {
                  fullText += content;
                  onChunk(content);
                }
              } catch {}
            }
          }
        }
      } catch (e: any) {
        if (e?.name === 'AbortError') {
          throw new Error('The engine stalled mid-response. Please retry.');
        }
        throw e;
      } finally {
        clearTimeout(idleTimer);
      }

      return fullText;
    } finally {
      if (externalSignal) externalSignal.removeEventListener('abort', onExternalAbort);
    }
  }
}
