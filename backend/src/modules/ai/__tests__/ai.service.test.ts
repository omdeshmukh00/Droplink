import { describe, it, beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import request from 'supertest';
import app from '../../../app';
import { env } from '../../../config/env';
import { AiConfigurationError, AiService } from '../ai.service';

describe('AiService & AI Routes', () => {
  const originalKey = env.GOOGLE_GENERATIVE_AI;
  const originalModel = env.GOOGLE_GENERATIVE_AI_MODEL;

  beforeEach(() => {
    (env as Record<string, unknown>).GOOGLE_GENERATIVE_AI = 'test-gemini-key';
    (env as Record<string, unknown>).GOOGLE_GENERATIVE_AI_MODEL = 'gemini-3.5-flash-lite';
  });

  afterEach(() => {
    (env as Record<string, unknown>).GOOGLE_GENERATIVE_AI = originalKey;
    (env as Record<string, unknown>).GOOGLE_GENERATIVE_AI_MODEL = originalModel;
  });

  it('sends systemInstruction + filtered history to Gemini and excludes internal thought parts', async () => {
    let capturedUrl = '';
    let capturedBody: Record<string, unknown> = {};

    const mockFetch: typeof fetch = async (input, init) => {
      capturedUrl = String(input);
      capturedBody = JSON.parse(String(init?.body || '{}'));
      return {
        ok: true,
        status: 200,
        json: async () => ({
          candidates: [
            {
              content: {
                parts: [
                  { text: 'internal reasoning', thought: true },
                  { text: 'DropLink streams files peer-to-peer using WebRTC.' },
                ],
              },
            },
          ],
        }),
      } as unknown as Response;
    };

    const service = new AiService(mockFetch);
    const result = await service.chat({
      message: 'How does DropLink work?',
      history: [{ role: 'user', text: 'Hi' }],
      context: { platform: 'web', screen: '/send' },
    });

    assert.ok(capturedUrl.includes('gemini-3.5-flash-lite:generateContent'));
    assert.ok(capturedUrl.includes('key=test-gemini-key'));
    assert.equal(result.model, 'gemini-3.5-flash-lite');
    assert.equal(result.reply, 'DropLink streams files peer-to-peer using WebRTC.');
    const contents = capturedBody.contents as Array<{ role: string }>;
    assert.equal(contents.length, 2);
    assert.equal(contents[0]?.role, 'user');
  });

  it('falls back to gemini-flash-lite-latest if primary model returns 404', async () => {
    const calledUrls: string[] = [];
    const mockFetch: typeof fetch = async (input) => {
      const url = String(input);
      calledUrls.push(url);
      if (calledUrls.length === 1) {
        return {
          ok: false,
          status: 404,
          json: async () => ({ error: { code: 404, message: 'Model not found' } }),
        } as unknown as Response;
      }
      return {
        ok: true,
        status: 200,
        json: async () => ({
          candidates: [{ content: { parts: [{ text: 'Fallback answer' }] } }],
        }),
      } as unknown as Response;
    };

    const service = new AiService(mockFetch);
    const result = await service.chat({ message: 'Hello' });

    assert.equal(calledUrls.length, 2);
    assert.ok(calledUrls[1]?.includes('gemini-flash-lite-latest:generateContent'));
    assert.equal(result.reply, 'Fallback answer');
    assert.equal(result.model, 'gemini-flash-lite-latest');
  });

  it('throws AiConfigurationError when GOOGLE_GENERATIVE_AI is empty', async () => {
    (env as Record<string, unknown>).GOOGLE_GENERATIVE_AI = '';
    const prevRaw = process.env.GOOGLE_GENERATIVE_AI;
    process.env.GOOGLE_GENERATIVE_AI = '';
    try {
      const service = new AiService();
      await assert.rejects(() => service.chat({ message: 'Hi' }), AiConfigurationError);
    } finally {
      process.env.GOOGLE_GENERATIVE_AI = prevRaw;
    }
  });

  it('GET /api/v1/ai/status reports configuration without exposing key', async () => {
    const res = await request(app).get('/api/v1/ai/status');
    assert.equal(res.status, 200);
    assert.equal(res.body.success, true);
    assert.equal(typeof res.body.data.configured, 'boolean');
    assert.equal(JSON.stringify(res.body).includes('test-gemini-key'), false);
  });

  it('POST /api/v1/ai/chat rejects empty message with 400', async () => {
    const res = await request(app).post('/api/v1/ai/chat').send({ message: '   ' });
    assert.equal(res.status, 400);
    assert.equal(res.body.success, false);
  });
});
