import { Request, Response } from 'express';
import { z } from 'zod';
import { HttpStatusCodes } from '../../constants/httpStatusCodes';
import { logger } from '../../utils/logger';
import {
  aiService,
  AiConfigurationError,
  AiUpstreamError,
} from './ai.service';

const chatRequestSchema = z.object({
  message: z
    .string()
    .trim()
    .min(1, 'Message cannot be empty')
    .max(2000, 'Message is too long (max 2000 characters)'),
  history: z
    .array(
      z.object({
        role: z.enum(['user', 'assistant']),
        text: z.string().max(4000),
      })
    )
    .max(12)
    .optional(),
  context: z
    .object({
      platform: z.string().max(40).optional(),
      screen: z.string().max(80).optional(),
    })
    .optional(),
});

export class AiController {
  public getStatus = async (_req: Request, res: Response): Promise<Response> => {
    return res.status(HttpStatusCodes.OK).json({
      success: true,
      data: {
        configured: aiService.isConfigured(),
        model: aiService.getPrimaryModel(),
      },
    });
  };

  public chat = async (req: Request, res: Response): Promise<Response> => {
    const parsed = chatRequestSchema.safeParse(req.body);
    if (!parsed.success) {
      const firstIssue = parsed.error.issues[0]?.message || 'Invalid AI chat request';
      return res.status(HttpStatusCodes.BAD_REQUEST).json({
        success: false,
        message: firstIssue,
      });
    }

    try {
      const result = await aiService.chat(parsed.data);
      return res.status(HttpStatusCodes.OK).json({
        success: true,
        data: result,
      });
    } catch (error) {
      if (error instanceof AiConfigurationError) {
        return res.status(HttpStatusCodes.SERVICE_UNAVAILABLE).json({
          success: false,
          message: error.message,
        });
      }

      if (error instanceof AiUpstreamError) {
        logger.warn(`[AI] Upstream Gemini error (${error.statusCode}): ${error.message}`);
        return res.status(HttpStatusCodes.BAD_GATEWAY).json({
          success: false,
          message: 'AI assistant is temporarily unavailable. Please try again.',
        });
      }

      const errorMessage = error instanceof Error ? error.message : 'Unknown AI error';
      logger.error(`[AI] Unexpected chat failure: ${errorMessage}`);
      return res.status(HttpStatusCodes.INTERNAL_SERVER_ERROR).json({
        success: false,
        message: 'Failed to process AI chat request',
      });
    }
  };
}

export const aiController = new AiController();
