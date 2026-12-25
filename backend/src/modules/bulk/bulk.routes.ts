import { Router } from 'express';
import { bulkController } from './controllers/bulk.controller';
import { requireModeEnabled } from '../../middleware/maintenance.middleware';

const router = Router();

// REST Endpoints
router.post('/sessions', requireModeEnabled('bulk'), bulkController.createSession);
router.get('/sessions/:bulkCode', requireModeEnabled('bulk'), bulkController.getSessionInfo);
router.post('/sessions/:sessionId/join', requireModeEnabled('bulk'), bulkController.joinSession);
router.get('/sessions/:sessionId/status', bulkController.getSessionStatus);
router.delete('/sessions/:sessionId', bulkController.endSession);

export const bulkRoutes = router;
