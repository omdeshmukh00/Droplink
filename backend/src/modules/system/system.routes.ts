import { Router, Request, Response } from 'express';
import { HttpStatusCodes } from '../../constants/httpStatusCodes';
import { aiService } from '../ai/ai.service';
import { systemService } from './system.service';

const router = Router();

router.get('/status', async (_req: Request, res: Response) => {
  const status = await systemService.getPublicStatus();
  res.status(HttpStatusCodes.OK).json({
    success: true,
    data: {
      aiEnabled: status.aiEnabled,
      aiConfigured: aiService.isConfigured(),
      model: aiService.getPrimaryModel(),
      maintenance: status.maintenance,
    },
  });
});

export const systemRoutes = router;
