import { Router } from 'express';
import { aiRateLimiter } from '../../middleware/rateLimiter';
import { aiController } from './ai.controller';

const router = Router();

router.get('/status', aiController.getStatus);
router.post('/chat', aiRateLimiter, aiController.chat);

export const aiRoutes = router;
