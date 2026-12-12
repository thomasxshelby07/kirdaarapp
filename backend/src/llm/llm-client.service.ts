import { Injectable, Logger } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { AdminSettingEntity } from '../database/entities/admin-setting.entity';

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
  static readonly DEFAULT_MODEL = 'deepseek/deepseek-v4.1-flash';
  static readonly DEFAULT_FALLBACK_MODEL = 'qwen/qwen3.8-flash';

  private readonly logger = new Logger(LlmClientService.name);

  constructor(
    @InjectRepository(AdminSettingEntity)
    private readonly settingsRepo: Repository<AdminSettingEntity>,
  ) {}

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
  async streamCompletion(
    prompt: string,
    onChunk: (chunk: string) => void,
    externalSignal?: AbortSignal,
    options?: { temperature?: number; frequency_penalty?: number; useFallbackModel?: boolean },
  ): Promise<string> {
    let dbOpenRouterKeys: string[] = [];
    let dbOpenRouterModel: string | null = null;
    let dbFallbackModel: string | null = null;

    try {
      const keysRow = await this.settingsRepo.findOne({
        where: { key: 'openrouter_api_keys' },
      });
      if (keysRow?.value) {
        dbOpenRouterKeys = JSON.parse(keysRow.value) || [];
      }
      const modelRow = await this.settingsRepo.findOne({
        where: { key: 'openrouter_model' },
      });
      if (modelRow?.value) {
        dbOpenRouterModel = modelRow.value.trim() || null;
      }
      const fallbackRow = await this.settingsRepo.findOne({
        where: { key: 'openrouter_fallback_model' },
      });
      if (fallbackRow?.value) {
        dbFallbackModel = fallbackRow.value.trim() || null;
      }
    } catch (err) {
      this.logger.error(
        'Failed to load OpenRouter settings from database: ' + err,
      );
    }

    const openRouterKeys = dbOpenRouterKeys.filter(Boolean);
    if (openRouterKeys.length === 0) {
      const openRouterKey = process.env.OPENROUTER_API_KEY;
      const openRouterFallbackKey = process.env.OPENROUTER_API_KEY_FALLBACK;
      if (openRouterKey) openRouterKeys.push(openRouterKey);
      if (openRouterFallbackKey) openRouterKeys.push(openRouterFallbackKey);
    }

    const primaryModel =
      dbOpenRouterModel ||
      process.env.OPENROUTER_MODEL ||
      LlmClientService.DEFAULT_MODEL;
    // Backup model: used for the orchestrator's last retry (after the
    // primary gave an empty/repeated reply) and whenever the primary fails
    // outright on every key — so one model's outage or bad turn never
    // stops a story.
    const fallbackModel =
      dbFallbackModel ||
      process.env.OPENROUTER_FALLBACK_MODEL ||
      LlmClientService.DEFAULT_FALLBACK_MODEL;
    const openRouterModel = options?.useFallbackModel
      ? fallbackModel
      : primaryModel;
    const openAiKey = process.env.OPENAI_API_KEY;

    let anyChunkForwarded = false;
    const guardedOnChunk = (chunk: string) => {
      anyChunkForwarded = true;
      onChunk(chunk);
    };

    for (let i = 0; i < openRouterKeys.length; i++) {
      if (anyChunkForwarded) break;
      const apiKey = openRouterKeys[i];
      try {
        if (i > 0) {
          this.logger.warn(
            `Primary OpenRouter key(s) failed before streaming any content — retrying with key #${i + 1}.`,
          );
        }
        return await this.callOpenRouter(
          prompt,
          guardedOnChunk,
          apiKey,
          openRouterModel,
          externalSignal,
          options,
        );
      } catch (e) {
        const maskedKey =
          apiKey.length > 12
            ? `${apiKey.slice(0, 8)}...${apiKey.slice(-4)}`
            : 'short-key';
        this.logger.warn(
          `OpenRouter key #${i + 1} (${maskedKey}) API call failed: ` + e,
        );
      }
    }

    if (
      !anyChunkForwarded &&
      openRouterKeys.length > 0 &&
      fallbackModel &&
      fallbackModel !== openRouterModel
    ) {
      try {
        this.logger.warn(
          `Model ${openRouterModel} failed on every key — retrying once with backup model ${fallbackModel}.`,
        );
        return await this.callOpenRouter(
          prompt,
          guardedOnChunk,
          openRouterKeys[0],
          fallbackModel,
          externalSignal,
          options,
        );
      } catch (e) {
        this.logger.warn(`Backup model ${fallbackModel} also failed: ` + e);
      }
    }

    if (openAiKey && !anyChunkForwarded) {
      try {
        return await this.callOpenAI(prompt, guardedOnChunk, externalSignal, options);
      } catch (e) {
        this.logger.warn('OpenAI API call failed: ' + e);
      }
    }

    throw new Error('NO_LLM_PROVIDER_AVAILABLE');
  }

  async hasConfiguredProvider(): Promise<boolean> {
    try {
      const keysRow = await this.settingsRepo.findOne({
        where: { key: 'openrouter_api_keys' },
      });
      if (keysRow?.value) {
        const dbKeys = JSON.parse(keysRow.value) || [];
        if (dbKeys.filter(Boolean).length > 0) return true;
      }
    } catch {}
    return !!(
      process.env.OPENROUTER_API_KEY ||
      process.env.OPENROUTER_API_KEY_FALLBACK ||
      process.env.OPENAI_API_KEY
    );
  }

  private async callOpenRouter(
    prompt: string,
    onChunk: (chunk: string) => void,
    apiKey: string,
    model: string,
    externalSignal?: AbortSignal,
    options?: { temperature?: number; frequency_penalty?: number; useFallbackModel?: boolean },
  ): Promise<string> {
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
      // Reasoning ("thinking") models such as DeepSeek V4.1 Flash think by
      // default: measured ~900 of the 1024 max_tokens spent on hidden
      // reasoning and ~5s added before the first visible word, which is
      // what produced blank/cut-off replies ("trouble generating a reply")
      // and the laggy feel. A roleplay turn doesn't need it, so it's turned
      // off. Some models refuse to disable it (400 "Reasoning is
      // mandatory") — for those the request is retried once without it.
      const send = (disableReasoning: boolean) =>
        fetch('https://openrouter.ai/api/v1/chat/completions', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${apiKey}`,
            'HTTP-Referer': 'https://kchat.app',
            'X-Title': 'Kirdar Engine',
          },
          body: JSON.stringify({
            model,
            ...(disableReasoning ? { reasoning: { enabled: false } } : {}),
              messages: [{ role: 'user', content: prompt }],
              stream: true,
              temperature: options?.temperature ?? 0.65,
              // Nudges the model away from re-emitting text it already just
              // generated — a real, observed failure mode in production was
              // the SAME sentence/phrase looping verbatim 3-7 times within
              // one turn (e.g. "Pandit ji? Pandit ji? Kya aap yahan ho?"
              // repeated back to back), which gets worse under the long
              // prompts this engine sends. 0.4 is a conservative value —
              // enough to break a degenerate loop without noticeably
              // flattening normal dialogue variety. This is a root-cause
              // mitigation; consolidateAndBudget's collapseRepeatedPhrases
              // is the safety net for whatever slips through anyway.
              frequency_penalty: options?.frequency_penalty ?? 0.4,
              // Hard ceiling on generation length — both engines' own replies
              // are short (Story Mode's visible text is capped at 120 words
              // by orchestrator's own word-budget truncation, Challenge Mode
              // even shorter), so 1024 tokens is generous headroom for the
              // reply plus its trailing STATE/SCORE JSON block. Without this,
              // a model that starts hallucinating/rambling (no natural stop)
              // has no ceiling except the caller's 45s turn watchdog — which
              // then kills the ENTIRE turn as "taking too long" instead of the
              // request finishing (possibly still usably) sooner. This caps
              // worst-case generation time directly at the source rather than
              // only truncating after the fact.
              max_tokens: 1024,
            }),
            signal: controller.signal,
        });
      try {
        response = await send(true);
        if (response.status === 400) {
          const body = await response.text().catch(() => '');
          if (/reasoning/i.test(body)) {
            response = await send(false);
          } else {
            throw new Error(`OpenRouter status 400: ${body.slice(0, 200)}`);
          }
        }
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
      // OpenRouter reports a provider failure that happens AFTER the 200
      // headers as an SSE chunk with an "error" field (and no choices).
      // That used to be swallowed by the catch below, so the call returned
      // an empty string after many seconds and the turn had to be retried —
      // the "reply takes 15-20s" case. Tracked here so it can be thrown.
      let streamError = '';
      let provider = '';
      let finishReason = '';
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
                if (data.provider) provider = data.provider;
                if (data.error) {
                  streamError =
                    data.error.message || JSON.stringify(data.error);
                }
                const choice = data.choices?.[0];
                if (choice?.finish_reason) finishReason = choice.finish_reason;
                const content = choice?.delta?.content || '';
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

      if (!fullText.trim()) {
        // Throwing (instead of returning '') lets streamCompletion move on
        // to the next key / the backup model right away.
        throw new Error(
          `Empty response from ${model} (provider ${provider || 'unknown'}, finish ${finishReason || 'none'}${streamError ? `, error: ${streamError.slice(0, 200)}` : ''})`,
        );
      }

      return fullText;
    } finally {
      if (externalSignal)
        externalSignal.removeEventListener('abort', onExternalAbort);
    }
  }

  private async callOpenAI(
    prompt: string,
    onChunk: (chunk: string) => void,
    externalSignal?: AbortSignal,
    options?: { temperature?: number; frequency_penalty?: number; useFallbackModel?: boolean },
  ): Promise<string> {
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
            temperature: options?.temperature ?? 0.65,
            // Same reasoning as the OpenRouter call above — nudge away from
            // verbatim repetition loops.
            frequency_penalty: options?.frequency_penalty ?? 0.4,
            // Same reasoning as the OpenRouter call above — bound worst-case
            // generation length/time at the API level.
            max_tokens: 1024,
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
      if (externalSignal)
        externalSignal.removeEventListener('abort', onExternalAbort);
    }
  }
}
