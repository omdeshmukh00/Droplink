import { Router } from 'express';
import { downloadController } from '../controllers/download.controller';
import { requireModeEnabled } from '../../../middleware/maintenance.middleware';

const router = Router();

// GET /api/v1/download/share/:shareId - Receiver lookup by Share ID
router.get('/share/:shareId', requireModeEnabled('receive'), downloadController.getByShareId);

// GET /api/v1/download/:token/download - Stream download
router.get('/:token/download', requireModeEnabled('receive'), downloadController.download);

// GET /api/v1/download/:token/status - Get status
router.get('/:token/status', downloadController.getStatus);

// GET /api/v1/download/:token - Stream download directly
router.get('/:token', requireModeEnabled('receive'), downloadController.download);

export const downloadRoutes = router;
