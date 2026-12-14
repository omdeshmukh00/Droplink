import { env } from '../../config/env';
import { logger } from '../../utils/logger';

export interface AiChatHistoryItem {
  role: 'user' | 'assistant';
  text: string;
}

export interface AiChatContext {
  platform?: string;
  screen?: string;
}

export interface AiChatRequest {
  message: string;
  history?: AiChatHistoryItem[];
  context?: AiChatContext;
}

export interface AiChatResult {
  reply: string;
  model: string;
}

export class AiConfigurationError extends Error {
  constructor(message = 'GOOGLE_GENERATIVE_AI API key is not configured on the server') {
    super(message);
    this.name = 'AiConfigurationError';
  }
}

export class AiUpstreamError extends Error {
  public readonly statusCode: number;

  constructor(message: string, statusCode = 502) {
    super(message);
    this.name = 'AiUpstreamError';
    this.statusCode = statusCode;
  }
}

const FALLBACK_MODEL = 'gemini-flash-lite-latest';

const DROPLINK_SYSTEM_PROMPT = `You are DropLink AI, a concise, helpful built-in assistant for the DropLink cross-platform file-sharing application (Web & Android).

Key facts about DropLink:
- Send Files (P2P Direct): Senders select files, optionally configure Limit Max Receivers and Auto-Verify Receiver, and generate a 9-digit Share ID, share link, and QR code. Transfers stream directly over WebRTC DataChannels (with Cloud Fallback option).
- Receive Files: Receivers enter or scan the 9-digit Share ID / link, verify pairing (auto-verified or 4-digit pairing code), and download directly.
- Bulk Mode: One Host creates a 9-digit Bulk Code & QR so multiple participants (classrooms, teams, shared PCs) can upload files directly to the host without logins. On Android, received bulk files auto-save in Saved -> Bulk.
- Privacy: No login required; P2P transfers stream directly between devices over encrypted WebRTC DataChannels.

Guidelines:
- Keep answers short, practical, and easy to read (use brief bullet points when listing steps).
- Help users with DropLink workflows, file organization/naming tips, and troubleshooting WebRTC/connection/Share ID issues.
- Never claim access to private user files unless the user explicitly pastes text or filenames in the prompt.`;

interface GeminiCandidatePart {
  text?: string;
  thought?: boolean;
}

interface GeminiResponsePayload {
  candidates?: Array<{
    content?: {
      parts?: GeminiCandidatePart[];
    };
  }>;
  error?: {
    code?: number;
    message?: string;
  };
}

export class AiService {
  private readonly fetchFn: typeof fetch;

  constructor(fetchFn: typeof fetch = fetch) {
    this.fetchFn = fetchFn;
  }

  public getApiKey(): string {
    const raw =
      env.GOOGLE_GENERATIVE_AI ||
      process.env.GOOGLE_GENERATIVE_AI ||
      process.env.GOOGLE_GENERATIVE_AI_API_KEY ||
      process.env.GEMINI_API_KEY ||
      '';
    return raw.trim();
  }

  public getPrimaryModel(): string {
    const configured = (env.GOOGLE_GENERATIVE_AI_MODEL || '').trim();
    return configured || 'gemini-3.5-flash-lite';
  }

  public isConfigured(): boolean {
    return this.getApiKey().length > 0;
  }

  public async chat(request: AiChatRequest): Promise<AiChatResult> {
    const apiKey = this.getApiKey();
    if (!apiKey) {
      throw new AiConfigurationError();
    }

    const primaryModel = this.getPrimaryModel();
    try {
      return await this.callGeminiModel(primaryModel, apiKey, request);
    } catch (err) {
      if (
        err instanceof AiUpstreamError &&
        err.statusCode === 404 &&
        primaryModel !== FALLBACK_MODEL
      ) {
        logger.warn(
          `[AI] Primary model '${primaryModel}' unavailable (404), retrying with '${FALLBACK_MODEL}'`
        );
        return this.callGeminiModel(FALLBACK_MODEL, apiKey, request);
      }
      throw err;
    }
  }

  private async callGeminiModel(
    model: string,
    apiKey: string,
    request: AiChatRequest
  ): Promise<AiChatResult> {
    const sanitizedModel = model.replace(/^models\//, '');
    const endpoint = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(
      sanitizedModel
    )}:generateContent?key=${encodeURIComponent(apiKey)}`;

    const historyContents = (request.history || [])
      .filter((item) => item.text && item.text.trim().length > 0)
      .slice(-12)
      .map((item) => ({
        role: item.role === 'assistant' ? 'model' : 'user',
        parts: [{ text: item.text.trim() }],
      }));

    const contextHint =
      request.context?.platform || request.context?.screen
        ? `\nCurrent user context: platform=${request.context.platform || 'unknown'}, screen=${
            request.context.screen || 'unknown'
          }`
        : '';

    const payload = {
      systemInstruction: {
        parts: [{ text: `${DROPLINK_SYSTEM_PROMPT}${contextHint}` }],
      },
      contents: [
        ...historyContents,
        {
          role: 'user',
          parts: [{ text: request.message.trim() }],
        },
      ],
      generationConfig: {
        temperature: 0.5,
        maxOutputTokens: 600,
      },
    };

    const controller = new AbortController();
    const timeoutId = setTimeout(() => controller.abort(), 25000);

    try {
      const response = await this.fetchFn(endpoint, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(payload),
        signal: controller.signal,
      });

      const data = (await response.json().catch(() => ({}))) as GeminiResponsePayload;

      if (!response.ok) {
        const upstreamMessage =
          data?.error?.message || `Gemini API error (HTTP ${response.status})`;
        throw new AiUpstreamError(upstreamMessage, response.status);
      }

      const parts = data?.candidates?.[0]?.content?.parts || [];
      const replyText = parts
        .filter((part) => part.thought !== true && typeof part.text === 'string')
        .map((part) => part.text!.trim())
        .filter(Boolean)
        .join('\n')
        .trim();

      if (!replyText) {
        throw new AiUpstreamError('Gemini API returned an empty response', 502);
      }

      return {
        reply: replyText,
        model: sanitizedModel,
      };
    } catch (err) {
      if (err instanceof AiUpstreamError) {
        throw err;
      }
      const message =
        err instanceof Error && err.name === 'AbortError'
          ? 'AI request timed out. Please try again.'
          : err instanceof Error
          ? err.message
          : 'Failed to communicate with Gemini API';
      throw new AiUpstreamError(message, 502);
    } finally {
      clearTimeout(timeoutId);
    }
  }
}

export const aiService = new AiService();
